import CoreMedia
import Foundation
import QuartzCore
import ReplayKit
import UserNotifications
import Vision

/// Extensión ReplayKit de bajo consumo (< 35 MB RAM) que lee ofertas en pantalla con Apple Vision (~0.25s).
final class SampleHandler: RPBroadcastSampleHandler {
    private let store = SharedAppStore.shared
    private let processingQueue = DispatchQueue(label: "co.rutarentable.ocr", qos: .userInitiated)
    private var lastProcessedAt: CFTimeInterval = 0
    private var isProcessing = false
    private var lastFingerprint: String?
    private var lastFingerprintAt: Date = .distantPast
    private var lastNotificationAt: Date = .distantPast

    /// Intervalo mínimo entre lecturas (~2.5 FPS) para mantener latencia baja y RAM estable.
    private let minFrameInterval: CFTimeInterval = 0.40
    /// Evita repetir la misma oferta mientras sigue en pantalla.
    private let duplicateCooldown: TimeInterval = 20.0
    /// Enfriamiento global para evitar ráfagas de notificaciones.
    private let minNotificationGap: TimeInterval = 4.0

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        store.setRadarActive(true)
        postStatusNotification(
            title: "RutaRentable Radar activo",
            body: "Abre Uber, DiDi o inDrive. Te avisaremos al instante según tus sectores y renta mínima."
        )
    }

    override func broadcastPaused() {
        store.setRadarActive(false)
    }

    override func broadcastResumed() {
        store.setRadarActive(true)
    }

    override func broadcastFinished() {
        store.setRadarActive(false)
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        guard sampleBufferType == .video else { return }

        let now = CACurrentMediaTime()
        guard !isProcessing, (now - lastProcessedAt) >= minFrameInterval else { return }
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        lastProcessedAt = now
        isProcessing = true

        processingQueue.async { [weak self] in
            guard let self else { return }
            defer { self.isProcessing = false }
            autoreleasepool {
                self.analyzeFrame(pixelBuffer)
            }
        }
    }

    private func analyzeFrame(_ pixelBuffer: CVPixelBuffer) {
        let request = VNRecognizeTextRequest()
        // `.fast` usa < 12 MB RAM (evita que iOS cierre la extensión por límite de 50 MB) y corre en ~120 ms.
        request.recognitionLevel = .fast
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["es-CO", "es-ES", "en-US"]
        // Región inferior donde aparece la tarjeta blanca de Uber/DiDi/inDrive (excluye el 40% superior).
        request.regionOfInterest = CGRect(x: 0.0, y: 0.02, width: 1.0, height: 0.58)

        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return
        }

        guard let observations = request.results, !observations.isEmpty else { return }
        let lines = observations.compactMap { $0.topCandidates(1).first?.string }
        guard let offer = OfferParser.parse(lines: lines) else { return }

        let now = Date()
        if offer.fingerprint == lastFingerprint, now.timeIntervalSince(lastFingerprintAt) < duplicateCooldown {
            return
        }
        if now.timeIntervalSince(lastNotificationAt) < minNotificationGap {
            return
        }
        lastFingerprint = offer.fingerprint
        lastFingerprintAt = now
        lastNotificationAt = now

        let economics = store.loadEconomics()
        let sectors = store.loadSectors()
        let filterSettings = store.loadSectorFilter()
        let targetConfig = store.loadTargetDestination()

        let verdict = ProfitCalculator.evaluate(
            offer: offer,
            economics: economics,
            zones: sectors,
            filterSettings: filterSettings,
            targetConfig: targetConfig,
            catalog: .shared
        )
        store.appendVerdict(verdict)

        if verdict.decision == .reject && !economics.notifyRejectedOffers {
            return
        }

        postVerdictNotification(verdict, playSound: economics.playSoundAlert)
    }

    private func postVerdictNotification(_ verdict: RideVerdict, playSound: Bool) {
        let content = UNMutableNotificationContent()
        content.categoryIdentifier = AppGroupConfig.verdictNotificationCategory
        content.interruptionLevel = .timeSensitive
        let icon = verdict.decision == .accept ? "🟢" : (verdict.decision == .caution ? "🟡" : "🔴")
        content.title = "\(icon) \(verdict.decision.title) · \(verdict.offer.platform.rawValue) · \(CurrencyFormat.cop(verdict.netProfit)) netos"
        content.subtitle = "\(CurrencyFormat.cop(verdict.netPerKm))/km · \(CurrencyFormat.cop(verdict.netPerHour))/h"
        content.body = verdict.reasons.isEmpty
            ? "Te lleva a tu sector (\(verdict.sectorMatch.dropoffSector ?? "OK")) con buena ganancia. ¡Acepta!"
            : verdict.reasons.joined(separator: " • ")
        content.sound = playSound ? .default : nil

        if let data = try? JSONEncoder().encode(verdict),
           let json = String(data: data, encoding: .utf8) {
            content.userInfo = ["verdict_json": json]
        }

        let request = UNNotificationRequest(
            identifier: "rr-live-verdict",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    private func postStatusNotification(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(
            identifier: "rr-status-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }
}
