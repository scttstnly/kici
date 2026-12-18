import Foundation

public enum WeightStatus: String, Codable, CaseIterable, Sendable {
    case frail, normal, overweight, sick
}

public enum PetState: String, Codable, CaseIterable, Sendable {
    case napping, roaming, climbing, resting, idleAction, sick
}

public enum Meal: String, Sendable {
    case full, half
    public var amount: Double { self == .full ? 1.0 : 0.5 }
}

/// Everything that survives a relaunch. `dailyMealsFed` is a Double (the brief says Int) because a
/// half meal counts 0.5.
public struct PetMetrics: Codable, Equatable, Sendable {
    public var hunger: Double = 0.8            // 0...1, 1 = full; drains continuously
    public var weightStatus: WeightStatus = .normal
    public var dailyMealsFed: Double = 0       // resets at local midnight
    public var affection: Double = 0.5         // 0...1, decays; petting rhythm moves it
    public var pendingPoop: Bool = false
    public var petState: PetState = .roaming

    // bookkeeping
    public var poopDueAt: Date?
    public var dayKey: String = ""
    public var fullMealToday = false
    public var halfMealToday = false
    public var dietStreak = 0                  // consecutive finished days fed only half meals
    public var lastDietDayKey: String?
    public var napUntil: Date?

    public init() {}

    public var isSad: Bool { affection < PetRules.sadBelow }
}

public enum MetricsEvent: Equatable, Sendable {
    case poopAppeared, becameFrail, becameOverweight, becameSick, recovered, dayRolledOver
}

public enum FeedResult: Equatable, Sendable {
    case fed([MetricsEvent])
    case refusedSick
    case refusedHalfNotOverweight
}

/// The rules from the brief, as pure functions over `PetMetrics`.
public struct PetRules: Sendable {
    public static let hungerDrainPerSecond = 1.0 / 86_400        // full -> empty in a day
    public static let affectionDecayPerSecond = 1.0 / (36 * 3600)
    public static let frailBelow = 0.15
    public static let sadBelow = 0.2
    public static let poopDelay: TimeInterval = 10 * 60
    public static let overweightAbove = 1.0
    public static let sickAbove = 3.0

    public var calendar: Calendar

    public init(calendar: Calendar = .current) { self.calendar = calendar }

    public func dayKey(_ d: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    func previousDayKey(_ d: Date) -> String {
        dayKey(calendar.date(byAdding: .day, value: -1, to: d) ?? d)
    }

    /// Continuous drains and timers. Call often (the app ticks at 1 Hz).
    @discardableResult
    public func advance(_ m: inout PetMetrics, by dt: TimeInterval, now: Date) -> [MetricsEvent] {
        var ev: [MetricsEvent] = []
        if rollover(&m, now: now) { ev.append(.dayRolledOver) }
        let dt = max(0, dt)
        m.hunger = clamp(m.hunger - dt * Self.hungerDrainPerSecond)
        m.affection = clamp(m.affection - dt * Self.affectionDecayPerSecond)
        if let due = m.poopDueAt, due <= now {
            m.poopDueAt = nil
            if !m.pendingPoop { m.pendingPoop = true; ev.append(.poopAppeared) }
        }
        if m.weightStatus == .normal && m.hunger < Self.frailBelow {
            m.weightStatus = .frail
            ev.append(.becameFrail)
        }
        return ev
    }

    /// Local-midnight reset. Returns true if a new day started.
    @discardableResult
    public func rollover(_ m: inout PetMetrics, now: Date) -> Bool {
        let today = dayKey(now)
        if m.dayKey.isEmpty { m.dayKey = today; return false }
        guard m.dayKey != today else { return false }

        // close out the finished day for the diet rule
        if m.halfMealToday && !m.fullMealToday {
            let finished = m.dayKey
            let dayBeforeFinished = dayKey(calendar.date(byAdding: .day, value: -1,
                                                        to: date(fromKey: finished) ?? now) ?? now)
            m.dietStreak = (m.lastDietDayKey == dayBeforeFinished) ? m.dietStreak + 1 : 1
            m.lastDietDayKey = finished
        } else {
            m.dietStreak = 0
            m.lastDietDayKey = nil
        }
        if m.weightStatus == .sick { m.weightStatus = .overweight }      // sleeps it off
        if m.weightStatus == .overweight && m.dietStreak >= 2 { m.weightStatus = .normal }

        m.dayKey = today
        m.dailyMealsFed = 0
        m.fullMealToday = false
        m.halfMealToday = false
        return true
    }

    public func canFeed(_ m: PetMetrics, _ meal: Meal) -> Bool {
        if m.weightStatus == .sick { return false }
        if meal == .half && m.weightStatus != .overweight { return false }
        return true
    }

    public func feed(_ m: inout PetMetrics, _ meal: Meal, now: Date) -> FeedResult {
        rollover(&m, now: now)
        if m.weightStatus == .sick { return .refusedSick }
        if meal == .half && m.weightStatus != .overweight { return .refusedHalfNotOverweight }

        var ev: [MetricsEvent] = []
        let before = m.weightStatus
        m.dailyMealsFed += meal.amount
        m.hunger = clamp(m.hunger + meal.amount)
        m.poopDueAt = now.addingTimeInterval(Self.poopDelay)
        switch meal {
        case .full: m.fullMealToday = true
        case .half:
            m.halfMealToday = true
            // second consecutive day of half meals only: back to normal straight away
            if !m.fullMealToday && m.lastDietDayKey == previousDayKey(now) && m.dietStreak >= 1 {
                m.weightStatus = .normal
                m.dietStreak += 1
                m.lastDietDayKey = nil   // counted; don't double-count at midnight
            }
        }

        if m.dailyMealsFed > Self.sickAbove {
            m.weightStatus = .sick
        } else if m.dailyMealsFed > Self.overweightAbove {
            m.weightStatus = .overweight
        } else if m.weightStatus == .frail && m.hunger >= Self.frailBelow {
            m.weightStatus = .normal
        }
        if m.weightStatus != before {
            switch m.weightStatus {
            case .sick: ev.append(.becameSick)
            case .overweight: ev.append(.becameOverweight)
            case .normal: ev.append(.recovered)
            case .frail: ev.append(.becameFrail)
            }
        }
        return .fed(ev)
    }

    public func clearPoop(_ m: inout PetMetrics) { m.pendingPoop = false }

    private func date(fromKey k: String) -> Date? {
        let p = k.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12))
    }
}

@inline(__always) func clamp(_ x: Double, _ lo: Double = 0, _ hi: Double = 1) -> Double { min(hi, max(lo, x)) }
