import Foundation

/// The game world's own time of day and weather. Not the real clock: every two hours it rolls a new
/// random combination.
public struct WorldClock: Codable, Equatable, Sendable {
    public enum Weather: String, Codable, CaseIterable, Sendable {
        case clear, cloudy, rain, storm, snow, heat
        /// Chance weights.
        var weight: Double {
            switch self {
            case .clear: return 34; case .cloudy: return 20; case .rain: return 18
            case .storm: return 7; case .snow: return 11; case .heat: return 10
            }
        }
    }

    public static let period: TimeInterval = 2 * 3600
    public var night = false
    public var weather: Weather = .clear
    public var changesAt = Date.distantPast
    /// Testing: hold the current state (no automatic changes).
    public var held = false

    public init() {}

    /// Roll a new state when the period is up. Returns true if it changed.
    @discardableResult
    public mutating func tick(now: Date, random: (ClosedRange<Double>) -> Double = { Double.random(in: $0) }) -> Bool {
        guard !held, now >= changesAt else { return false }
        night = random(0...1) < 0.45
        let total = Weather.allCases.reduce(0) { $0 + $1.weight }
        var roll = random(0...total) * 0.999999
        weather = .clear
        for w in Weather.allCases { if roll < w.weight { weather = w; break }; roll -= w.weight }
        changesAt = now.addingTimeInterval(Self.period)
        return true
    }

    /// 0...1 through the current two-hour spell.
    public func progress(now: Date) -> Double {
        min(1, max(0, 1 - changesAt.timeIntervalSince(now) / Self.period))
    }

    /// The sun is out: there's a sunbeam on the floor.
    public var sunny: Bool { !night && (weather == .clear || weather == .heat) }

    public var label: String {
        let w: String
        switch weather {
        case .clear: w = night ? "Clear" : "Sunny"
        case .cloudy: w = "Cloudy"; case .rain: w = "Rain"; case .storm: w = "Storm"
        case .snow: w = "Snow"; case .heat: w = night ? "Warm" : "Hot"
        }
        return "\(night ? "Night" : "Day") · \(w)"
    }
}
