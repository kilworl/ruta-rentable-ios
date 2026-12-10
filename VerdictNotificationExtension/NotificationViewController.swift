import SwiftUI
import UIKit
import UserNotifications
import UserNotificationsUI

/// Muestra la tarjeta gigante de semáforo (ACEPTA / REVISA / RECHAZA) directamente sobre Uber, DiDi o inDrive.
final class NotificationViewController: UIViewController, UNNotificationContentExtension {
    private var hostingController: UIHostingController<VerdictBannerView>?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.05, green: 0.07, blue: 0.11, alpha: 1.0)
    }

    func didReceive(_ notification: UNNotification) {
        let userInfo = notification.request.content.userInfo
        let verdict: RideVerdict?
        if let json = userInfo["verdict_json"] as? String,
           let data = json.data(using: .utf8) {
            verdict = try? JSONDecoder().decode(RideVerdict.self, from: data)
        } else {
            verdict = SharedAppStore.shared.loadLastVerdict()
        }

        let bannerView = VerdictBannerView(
            verdict: verdict,
            fallbackTitle: notification.request.content.title,
            fallbackBody: notification.request.content.body
        )

        if let host = hostingController {
            host.rootView = bannerView
        } else {
            let host = UIHostingController(rootView: bannerView)
            addChild(host)
            host.view.translatesAutoresizingMaskIntoConstraints = false
            host.view.backgroundColor = .clear
            view.addSubview(host.view)
            NSLayoutConstraint.activate([
                host.view.topAnchor.constraint(equalTo: view.topAnchor),
                host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
            ])
            host.didMove(toParent: self)
            hostingController = host
        }
    }
}

struct VerdictBannerView: View {
    let verdict: RideVerdict?
    let fallbackTitle: String
    let fallbackBody: String

    var body: some View {
        if let v = verdict {
            let accent: Color = switch v.decision {
            case .accept: Color(red: 0.10, green: 0.78, blue: 0.45)
            case .caution: Color.orange
            case .reject: Color(red: 0.92, green: 0.25, blue: 0.28)
            }
            let sectorText = [v.sectorMatch.pickupSector, v.sectorMatch.dropoffSector]
                .compactMap { $0 }
                .joined(separator: " → ")

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(v.decision.title)
                        .font(.title3.weight(.black))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .background(accent, in: Capsule())
                    Text(v.offer.platform.rawValue)
                        .font(.caption.bold())
                        .foregroundStyle(.white.opacity(0.8))
                    Spacer()
                    Text("\(CurrencyFormat.cop(v.netProfit)) netos")
                        .font(.headline.bold())
                        .foregroundStyle(accent)
                }

                HStack(spacing: 12) {
                    stat("Bruto", CurrencyFormat.cop(v.offer.grossFare))
                    stat("Neto/km", CurrencyFormat.cop(v.netPerKm))
                    stat("Neto/hora", CurrencyFormat.cop(v.netPerHour))
                    stat("Total", String(format: "%.1f km", v.offer.totalKm))
                }

                if !sectorText.isEmpty {
                    Label(sectorText, systemImage: "map.fill")
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                }

                if let reason = v.reasons.first {
                    Text(reason)
                        .font(.caption.bold())
                        .foregroundStyle(accent)
                }
            }
            .padding(14)
            .background(Color(red: 0.06, green: 0.09, blue: 0.14))
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text(fallbackTitle)
                    .font(.headline.bold())
                    .foregroundStyle(.white)
                Text(fallbackBody)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.8))
            }
            .padding(14)
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.55))
            Text(value)
                .font(.caption.bold())
                .foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
