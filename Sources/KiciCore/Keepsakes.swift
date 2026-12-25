import Foundation

/// Rev 19: what builds up over time. Stickers for firsts, a line of diary a day, her history (for the
/// graphs), her birthday, a daily wish, and streaks of days you looked after her.
public struct Keepsakes: Codable, Equatable, Sendable {
    // MARK: stickers

    public struct StickerInfo: Sendable { public let id: String, name: String, icon: String }
    public static let stickers: [StickerInfo] = [
        .init(id: "meal", name: "First dinner", icon: "fork.knife"),
        .init(id: "vacuum", name: "Vacuum rider", icon: "circle.circle.fill"),
        .init(id: "mirror", name: "Met the cat in the mirror", icon: "rectangle.portrait.fill"),
        .init(id: "trick", name: "First trick", icon: "star.fill"),
        .init(id: "alltricks", name: "Every trick", icon: "star.circle.fill"),
        .init(id: "fly", name: "Caught a fly", icon: "ladybug.fill"),
        .init(id: "friend", name: "A best friend", icon: "heart.circle.fill"),
        .init(id: "gift", name: "First gift", icon: "gift.fill"),
        .init(id: "fetch", name: "Fetch!", icon: "arrow.uturn.backward.circle.fill"),
        .init(id: "pomodoro", name: "Break fetcher", icon: "timer"),
        .init(id: "photo", name: "First photo", icon: "camera.fill"),
        .init(id: "windup", name: "Caught the wind-up mouse", icon: "key.fill"),
        .init(id: "baggame", name: "The bag game", icon: "bag.fill"),
        .init(id: "catnip", name: "Catnip!", icon: "leaf.fill"),
        .init(id: "zoomies", name: "Zoomies", icon: "hare.fill"),
        .init(id: "cursornap", name: "Slept on the cursor", icon: "cursorarrow.rays"),
        .init(id: "wentout", name: "Went out and came back", icon: "door.left.hand.open"),
        .init(id: "adult", name: "All grown up", icon: "pawprint.fill"),
        .init(id: "senior", name: "A wise old cat", icon: "crown.fill"),
        .init(id: "birthday", name: "Birthday", icon: "birthday.cake.fill"),
        .init(id: "streak7", name: "A week of care", icon: "flame.fill"),
        .init(id: "streak30", name: "A month of care", icon: "flame.circle.fill"),
        .init(id: "bath", name: "Survived a bath", icon: "drop.fill"),
        .init(id: "wish", name: "Granted a wish", icon: "sparkles"),
        .init(id: "movedin", name: "A new housemate", icon: "house.fill"),
    ]
    public var stickers: [String: Date] = [:]
    /// Award a sticker (once). True if it's new.
    @discardableResult
    public mutating func award(_ id: String, now: Date) -> Bool {
        guard stickers[id] == nil, Keepsakes.stickers.contains(where: { $0.id == id }) else { return false }
        stickers[id] = now
        return true
    }

    // MARK: diary

    /// Day ("yyyy-MM-dd") -> what happened, counted.
    public var diary: [String: [String: Int]] = [:]
    public static func day(_ d: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    public mutating func note(_ what: String, now: Date, times: Int = 1) {
        let d = Keepsakes.day(now)
        diary[d, default: [:]][what, default: 0] += times
        if diary.count > 60 { for k in diary.keys.sorted().prefix(diary.count - 60) { diary[k] = nil } }
    }

    /// One line for a day: the two or three most telling things she did.
    public static func line(_ counts: [String: Int]) -> String {
        let phrases: [(String, (Int) -> String)] = [
            ("vacuum", { $0 == 1 ? "Rode the vacuum." : "Rode the vacuum \(times($0))." }),
            ("fly", { _ in "Caught a fly!" }),
            ("trick", { $0 == 1 ? "Learned a trick." : "Learned \($0) tricks." }),
            ("mirror", { _ in "Had words with the cat in the mirror." }),
            ("guest", { $0 == 1 ? "Had a visitor." : "Had \($0) visitors." }),
            ("mice", { $0 == 1 ? "Chased a mouse." : "Chased \($0) mice." }),
            ("birds", { $0 == 1 ? "Chattered at a bird." : "Chattered at \($0) birds." }),
            ("zoomies", { _ in "Had the zoomies." }),
            ("fetch", { $0 == 1 ? "Played fetch." : "Played fetch \(times($0))." }),
            ("gift", { _ in "Brought you a present." }),
            ("photo", { $0 == 1 ? "Posed for a photo." : "Posed for \($0) photos." }),
            ("wentout", { _ in "Went out exploring." }),
            ("cursornap", { _ in "Fell asleep on your cursor." }),
            ("bath", { _ in "Had a bath (and hasn't forgiven you)." }),
            ("laser", { _ in "Chased the red dot." }),
            ("ball", { _ in "Batted the ball about." }),
            ("meal", { $0 >= 2 ? "Ate well." : "Had dinner." }),
            ("nap", { $0 >= 3 ? "Napped a lot." : "Had a nap." }),
        ]
        let picked = phrases.filter { (counts[$0.0] ?? 0) > 0 }.prefix(3).map { $0.1(counts[$0.0]!) }
        return picked.isEmpty ? "A quiet day." : picked.joined(separator: " ")
    }
    private static func times(_ n: Int) -> String { n == 2 ? "twice" : "\(n) times" }

    // MARK: history (the graphs)

    public struct Sample: Codable, Equatable, Sendable { public var t: Date; public var hunger: Double; public var engagement: Double }
    public var history: [Sample] = []
    public var lastSampleAt: Date?
    /// Every ten minutes; a week's worth.
    public mutating func sample(hunger: Double, engagement: Double, now: Date) {
        if let l = lastSampleAt, now.timeIntervalSince(l) < 600 { return }
        lastSampleAt = now
        history.append(Sample(t: now, hunger: hunger, engagement: engagement))
        if history.count > 7 * 144 { history.removeFirst(history.count - 7 * 144) }
    }

    // MARK: birthday

    public var bornOn: Date?
    public var lastBirthday: Int?
    /// Her birthday today (the anniversary of the day she arrived), not yet celebrated this year?
    public func isBirthday(_ now: Date, calendar: Calendar = .current) -> Bool {
        guard let b = bornOn else { return false }
        let x = calendar.dateComponents([.year, .month, .day], from: b), y = calendar.dateComponents([.year, .month, .day], from: now)
        return x.month == y.month && x.day == y.day && (y.year ?? 0) > (x.year ?? 0)
    }
    public func years(_ now: Date, calendar: Calendar = .current) -> Int {
        guard let b = bornOn else { return 0 }
        return calendar.dateComponents([.year], from: b, to: now).year ?? 0
    }

    // MARK: the daily wish

    public struct WishInfo: Sendable { public let id: String, name: String, icon: String }
    public static let wishes: [WishInfo] = [
        .init(id: "laser", name: "a go with the laser", icon: "light.max"),
        .init(id: "ball", name: "a ball session", icon: "circle.fill"),
        .init(id: "brush", name: "a good brushing", icon: "comb.fill"),
        .init(id: "feather", name: "the feather wand", icon: "wand.and.rays"),
        .init(id: "fetch", name: "a game of fetch", icon: "arrow.uturn.backward"),
        .init(id: "catnip", name: "a pinch of catnip", icon: "leaf.fill"),
        .init(id: "treat", name: "a treat", icon: "gift.fill"),
        .init(id: "photo", name: "her photo taken", icon: "camera.fill"),
    ]
    public var wishDay: String?
    public var wish: String?
    public var wishGranted = false
    public static let wishFish = 5
    /// Today's wish (picked fresh each day).
    public mutating func todaysWish(now: Date, pick: (Int) -> Int) -> String {
        let d = Keepsakes.day(now)
        if wishDay != d || wish == nil {
            wishDay = d; wishGranted = false
            wish = Keepsakes.wishes[pick(Keepsakes.wishes.count)].id
        }
        return wish!
    }
    /// She got something: if it was today's wish, it's granted (true, once).
    public mutating func grant(_ what: String, now: Date) -> Bool {
        guard wishDay == Keepsakes.day(now), wish == what, !wishGranted else { return false }
        wishGranted = true
        return true
    }

    // MARK: streaks

    /// Days in a row you fed her and played with her.
    public var streak = 0
    public var streakDay: String?
    public var todayFed = false
    public var todayPlayed = false
    public var bestStreak = 0
    /// Fish for reaching these.
    public static let streakRewards: [Int: Int] = [3: 5, 7: 15, 14: 30, 30: 60]

    /// Something counted toward today (fed / played). Returns the fish earned if today completed a streak
    /// day that hit a reward.
    public mutating func tick(fed: Bool = false, played: Bool = false, now: Date, calendar: Calendar = .current) -> Int {
        let d = Keepsakes.day(now, calendar: calendar)
        if streakDay != d {
            // a new day: the streak carries on only if yesterday was a full day (fed and played)
            let y = Keepsakes.day(calendar.date(byAdding: .day, value: -1, to: now) ?? now, calendar: calendar)
            if !(streakDay == y && todayFed && todayPlayed) { streak = 0 }
            streakDay = d; todayFed = false; todayPlayed = false
        }
        let before = todayFed && todayPlayed
        if fed { todayFed = true }
        if played { todayPlayed = true }
        guard !before && todayFed && todayPlayed else { return 0 }
        streak += 1
        bestStreak = max(bestStreak, streak)
        return Keepsakes.streakRewards[streak] ?? 0
    }

    public init() {}
}
