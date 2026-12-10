import Foundation

#if canImport(ActivityKit) && os(iOS)
import ActivityKit

@available(iOS 17.0, *)
public struct RadarActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var statusText: String
        public var decision: String // "accept" | "caution" | "reject" | "idle"
        public var netProfitText: String
        public var netPerKmText: String
        public var sectorText: String

        public init(
            statusText: String,
            decision: String,
            netProfitText: String,
            netPerKmText: String,
            sectorText: String
        ) {
            self.statusText = statusText
            self.decision = decision
            self.netProfitText = netProfitText
            self.netPerKmText = netPerKmText
            self.sectorText = sectorText
        }
    }

    public var allowedSectorSummary: String

    public init(allowedSectorSummary: String) {
        self.allowedSectorSummary = allowedSectorSummary
    }
}
#endif
