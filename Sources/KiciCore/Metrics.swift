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
    /// 0...1, decays. Rises whenever she has something to do (you, the laser, a bird, a mouse, the vacuum);
    /// well-spaced petting adds a lot, rapid clicking takes some away. (Was "affection" before v0.6.)
    public var engagement: Double = 0.5
    public var pendingPoop: Bool = false
    /// Unscooped visits to her litter tray, and whether she has left a protest beside it.
    public var litterCount = 0
    public var protestPile = false
    public var petState: PetState = .roaming

    // bookkeeping
    public var poopDueAt: Date?
    public var dayKey: String = ""
    public var fullMealToday = false
    public var halfMealToday = false
    public var dietStreak = 0                  // consecutive finished days fed only half meals
    public var lastDietDayKey: String?
    public var napUntil: Date?
    public var treatsToday = 0                 // resets at midnight; the 4th+ counts as half a meal

    public init() {}

    private enum LegacyKeys: String, CodingKey { case affection }

    enum CodingKeys: String, CodingKey {
        case hunger, weightStatus, dailyMealsFed, engagement, pendingPoop, petState, poopDueAt, dayKey
        case litterCount, protestPile
        case fullMealToday, halfMealToday, dietStreak, lastDietDayKey, napUntil, treatsToday
    }

    /// Tolerant decoding: fields added in later versions fall back to defaults, so an older save
    /// still loads instead of resetting the pet.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = PetMetrics()
        hunger = try c.decodeIfPresent(Double.self, forKey: .hunger) ?? d.hunger
        weightStatus = try c.decodeIfPresent(WeightStatus.self, forKey: .weightStatus) ?? d.weightStatus
        dailyMealsFed = try c.decodeIfPresent(Double.self, forKey: .dailyMealsFed) ?? d.dailyMealsFed
        engagement = try c.decodeIfPresent(Double.self, forKey: .engagement)
            ?? decoder.container(keyedBy: LegacyKeys.self).decodeIfPresent(Double.self, forKey: .affection)
            ?? d.engagement
        pendingPoop = try c.decodeIfPresent(Bool.self, forKey: .pendingPoop) ?? d.pendingPoop
        petState = try c.decodeIfPresent(PetState.self, forKey: .petState) ?? d.petState
        poopDueAt = try c.decodeIfPresent(Date.self, forKey: .poopDueAt)
        litterCount = try c.decodeIfPresent(Int.self, forKey: .litterCount) ?? 0
        protestPile = try c.decodeIfPresent(Bool.self, forKey: .protestPile) ?? false
        dayKey = try c.decodeIfPresent(String.self, forKey: .dayKey) ?? d.dayKey
        fullMealToday = try c.decodeIfPresent(Bool.self, forKey: .fullMealToday) ?? false
        halfMealToday = try c.decodeIfPresent(Bool.self, forKey: .halfMealToday) ?? false
        dietStreak = try c.decodeIfPresent(Int.self, forKey: .dietStreak) ?? 0
        lastDietDayKey = try c.decodeIfPresent(String.self, forKey: .lastDietDayKey)
        napUntil = try c.decodeIfPresent(Date.self, forKey: .napUntil)
        treatsToday = try c.decodeIfPresent(Int.self, forKey: .treatsToday) ?? 0
    }

    public var isSad: Bool { engagement < PetRules.sadBelow }
}

public enum MetricsEvent: Equatable, Sendable {
    case poopAppeared, becameFrail, becameOverweight, becameSick, recovered, dayRolledOver
}

public enum TreatResult: Equatable, Sendable {
    case treat                    // a small snack: +hunger, +engagement
    case countedAsMeal([MetricsEvent])   // over the daily treat allowance: counts as half a meal
    case refusedSick
}

public enum FeedResult: Equatable, Sendable {
    case fed([MetricsEvent])
    case refusedSick
    case refusedHalfNotOverweight
}

/// The rules from the brief, as pure functions over `PetMetrics`.
public struct PetRules: Sendable {
    public static let hungerDrainPerSecond = 1.0 / 86_400        // full -> empty in a day
    public static let engagementDecayPerSecond = 1.0 / (36 * 3600)
    /// While she's busy with something (chasing, playing, riding, being handled): 0.05 a minute, so
    /// 20 minutes of play takes her from empty to full.
    public static let engagedGainPerSecond = 0.05 / 60
    public static let frailBelow = 0.15
    public static let sadBelow = 0.2
    public static let poopDelay: TimeInterval = 10 * 60
    public static let overweightAbove = 1.0
    public static let sickAbove = 3.0
    public static let treatsPerDay = 3
    public static let treatHunger = 0.1
    public static let treatEngagement = 0.08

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
    /// Time spent engaged with something (counted by the app from the brain's `engaged` flag).
    public func engaged(_ m: inout PetMetrics, for dt: TimeInterval) {
        m.engagement = min(1, m.engagement + max(0, dt) * Self.engagedGainPerSecond)
    }

    public func advance(_ m: inout PetMetrics, by dt: TimeInterval, now: Date) -> [MetricsEvent] {
        var ev: [MetricsEvent] = []
        if rollover(&m, now: now) { ev.append(.dayRolledOver) }
        let dt = max(0, dt)
        m.hunger = clamp(m.hunger - dt * Self.hungerDrainPerSecond)
        m.engagement = clamp(m.engagement - dt * Self.engagementDecayPerSecond)
        if let due = m.poopDueAt, due <= now {
            m.poopDueAt = nil
            // (with a litter tray the app routes her there; `pendingPoop` then means "something to scoop")
            m.pendingPoop = true; ev.append(.poopAppeared)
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
        m.treatsToday = 0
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

    public func clearPoop(_ m: inout PetMetrics) { m.pendingPoop = false; m.litterCount = 0; m.protestPile = false }

    /// The tray is too dirty to use (she protests beside it instead). A fussier cat tolerates less.
    public static func litterTooDirty(count: Int, finicky: Double) -> Bool { count >= (finicky >= 0.75 ? 1 : 2) }

    public func treatsLeft(_ m: PetMetrics) -> Int { max(0, Self.treatsPerDay - m.treatsToday) }

    /// A treat: small and good, up to 3 a day; after that each one counts as half a meal (weight rules apply).
    public func treat(_ m: inout PetMetrics, now: Date) -> TreatResult {
        rollover(&m, now: now)
        if m.weightStatus == .sick { return .refusedSick }
        m.treatsToday += 1
        m.engagement = clamp(m.engagement + Self.treatEngagement)
        if m.treatsToday <= Self.treatsPerDay {
            m.hunger = clamp(m.hunger + Self.treatHunger)
            return .treat
        }
        let before = m.weightStatus
        m.dailyMealsFed += 0.5
        m.hunger = clamp(m.hunger + 0.5)
        if m.dailyMealsFed > Self.sickAbove { m.weightStatus = .sick }
        else if m.dailyMealsFed > Self.overweightAbove { m.weightStatus = .overweight }
        var ev: [MetricsEvent] = []
        if m.weightStatus != before { ev.append(m.weightStatus == .sick ? .becameSick : .becameOverweight) }
        return .countedAsMeal(ev)
    }

    private func date(fromKey k: String) -> Date? {
        let p = k.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12))
    }
}

@inline(__always) func clamp(_ x: Double, _ lo: Double = 0, _ hi: Double = 1) -> Double { min(hi, max(lo, x)) }
