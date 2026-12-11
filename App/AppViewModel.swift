import Foundation
import SwiftUI
import UserNotifications

#if canImport(ActivityKit) && os(iOS)
import ActivityKit
#endif

@MainActor
final class AppViewModel: ObservableObject {
    @Published var economics: DriverEconomics
    @Published var sectors: [SectorZone]
    @Published var sectorFilter: SectorFilterSettings
    @Published var targetConfig: TargetDestinationConfig
    @Published var history: [RideVerdict]
    @Published var lastVerdict: RideVerdict?
    @Published var isRadarActive: Bool
    @Published var notificationsAuthorized: Bool = false
    @Published var selectedTab: Int = 0

    let catalog: BarrioCatalog = .shared
    let locationManager = LocationManager()
    private let store: SharedAppStore

    init(store: SharedAppStore = .shared) {
        self.store = store
        self.economics = store.loadEconomics()
        self.sectors = store.loadSectors()
        self.sectorFilter = store.loadSectorFilter()
        self.targetConfig = store.loadTargetDestination()
        self.history = store.loadHistory()
        self.lastVerdict = store.loadLastVerdict()
        self.isRadarActive = store.isRadarActive()

        locationManager.onLocationUpdate = { [weak self] lat, lng in
            self?.handleGpsUpdate(lat: lat, lng: lng)
        }
    }

    var currentBarrio: BarrioItem? {
        if let id = targetConfig.currentBarrioId, let found = catalog.barrio(id: id) {
            return found
        }
        return catalog.popularBarrios.first
    }

    var targetBarrio: BarrioItem? {
        catalog.barrio(id: targetConfig.targetBarrioId)
    }

    var blockedBarrios: [BarrioItem] {
        targetConfig.blockedBarrioIds.compactMap { catalog.barrio(id: $0) }
    }

    var distanceToTargetKm: Double? {
        guard let target = targetBarrio else { return nil }
        let lat = targetConfig.currentLat ?? currentBarrio?.lat
        let lng = targetConfig.currentLng ?? currentBarrio?.lng
        guard let lat, let lng else { return nil }
        return BarrioCatalog.distanceKm(lat1: lat, lng1: lng, lat2: target.lat, lng2: target.lng)
    }

    func handleGpsUpdate(lat: Double, lng: Double) {
        targetConfig.currentLat = lat
        targetConfig.currentLng = lng
        if let nearest = catalog.nearestBarrio(lat: lat, lng: lng) {
            targetConfig.currentBarrioId = nearest.barrio.id
        }
        store.saveTargetDestination(targetConfig)
    }

    func selectTargetBarrio(_ barrio: BarrioItem?) {
        targetConfig.targetBarrioId = barrio?.id
        // Si el barrio estaba vetado, lo sacamos de vetados al elegirlo como destino.
        if let id = barrio?.id {
            targetConfig.blockedBarrioIds.removeAll { $0 == id }
        }
        store.saveTargetDestination(targetConfig)
    }

    func saveTargetConfig() {
        store.saveTargetDestination(targetConfig)
    }

    func toggleBlockedBarrio(_ barrio: BarrioItem) {
        var blocked = targetConfig.blockedBarrioIds
        if blocked.contains(barrio.id) {
            blocked.removeAll { $0 == barrio.id }
        } else {
            blocked.append(barrio.id)
        }
        updateBlockedBarrios(blocked)
    }

    // MARK: - Selección masiva de barrios (lazo en el mapa, zonas, búsqueda)

    /// Instantánea para "Deshacer": vetados + destino elegido (vetar el destino lo borra).
    private struct SelectionSnapshot {
        let blocked: [String]
        let targetId: String?
    }

    private var selectionUndoStack: [SelectionSnapshot] = []
    @Published private(set) var canUndoSelection = false

    /// Barrios permitidos = catálogo completo menos vetados.
    var allowedBarrioCount: Int {
        let blocked = Set(targetConfig.blockedBarrioIds)
        return catalog.barrios.reduce(0) { $0 + (blocked.contains($1.id) ? 0 : 1) }
    }

    /// Punto único de escritura de vetados: guarda en el App Group (mismo modelo que leen
    /// ProfitCalculator y la extensión de transmisión) y apila el estado anterior para deshacer.
    func updateBlockedBarrios(_ newBlocked: [String]) {
        guard newBlocked != targetConfig.blockedBarrioIds else { return }
        selectionUndoStack.append(SelectionSnapshot(blocked: targetConfig.blockedBarrioIds, targetId: targetConfig.targetBarrioId))
        if selectionUndoStack.count > 40 {
            selectionUndoStack.removeFirst()
        }
        canUndoSelection = true
        targetConfig.blockedBarrioIds = newBlocked
        if let target = targetConfig.targetBarrioId, newBlocked.contains(target) {
            targetConfig.targetBarrioId = nil
        }
        store.saveTargetDestination(targetConfig)
    }

    func undoBarrioSelection() {
        guard let last = selectionUndoStack.popLast() else { return }
        targetConfig.blockedBarrioIds = last.blocked
        targetConfig.targetBarrioId = last.targetId
        canUndoSelection = !selectionUndoStack.isEmpty
        store.saveTargetDestination(targetConfig)
    }

    /// Aplica un lazo dibujado en el mapa. Devuelve cuántos barrios quedaron dentro del dibujo.
    @discardableResult
    func applyLasso(_ polygon: [GeoPoint], mode: LassoSelectionMode) -> Int {
        let inside = BarrioSelection.barrioIds(inside: polygon, from: catalog.barrios)
        updateBlockedBarrios(
            BarrioSelection.applying(
                mode,
                inside: inside,
                allIds: catalog.barrios.map(\.id),
                blocked: targetConfig.blockedBarrioIds
            )
        )
        return inside.count
    }

    /// Permite o veta un grupo de barrios de una vez (zona completa o resultados de búsqueda).
    func setBarrios(_ ids: [String], allowed: Bool) {
        updateBlockedBarrios(BarrioSelection.setting(ids, allowed: allowed, blocked: targetConfig.blockedBarrioIds))
    }

    func allowAllBarrios() {
        setBarrios(catalog.barrios.map(\.id), allowed: true)
    }

    func blockAllBarrios() {
        setBarrios(catalog.barrios.map(\.id), allowed: false)
    }

    func isBlocked(_ barrio: BarrioItem) -> Bool {
        targetConfig.blockedBarrioIds.contains(barrio.id)
    }

    func reloadFromSharedStore() {
        history = store.loadHistory()
        lastVerdict = store.loadLastVerdict()
        isRadarActive = store.isRadarActive()
    }

    func saveEconomics() {
        store.saveEconomics(economics)
    }

    func clearHistory() {
        store.clearHistory()
        history = []
        lastVerdict = nil
    }

    func requestNotificationPermission() async {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        notificationsAuthorized = granted
    }

    /// Simula una oferta real desde tu ubicación actual hacia tu destino elegido (o un destino malo) y lanza el Push.
    func simulateOfferToSelectedTarget() {
        let origin = currentBarrio?.name ?? "Bocagrande"
        let destination = targetBarrio?.name ?? "Manga"
        let dist = max(distanceToTargetKm ?? 4.2, 2.5)
        let mins = Int(max(dist * 3.0, 9.0))
        let goodFare = Int(((dist + 1.0) * (economics.costPerKm + economics.minNetPerKm + 500) / 500).rounded() * 500)

        simulateOffer(ocrLines: [
            "UberX · Exclusivo",
            "$ \(goodFare)",
            "3 min (1.0 km)",
            "\(origin), Cartagena",
            "\(mins) min (\(String(format: "%.1f", dist)) km)",
            "\(destination), Cartagena"
        ])
    }

    func simulateBadOfferOutsideSector() {
        let origin = currentBarrio?.name ?? "Centro Histórico"
        let badBarrio = blockedBarrios.first?.name ?? "El Pozón"
        simulateOffer(ocrLines: [
            "DiDi Express",
            "$ 12.000",
            "5 min (1.8 km)",
            "\(origin), Cartagena",
            "24 min (11.5 km)",
            "\(badBarrio), Cartagena"
        ])
    }

    func simulateOffer(ocrLines: [String]) {
        guard let offer = OfferParser.parse(lines: ocrLines) else { return }
        let verdict = ProfitCalculator.evaluate(
            offer: offer,
            economics: economics,
            zones: sectors,
            filterSettings: sectorFilter,
            targetConfig: targetConfig,
            catalog: catalog
        )
        store.appendVerdict(verdict)
        reloadFromSharedStore()
        postLocalVerdictNotification(verdict)
        updateLiveActivity(with: verdict)
    }

    func postLocalVerdictNotification(_ verdict: RideVerdict) {
        let content = UNMutableNotificationContent()
        content.categoryIdentifier = AppGroupConfig.verdictNotificationCategory
        content.interruptionLevel = .timeSensitive
        let icon = verdict.decision == .accept ? "🟢" : (verdict.decision == .caution ? "🟡" : "🔴")
        content.title = "\(icon) \(verdict.decision.title) · \(verdict.offer.platform.rawValue) · \(CurrencyFormat.cop(verdict.netProfit)) netos"
        content.subtitle = "\(CurrencyFormat.cop(verdict.netPerKm))/km · \(CurrencyFormat.cop(verdict.netPerHour))/h"
        content.body = verdict.reasons.isEmpty
            ? "Te lleva a tu sector (\(verdict.sectorMatch.dropoffSector ?? "OK")) con buena ganancia. ¡Acepta!"
            : verdict.reasons.joined(separator: " • ")
        content.sound = economics.playSoundAlert ? .default : nil

        if let encoded = try? JSONEncoder().encode(verdict),
           let jsonString = String(data: encoded, encoding: .utf8) {
            content.userInfo = ["verdict_json": jsonString]
        }

        content.threadIdentifier = "rr-live-verdict"
        content.relevanceScore = 1.0

        // Un identificador nuevo por oferta: si se reutiliza el mismo, iOS solo
        // reemplaza la notificacion en el centro de notificaciones sin volver a
        // mostrar el banner ni sonar. Se limpian las anteriores para no acumular.
        let center = UNUserNotificationCenter.current()
        center.getDeliveredNotifications { delivered in
            let old = delivered
                .map { $0.request.identifier }
                .filter { $0.hasPrefix("rr-live-verdict") }
            if !old.isEmpty {
                center.removeDeliveredNotifications(withIdentifiers: old)
            }
            let request = UNNotificationRequest(
                identifier: "rr-live-verdict-\(UUID().uuidString)",
                content: content,
                trigger: nil
            )
            center.add(request)
        }
    }

    func startLiveActivity() {
        #if canImport(ActivityKit) && os(iOS)
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let targetText = targetBarrio?.name ?? "Modo libre (rentable)"
        let attributes = RadarActivityAttributes(allowedSectorSummary: targetText)
        let state = RadarActivityAttributes.ContentState(
            statusText: "Buscando ofertas hacia \(targetText)…",
            decision: "idle",
            netProfitText: "--",
            netPerKmText: "--",
            sectorText: targetText
        )
        let content = ActivityContent(state: state, staleDate: nil)
        _ = try? Activity<RadarActivityAttributes>.request(attributes: attributes, content: content)
        #endif
    }

    func updateLiveActivity(with verdict: RideVerdict) {
        #if canImport(ActivityKit) && os(iOS)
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
