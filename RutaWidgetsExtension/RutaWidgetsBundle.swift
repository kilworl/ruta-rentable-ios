import ActivityKit
import SwiftUI
import WidgetKit

@main
struct RutaWidgetsBundle: WidgetBundle {
    var body: some Widget {
        RadarLiveActivityWidget()
    }
}

struct RadarLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RadarActivityAttributes.self) { context in
            HStack(spacing: 12) {
                Circle()
                    .fill(accent(for: context.state.decision))
                    .frame(width: 14, height: 14)
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.state.statusText)
                        .font(.subheadline.bold())
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text("Sectores: \(context.state.sectorText)")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(1)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(context.state.netProfitText)
                        .font(.subheadline.bold())
                        .foregroundStyle(accent(for: context.state.decision))
                    Text(context.state.netPerKmText)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.75))
                }
            }
            .padding(14)
            .activityBackgroundTint(Color(red: 0.06, green: 0.09, blue: 0.14))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text(context.state.netProfitText)
                        .font(.headline.bold())
                        .foregroundStyle(accent(for: context.state.decision))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.netPerKmText)
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.state.statusText)
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                        .lineLimit(2)
                }
            } compactLeading: {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .foregroundStyle(accent(for: context.state.decision))
            } compactTrailing: {
                Text(context.state.netPerKmText)
                    .font(.caption2.bold())
                    .foregroundStyle(.white)
            } minimal: {
                Circle()
                    .fill(accent(for: context.state.decision))
            }
        }
    }

    private func accent(for decision: String) -> Color {
        switch decision {
        case "accept": return Color(red: 0.10, green: 0.78, blue: 0.45)
        case "caution": return .orange
        case "reject": return Color(red: 0.92, green: 0.25, blue: 0.28)
        default: return .cyan
        }
    }
}
