import Foundation
import CoreGraphics

// Rev 10: her bowl and her litter tray are things on the floor that you place. She walks to the bowl to
// eat (and can take against where it is), and to the tray when she needs it (and protests beside it,
// then comes to fetch you, if it's too dirty).

struct LitterTrip {
    enum Phase { case go, squat, cover, fetch, show, lead, wait }
    var protest: Bool
    var phase: Phase = .go
    var until: Date = .distantPast
}

public extension PetBrain {
    /// She needs her tray. `protest`: it's too dirty, so she goes beside it instead and then fetches you.
    func needLitter(protest: Bool, now: Date) {
        guard life.litter == nil else { return }
        if state == .napping { wake(now: now) }
        life.litter = LitterTrip(protest: protest)
    }

    /// The tray was scooped: nothing left to complain about.
    func litterCleaned(now: Date) {
        guard let t = life.litter, t.phase == .fetch || t.phase == .show || t.phase == .lead || t.phase == .wait else { return }
        life.litter = nil
        if case .surface = place, state != .sick { oneShot = ("happy", now.addingTimeInterval(1.0)) }
    }

    var isOnLitterTrip: Bool { life.litter != nil }
}

extension PetBrain {
    /// How close to the litter tray a bowl can be before she won't eat from it (fussier = further).
    func bowlTooCloseToLitter(_ world: WorldSnapshot) -> Bool {
        guard mind.isOn("bowlfussy"), let b = world.bowl, let l = world.litter else { return false }
        return abs(b.x - l.x) < CGFloat(90 + 160 * mind.trait("finicky"))
    }

    /// Dinner: go to the bowl and eat. If she doesn't like where it is, she sits by it asking.
    func mealStep(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        guard world.bowlFull, let bowl = world.bowl, state != .sick else {
            life.mealAnnounced = false; life.mealGiveUpAt = nil
            return nil
        }
        if let r = life.mealRetryAt { if now < r { return nil }; life.mealRetryAt = nil }
        hunt = nil; rubTarget = nil
        let side: CGFloat = position.x <= bowl.x ? -1 : 1
        if life.hunger < 0.35 { rushUntil = now.addingTimeInterval(0.3); rushing = true }      // starving: she runs
        // someone's already eating: wait her turn if the other cat outranks her or she doesn't like it
        if let b = world.others.first(where: { $0.eating && abs($0.position.x - bowl.x) < 70 &&
                                                ($0.dominance > mind.trait("dominance") || $0.myAffinity < -0.15) }) {
            let wait = bowl.x + (position.x <= bowl.x ? -110 : 110)
            if let m = goTo(0, x: wait, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
            facingRight = bowl.x >= position.x
            life.anim = b.myAffinity < -0.15 ? "airplane" : "sit"
            return false
        }
        if let m = goTo(0, x: bowl.x + side * 38, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
        facingRight = bowl.x >= position.x
        if bowlTooCloseToLitter(world) {
            // not there. She sits by it and asks; after a while she gives up for a bit.
            if !life.mealAnnounced { life.mealAnnounced = true; events.append(.bowlRefused) }
            if life.mealGiveUpAt == nil { life.mealGiveUpAt = now.addingTimeInterval(15) }
            if now >= life.mealGiveUpAt! {
                life.mealGiveUpAt = nil
                life.mealRetryAt = now.addingTimeInterval(90)
                return nil
            }
            life.anim = "pawlift"
            return false
        }
        events.append(.mealEaten)
        oneShot = ("eat", now.addingTimeInterval(3.0))
        return false
    }

    /// The litter tray: go, squat, cover. A protest goes beside the tray, and then she comes to get you.
    func litterStep(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        guard var t = life.litter else { return nil }
        hunt = nil; rubTarget = nil
        defer { if life.litter != nil { life.litter = t } }
        let floor = map.screen.minY
        switch t.phase {
        case .go:
            guard let tray = world.litter else {
                // no tray: wherever she is
                t.phase = .squat; t.until = now.addingTimeInterval(2.0)
                return false
            }
            let beside: CGFloat = tray.x < map.screen.midX ? 46 : -46
            let x = t.protest ? tray.x + beside : tray.x
            if let m = goTo(0, x: x, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
            t.phase = .squat; t.until = now.addingTimeInterval(2.5)
            return false
        case .squat:
            life.anim = "crouch"
            if now >= t.until {
                events.append(.usedLitter(protest: t.protest, at: CGPoint(x: position.x, y: floor)))
                if t.protest { t.phase = .fetch } else { t.phase = .cover; t.until = now.addingTimeInterval(1.4) }
            }
            return false
        case .cover:
            life.anim = "bury"
            if now >= t.until { life.litter = nil; if mind.isOn("pawshake") { oneShotQueue.append(("pawshake", 1.4)) } }   // ugh, litter
            return false
        case .fetch:
            // come and get you
            guard let c = world.cursor, let s = laserPerch(c, map: map) else { t.phase = .lead; return false }
            let stop = c.x + (c.x >= position.x ? -40 : 40)
            if let m = goTo(s.windowID, x: stop, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
            facingRight = c.x >= position.x
            t.phase = .show; t.until = now.addingTimeInterval(2.2)
            return false
        case .show:
            // "follow me": looks back at you, pointing the way to the tray
            if let tray = world.litter { facingRight = tray.x >= position.x }
            life.anim = "lookback"
            if now >= t.until { t.phase = .lead }
            return false
        case .lead:
            guard let tray = world.litter else { life.litter = nil; return nil }
            let stand = tray.x + (position.x <= tray.x ? -70 : 70)
            if let m = goTo(0, x: stand, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
            facingRight = tray.x >= position.x
            t.phase = .wait; t.until = now.addingTimeInterval(12)
            return false
        case .wait:
            life.anim = "pawlift"
            if now >= t.until { life.litter = nil }
            return false
        }
    }
}
