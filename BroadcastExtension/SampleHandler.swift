import CoreMedia
import Foundation
import ImageIO
import QuartzCore
import ReplayKit
import UserNotifications
import Vision

/// Extensión ReplayKit de bajo consumo (< 35 MB RAM) que lee ofertas en pantalla con Apple Vision.
/// El OCR por zonas en tiempo real vive en OfferFrameProcessor.
final class SampleHandler: RPBroadcastSampleHandler {
    private let store = SharedAppStore.shared
    private let processingQueue = DispatchQueue(label: "co.rutarentable.ocr", qos: .userInitiated)
    /// Solo se usa desde processingQueue (Vision + parser por zonas, solicitudes reutilizadas).
    private let frameProcessor = OfferFrameProcessor()
    /// Protege isProcessing y lastProcessedAt: ReplayKit entrega frames en un hilo distinto a la cola de OCR.
    private let stateLock = NSLock()
    private var lastProcessedAt: CFTimeInterval = 0
    private var isProcessing = false
    private var lastFingerprint: String?
    private var lastFingerprintAt: Date = .distantPast
    private var lastNotificationAt: Date = .distantPast

    /// Intervalo mínimo entre muestras (~5 FPS). Los frames sin cambios en la tarjeta se descartan
    /// antes de Vision (detector por bloques de luminancia), así que muestrear más seguido baja la latencia sin subir CPU.
    private let minFrameInterval: CFTimeInterval = 0.20
    /// Evita repetir la misma oferta mientras sigue en pantalla.
    private let duplicateCooldown: TimeInterval = 20.0
    /// Enfriamiento global para evitar ráfagas de notificaciones.
    private let minNotificationGap: TimeInterval = 4.0

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        processingQueue.async { [frameProcessor] in frameProcessor.reset() }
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
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        // Si la cola está ocupada se descarta el frame (nunca se encolan frames viejos).
        stateLock.lock()
        guard !isProcessing, (now - lastProcessedAt) >= minFrameInterval else {
            stateLock.unlock()
            return
        }
        lastProcessedAt = now
        isProcessing = true
        stateLock.unlock()

        let orientation = Self.orientation(of: sampleBuffer)
        processingQueue.async { [weak self] in
            guard let self else { return }
            defer {
                self.stateLock.lock()
                self.isProcessing = false
                self.stateLock.unlock()
            }
            autoreleasepool {
                self.analyzeFrame(pixelBuffer, orientation: orientation)
            }
        }
    }

    /// Orientación que ReplayKit adjunta al frame (normalmente .up con el iPhone vertical).
    private static func orientation(of sampleBuffer: CMSampleBuffer) -> CGImagePropertyOrientation {
        guard let number = CMGetAttachment(sampleBuffer, key: RPVideoSampleOrientationKey as CFString, attachmentModeOut: nil) as? NSNumber,
              let orientation = CGImagePropertyOrientation(rawValue: number.uint32Value) else {
            return .up
        }
        return orientation
    }

    private func analyzeFrame(_ pixelBuffer: CVPixelBuffer, orientation: CGImagePropertyOrientation) {
        // OCR por zonas: .fast en la región de la tarjeta, .accurate solo si faltan campos (ver OfferFrameProcessor).
        guard let output = frameProcessor.process(pixelBuffer, orientation: orientation) else { return }
        let offer = output.offer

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
