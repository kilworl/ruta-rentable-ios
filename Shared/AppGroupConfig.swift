import Foundation

public enum AppGroupConfig {
    public static let suiteName = "group.co.rutarentable.app"
    public static let economicsKey = "rr_driver_economics_v1"
    public static let sectorsKey = "rr_sectors_v1"
    public static let sectorFilterKey = "rr_sector_filter_v1"
    public static let targetDestinationKey = "rr_target_destination_v1"
    public static let historyKey = "rr_offer_history_v1"
    public static let radarActiveKey = "rr_radar_active_v1"
    public static let lastVerdictKey = "rr_last_verdict_v1"
    public static let verdictNotificationCategory = "verdict.offer"

    public static var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: suiteName) ?? .standard
    }
}
