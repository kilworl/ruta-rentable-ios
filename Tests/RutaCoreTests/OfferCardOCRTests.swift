import Foundation
import XCTest
@testable import RutaCore

/// Pruebas del OCR por zonas con las cajas reales (PaddleOCR) y la luminancia reducida de las capturas
/// co1/co2 de Cartagena. Los valores esperados son los mismos 17 campos que valida la versión Python.
final class OfferCardOCRTests: XCTestCase {
    struct Fixture: Decodable {
        let imageWidth: Double
        let imageHeight: Double
        let lumaWidth: Int
        let lumaHeight: Int
        let pythonCardRect: OCRRect
        let boxes: [OCRTextBox]
    }

    struct Expected: Decodable {
        let tipo_servicio: String
        let etiquetas: [String]
        let precio_texto: String
        let precio_valor: Double
        let precio_por_km: Double
        let calificacion: Double
        let num_viajes_resenas: Int
        let verificado: Bool
        let recargo_incluido: String?
        let recogida_min: Int
        let recogida_km: Double
        let recogida_dir: String
        let viaje_min: Int
        let viaje_km: Double
        let viaje_dir: String
        let boton: String
        let hora_captura: String
    }

    private func fixtureURL(_ name: String) throws -> URL {
        let url = Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures")
        return try XCTUnwrap(url, "Falta fixture \(name)")
    }

    private func load(_ name: String) throws -> (Fixture, LumaGrid, Expected) {
        let fx = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: fixtureURL("\(name)_boxes.json")))
        let raw = try Data(contentsOf: fixtureURL("\(name)_luma270.gray"))
        XCTAssertEqual(raw.count, fx.lumaWidth * fx.lumaHeight)
        let grid = LumaGrid(width: fx.lumaWidth, height: fx.lumaHeight, pixels: [UInt8](raw))
        let all = try JSONDecoder().decode([String: Expected].self, from: Data(contentsOf: fixtureURL("expected_co.json")))
        return (fx, grid, try XCTUnwrap(all["\(name).png"]))
    }

    private func assertAllFields(_ r: OfferCardReading, _ e: Expected, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(r.serviceType, e.tipo_servicio, file: file, line: line)
        XCTAssertEqual(r.tags, e.etiquetas, file: file, line: line)
        XCTAssertEqual(r.priceText, e.precio_texto, file: file, line: line)
        XCTAssertEqual(r.priceValue, e.precio_valor, file: file, line: line)
        XCTAssertEqual(r.ratePerKm, e.precio_por_km, file: file, line: line)
        XCTAssertEqual(r.rating, e.calificacion, file: file, line: line)
        XCTAssertEqual(r.ratingCount, e.num_viajes_resenas, file: file, line: line)
        XCTAssertEqual(r.verified, e.verificado, file: file, line: line)
        XCTAssertEqual(r.surgeIncludedText, e.recargo_incluido, file: file, line: line)
        XCTAssertEqual(r.pickup?.minutes, e.recogida_min, file: file, line: line)
        XCTAssertEqual(r.pickup?.km, e.recogida_km, file: file, line: line)
        XCTAssertEqual(r.pickup?.address, e.recogida_dir, file: file, line: line)
        XCTAssertEqual(r.trip?.minutes, e.viaje_min, file: file, line: line)
        XCTAssertEqual(r.trip?.km, e.viaje_km, file: file, line: line)
        XCTAssertEqual(r.trip?.address, e.viaje_dir, file: file, line: line)
        XCTAssertEqual(r.button, e.boton, file: file, line: line)
        XCTAssertEqual(r.captureTime, e.hora_captura, file: file, line: line)
        XCTAssertEqual(r.currency, "COP", file: file, line: line)
        XCTAssertTrue(r.isCompleteOffer, file: file, line: line)
    }

    func testZoneParserCo1WithColourCardLocation() throws {
        let (fx, grid, expected) = try load("co1")
        let r = try XCTUnwrap(OfferCardParser.read(boxes: fx.boxes, imageWidth: fx.imageWidth, imageHeight: fx.imageHeight, luma: grid))
        XCTAssertEqual(r.method, "procesamiento_imagen")
        XCTAssertEqual(r.darkMode, false)
        XCTAssertEqual(r.cardRect.minX, fx.pythonCardRect.minX, accuracy: 0.015)
        XCTAssertEqual(r.cardRect.minY, fx.pythonCardRect.minY, accuracy: 0.015)
        XCTAssertEqual(r.cardRect.maxX, fx.pythonCardRect.maxX, accuracy: 0.015)
        XCTAssertEqual(r.cardRect.maxY, fx.pythonCardRect.maxY, accuracy: 0.015)
        assertAllFields(r, expected)
    }

    func testZoneParserCo2WithColourCardLocation() throws {
        let (fx, grid, expected) = try load("co2")
        let r = try XCTUnwrap(OfferCardParser.read(boxes: fx.boxes, imageWidth: fx.imageWidth, imageHeight: fx.imageHeight, luma: grid))
        XCTAssertEqual(r.method, "procesamiento_imagen")
        XCTAssertEqual(r.cardRect.minY, fx.pythonCardRect.minY, accuracy: 0.015)
        XCTAssertEqual(r.cardRect.maxY, fx.pythonCardRect.maxY, accuracy: 0.015)
        assertAllFields(r, expected)
    }

    /// Sin píxeles (p. ej. frame rotado) el respaldo por texto debe seguir sacando lo esencial.
    func testZoneParserTextFallbackWithoutPixels() throws {
        for name in ["co1", "co2"] {
            let (fx, _, e) = try load(name)
            let r = try XCTUnwrap(OfferCardParser.read(boxes: fx.boxes, imageWidth: fx.imageWidth, imageHeight: fx.imageHeight, luma: nil))
            XCTAssertTrue(r.method.hasPrefix("respaldo_texto"), r.method)
            XCTAssertEqual(r.priceValue, e.precio_valor)
            XCTAssertEqual(r.pickup?.km, e.recogida_km)
            XCTAssertEqual(r.trip?.km, e.viaje_km)
            XCTAssertEqual(r.pickup?.address, e.recogida_dir)
            XCTAssertEqual(r.trip?.address, e.viaje_dir)
            XCTAssertEqual(r.ratePerKm, e.precio_por_km)
        }
    }

    /// Solo las cajas de la región que lee Vision (40 %–98 % inferior), como en el iPhone.
    func testRecognizeBuildsRideOfferFromRoiBoxes() throws {
        let (fx, grid, _) = try load("co1")
        let roiBoxes = fx.boxes.filter { $0.rect.minY >= 0.40 && $0.rect.maxY <= 0.98 }
        let rec = OfferParser.recognize(boxes: roiBoxes, imageWidth: fx.imageWidth, imageHeight: fx.imageHeight, luma: grid)
        XCTAssertEqual(rec.source, "zonas")
        let offer = try XCTUnwrap(rec.offer)
        XCTAssertEqual(offer.platform, .uber)
        XCTAssertEqual(offer.grossFare, 8585)
        XCTAssertEqual(offer.pickupKm, 1.2, accuracy: 0.001)
        XCTAssertEqual(offer.tripKm, 8.5, accuracy: 0.001)
        XCTAssertEqual(offer.pickupMinutes, 4)
        XCTAssertEqual(offer.tripMinutes, 22)
        XCTAssertEqual(offer.pickupAddress, "Variante Mamonal Gambote, Zona Industrial")
        XCTAssertEqual(offer.dropoffAddress, "Dg. 62, Tacarigua")
        XCTAssertEqual(BarrioCatalog.shared.matchBarrio(in: offer.pickupAddress)?.id, "mamonal")
        XCTAssertEqual(BarrioCatalog.shared.matchBarrio(in: offer.dropoffAddress)?.id, "tacarigua")
    }

    /// Vision suele partir "4 min" y "(1.2 km)" en dos observaciones: mergeAdjacent debe unirlas.
    func testMergesSplitVisionLines() throws {
        let (fx, grid, _) = try load("co2")
        var boxes: [OCRTextBox] = []
        for b in fx.boxes {
            if b.text == "28 min (15.0 km)" {
                let w = b.rect.width
                boxes.append(OCRTextBox(text: "28 min", confidence: 1, rect: OCRRect(minX: b.rect.minX, minY: b.rect.minY, maxX: b.rect.minX + w * 0.38, maxY: b.rect.maxY)))
                boxes.append(OCRTextBox(text: "(15.0 km)", confidence: 1, rect: OCRRect(minX: b.rect.minX + w * 0.42, minY: b.rect.minY, maxX: b.rect.maxX, maxY: b.rect.maxY)))
            } else {
                boxes.append(b)
            }
        }
        let r = try XCTUnwrap(OfferCardParser.read(boxes: boxes, imageWidth: fx.imageWidth, imageHeight: fx.imageHeight, luma: grid))
        XCTAssertEqual(r.trip?.minutes, 28)
        XCTAssertEqual(r.trip?.km, 15)
        XCTAssertEqual(r.trip?.address, "Cra. 108 39, Pradera")
    }

    func testParseAmountColombianRules() {
        XCTAssertEqual(OfferCardParser.parseAmount("$ 8.585"), 8585)
        XCTAssertEqual(OfferCardParser.parseAmount("$ 14.632"), 14632)
        XCTAssertEqual(OfferCardParser.parseAmount("COP 125.000"), 125000)
        XCTAssertEqual(OfferCardParser.parseAmount("$12,500"), 12500)
        XCTAssertEqual(OfferCardParser.parseAmount("4.03"), 4.03)
        XCTAssertEqual(OfferCardParser.parseAmount("32,96"), 32.96)
        XCTAssertEqual(OfferCardParser.parseAmount("1,234.50"), 1234.5)
        XCTAssertNil(OfferCardParser.parseAmount("Moto"))
    }

    func testIgnoresOwnNotificationBoxes() {
        let boxes = [
            OCRTextBox(text: "🟢 ACEPTA · Uber · $ 9.000 netos", confidence: 1, rect: OCRRect(minX: 0.05, minY: 0.50, maxX: 0.9, maxY: 0.53)),
            OCRTextBox(text: "$ 16.500", confidence: 1, rect: OCRRect(minX: 0.05, minY: 0.56, maxX: 0.4, maxY: 0.61)),
            OCRTextBox(text: "4 min (1.1 km)", confidence: 1, rect: OCRRect(minX: 0.1, minY: 0.65, maxX: 0.4, maxY: 0.67)),
            OCRTextBox(text: "Bocagrande", confidence: 1, rect: OCRRect(minX: 0.1, minY: 0.675, maxX: 0.4, maxY: 0.695))
        ]
        let rec = OfferParser.recognize(boxes: boxes, imageWidth: 828, imageHeight: 1792)
        XCTAssertNil(rec.offer)
    }

    func testLumaDownsampleAndChangeDetector() {
        // Frame sintético 828x1792: fondo gris, "tarjeta" blanca abajo.
        let w = 828, h = 1792
        var frame = [UInt8](repeating: 90, count: w * h)
        for y in 900..<1680 { for x in 40..<790 { frame[y * w + x] = 255 } }
        let grid = frame.withUnsafeBytes { LumaGrid.downsample(base: $0.baseAddress!, width: w, height: h, bytesPerRow: w, format: .luma8)! }
        XCTAssertEqual(grid.width, 270)
        XCTAssertEqual(grid.height, 584)
        XCTAssertEqual(grid[135, 400], 255)
        XCTAssertEqual(grid[5, 100], 90)

        var detector = FrameChangeDetector()
        let roi = OCRRect(minX: 0, minY: 0.40, maxX: 1, maxY: 0.98)
        XCTAssertTrue(detector.update(grid: grid, region: roi), "primer frame siempre cuenta como cambio")
        XCTAssertFalse(detector.update(grid: grid, region: roi), "mismo frame -> se omite Vision")

        // Cambia el "precio": un bloque de texto oscuro dentro de la tarjeta.
        var changed = grid
        for y in 330..<345 { for x in 20..<90 { changed.pixels[y * changed.width + x] = 20 } }
        XCTAssertTrue(detector.update(grid: changed, region: roi))
        XCTAssertFalse(detector.update(grid: changed, region: roi))

        // BGRA -> luma
        let bgra: [UInt8] = [255, 255, 255, 255, 0, 0, 0, 255]
        let g2 = bgra.withUnsafeBytes { LumaGrid.downsample(base: $0.baseAddress!, width: 2, height: 1, bytesPerRow: 8, format: .bgra8)! }
        XCTAssertEqual(g2.pixels, [255, 0])
    }

    /// Mide el coste del parser + localización (lo que corre después de Vision en cada frame).
    func testParserIsFast() throws {
        let (fx, grid, _) = try load("co1")
        let start = Date()
        for _ in 0..<50 {
            _ = OfferParser.recognize(boxes: fx.boxes, imageWidth: fx.imageWidth, imageHeight: fx.imageHeight, luma: grid)
        }
        let perFrameMs = Date().timeIntervalSince(start) * 1000 / 50
        print("OfferCardParser + OfferCardLocator: \(String(format: "%.2f", perFrameMs)) ms/frame")
        // Límite holgado: en Debug (CI macOS sin optimizar) es mucho más lento que en Release (~1 ms).
        XCTAssertLessThan(perFrameMs, 400)
    }
}
