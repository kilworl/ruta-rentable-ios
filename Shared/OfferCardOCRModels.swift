import Foundation

// MARK: - Tipos puros (solo Foundation) compartidos por el OCR por zonas de tarjetas de oferta.
// No dependen de Vision ni de CoreVideo para poder probarse con `swift test` en macOS o Linux.

/// Rectángulo normalizado (0–1) con origen ARRIBA-IZQUIERDA (convención de imagen, no la de Vision).
public struct OCRRect: Codable, Equatable, Sendable {
    public var minX: Double
    public var minY: Double
    public var maxX: Double
    public var maxY: Double

    public init(minX: Double, minY: Double, maxX: Double, maxY: Double) {
        self.minX = minX
        self.minY = minY
        self.maxX = maxX
        self.maxY = maxY
    }

    public var width: Double { maxX - minX }
    public var height: Double { maxY - minY }
    public var midX: Double { (minX + maxX) / 2 }
    public var midY: Double { (minY + maxY) / 2 }

    public static let full = OCRRect(minX: 0, minY: 0, maxX: 1, maxY: 1)

    /// Amplía el rectángulo (márgenes normalizados) y lo recorta a [0, 1].
    public func expanded(dx: Double, dy: Double) -> OCRRect {
        OCRRect(
            minX: max(0, minX - dx),
            minY: max(0, minY - dy),
            maxX: min(1, maxX + dx),
            maxY: min(1, maxY + dy)
        )
    }
}

/// Una línea de texto reconocida por el motor OCR (Vision en el iPhone, PaddleOCR en los fixtures).
public struct OCRTextBox: Codable, Equatable, Sendable {
    public var text: String
    public var confidence: Double
    /// Caja normalizada respecto a la imagen completa, origen arriba-izquierda.
    public var rect: OCRRect

    public init(text: String, confidence: Double, rect: OCRRect) {
        self.text = text
        self.confidence = confidence
        self.rect = rect
    }
}

/// Imagen de luminancia (Y) reducida, suficiente para ubicar la tarjeta por color y detectar cambios.
/// ~270 px de ancho -> ~158 KB por frame: cabe holgado en el límite de ~50 MB de la extensión ReplayKit.
public struct LumaGrid: Sendable {
    public let width: Int
    public let height: Int
    public var pixels: [UInt8]

    public init(width: Int, height: Int, pixels: [UInt8]) {
        precondition(pixels.count >= width * height, "LumaGrid: buffer demasiado pequeño")
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    @inline(__always)
    public subscript(x: Int, y: Int) -> UInt8 { pixels[y * width + x] }

    public enum SourceFormat: Sendable {
        /// Plano Y de un buffer 420YpCbCr8 (formato habitual de ReplayKit).
        case luma8
        /// BGRA 8 bits por canal.
        case bgra8
    }

    /// Reduce por muestreo puntual (vecino más cercano) un buffer crudo. Coste O(targetWidth * targetHeight).
    public static func downsample(
        base: UnsafeRawPointer,
        width: Int,
        height: Int,
        bytesPerRow: Int,
        format: SourceFormat,
        targetWidth: Int = 270
    ) -> LumaGrid? {
        guard width > 0, height > 0, targetWidth > 0 else { return nil }
        let tw = min(targetWidth, width)
        let th = max(1, Int((Double(height) * Double(tw) / Double(width)).rounded()))
        var out = [UInt8](repeating: 0, count: tw * th)
        let src = base.assumingMemoryBound(to: UInt8.self)
        var xs = [Int](repeating: 0, count: tw)
        for x in 0..<tw { xs[x] = x * width / tw }
        out.withUnsafeMutableBufferPointer { dst in
            for y in 0..<th {
                let row = src + (y * height / th) * bytesPerRow
                let o = y * tw
                switch format {
                case .luma8:
                    for x in 0..<tw { dst[o + x] = row[xs[x]] }
                case .bgra8:
                    for x in 0..<tw {
                        let p = row + xs[x] * 4
                        // BT.601: Y ≈ 0.114 B + 0.587 G + 0.299 R
                        dst[o + x] = UInt8((Int(p[0]) * 29 + Int(p[1]) * 150 + Int(p[2]) * 77) >> 8)
                    }
                }
            }
        }
        return LumaGrid(width: tw, height: th, pixels: out)
    }
}

/// Detector barato de cambios: medias de luminancia por bloques sobre la zona de la tarjeta.
/// Si ningún bloque cambia más de `threshold` niveles, el frame se descarta sin llamar a Vision.
public struct FrameChangeDetector: Sendable {
    public var columns: Int
    public var rows: Int
    public var threshold: Int
    private var lastSignature: [UInt8]?
    private var lastRegion: OCRRect?

    public init(columns: Int = 12, rows: Int = 24, threshold: Int = 5) {
        self.columns = columns
        self.rows = rows
        self.threshold = threshold
    }

    public mutating func reset() {
        lastSignature = nil
        lastRegion = nil
    }

    /// Devuelve true si el contenido de `region` cambió respecto al último frame evaluado (o si es el primero).
    public mutating func update(grid: LumaGrid, region: OCRRect) -> Bool {
        let signature = Self.signature(grid: grid, region: region, columns: columns, rows: rows)
        defer {
            lastSignature = signature
            lastRegion = region
        }
        guard let previous = lastSignature, lastRegion == region, previous.count == signature.count else {
            return true
        }
        for i in 0..<signature.count where abs(Int(signature[i]) - Int(previous[i])) > threshold {
            return true
        }
        return false
    }

    public static func signature(grid: LumaGrid, region: OCRRect, columns: Int, rows: Int) -> [UInt8] {
        let x0 = max(0, min(grid.width - 1, Int(region.minX * Double(grid.width))))
        let x1 = max(x0 + 1, min(grid.width, Int(region.maxX * Double(grid.width))))
        let y0 = max(0, min(grid.height - 1, Int(region.minY * Double(grid.height))))
        let y1 = max(y0 + 1, min(grid.height, Int(region.maxY * Double(grid.height))))
        var sig = [UInt8](repeating: 0, count: columns * rows)
        for r in 0..<rows {
            let by0 = y0 + (y1 - y0) * r / rows
            let by1 = max(by0 + 1, y0 + (y1 - y0) * (r + 1) / rows)
            for c in 0..<columns {
                let bx0 = x0 + (x1 - x0) * c / columns
                let bx1 = max(bx0 + 1, x0 + (x1 - x0) * (c + 1) / columns)
                var sum = 0
                var n = 0
                var y = by0
                while y < by1 {
                    var x = bx0
                    while x < bx1 {
                        sum += Int(grid[x, y])
                        n += 1
                        x += 1
                    }
                    y += 1
                }
                sig[r * columns + c] = UInt8(sum / max(n, 1))
            }
        }
        return sig
    }
}

/// Un tramo de la ruta ("4 min (1.2 km)" + dirección debajo).
public struct OfferCardLeg: Codable, Equatable, Sendable {
    public var text: String
    public var minutes: Int
    public var distance: Double
    public var unit: String
    public var km: Double
    public var address: String?
}

/// Línea de texto con el campo que le asignó el parser por zonas.
public struct OfferCardLine: Codable, Equatable, Sendable {
    public var text: String
    public var field: String
    public var confidence: Double
    /// Caja normalizada respecto a la tarjeta (nil si está fuera de la tarjeta).
    public var cardRect: OCRRect?
}

/// Resultado completo del OCR por zonas (equivalente Swift del JSON de ocr_oferta.py).
public struct OfferCardReading: Codable, Equatable, Sendable {
    public var cardRect: OCRRect
    public var method: String
    public var darkMode: Bool?
    public var serviceType: String?
    public var tags: [String] = []
    public var priceText: String?
    public var priceValue: Double?
    public var currency: String?
    public var ratePerKm: Double?
    public var ratePerHour: Double?
    public var rating: Double?
    public var ratingCount: Int?
    public var verified: Bool = false
    public var surgeIncludedText: String?
    public var surgeIncluded: Double?
    public var pickup: OfferCardLeg?
    public var trip: OfferCardLeg?
    public var button: String?
    public var captureTime: String?
    public var language: String = "es"
    public var otherChips: [String] = []
    public var confidence: [String: Double] = [:]
    public var lines: [OfferCardLine] = []

    /// Precio + recogida + viaje: suficiente para evaluar rentabilidad sin segunda pasada.
    public var isCompleteOffer: Bool { priceValue != nil && pickup != nil && trip != nil }

    /// Texto de la tarjeta en orden de lectura (excluye mapa y barra de estado).
    public var cardText: String {
        lines.filter { $0.cardRect != nil }.map(\.text).joined(separator: "\n")
    }

    /// Todas las líneas en orden de lectura.
    public var allText: [String] { lines.map(\.text) }
}
