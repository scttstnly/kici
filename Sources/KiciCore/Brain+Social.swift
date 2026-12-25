import Foundation
import CoreGraphics

/// Rev 24: how the cats of the household get on, from what each feels for the other.
///   friends: now and then one goes over for a headbump, and they nap nearer each other;
///   one-sided: the keen one comes over asking for attention, and gets nowhere (the other turns away);
///   both dislike: they keep their distance; cornered, or caught by surprise, an arch and a hiss.
struct Social {
    var nextVisitAt: Date?
    var visiting: (name: String, until: Date)?
    var lastSeen: [String: CGPoint] = [:]
    var hissedAt: [String: Date] = [:]
    var turnedAwayAt: [String: Date] = [:]
    var shuffleTo: (surface: Int, x: CGFloat)?
}

extension PetBrain {
    /// The other cats, before she does anything else: frights, giving a wide berth, turning away.
    func socialStep(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        guard !world.others.isEmpty, state != .sick, case .surface(let sid, _) = place else { return nil }
        defer { for o in world.others { social.lastSeen[o.name] = o.position } }
        let s = currentSurface(sid, map: map)
        // settled right on top of another cat: shuffle along to a space of her own (and go all the way there)
        if let sh = social.shuffleTo {
            if sh.surface == sid, let m = goTo(sid, x: sh.x, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
            social.shuffleTo = nil
        }
        if state != .napping, hunt == nil, oneShot == nil, plan == nil,
           let o = world.others.first(where: { !$0.moving && abs($0.position.x - position.x) < 34 && abs($0.position.y - position.y) < 6 }) {
            let room: [CGFloat] = [70, -70, 140, -140]
            let gap = room.map { position.x + ((o.position.x <= position.x) ? $0 : -$0) }
                .first { x in x > s.x0 + 30 && x < s.x1 - 30 && !world.others.contains { abs($0.position.x - x) < 40 && abs($0.position.y - position.y) < 6 } }
            if let x = gap { social.shuffleTo = (sid, x); return goTo(sid, x: x, id: id, map: map, now: now, dt: dt, speedK: speedK) ?? false }
        }
        for o in world.others {
            let dx = o.position.x - position.x, d = hypot(dx, o.position.y - position.y)
            // both dislike each other: cornered, or caught by surprise, she arches and hisses
            if o.myAffinity < -0.15 && o.herAffinity < -0.15 && mind.isOn("catquarrels") {
                let prev = social.lastSeen[o.name] ?? o.position
                let closing = hypot(prev.x - position.x, prev.y - position.y) - d           // how fast she came at her
                let cornered = (dx > 0 ? position.x - s.x0 : s.x1 - position.x) < 60
                if d < 70, closing > 1.2 || cornered, now.timeIntervalSince(social.hissedAt[o.name] ?? .distantPast) > 20 {
                    social.hissedAt[o.name] = now
                    if state == .napping { wake(now: now) }
                    spook(away: dx > 0 ? -1 : 1, now: now)
                    events.append(.hissedAt(o.name))
                    return true
                }
                // otherwise: keep her distance
                if d < 160, state != .napping, hunt == nil, oneShot == nil {
                    let away = min(max(position.x - (dx >= 0 ? 1 : -1) * 220, s.x0 + 30), s.x1 - 30)
                    if abs(away - position.x) > 20 {
                        return goTo(sid, x: away, id: id, map: map, now: now, dt: dt, speedK: speedK) ?? false
                    }
                }
            }
            // she doesn't care for this one, and it's come right up wanting attention: she turns away
            if o.myAffinity < -0.15 && o.herAffinity > 0.15 && d < 60 && state != .napping && oneShot == nil,
               now.timeIntervalSince(social.turnedAwayAt[o.name] ?? .distantPast) > 15 {
                social.turnedAwayAt[o.name] = now
                facingRight = dx < 0
                oneShot = ("lookaway", now.addingTimeInterval(1.6))
                events.append(.rebuffed(o.name))
                return false
            }
        }
        return nil
    }

    /// Her own visits to the other cats (from pastimeStep): to a friend, or (one-sided) to ask.
    func socialVisits(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        guard !world.others.isEmpty, state != .sick, state != .napping, hunt == nil else { return nil }
        if let v = social.visiting {
            guard now < v.until, let o = world.others.first(where: { $0.name == v.name }) else { social.visiting = nil; return nil }
            let stand = o.position.x + (position.x <= o.position.x ? -40 : 40)
            let target = map.landing(x: o.position.x, from: o.position.y + 4, to: map.screen.minY) ?? map.surfaces[0]
            if let m = goTo(target.windowID, x: stand, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
            facingRight = o.position.x >= position.x
            social.visiting = nil
            if o.herAffinity > 0.15 {
                oneShot = ("headbump", now.addingTimeInterval(1.6)); oneShotQueue = [("groom", 2.0)]
                events.append(.groomedWith(o.name))
            } else {
                // she asks... and gets nowhere
                oneShot = ("mrrp", now.addingTimeInterval(0.8)); oneShotQueue = [("pawlift", 1.2), ("sad", 2.0)]
                events.append(.beckoned(o.name))
            }
            return false
        }
        guard oneShot == nil, case .surface = place else { return nil }
        if social.nextVisitAt == nil { social.nextVisitAt = now.addingTimeInterval(random(150...420)) }
        guard now >= social.nextVisitAt! else { return nil }
        social.nextVisitAt = now.addingTimeInterval(random(200...500))
        // whoever she likes most (a friend, or someone she's keen on who isn't keen on her)
        if let o = world.others.filter({ $0.myAffinity > 0.15 }).max(by: { $0.myAffinity < $1.myAffinity }), mind.isOn("catvisits") {
            social.visiting = (o.name, now.addingTimeInterval(25))
            return false
        }
        return nil
    }
}
