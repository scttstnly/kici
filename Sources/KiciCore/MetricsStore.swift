import Foundation

/// UserDefaults-backed persistence. Values are restored exactly: no offline decay is applied, so a
/// relaunch shows the same hunger, weight and engagement the pet had when the app quit.
public struct MetricsStore {
    public static let key = "kici.metrics.v1"
    let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public func load() -> PetMetrics? {
        guard let data = defaults.data(forKey: Self.key) else { return nil }
        return try? JSONDecoder().decode(PetMetrics.self, from: data)
    }

    public func save(_ m: PetMetrics) {
        if let data = try? JSONEncoder().encode(m) { defaults.set(data, forKey: Self.key) }
    }
}
