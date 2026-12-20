import Foundation

/// Pomodoro timer. Work counts down silently; when it ends, the break starts and kici comes to get you
/// (she runs off the side of the screen, then her big head pops up from the bottom, meowing). Click her
/// once and she holds up an analog countdown for the break; click her again and she drops down while the
/// timer keeps going; click the timer and it's back to (silent) work. A break that runs out on its own
/// also goes back to work.
public struct Pomodoro: Equatable, Sendable {
    public enum Phase: String, Sendable { case work, rest }
    /// What's on screen during a break.
    public enum Stage: String, Sendable {
        case calling        // her big head is up, meowing for attention
        case holding        // you clicked her: she holds up the countdown
        case timer          // you clicked her again: she's dropped down, the countdown stays
    }
    public enum Event: Equatable, Sendable {
        case workDone       // time for a break: off she goes to fetch you
        case held           // first click on her
        case dropped        // second click on her
        case breakDone      // back to work (the break ran out, or you clicked the timer)
    }

    public var workMinutes: Double = 45 { didSet { workMinutes = max(1, min(240, workMinutes)) } }
    public var restMinutes: Double = 15 { didSet { restMinutes = max(1, min(120, restMinutes)) } }
    public private(set) var phase: Phase = .work
    public private(set) var stage: Stage?
    public private(set) var running = false
    /// Seconds left in the current period.
    public private(set) var remaining: TimeInterval = 45 * 60

    public init(workMinutes: Double = 45, restMinutes: Double = 15) {
        self.workMinutes = workMinutes
        self.restMinutes = restMinutes
        remaining = workMinutes * 60
    }

    /// Length of the current period, in seconds.
    public var periodLength: TimeInterval { (phase == .work ? workMinutes : restMinutes) * 60 }

    public mutating func start() {
        if remaining <= 0 { remaining = periodLength }
        running = true
    }

    public mutating func stop() { running = false }

    /// Back to a fresh, stopped work period (whatever was on screen goes away).
    @discardableResult
    public mutating func reset() -> [Event] {
        let wasRest = phase == .rest
        phase = .work; stage = nil; running = false
        remaining = workMinutes * 60
        return wasRest ? [.breakDone] : []
    }

    /// Settings changed: a stopped, untouched work period picks up the new length.
    public mutating func lengthsChanged() {
        if !running && phase == .work && stage == nil { remaining = workMinutes * 60 }
    }

    public mutating func tick(_ dt: TimeInterval) -> [Event] {
        guard running, dt > 0 else { return [] }
        remaining -= dt
        guard remaining <= 0 else { return [] }
        return phase == .work ? endWork() : endBreak()
    }

    /// A click on her big head: calling -> holding -> timer.
    public mutating func clickHer() -> [Event] {
        switch stage {
        case .calling: stage = .holding; return [.held]
        case .holding: stage = .timer; return [.dropped]
        default: return []
        }
    }

    /// A click on the countdown: break over, back to work.
    public mutating func clickTimer() -> [Event] {
        guard phase == .rest else { return [] }
        return endBreak()
    }

    /// Testing (menu): end the work period now / end the break now.
    public mutating func endWork() -> [Event] {
        phase = .rest; stage = .calling; running = true
        remaining = restMinutes * 60
        return [.workDone]
    }

    public mutating func endBreak() -> [Event] {
        phase = .work; stage = nil; running = true
        remaining = workMinutes * 60
        return [.breakDone]
    }

    /// "mm:ss" for the menu.
    public var clock: String {
        let s = max(0, Int(remaining.rounded(.up)))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
