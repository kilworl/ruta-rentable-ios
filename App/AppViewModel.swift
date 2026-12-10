import Foundation
import SwiftUI
import UserNotifications

#if canImport(ActivityKit)
import ActivityKit
#endif

@MainActor
final class AppViewModel: ObservableObject {
    @Published var economics: DriverEconomics
    @Published var sectors: [SectorZone]
    @Published var sectorFilter: SectorFilterSettings
    @Published var history: [RideVerdict]
    @Published var lastVerdict: RideVerdict?
    @Published var isRadarActive: Bool
    @Published var notificationsAuthorized: Bool = false

    private let store: SharedAppStore

    init(store: SharedAppStore = .shared) {
        self.store = store
        self.economics = store.loadEconomics()
        self.sectors = store.loadSectors()
        self.sectorFilter = store.loadSectorFilter()
        self.history = store.loadHistory()
        self.lastVerdict = store.loadLastVerdict()
        self.isRadarActive = store.isRadarActive()
    }

    func reloadFromSharedStore() {
        history = store.loadHistory()
        lastVerdict = store.loadLastVerdict()
        isRadarActive = store.isRadarActive()
    }

    func saveEconomics() {
        store.saveEconomics(economics)
    }

    func saveSectorFilter() {
        store.saveSectorFilter(sectorFilter)
    }

    func cycleSectorStatus(_ zone: SectorZone) {
        guard let idx = sectors.firstIndex(where: { $0.id == zone.id }) else { return }
        sectors[idx].status = sectors[idx].status.next
        store.saveSectors(sectors)
    }

    func setSectorStatus(_ zone: SectorZone, status: SectorStatus) {
        guard let idx = sectors.firstIndex(where: { $0.id == zone.id }) else { return }
        sectors[idx].status = status
        store.saveSectors(sectors)
    }

    func addSector(name: String, city: String, rawKeywords: String, status: SectorStatus) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }
        let keys = rawKeywords
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let zone = SectorZone(
            name: trimmedName,
            city: city.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Personalizado" : city,
            keywords: keys.isEmpty ? [trimmedName] : keys,
            status: status
        )
        sectors.insert(zone, at: 0)
        store.saveSectors(sectors)
    }

    func deleteSector(_ zone: SectorZone) {
        sectors.removeAll { $0.id == zone.id }
        store.saveSectors(sectors)
    }

    func resetDefaultSectors() {
        sectors = SectorZone.defaultCartagena
        store.saveSectors(sectors)
    }

    func clearHistory() {
        store.clearHistory()
        history = []
        lastVerdict = nil
    }

    var allowedSectors: [SectorZone] {
        sectors.filter { $0.status == .allowed }
    }

    var blockedSectors: [SectorZone] {
        sectors.filter { $0.status == .blocked }
    }

    func requestNotificationPermission() async {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        notificationsAuthorized = granted
    }

    /// Simula una oferta OCR real para probar el cálculo + filtro de sectores + notificación enriquecida.
    func simulateOffer(ocrLines: [String]) {
        guard let offer = OfferParser.parse(lines: ocrLines) else { return }
        let verdict = ProfitCalculator.evaluate(
            offer: offer,
            economics: economics,
            zones: sectors,
            filterSettings: sectorFilter
        )
        store.appendVerdict(verdict)
        reloadFromSharedStore()
        postLocalVerdictNotification(verdict)
        updateLiveActivity(with: verdict)
    }

    func postLocalVerdictNotification(_ verdict: RideVerdict) {
        let content = UNMutableNotificationContent()
        content.categoryIdentifier = AppGroupConfig.verdictNotificationCategory
        content.title = "\(verdict.decision.title) · \(verdict.offer.platform.rawValue)"
        content.subtitle = "\(CurrencyFormat.cop(verdict.netProfit)) netos (\(CurrencyFormat.cop(verdict.netPerKm))/km · \(CurrencyFormat.cop(verdict.netPerHour))/h)"
        content.body = verdict.reasons.isEmpty
            ? "Cumple tu sector y rentabilidad mínima. ¡Dale aceptar!"
            : verdict.reasons.joined(separator: " • ")
        content.sound = economics.playSoundAlert ? .default : nil

        if let encoded = try? JSONEncoder().encode(verdict),
           let jsonString = String(data: encoded, encoding: .utf8) {
            content.userInfo = ["verdict_json": jsonString]
        }

        let request = UNNotificationRequest(
            identifier: "rr-verdict-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    func startLiveActivity() {
        #if canImport(ActivityKit)
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let summary = allowedSectors.prefix(3).map(\.name).joined(separator: ", ")
        let attributes = RadarActivityAttributes(
            allowedSectorSummary: summary.isEmpty ? "Todos los sectores" : summary
        )
        let state = RadarActivityAttributes.ContentState(
            statusText: "Radar esperando ofertas…",
            decision: "idle",
            netProfitText: "--",
            netPerKmText: "--",
            sectorText: attributes.allowedSectorSummary
        )
        let content = ActivityContent(state: state, staleDate: nil)
        _ = try? Activity<RadarActivityAttributes>.request(attributes: attributes, content: content)
        #endif
    }

    func updateLiveActivity(with verdict: RideVerdict) {
        #if canImport(ActivityKit)
        let sectorText = [verdict.sectorMatch.pickupSector, verdict.sectorMatch.dropoffSector]
            .compactMap { $0 }
            .joined(separator: " → ")
        let state = RadarActivityAttributes.ContentState(
            statusText: verdict.headline,
            decision: verdict.decision.rawValue,
            netProfitText: CurrencyFormat.cop(verdict.netProfit),
            netPerKmText: "\(CurrencyFormat.cop(verdict.netPerKm))/km",
            sectorText: sectorText.isEmpty ? verdict.offer.dropoffAddress : sectorText
        )
        let content = ActivityContent(state: state, staleDate: nil)
        Task {
            for activity in Activity<RadarActivityAttributes>.activities {
                await activity.update(content)
            }
        }
        #endif
    }
}
