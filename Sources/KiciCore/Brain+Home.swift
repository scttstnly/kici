import Foundation
import CoreGraphics

/// Rev 19: her home. Things you've bought and put out (the fountain, the puzzle feeder, the fish tank,
/// the plant, cat grass, the bin, the bed, the hammock, the blanket, the wind-up mouse, bubbles). Every
/// so often she goes and does something with one of them.
struct Home {
    var nextVisitAt: [String: Date] = [:]
    var visit: (id: String, until: Date, step: Int)?
    var grassAt: Date?
    var bumpPounceAt: Date?
    var nextBubbleJumpAt = Date.distantPast
    var windupPounceAt = Date.distantPast
    var props: [String: CGFloat] = [:]
    var hammock: (window: Int, seat: CGPoint)?
}

extension PetBrain {
    /// How often she gets round to each thing (seconds between visits), and how long she spends.
    static let homeVisits: [String: (every: ClosedRange<Double>, stay: Double)] = [
        "fountain": (900...2000, 5), "feeder": (900...1800, 6), "tank": (700...1600, 8), "plant": (1500...3000, 3),
        "grass": (1500...2800, 4), "trash": (1800...3600, 5), "cake": (60...120, 3),
    ]

    /// Games that come to her (the blanket, the wind-up mouse, bubbles): from habitsStep, before her own
    /// pastimes.
    func homeGames(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        guard state != .sick, state != .napping, case .surface = place else { return nil }
        // the wind-up mouse scuttling across the floor
        if let w = world.windup, mind.isOn("windup") {
            habitsEngaged = true
            hunt = nil
            if id != 0 { return goTo(0, x: w.x, id: id, map: map, now: now, dt: dt, speedK: speedK) ?? false }
            let dx = w.x - position.x
            if abs(dx) < 110, now >= home.windupPounceAt {
                home.windupPounceAt = now.addingTimeInterval(1.4)
                startJump(to: CGPoint(x: w.x, y: map.screen.minY), cornerX: nil, windowID: 0, allowNearMiss: false)
                if abs(dx) < 70 { events.append(.caughtWindup) }
                return true
            }
            life.runAnim = abs(dx) < 260 ? "stalk" : nil
            return goTo(0, x: w.x, id: id, map: map, now: now, dt: dt, speedK: speedK,
                        speed: abs(dx) < 260 ? tuning.stalkSpeed * 1.3 * speedK : tuning.nav.runSpeed * speedK) ?? false
        }
        // something moving under the blanket
        if let bump = world.blanketBump, mind.isOn("blanket") {
            habitsEngaged = true
            let bsid = propSurface("blanket", world, map).id
            if id != bsid { return goTo(bsid, x: bump, id: id, map: map, now: now, dt: dt, speedK: speedK) ?? false }
            let stand = bump + (position.x <= bump ? -70 : 70)
            if abs(stand - position.x) > 8, home.bumpPounceAt == nil {
                life.runAnim = "stalk"
                return goTo(bsid, x: stand, id: id, map: map, now: now, dt: dt, speedK: speedK, speed: tuning.stalkSpeed * speedK) ?? false
            }
            facingRight = bump >= position.x
            if home.bumpPounceAt == nil { home.bumpPounceAt = now.addingTimeInterval(1.3) }
            if now < home.bumpPounceAt! { life.anim = now < home.bumpPounceAt!.addingTimeInterval(-0.6) ? "crouch" : "wiggle"; return false }
            home.bumpPounceAt = nil
            startJump(to: CGPoint(x: bump, y: propSurface("blanket", world, map).y), cornerX: nil, windowID: bsid, allowNearMiss: false)
            events.append(.pouncedBump)
            return true
        }
        home.bumpPounceAt = nil
        // bubbles drifting down within reach: leap and clap at the nearest
        if mind.isOn("bubbles"), let b = world.bubbles.filter({ $0.y - position.y < 240 && $0.y > position.y + 10 })
            .min(by: { abs($0.x - position.x) < abs($1.x - position.x) }) {
            habitsEngaged = true
            let dx = b.x - position.x
            facingRight = dx >= 0
            if abs(dx) < 70, now >= home.nextBubbleJumpAt {
                home.nextBubbleJumpAt = now.addingTimeInterval(0.9)
                quirks.flyClap = true
                startJump(to: CGPoint(x: b.x, y: b.y - 34), cornerX: nil, windowID: id, allowNearMiss: false)
                events.append(.poppedBubble(b))
                return true
            }
            if abs(dx) > 30 { return goTo(id, x: b.x, id: id, map: map, now: now, dt: dt, speedK: speedK) ?? false }
            life.anim = "stare"
            return false
        }
        return nil
    }

    /// Her own visits to the things in her home (from pastimeStep).
    func homeVisits(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        guard state != .sick, state != .napping, hunt == nil else { return nil }
        // a hairball, a while after grazing
        if let g = home.grassAt, now >= g, case .surface = place {
            home.grassAt = nil
            oneShot = ("vomit", now.addingTimeInterval(1.6))
            events.append(.hairball)
            return false
        }
        if let v = home.visit {
            guard let x = world.props[v.id], now < v.until.addingTimeInterval(30) else { home.visit = nil; return nil }
            let side: CGFloat = position.x <= x ? -1 : 1
            let stand = x + side * (v.id == "tank" ? 60 : v.id == "trash" ? 34 : 40)
            if v.step == 0 {
                if let m = goTo(propSurface(v.id, world, map).id, x: stand, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
                facingRight = x >= position.x
                home.visit = (v.id, now.addingTimeInterval(PetBrain.homeVisits[v.id]?.stay ?? 4), 1)
                switch v.id {
                case "fountain": oneShot = ("drink", now.addingTimeInterval(3.5)); oneShotQueue = random(0...1) < 0.4 ? [("bat", 0.8), ("pawshake", 1.4)] : []
                    events.append(.drank)
                case "feeder": oneShot = ("bat", now.addingTimeInterval(1.0)); oneShotQueue = [("bat", 1.0), ("eat", 1.6), ("bat", 1.0)]
                    events.append(.kibble)
                case "tank": oneShot = ("stare", now.addingTimeInterval(3)); oneShotQueue = [("pawlift", 1.2), ("bat", 0.8), ("stare", 2.0)]
                    events.append(.tankPaw)
                case "plant": oneShot = ("eat", now.addingTimeInterval(2.0))
                    events.append(.nibbled)
                    if mind.trait("mischief") >= 0.4 && random(0...1) < 0.3 { oneShotQueue = [("pushpaw", 1.0)]; events.append(.spilledSoil) }
                case "grass": oneShot = ("eat", now.addingTimeInterval(3.0))
                    if random(0...1) < 0.35 { home.grassAt = now.addingTimeInterval(random(40...120)) }
                case "trash": oneShot = ("rummage", now.addingTimeInterval(3.5))
                    events.append(.rummaged)
                    if mind.trait("mischief") >= 0.5 && random(0...1) < 0.25 { oneShotQueue = [("pushpaw", 1.0)]; events.append(.tippedTrash) }
                case "cake": oneShot = ("sniff", now.addingTimeInterval(1.6)); oneShotQueue = [("happy", 1.0)]
                default: break
                }
                return false
            }
            if now >= v.until { home.visit = nil; return nil }
            facingRight = x >= position.x
            return oneShot == nil ? nil : false
        }
        guard oneShot == nil, case .surface = place else { return nil }
        for (pid, x) in world.props.sorted(by: { $0.key < $1.key }) {
            guard let spec = PetBrain.homeVisits[pid], mind.isOn("home_" + pid) || pid == "cake" else { continue }
            if home.nextVisitAt[pid] == nil { home.nextVisitAt[pid] = now.addingTimeInterval(random(spec.every) * 0.4) }
            if now >= home.nextVisitAt[pid]! {
                home.nextVisitAt[pid] = now.addingTimeInterval(random(spec.every))
                home.visit = (pid, now.addingTimeInterval(spec.stay), 0)
                _ = x
                return false
            }
        }
        return nil
    }

    /// The Brain window's play buttons: go and use that thing now.
    public func visitNow(_ pid: String, now: Date) {
        guard state != .sick else { return }
        if state == .napping { wake(now: now) }
        home.visit = (pid, now.addingTimeInterval(PetBrain.homeVisits[pid]?.stay ?? 4), 0)
    }
}
