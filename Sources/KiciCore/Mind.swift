import Foundation

/// kici's mind: her traits (dials), what she has learned, who she knows, and which behaviours are on.
/// Her AGE is not time: it is how many distinct entries in here have developed beyond where they started
/// (a trait that has moved, a habit learned, a cat met, a favourite found). The Brain window shows and
/// edits all of it.
public struct Mind: Codable, Equatable, Sendable {
    public struct TraitInfo: Sendable {
        public let id: String, name: String, low: String, high: String, does: String
    }
    public struct LearnedInfo: Sendable {
        public let id: String, name: String, how: String
    }

    /// The dials. All start at 0.5.
    public static let traitCatalog: [TraitInfo] = [
        .init(id: "obedience", name: "Comes when called", low: "in her own time", high: "at once",
              does: "How long she makes you wait after a call."),
        .init(id: "patience", name: "Patience", low: "three and she's done", high: "keeps going",
              does: "How many pets, throws or grabs in a row before she's had enough."),
        .init(id: "pride", name: "Pride", low: "forgives at once", high: "holds a grudge",
              does: "How long she sulks after you've been away, and how easily she takes offence."),
        .init(id: "novelty", name: "Needs novelty", low: "happy with the same toy", high: "bores fast",
              does: "How quickly a toy stops being interesting."),
        .init(id: "boldness", name: "Boldness", low: "hides", high: "fears nothing",
              does: "How high she perches and what she does after a scare."),
        .init(id: "sociability", name: "Sociability", low: "a loner", high: "everyone's friend",
              does: "How fast friendships form with guest cats, and how often quarrels fizzle out."),
        .init(id: "mischief", name: "Mischief", low: "an angel", high: "a menace",
              does: "How much she gets up to when you're not looking."),
        .init(id: "finicky", name: "Finicky", low: "eats anywhere", high: "very particular",
              does: "How fussy she is about where her bowl is and how clean her litter is."),
        .init(id: "playfulness", name: "Playfulness", low: "sedate", high: "never stops",
              does: "How often she starts games, zoomies and ball sessions."),
        .init(id: "affection", name: "Affection", low: "aloof", high: "a lap cat",
              does: "How much a pet is worth to her and how often she comes for a cheek rub."),
        .init(id: "curiosity", name: "Curiosity", low: "incurious", high: "into everything",
              does: "Whether she inspects new windows and peeks at what you open."),
    ]

    /// Things she can pick up along the way. 0 = not yet.
    public static let learnedCatalog: [LearnedInfo] = [
        .init(id: "favToy", name: "A favourite toy", how: "Play with one toy more than the others."),
        .init(id: "favSpot", name: "A favourite spot", how: "She spends enough time on one app's windows."),
        .init(id: "schedule", name: "Your schedule", how: "She notices when you usually start and stop."),
        .init(id: "bowlSpot", name: "Where her bowl belongs", how: "She has eaten in the same place enough times."),
        .init(id: "litterHabit", name: "Using her tray", how: "She has used the litter tray."),
        .init(id: "marked", name: "Marked windows", how: "She has cheek-rubbed windows as hers."),
        .init(id: "seenTV", name: "Seen television", how: "She has watched a video app once."),
        .init(id: "vacuumRider", name: "Vacuum rider", how: "She has ridden the robot vacuum."),
        .init(id: "ballPlayer", name: "Ball player", how: "She has batted the ball about."),
        .init(id: "fetcher", name: "Fetch", how: "She has brought the toy back to you."),
        .init(id: "boxSitter", name: "Box sitter", how: "She has sat in the box."),
        .init(id: "postScratcher", name: "Post scratcher", how: "She has used the scratching post."),
        .init(id: "pomodoro", name: "Break fetcher", how: "She has come to get you for a break."),
        .init(id: "trick_sit", name: "Trick: sit", how: "Taught with the clicker (Tricks in the menu)."),
        .init(id: "trick_highfive", name: "Trick: high five", how: "Taught with the clicker (Tricks in the menu)."),
        .init(id: "trick_spin", name: "Trick: spin", how: "Taught with the clicker (Tricks in the menu)."),
        .init(id: "trick_liedown", name: "Trick: lie down", how: "Taught with the clicker (Tricks in the menu)."),
        .init(id: "mirror", name: "Knows the mirror", how: "Enough visits to the mirror that the cat in it is old news."),
    ]

    public var traits: [String: Double] = [:]
    public var learned: [String: Double] = [:]
    /// Guest cat name -> how well she knows them (0...1).
    public var friendships: [String: Double] = [:]
    /// Behaviour ids that are switched off.
    public var disabled: Set<String> = []
    /// Testing: pin her age to this number.
    public var ageOverride: Int?
    /// Things on their way to being learned (trick lessons, mirror meetings). Doesn't count toward age.
    public var progress: [String: Double]?
    /// How likely she is to take an interest each time (the things set off by what you do with the mouse).
    public var chances: [String: Double]?
    public static let defaultChance: [String: Double] = ["dragbat": 0.25, "scrollwatch": 0.5, "dockpounce": 0.6]
    public func chance(_ id: String) -> Double { min(1, max(0, chances?[id] ?? Mind.defaultChance[id] ?? 1)) }
    public mutating func setChance(_ id: String, _ v: Double) {
        var c = chances ?? [:]; c[id] = min(1, max(0, v)); chances = c
    }
    /// A cat born with her nature set (the guest cats, once you can play as them): the dials don't move,
    /// and don't count toward age. `baseline` is where each dial started.
    public var fixedTraits: Bool?
    public var baseline: [String: Double]?

    /// A newborn with a fixed nature.
    public init(born traits: [String: Double]) {
        self.traits = traits
        baseline = traits
        fixedTraits = true
    }
    public var isFixed: Bool { fixedTraits ?? false }

    public init() {}

    public func trait(_ id: String) -> Double { min(1, max(0, traits[id] ?? 0.5)) }
    public mutating func setTrait(_ id: String, _ v: Double) { if !isFixed { traits[id] = min(1, max(0, v)) } }
    /// Experience moves a dial a little.
    public mutating func nudge(_ id: String, by d: Double) { setTrait(id, trait(id) + d) }

    public func knows(_ id: String) -> Bool { (learned[id] ?? 0) > 0 }
    public mutating func learn(_ id: String, level: Double = 1) { learned[id] = max(learned[id] ?? 0, min(1, level)) }

    public func isOn(_ behaviour: String) -> Bool { !disabled.contains(behaviour) }
    public mutating func setOn(_ behaviour: String, _ on: Bool) {
        if on { disabled.remove(behaviour) } else { disabled.insert(behaviour) }
    }

    /// How many entries have developed: traits that have moved at least 0.1 from the middle, things
    /// learned, and cats met.
    public var developed: Int {
        (isFixed ? 0 : (Mind.traitCatalog + Mind.socialCatalog).filter { abs(trait($0.id) - (baseline?[$0.id] ?? 0.5)) >= 0.1 }.count)
            + learned.values.filter { $0 > 0 }.count
            + friendships.values.filter { $0 > 0 }.count
    }

    public var age: Int { ageOverride ?? developed }

    public enum Stage: String, Sendable { case kitten, adult, senior }
    public static let adultAt = 6
    public static let seniorAt = 30
    public var stage: Stage { age < Mind.adultAt ? .kitten : age >= Mind.seniorAt ? .senior : .adult }
}
