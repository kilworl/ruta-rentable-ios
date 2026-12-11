import CoreVideo
import Foundation
import ImageIO
import QuartzCore
import Vision
import os

/// Pipeline OCR en tiempo real para la extensión ReplayKit (todo en el iPhone, sin red).
///
/// Por frame:
/// 1. Luminancia reducida (~270 px de ancho, < 1 ms) del plano Y del CVPixelBuffer, sin copiar el frame completo.
/// 2. Detector de cambios por bloques sobre la tarjeta: si la pantalla no cambió, no se llama a Vision.
/// 3. Pasada rápida: VNRecognizeTextRequest .fast SOLO en la región de la tarjeta (o en el 58 % inferior si aún no se conoce).
/// 4. Parser por zonas (OfferCardParser, port del OCR Python validado 17/17 campos) + ubicación de la tarjeta por color.
/// 5. Si faltan precio, recogida o viaje: segunda pasada .accurate SOLO dentro del rectángulo de la tarjeta.
///
/// No es thread-safe: úsalo siempre desde la misma cola serial.
final class OfferFrameProcessor {
    struct Output {
        let offer: RideOffer
        let reading: OfferCardReading?
        let pass: String
        let elapsedMs: Double
    }

    /// Región de descubrimiento (origen arriba-izquierda): 58 % inferior, calibrada con tarjetas reales de Cartagena.
    static let discoveryROI = OCRRect(minX: 0, minY: 0.40, maxX: 1, maxY: 0.98)
    /// Ancho de la luminancia reducida usada para ubicar la tarjeta y detectar cambios.
    static let lumaWidth = 270
    /// Aunque la pantalla parezca igual, se vuelve a leer cada cierto tiempo (red de seguridad).
    static let forcedRescanInterval: CFTimeInterval = 1.5
    /// Tiempo que se reutiliza el rectángulo de la última tarjeta como región de interés.
    static let cardCacheTTL: CFTimeInterval = 4.0

    private let fastRequest: VNRecognizeTextRequest
    private let accurateRequest: VNRecognizeTextRequest
    private var changeDetector = FrameChangeDetector(columns: 12, rows: 24, threshold: 5)
    private var cachedCard: OCRRect?
    private var cachedCardAt: CFTimeInterval = 0
    private var lastScanAt: CFTimeInterval = 0
    private let logger = Logger(subsystem: "co.rutarentable.app.broadcast", category: "ocr")

    init() {
        // Las solicitudes se crean UNA vez y se reutilizan en cada frame (menos asignaciones y RAM estable).
        fastRequest = VNRecognizeTextRequest()
        fastRequest.recognitionLevel = .fast
        fastRequest.usesLanguageCorrection = false

        accurateRequest = VNRecognizeTextRequest()
        accurateRequest.recognitionLevel = .accurate
        accurateRequest.usesLanguageCorrection = false
        // Vocabulario propio de la tarjeta de Uber Driver en Colombia (ayuda al reconocedor .accurate).
        accurateRequest.customWords = [
            "Moto", "UberX", "Exclusivo", "Verificado", "incluido", "Me interesa",
            "Aceptar", "contrato", "renta", "km", "min", "est."
        ]

        for request in [fastRequest, accurateRequest] {
            request.revision = VNRecognizeTextRequestRevision3
            request.recognitionLanguages = Self.languages(for: request)
        }
    }

    /// es-CO/es primero y en después, filtrado a lo que soporta el reconocedor de este nivel (evita errores en .fast).
    private static func languages(for request: VNRecognizeTextRequest) -> [String] {
        let wanted = ["es-CO", "es-ES", "es-MX", "en-US"]
        guard let supported = try? request.supportedRecognitionLanguages() else { return ["es-ES", "en-US"] }
        let chosen = wanted.filter { supported.contains($0) }
        return chosen.isEmpty ? ["es-ES", "en-US"] : chosen
    }

    func reset() {
        changeDetector.reset()
        cachedCard = nil
        lastScanAt = 0
    }

    /// Procesa un frame. Devuelve nil si no hay oferta o si el frame se omitió por no haber cambios.
    func process(_ pixelBuffer: CVPixelBuffer, orientation: CGImagePropertyOrientation) -> Output? {
        let t0 = CACurrentMediaTime()

        // Tamaño de la imagen ORIENTADA (las coordenadas de Vision siguen la orientación indicada).
        let bufferWidth = Double(CVPixelBufferGetWidth(pixelBuffer))
        let bufferHeight = Double(CVPixelBufferGetHeight(pixelBuffer))
        let rotated: Bool
        switch orientation {
        case .left, .right, .leftMirrored, .rightMirrored: rotated = true
        default: rotated = false
        }
        let imageWidth = rotated ? bufferHeight : bufferWidth
        let imageHeight = rotated ? bufferWidth : bufferHeight

        // 1. Luminancia reducida (solo si el frame viene derecho; si no, se usa el respaldo por texto).
        let luma = orientation == .up ? Self.makeLuma(pixelBuffer) : nil

        // 2. ¿Cambió la zona de la tarjeta?
        if t0 - cachedCardAt > Self.cardCacheTTL { cachedCard = nil }
        let gateRegion = cachedCard ?? Self.discoveryROI
        if let luma {
            let changed = changeDetector.update(grid: luma, region: gateRegion)
            if !changed && (t0 - lastScanAt) < Self.forcedRescanInterval {
                return nil
            }
        }
        lastScanAt = t0

        // 3. Pasada rápida solo sobre la tarjeta (con margen) o la región de descubrimiento.
        let fastROI = cachedCard?.expanded(dx: 0.0, dy: 0.06) ?? Self.discoveryROI
        let fastBoxes = recognize(fastRequest, pixelBuffer, orientation, roi: fastROI)
        // Sin ningún "$" con dígitos no puede haber oferta: no gastamos la pasada precisa.
        guard fastBoxes.contains(where: { $0.text.contains("$") && $0.text.rangeOfCharacter(from: .decimalDigits) != nil }) else {
            cachedCard = nil
            return nil
        }
        var recognition = OfferParser.recognize(boxes: fastBoxes, imageWidth: imageWidth, imageHeight: imageHeight, luma: luma)
        var pass = "fast"
        let tFast = CACurrentMediaTime()

        // 4. Pasada precisa SOLO dentro de la tarjeta si la rápida no sacó precio + recogida + viaje.
        if recognition.reading?.isCompleteOffer != true {
            let cardROI = recognition.reading.flatMap { $0.method.hasPrefix("procesamiento_imagen") ? $0.cardRect : nil }
            let accurateROI = cardROI?.expanded(dx: 0.01, dy: 0.02) ?? fastROI
            let accurateBoxes = recognize(accurateRequest, pixelBuffer, orientation, roi: accurateROI)
            let second = OfferParser.recognize(boxes: accurateBoxes, imageWidth: imageWidth, imageHeight: imageHeight, luma: luma)
            if second.offer != nil || recognition.offer == nil {
                recognition = second
                pass = "accurate"
            }
        }

        // 5. Recordar dónde está la tarjeta para leer solo esa región en los próximos frames.
        if let reading = recognition.reading, recognition.offer != nil, reading.method.hasPrefix("procesamiento_imagen") {
            cachedCard = reading.cardRect
            cachedCardAt = t0
        } else if recognition.offer == nil {
            cachedCard = nil
        }

        let elapsed = (CACurrentMediaTime() - t0) * 1000
        let fastMs = (tFast - t0) * 1000
        let source = recognition.source
        logger.debug("OCR \(pass, privacy: .public): \(elapsed, format: .fixed(precision: 1)) ms (fast \(fastMs, format: .fixed(precision: 1)) ms), fuente \(source, privacy: .public)")
        guard let offer = recognition.offer else { return nil }
        return Output(offer: offer, reading: recognition.reading, pass: pass, elapsedMs: elapsed)
    }

    // MARK: - Vision

    private func recognize(
        _ request: VNRecognizeTextRequest,
        _ pixelBuffer: CVPixelBuffer,
        _ orientation: CGImagePropertyOrientation,
        roi: OCRRect
    ) -> [OCRTextBox] {
        // Vision usa origen ABAJO-izquierda; OCRRect usa arriba-izquierda.
        let visionROI = CGRect(x: roi.minX, y: 1 - roi.maxY, width: roi.width, height: roi.height)
        request.regionOfInterest = visionROI
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: orientation, options: [:])
        do {
            try handler.perform([request])
        } catch {
            logger.error("Vision falló: \(error.localizedDescription, privacy: .public)")
            return []
        }
        guard let observations = request.results else { return [] }
        return observations.compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            // boundingBox viene normalizado RESPECTO A regionOfInterest: se pasa a coordenadas de imagen completa.
            let bb = observation.boundingBox
            let gx = Double(visionROI.minX + bb.minX * visionROI.width)
            let gy = Double(visionROI.minY + bb.minY * visionROI.height)
            let gw = Double(bb.width * visionROI.width)
            let gh = Double(bb.height * visionROI.height)
            return OCRTextBox(
                text: candidate.string,
                confidence: Double(candidate.confidence),
                rect: OCRRect(minX: gx, minY: 1 - (gy + gh), maxX: gx + gw, maxY: 1 - gy)
            )
        }
    }

    // MARK: - Luminancia

    /// Lee el plano Y (420YpCbCr8, formato de ReplayKit) o BGRA y lo reduce a ~270 px de ancho.
    static func makeLuma(_ pixelBuffer: CVPixelBuffer) -> LumaGrid? {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
        let format = CVPixelBufferGetPixelFormatType(pixelBuffer)
        if CVPixelBufferIsPlanar(pixelBuffer), CVPixelBufferGetPlaneCount(pixelBuffer) >= 1,
           format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange || format == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
           let base = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0) {
            return LumaGrid.downsample(
                base: UnsafeRawPointer(base),
                width: CVPixelBufferGetWidthOfPlane(pixelBuffer, 0),
                height: CVPixelBufferGetHeightOfPlane(pixelBuffer, 0),
                bytesPerRow: CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0),
                format: .luma8,
                targetWidth: lumaWidth
            )
        }
        if format == kCVPixelFormatType_32BGRA, let base = CVPixelBufferGetBaseAddress(pixelBuffer) {
            return LumaGrid.downsample(
                base: UnsafeRawPointer(base),
                width: CVPixelBufferGetWidth(pixelBuffer),
                height: CVPixelBufferGetHeight(pixelBuffer),
                bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
                format: .bgra8,
                targetWidth: lumaWidth
            )
        }
        return nil
    }
}
