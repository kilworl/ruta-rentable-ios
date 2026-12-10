import Foundation

/// Persistencia compartida vía App Group entre la app principal y las 3 extensiones iOS.
public final class SharedAppStore: @unchecked Sendable {
    public static let shared = SharedAppStore()

    private let defaults: UserDefaults
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(defaults: UserDefaults = AppGroupConfig.sharedDefaults) {
        self.defaults = defaults
    }

    public func loadEconomics() -> DriverEconomics {
        guard let data = defaults.data(forKey: AppGroupConfig.economicsKey),
              let value = try? decoder.decode(DriverEconomics.self, from: data)
        else { return DriverEconomics() }
        return value
    }

    public func saveEconomics(_ value: DriverEconomics) {
        if let data = try? encoder.encode(value) {
            defaults.set(data, forKey: AppGroupConfig.economicsKey)
        }
    }

    public func loadSectors() -> [SectorZone] {
        guard let data = defaults.data(forKey: AppGroupConfig.sectorsKey),
              let value = try? decoder.decode([SectorZone].self, from: data),
              !value.isEmpty
        else { return SectorZone.defaultCartagena }
        return value
    }

    public func saveSectors(_ zones: [SectorZone]) {
        if let data = try? encoder.encode(zones) {
            defaults.set(data, forKey: AppGroupConfig.sectorsKey)
        }
    }

    public func loadSectorFilter() -> SectorFilterSettings {
        guard let data = defaults.data(forKey: AppGroupConfig.sectorFilterKey),
              let value = try? decoder.decode(SectorFilterSettings.self, from: data)
        else { return SectorFilterSettings() }
        return value
    }

    public func saveSectorFilter(_ settings: SectorFilterSettings) {
        if let data = try? encoder.encode(settings) {
            defaults.set(data, forKey: AppGroupConfig.sectorFilterKey)
        }
    }

    public func loadTargetDestination() -> TargetDestinationConfig {
        guard let data = defaults.data(forKey: AppGroupConfig.targetDestinationKey),
              let value = try? decoder.decode(TargetDestinationConfig.self, from: data)
        else { return TargetDestinationConfig() }
        return value
    }

    public func saveTargetDestination(_ config: TargetDestinationConfig) {
        if let data = try? encoder.encode(config) {
            defaults.set(data, forKey: AppGroupConfig.targetDestinationKey)
        }
    }

    public func loadHistory() -> [RideVerdict] {
        guard let data = defaults.data(forKey: AppGroupConfig.historyKey),
              let value = try? decoder.decode([RideVerdict].self, from: data)
        else { return [] }
        return value
    }

    public func appendVerdict(_ verdict: RideVerdict) {
        var current = loadHistory()
        current.insert(verdict, at: 0)
        if current.count > 100 {
            current = Array(current.prefix(100))
        }
        if let data = try? encoder.encode(current) {
            defaults.set(data, forKey: AppGroupConfig.historyKey)
        }
        if let lastData = try? encoder.encode(verdict) {
            defaults.set(lastData, forKey: AppGroupConfig.lastVerdictKey)
        }
    }

    public func clearHistory() {
        defaults.removeObject(forKey: AppGroupConfig.historyKey)
        defaults.removeObject(forKey: AppGroupConfig.lastVerdictKey)
    }

    public func loadLastVerdict() -> RideVerdict? {
        guard let data = defaults.data(forKey: AppGroupConfig.lastVerdictKey) else { return nil }
        return try? decoder.decode(RideVerdict.self, from: data)
    }

    public func isRadarActive() -> Bool {
        defaults.bool(forKey: AppGroupConfig.radarActiveKey)
    }

    public func setRadarActive(_ active: Bool) {
        defaults.set(active, forKey: AppGroupConfig.radarActiveKey)
    }
}
