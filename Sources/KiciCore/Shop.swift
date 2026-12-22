import Foundation

/// The shop's economy: fish (the currency), what's for sale, what she owns, and how fish are earned.
public struct Economy: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case treat, supply, toy, guest }

    /// The shop's tabs.
    public enum Category: String, CaseIterable, Sendable {
        case toys = "Toys", treats = "Treats", supplies = "Supplies", friends = "Friends"
    }

    public struct Item: Equatable, Sendable {
        public let id: String, name: String, blurb: String
        public let price: Int
        public let kind: Kind
        /// How many uses one purchase gives (0 = owned for good).
        public let uses: Int
        public var category: Category {
            switch kind { case .toy: return .toys; case .treat: return .treats; case .supply: return .supplies; case .guest: return .friends }
        }
    }

    /// Fish everyone starts with: enough for an obvious first toy.
    public static let starterFish = 10

    /// What earns fish, and how much.
    public enum Earn: String, CaseIterable, Sendable {
        case playMinute          // a minute of her being engaged with something
        case mealEaten           // the first meal she eats each day
        case scooped             // scooping a used tray
        case pomodoro            // finishing a work period
        case guestMet            // a guest visit that she took part in
        case grewUp              // her age went up by one
        case foundHiding
        case fetched
        case savedKnick          // you rescued the thing she was pushing off
        case cleanedUp           // you cleared a puddle a guest left
        public var fish: Int {
            switch self {
            case .playMinute: return 1
            case .mealEaten: return 5
            case .scooped: return 2
            case .pomodoro: return 10
            case .guestMet: return 3
            case .grewUp: return 10
            case .foundHiding: return 3
            case .fetched: return 1
            case .savedKnick: return 1
            case .cleanedUp: return 1
            }
        }
    }

    /// Flavoured treats: one of these is what she fancies each day.
    public static let flavours = ["tuna", "chicken", "cream"]

    public static let catalog: [Item] = {
        var items: [Item] = [
            // toys: cheap, obvious first buys (the ball and the box are free)
            .init(id: "toymouse", name: "Toy mouse", blurb: "Drag it and let go: she chases it and brings it back.", price: 3, kind: .toy, uses: 0),
            .init(id: "laser", name: "Laser pointer", blurb: "Click to switch the dot on and off. She can't resist it.", price: 4, kind: .toy, uses: 0),
            .init(id: "feather", name: "Feather wand", blurb: "Dangle it over her; hold it still and she'll grab it.", price: 4, kind: .toy, uses: 0),
            .init(id: "brush", name: "Brush", blurb: "Stroke back and forth over her. Not for too long.", price: 5, kind: .toy, uses: 0),
            .init(id: "post", name: "Scratching post", blurb: "Hers to scratch after a nap. Drag it where you like.", price: 6, kind: .toy, uses: 0),
            .init(id: "mirror", name: "Mirror", blurb: "There's another cat in there! (She'll get used to it.) Drag it where you like.", price: 8, kind: .toy, uses: 0),
            .init(id: "treat_tuna", name: "Tuna treats", blurb: "A bag of three. A treat she fancies is worth more to her.", price: 4, kind: .treat, uses: 3),
            .init(id: "treat_chicken", name: "Chicken treats", blurb: "A bag of three.", price: 4, kind: .treat, uses: 3),
            .init(id: "treat_cream", name: "Cream treats", blurb: "A bag of three.", price: 4, kind: .treat, uses: 3),
            .init(id: "catnip", name: "Catnip", blurb: "Three pinches. A frenzy, less each time until she's had a rest from it.", price: 8, kind: .supply, uses: 3),
            .init(id: "liner", name: "Tray liners", blurb: "Three liners: each scoops the tray for you once, when it needs it.", price: 9, kind: .supply, uses: 3),
            .init(id: "sunlamp", name: "Sun lamp", blurb: "Three sessions of a sunbeam of her own, whatever the weather.", price: 12, kind: .supply, uses: 3),
            .init(id: "bag", name: "Paper bag", blurb: "To hide in and ambush from. Hers for good.", price: 15, kind: .toy, uses: 0),
        ]
        for g in GuestCat.roster where !g.starter {
            items.append(.init(id: "card_" + g.name, name: "\(g.name)'s calling card",
                               blurb: g.blurb + " Buying the card lets \(g.name) come to visit.", price: g.price, kind: .guest, uses: 0))
        }
        return items
    }()

    public static func item(_ id: String) -> Item? { catalog.first { $0.id == id } }

    public private(set) var fish = 0
    public private(set) var earnedTotal = 0
    /// Things owned for good (toys, calling cards).
    public private(set) var owned: Set<String> = []
    /// Uses left of things that run out.
    public private(set) var stock: [String: Int] = [:]
    /// Testing: everything counts as owned, and nothing costs anything.
    public var everythingUnlocked = false
    /// The day the meal bonus was last paid, and the flavour she fancies that day.
    public var mealBonusDay = ""
    public var cravingDay = ""
    public var craving = "tuna"
    /// Seconds of play banked toward the next fish.
    public var playSeconds: Double = 0
    /// The starting purse has been handed over (saves from before it existed get it once on load).
    public var starterGiven: Bool?
    /// The highest (real) age the growing-up bonus has been paid for: it pays once per point, ever.
    public var paidAge: Int?
    /// Guest cats she is on the very best terms with: they can be played as, starting as kittens.
    public var playable: Set<String>?

    public init() { fish = Economy.starterFish; earnedTotal = Economy.starterFish; starterGiven = true }

    /// A save from before the starting purse: hand it over once.
    public mutating func giveStarterIfNeeded() {
        guard starterGiven != true else { return }
        starterGiven = true
        fish += Economy.starterFish; earnedTotal += Economy.starterFish
    }

    @discardableResult
    public mutating func earn(_ e: Earn, times: Int = 1) -> Int {
        let n = e.fish * times
        fish += n; earnedTotal += n
        return n
    }

    /// Time she spent engaged: a fish a minute.
    @discardableResult
    public mutating func played(seconds: Double) -> Int {
        playSeconds += max(0, seconds)
        let n = Int(playSeconds / 60)
        if n > 0 { playSeconds -= Double(n) * 60; earn(.playMinute, times: n) }
        return n
    }

    /// Growing up pays, once for each point of real (developed) age. Pinning her age for testing doesn't.
    @discardableResult
    public mutating func grewUp(to developed: Int) -> Int {
        let paid = paidAge ?? 0
        guard developed > paid else { return 0 }
        paidAge = developed
        return earn(.grewUp, times: developed - paid)
    }

    public func canPlay(_ name: String) -> Bool { name == "kici" || everythingUnlocked || (playable ?? []).contains(name) }
    @discardableResult
    public mutating func unlockPlayable(_ name: String) -> Bool {
        guard !(playable ?? []).contains(name) else { return false }
        playable = (playable ?? []).union([name])
        return true
    }

    /// The first meal of each day pays a bonus.
    @discardableResult
    public mutating func mealEaten(dayKey: String) -> Int {
        guard mealBonusDay != dayKey else { return 0 }
        mealBonusDay = dayKey
        return earn(.mealEaten)
    }

    public func owns(_ id: String) -> Bool { everythingUnlocked || owned.contains(id) }
    public func uses(_ id: String) -> Int { everythingUnlocked ? max(stock[id] ?? 0, 9) : (stock[id] ?? 0) }

    public func canBuy(_ id: String) -> Bool {
        guard let it = Economy.item(id) else { return false }
        if it.uses == 0 && owned.contains(id) { return false }
        return everythingUnlocked || fish >= it.price
    }

    @discardableResult
    public mutating func buy(_ id: String) -> Bool {
        guard let it = Economy.item(id), canBuy(id) else { return false }
        if !everythingUnlocked { fish -= it.price }
        if it.uses == 0 { owned.insert(id) } else { stock[id, default: 0] += it.uses }
        return true
    }

    /// Use one of something that runs out. False if there's none left.
    @discardableResult
    public mutating func use(_ id: String) -> Bool {
        if everythingUnlocked && (stock[id] ?? 0) <= 0 { return true }
        guard let n = stock[id], n > 0 else { return false }
        stock[id] = n - 1
        return true
    }

    /// Testing: set the balance.
    public mutating func setFish(_ n: Int) { fish = max(0, n) }

    /// Today's craving (picked once a day).
    public mutating func rollCraving(dayKey: String, random: (ClosedRange<Double>) -> Double = { Double.random(in: $0) }) {
        guard cravingDay != dayKey else { return }
        cravingDay = dayKey
        let i = min(Economy.flavours.count - 1, Int(random(0...Double(Economy.flavours.count)) * 0.999999))
        craving = Economy.flavours[i]
    }

    /// Can this guest come to visit yet? Starters always can; the rest need their calling card.
    public func guestUnlocked(_ g: GuestCat) -> Bool { g.starter || owns("card_" + g.name) }
}
