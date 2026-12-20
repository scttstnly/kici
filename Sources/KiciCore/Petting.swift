import Foundation

public enum PetReaction: Equatable, Sendable {
    case loved          // well-spaced pet: +0.1 engagement
    case neutral        // pet registered, too soon/late to count
    case irritated      // >3 clicks inside 2 s: hiss, engagement drops
    case stillIrritated // clicks during the hiss: ignored
}

/// Click-rhythm rules: one pet every 3-10 s raises engagement; more than 3 clicks within 2 s irritates.
public struct PettingTracker: Sendable {
    public static let rapidWindow: TimeInterval = 2
    public static let rapidCount = 3
    public static let goodGap: ClosedRange<TimeInterval> = 3...10
    public static let loveGain = 0.1
    public static let irritationLoss = 0.15
    public static let irritationCooldown: TimeInterval = 1.5

    private var recent: [Date] = []
    private var lastPet: Date?
    private var irritatedUntil: Date?

    public init() {}

    public mutating func pet(at now: Date, metrics m: inout PetMetrics) -> PetReaction {
        if let until = irritatedUntil, now < until { return .stillIrritated }
        recent = recent.filter { now.timeIntervalSince($0) < Self.rapidWindow } + [now]
        defer { lastPet = now }
        if recent.count > Self.rapidCount {
            recent.removeAll()
            irritatedUntil = now.addingTimeInterval(Self.irritationCooldown)
            m.engagement = clamp(m.engagement - Self.irritationLoss)
            return .irritated
        }
        if let last = lastPet, Self.goodGap.contains(now.timeIntervalSince(last)) {
            m.engagement = clamp(m.engagement + Self.loveGain)
            return .loved
        }
        return .neutral
    }
}
