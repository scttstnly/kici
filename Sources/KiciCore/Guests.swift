import Foundation

/// The guest cats: named for the cats in Barbara Holland's "Secrets of the Cat", each with a coat, a
/// nature and one signature habit. Three come by from the start; the rest come once you have their
/// calling card from the shop.
public struct GuestCat: Equatable, Sendable {
    public enum Quirk: String, Sendable {
        case wallStarer        // Sidney: stares at one spot, then swats it; gets his face washed by friends
        case secretary         // Morgan: rounds kici up for a meal that's waiting
        case sultan            // Barney: takes her spot just by staring
        case nightVisitor      // Boy: only comes at night; sulks with his back turned if ignored
        case windowWatcher     // Corvo: sits and studies you (the cursor), not her
        case tattler           // Betsy: goes and points out a dirty litter tray
        case fakeLimp          // Monty: limps when it's time to go; click him and he walks off fine
        case bringer           // Charlie: turns up with something for you
        case birdFather        // George: a small bird tags along behind him
        case polite            // Caroline: modest, asks first, makes friends fastest
        case wolfer            // Blueberry: wolfs whatever is in kici's bowl and brings it back up
        case hugger            // Flanagan: all display as a stranger, all hugs as a friend
        case reformed          // Basil: a bully until he suddenly isn't
        case supervisor        // Muffie: sits by the bowl and oversees mealtimes
        case humble            // Snipe: hangs back at the edge
        case queen             // Mehitabel: holds her ground and hisses until she really knows you
        case mouseFriend       // Esmeralda: a mouse comes with her, unbothered
        case feral             // Rupert: afraid of YOU: bolts if the cursor comes near
        case giftBringer       // Hector: leaves a small present
        case waiter            // Rose: waits at the edge until you click her to let her in
        case plain
    }

    public let name: String
    /// Two-tone coat, light then shadow (the app recolours the guest strips with these).
    public let coat: [String]
    /// The look: "visitor" (a solid coat), "points" (Siamese), "tux" (black-and-white style) or "tabby".
    public var look: String { GuestCat.looks[name]?.look ?? "visitor" }
    /// The colour of the markings (points, stripes, or a tuxedo's main coat) and of white patches.
    public var marks: [String]? { GuestCat.looks[name]?.marks }
    public var white: [String] { ["#F7F5F1", "#D9D4CC"] }
    static let looks: [String: (look: String, marks: [String])] = [
        "Sidney": ("tux", ["#55535C", "#38363F"]),
        "Betsy": ("tux", ["#C99B74", "#9C7150"]),
        "Esmeralda": ("tux", ["#AC9DC4", "#8577A0"]),
        "Rose": ("tux", ["#CFA69F", "#A9827B"]),
        "Morgan": ("points", ["#6E5546", "#4E3A2F"]),
        "Corvo": ("points", ["#5D4B40", "#41332B"]),
        "George": ("tabby", ["#B8874E", "#8F6636"]),
        "Charlie": ("tabby", ["#9A7448", "#755533"]),
        "Hector": ("tabby", ["#8C6440", "#69482B"]),
        "Mehitabel": ("tabby", ["#C46A2C", "#9A4F1D"]),
        "Monty": ("tabby", ["#C9772F", "#A05A1E"]),
        "Snipe": ("tabby", ["#8C8274", "#6A6155"]),
        "Rupert": ("tabby", ["#6E604B", "#514535"]),
    ]
    public let blurb: String
    public let quirk: Quirk
    /// 0 = always gives way, 1 = expects everyone to give way.
    public let dominance: Double
    /// Multiplier on how fast friendship grows.
    public let warmth: Double
    public let starter: Bool
    public let price: Int

    public static let roster: [GuestCat] = [
        .init(name: "Caroline", coat: ["#E9E4DA", "#C2B9A9"], blurb: "Modest and sweet-mannered; asks before she joins in.",
              quirk: .polite, dominance: 0.2, warmth: 1.6, starter: true, price: 0),
        .init(name: "Snipe", coat: ["#D9D2C4", "#ADA291"], blurb: "The last and least of cats; hangs back at the edge.",
              quirk: .humble, dominance: 0.0, warmth: 1.0, starter: true, price: 0),
        .init(name: "Sidney", coat: ["#F7F5F1", "#D9D4CC"], blurb: "Stares at one patch of wall, and has never washed his own face.",
              quirk: .wallStarer, dominance: 0.4, warmth: 1.2, starter: true, price: 0),
        .init(name: "Morgan", coat: ["#EFE4D2", "#CBB89A"], blurb: "The secretary: keeps everyone to their mealtimes.",
              quirk: .secretary, dominance: 0.7, warmth: 0.9, starter: false, price: 12),
        .init(name: "Barney", coat: ["#FAFAFA", "#D5DAE2"], blurb: "A sultan who rules by staring.",
              quirk: .sultan, dominance: 0.95, warmth: 0.7, starter: false, price: 20),
        .init(name: "Boy", coat: ["#514C58", "#35313B"], blurb: "Vain, and only out at night; sulks if ignored.",
              quirk: .nightVisitor, dominance: 0.5, warmth: 0.8, starter: false, price: 16),
        .init(name: "Corvo", coat: ["#E6DACA", "#BFAE97"], blurb: "Comes to study you through the window, not her.",
              quirk: .windowWatcher, dominance: 0.6, warmth: 0.6, starter: false, price: 14),
        .init(name: "Betsy", coat: ["#C99B74", "#9C7150"], blurb: "Spotless; will point out a dirty litter tray.",
              quirk: .tattler, dominance: 0.5, warmth: 1.0, starter: false, price: 12),
        .init(name: "Monty", coat: ["#F3B26E", "#D58D45"], blurb: "Develops a limp whenever it's time to leave.",
              quirk: .fakeLimp, dominance: 0.4, warmth: 1.1, starter: false, price: 10),
        .init(name: "Charlie", coat: ["#E2C79C", "#BC9B6C"], blurb: "Never turns up empty-handed.",
              quirk: .bringer, dominance: 0.4, warmth: 1.3, starter: false, price: 18),
        .init(name: "George", coat: ["#EBD3A8", "#C9A972"], blurb: "Mortified adoptive father of a small bird.",
              quirk: .birdFather, dominance: 0.3, warmth: 1.1, starter: false, price: 14),
        .init(name: "Blueberry", coat: ["#A9B8D0", "#7F90AC"], blurb: "Wolfs her dinner (and anyone else's) and regrets it.",
              quirk: .wolfer, dominance: 0.7, warmth: 0.9, starter: false, price: 10),
        .init(name: "Flanagan", coat: ["#B8C0CC", "#8A93A3"], blurb: "All noise as a stranger, all hugs as a friend.",
              quirk: .hugger, dominance: 0.5, warmth: 1.4, starter: false, price: 16),
        .init(name: "Basil", coat: ["#45414B", "#2B2830"], blurb: "Was Boston Blackie, the terror of the yard. Was.",
              quirk: .reformed, dominance: 0.9, warmth: 1.0, starter: false, price: 30),
        .init(name: "Muffie", coat: ["#BFB8B0", "#928A82"], blurb: "The senior cat; supervises every mealtime.",
              quirk: .supervisor, dominance: 0.8, warmth: 0.8, starter: false, price: 14),
        .init(name: "Mehitabel", coat: ["#F0A868", "#C97F45"], blurb: "The queen mother; holds her ground.",
              quirk: .queen, dominance: 0.9, warmth: 0.5, starter: false, price: 22),
        .init(name: "Esmeralda", coat: ["#D8CDE8", "#AC9DC4"], blurb: "Shares her dish with the mice.",
              quirk: .mouseFriend, dominance: 0.2, warmth: 1.2, starter: false, price: 14),
        .init(name: "Rupert", coat: ["#B9A98F", "#8B7B62"], blurb: "Feral; twelve years on and still not sure about you.",
              quirk: .feral, dominance: 0.1, warmth: 0.4, starter: false, price: 12),
        .init(name: "Hector", coat: ["#D6B48A", "#AA875D"], blurb: "Brings home socks, earrings, the odd dollar bill.",
              quirk: .giftBringer, dominance: 0.4, warmth: 1.1, starter: false, price: 18),
        .init(name: "Rose", coat: ["#F2D5D0", "#CFA69F"], blurb: "Stared in at the window for three months until she was let in.",
              quirk: .waiter, dominance: 0.3, warmth: 1.0, starter: false, price: 12),
    ]

    public static func named(_ name: String) -> GuestCat? { roster.first { $0.name == name } }

    /// The nature each cat is born with (when you play as them their dials are fixed at these).
    public var birthTraits: [String: Double] { GuestCat.traitsByName[name] ?? [:] }
    static let traitsByName: [String: [String: Double]] = [
        "Caroline": ["affection": 0.8, "pride": 0.2, "sociability": 0.85, "obedience": 0.7, "mischief": 0.2],
        "Snipe": ["boldness": 0.1, "sociability": 0.6, "pride": 0.1, "mischief": 0.2],
        "Sidney": ["patience": 0.9, "playfulness": 0.3, "affection": 0.7, "curiosity": 0.3, "finicky": 0.3],
        "Morgan": ["finicky": 0.9, "obedience": 0.3, "mischief": 0.4, "curiosity": 0.8, "sociability": 0.4, "pride": 0.6],
        "Barney": ["pride": 0.95, "boldness": 0.95, "obedience": 0.1, "sociability": 0.2, "playfulness": 0.3],
        "Boy": ["pride": 0.95, "affection": 0.7, "sociability": 0.15, "novelty": 0.6],
        "Corvo": ["curiosity": 0.9, "sociability": 0.2, "finicky": 0.85, "pride": 0.7],
        "Betsy": ["finicky": 0.95, "obedience": 0.6, "mischief": 0.1],
        "Monty": ["mischief": 0.8, "affection": 0.7, "pride": 0.4],
        "Charlie": ["sociability": 0.9, "playfulness": 0.8, "obedience": 0.7],
        "George": ["boldness": 0.25, "affection": 0.7, "sociability": 0.7, "pride": 0.3],
        "Blueberry": ["finicky": 0.1, "pride": 0.6, "mischief": 0.7, "patience": 0.2],
        "Flanagan": ["affection": 0.95, "sociability": 0.9, "boldness": 0.7, "playfulness": 0.8],
        "Basil": ["boldness": 0.95, "pride": 0.7, "sociability": 0.6, "affection": 0.7],
        "Muffie": ["patience": 0.8, "pride": 0.7, "finicky": 0.7, "playfulness": 0.15],
        "Mehitabel": ["boldness": 0.9, "sociability": 0.05, "pride": 0.9, "affection": 0.2],
        "Esmeralda": ["affection": 0.85, "sociability": 0.9, "obedience": 0.7, "boldness": 0.4],
        "Rupert": ["boldness": 0.05, "sociability": 0.1, "affection": 0.3, "curiosity": 0.3],
        "Hector": ["curiosity": 0.9, "mischief": 0.75, "playfulness": 0.7],
        "Rose": ["patience": 0.95, "affection": 0.8, "pride": 0.3],
    ]

    public static func level(_ friendship: Double) -> String {
        friendship <= 0 ? "Not met" : friendship >= 0.7 ? "Friend" : friendship >= 0.3 ? "Acquaintance" : "Stranger"
    }
}
