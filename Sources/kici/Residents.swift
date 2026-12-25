import AppKit
import KiciCore

/// Rev 24: the cats who live here (besides kici), out on the screen. Each has a brain of her own (the same
/// brain kici has, minus the things that are kici's and yours alone), drawn in her coat and at her age.
/// Up to the household's visible limit are out at once; the rest are elsewhere in the house, and who's out
/// changes now and then.
final class ResidentCat {
    let name: String
    let guest: GuestCat
    let brain: PetBrain
    let panel: CritterPanel
    var metrics: PetMetrics
    var last: BrainOutput?

    /// Things that are kici's (and yours) alone.
    static let kiciOnly = ["cursornap", "keywalk", "photobomb", "notch", "bedtime", "laptime", "wantout", "closesit",
                           "dockpounce", "talk", "lickcursor", "shadow", "peekaboo", "treathunt"]

    init(name: String, guest: GuestCat, mind: Mind, metrics: PetMetrics, at p: CGPoint, library: SpriteLibrary, art: ParticleArt, spritePt: CGFloat) {
        self.name = name
        self.guest = guest
        self.metrics = metrics
        brain = PetBrain(position: p)
        var m = mind
        for b in ResidentCat.kiciOnly { m.setOn(b, false) }
        brain.mind = m
        panel = CritterPanel(library: library, art: art, spritePt: spritePt)
        panel.show()
    }

    func close() { panel.close() }
}

final class ResidentsDirector {
    private(set) var cats: [String: ResidentCat] = [:]
    private let library: SpriteLibrary
    private let art: ParticleArt
    private let spritePt: CGFloat
    var onPet: ((String) -> Void)?

    init(library: SpriteLibrary, art: ParticleArt, spritePt: CGFloat) {
        self.library = library; self.art = art; self.spritePt = spritePt
    }

    /// Bring out who should be out, put away who shouldn't.
    func sync(visible: [String], household: Household, screen: CGRect) {
        for (n, c) in cats where !visible.contains(n) { c.close(); cats[n] = nil }
        for n in visible where cats[n] == nil {
            guard let g = GuestCat.named(n), let m = household.minds[n] else { continue }
            // she wanders in from one side
            let left = Bool.random()
            let p = CGPoint(x: left ? screen.minX + 40 : screen.maxX - 40, y: screen.minY)
            let c = ResidentCat(name: n, guest: g, mind: m, metrics: household.metrics[n] ?? PetMetrics(), at: p,
                                library: library, art: art, spritePt: spritePt)
            c.panel.onClick = { [weak self] in self?.onPet?(n) }
            cats[n] = c
        }
    }

    /// Once a frame: each of them thinks and moves (each sees the world her own way: her portion in the
    /// bowl, the other cats).
    func update(dt: Double, now: Date, worldFor: (String) -> WorldSnapshot, events: (String, [BrainEvent]) -> Void) {
        for c in cats.values {
            let o = c.brain.update(dt: dt, now: now, world: worldFor(c.name), metrics: c.metrics)
            c.last = o
            if !o.events.isEmpty { events(c.name, o.events) }
            c.panel.update(kind: "", anim: o.anim, position: o.position, facingRight: o.facingRight, clipBelow: o.clipBelow,
                           dt: dt, variant: "visitor", rate: o.animRate, guest: c.guest, age: c.brain.mind.stage)
            c.panel.updateHit(mouse: NSEvent.mouseLocation)
        }
    }

    /// Where everyone is (for familiarity, and later for how they get on).
    var positions: [(name: String, p: CGPoint)] { cats.values.compactMap { c in c.last.map { (c.name, $0.position) } } }

    /// Their minds and bodies, to save.
    func writeBack(into h: inout Household) {
        for c in cats.values { h.minds[c.name] = c.brain.mind; h.metrics[c.name] = c.metrics }
    }

    func closeAll() { for c in cats.values { c.close() }; cats = [:] }
}
