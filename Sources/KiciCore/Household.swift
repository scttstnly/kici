import Foundation

/// Rev 23: the household. kici, plus any guests who've moved in. Between every pair of cats there's a
/// familiarity (how well they know each other: 0...1, the same both ways) and an affinity (how much one
/// likes the other: -1...1, and it can be one-sided). A guest can move in once it's familiar enough with
/// every cat already living here; likes and dislikes don't stop it, they decide how the cats get on.
public struct Household: Codable, Equatable, Sendable {
    public static let kici = "kici"
    /// Familiarity a guest needs with every resident before it can be invited to live here.
    public static let moveInFamiliarity = 0.8

    /// The guests who live here (kici always does).
    public var residents: [String] = []
    /// How many cats besides kici are out on the screen at once (the rest are "elsewhere in the house").
    public var visibleLimit = 2
    /// Residents' minds and bodies (kici's are kept where they always were).
    public var minds: [String: Mind] = [:]
    public var metrics: [String: PetMetrics] = [:]
    var familiarityPairs: [String: Double] = [:]          // "a|b", names sorted
    var affinityPairs: [String: Double] = [:]             // "a>b": how much a likes b

    public init() {}

    public var everyone: [String] { [Household.kici] + residents }
    public func lives(_ name: String) -> Bool { name == Household.kici || residents.contains(name) }

    // MARK: familiarity (symmetric)

    private static func key(_ a: String, _ b: String) -> String { a < b ? "\(a)|\(b)" : "\(b)|\(a)" }
    public func familiarity(_ a: String, _ b: String) -> Double {
        a == b ? 1 : familiarityPairs[Household.key(a, b)] ?? 0
    }
    public mutating func setFamiliarity(_ a: String, _ b: String, _ v: Double) {
        guard a != b else { return }
        familiarityPairs[Household.key(a, b)] = min(1, max(0, v))
    }
    /// Time spent together: familiarity grows (an adaptable cat warms up faster).
    public mutating func meet(_ a: String, _ b: String, by d: Double) {
        setFamiliarity(a, b, familiarity(a, b) + d)
    }

    // MARK: affinity (can be one-sided)

    public func affinity(_ a: String, toward b: String) -> Double? { affinityPairs["\(a)>\(b)"] }
    public mutating func setAffinity(_ a: String, toward b: String, _ v: Double) {
        guard a != b else { return }
        affinityPairs["\(a)>\(b)"] = min(1, max(-1, v))
    }
    public mutating func nudgeAffinity(_ a: String, toward b: String, by d: Double) {
        setAffinity(a, toward: b, (affinity(a, toward: b) ?? 0) + d)
    }
    /// The first time two cats meet, how much each likes the other comes from how their natures fit.
    public mutating func introduce(_ a: String, _ ma: Mind, _ b: String, _ mb: Mind) {
        if affinity(a, toward: b) == nil { setAffinity(a, toward: b, Household.fit(ma, mb)) }
        if affinity(b, toward: a) == nil { setAffinity(b, toward: a, Household.fit(mb, ma)) }
    }

    /// How well `a`'s nature fits with `b`'s, from `a`'s side (-1...1). Sociable cats get on; two bossy or
    /// territorial cats clash; matched energy and playfulness help; a nurturing cat is good with kittens.
    public static func fit(_ a: Mind, _ b: Mind) -> Double {
        func t(_ m: Mind, _ id: String) -> Double { m.trait(id) }
        var f = 0.55 * (t(a, "sociability") - 0.5) + 0.25 * (t(b, "sociability") - 0.5)
        f -= 0.9 * max(0, t(a, "dominance") + t(b, "dominance") - 1.2)
        f -= 0.5 * max(0, t(a, "territoriality") - 0.5) * (0.5 + t(b, "dominance"))
        f += 0.25 * (1 - 2 * abs(t(a, "energy") - t(b, "energy")))
        f += 0.15 * (1 - 2 * abs(t(a, "playfulness") - t(b, "playfulness")))
        f += 0.3 * (t(a, "adaptability") - 0.5)
        if b.stage == .kitten { f += 0.4 * (t(a, "nurturing") - 0.5) }
        return min(1, max(-1, f))
    }

    /// How two cats get on.
    public enum Relation: Equatable, Sendable { case friends, neutral, oneSided(liker: String), rivals }
    public func relation(_ a: String, _ b: String) -> Relation {
        let ab = affinity(a, toward: b) ?? 0, ba = affinity(b, toward: a) ?? 0
        if ab < -0.15 && ba < -0.15 { return .rivals }
        if ab > 0.15 && ba < -0.15 { return .oneSided(liker: a) }
        if ba > 0.15 && ab < -0.15 { return .oneSided(liker: b) }
        if ab > 0.3 && ba > 0.3 { return .friends }
        return .neutral
    }

    // MARK: moving in

    public struct Check: Equatable, Sendable {
        public let resident: String
        public let familiarity: Double
        public var ok: Bool { familiarity >= Household.moveInFamiliarity }
    }
    /// For each cat living here: how familiar it is with `guest`, and whether that's enough.
    public func moveInChecks(_ guest: String) -> [Check] {
        everyone.map { Check(resident: $0, familiarity: familiarity($0, guest)) }
    }
    public func canMoveIn(_ guest: String) -> Bool { !lives(guest) && moveInChecks(guest).allSatisfy(\.ok) }

    /// Welcome home: the guest lives here now (born with its nature, at its age).
    @discardableResult
    public mutating func moveIn(_ guest: String, mind: Mind) -> Bool {
        guard canMoveIn(guest) else { return false }
        residents.append(guest)
        minds[guest] = mind
        metrics[guest] = PetMetrics()
        return true
    }

    /// The residents who are out on the screen right now (the first few; the rest are elsewhere).
    public var visible: [String] { Array(residents.prefix(max(0, visibleLimit))) }
}

extension Mind {
    /// Rev 23: the traits behind how cats get on with each other, and more of what drives her.
    public static let socialCatalog: [TraitInfo] = [
        .init(id: "dominance", name: "Dominance", low: "gives way", high: "boss of the house",
              does: "Who eats first, and who gets the sunbeam, the box, the best window."),
        .init(id: "territoriality", name: "Territoriality", low: "shares everything", high: "mine, all mine",
              does: "How much she guards her windows and spots from other cats."),
        .init(id: "energy", name: "Energy", low: "a napper", high: "always on the go",
              does: "How much she naps versus roams; cats with matched energy get on."),
        .init(id: "vocality", name: "Vocality", low: "the strong silent type", high: "never stops talking",
              does: "How often she chats."),
        .init(id: "foodDrive", name: "Food drive", low: "picks at it", high: "lives for dinner",
              does: "Begging, and helping herself from other cats' bowls."),
        .init(id: "huntDrive", name: "Hunting drive", low: "can't be bothered", high: "a born hunter",
              does: "How hard she goes after mice, birds, the fly, and the laser."),
        .init(id: "independence", name: "Independence", low: "your shadow", high: "her own cat",
              does: "Whether she seeks you out or keeps to herself."),
        .init(id: "adaptability", name: "Adaptability", low: "set in her ways", high: "takes it in her stride",
              does: "How quickly she gets to know other cats, and how she copes with change."),
        .init(id: "skittish", name: "Skittishness", low: "unflappable", high: "jumps at shadows",
              does: "Frights: the vacuum, storms, a cat surprising her."),
        .init(id: "handling", name: "Handling", low: "don't touch", high: "pick me up",
              does: "How she takes being picked up and brushed."),
        .init(id: "nurturing", name: "Nurturing", low: "not a kitten person", high: "everyone's mum",
              does: "How she is with kittens."),
    ]
}

extension GuestCat {
    /// The new traits, from each guest's nature (their old ones are in `birthTraits`).
    public var socialTraits: [String: Double] {
        var t: [String: Double] = ["dominance": min(1, max(0, dominance)),
                                   "adaptability": min(1, max(0, 0.3 + warmth * 0.3))]
        switch quirk {
        case .sultan: t["territoriality"] = 0.85; t["energy"] = 0.25
        case .polite: t["adaptability"] = 0.85; t["vocality"] = 0.3
        case .humble: t["skittish"] = 0.7; t["independence"] = 0.7
        case .nightVisitor: t["independence"] = 0.85
        case .windowWatcher: t["independence"] = 0.7; t["vocality"] = 0.2
        case .wolfer: t["foodDrive"] = 0.95
        case .hugger: t["handling"] = 0.9; t["vocality"] = 0.75
        case .reformed: t["territoriality"] = 0.75; t["dominance"] = max(t["dominance"]!, 0.7)
        case .birdFather: t["huntDrive"] = 0.1; t["nurturing"] = 0.85
        case .bringer: t["huntDrive"] = 0.85
        case .fakeLimp: t["vocality"] = 0.7
        default: break
        }
        return t
    }
    /// Everything it was born with (old traits and new).
    public var fullBirthTraits: [String: Double] { birthTraits.merging(socialTraits) { a, _ in a } }
}
