import Foundation

/// OCR por ZONAS para la tarjeta de oferta de Uber Driver (diseño 2025-26), port 1:1 de `ocr_oferta.py`.
///
/// 1. Ubica la tarjeta (por color con `OfferCardLocator`; si no hay píxeles, por el texto).
/// 2. Normaliza cada caja a la tarjeta (0–1).
/// 3. Asigna campos por posición fija (encabezado, precio, tarifa/chips, ruta, botón) y confirma con regex ligeras.
///
/// Es una función pura: recibe cajas de texto (de Vision o de cualquier OCR) y devuelve un `OfferCardReading`.
public enum OfferCardParser {
    // MARK: Regex de validación (idénticas a la versión Python)

    static let rePrice = Rx(#"^(R\$|US\$|COP|\$)\s?\d[\d.,\s]*$"#)
    static let reRate = Rx(#"(R?\$)\s?([\d.,]+)\s*/\s*(km|mi|active\s*hr|hr|hora|h)\b"#, .caseInsensitive)
    static let reTimeDist = Rx(#"^(?:viagem de|viaje de)?\s*<?\s*(?:(\d+)\s*(?:h|hr|hrs|hora|horas)\s*)?(\d+)\s*(?:mins?|minutos?)\b[^()\d]*?(?:\(\s*|[·•\-]\s*)([\d.,]+)\s*(km|mi)\b"#, .caseInsensitive)
    static let reRating = Rx(#"^[\W]*?(\d[.,]\d{1,2})\s*(?:\(\s*([\d.,]+\s*[kK]?)\s*\))?"#)
    static let reVerified = Rx(#"verific|verified"#, .caseInsensitive)
    static let reSurge = Rx(#"\+\s*(R?\$)\s?([\d.,]+).*(inclu|incl)"#, .caseInsensitive)
    static let reClock = Rx(#"(\d{1,2})\s*[:.]\s*(\d{2})"#)
    static let reRouteNoise = Rx(#"wait time|espera|tiempo de espera|stops?\b|paradas?\b|from fast charger|cargador"#, .caseInsensitive)
    static let reSpanish = Rx(#"incluido|verificado|aceptar|interesa|exclusivo|contrato|\bkm\b"#, .caseInsensitive)
    static let reDigit = Rx(#"\d"#)

    /// Regla COP: "." o "," seguido de 3 dígitos = miles; seguido de 2 = decimales.
    /// "8.585" -> 8585 · "14.632" -> 14632 · "4.03" -> 4.03 · "32,96" -> 32.96 · "1,234.50" -> 1234.5
    public static func parseAmount(_ raw: String) -> Double? {
        let s = String(raw.filter { ("0"..."9").contains($0) || $0 == "." || $0 == "," })
        guard !s.isEmpty else { return nil }
        guard let lastSep = s.lastIndex(where: { $0 == "." || $0 == "," }) else { return Double(s) }
        let tail = String(s[s.index(after: lastSep)...])
        let intPart = String(s[..<lastSep].filter { $0 != "." && $0 != "," })
        if tail.count == 3 { return Double(intPart + tail) }
        if tail.isEmpty { return intPart.isEmpty ? nil : Double(intPart) }
        return Double("\(intPart.isEmpty ? "0" : intPart).\(tail)")
    }

    // MARK: Caja de trabajo (mutable, en píxeles de la imagen)

    final class WBox {
        var text: String
        var score: Double
        var x0: Double, y0: Double, x1: Double, y1: Double
        var field: String?
        var n: OCRRect = .full
        var inCard = false
        var h: Double { y1 - y0 }
        var cy: Double { (y0 + y1) / 2 }
        init(text: String, score: Double, x0: Double, y0: Double, x1: Double, y1: Double) {
            self.text = text
            self.score = score
            self.x0 = x0
            self.y0 = y0
            self.x1 = x1
            self.y1 = y1
        }
    }

    /// Une cajas que el detector partió dentro de una misma línea visual (p. ej. "33 mins" + "(14.5 mi)").
    static func mergeAdjacent(_ input: [WBox]) -> [WBox] {
        var boxes = input.sorted { ($0.y0, $0.x0) < ($1.y0, $1.x0) }
        var changed = true
        while changed {
            changed = false
            outer: for i in boxes.indices {
                for j in boxes.indices where i != j {
                    let a = boxes[i], b = boxes[j]
                    let ha = a.h, hb = b.h
                    if max(ha, hb) > 1.5 * min(ha, hb) { continue }
                    let overlap = min(a.y1, b.y1) - max(a.y0, b.y0)
                    let gap = b.x0 - a.x1
                    if overlap > 0.6 * min(ha, hb) && gap >= -0.5 * ha && gap < 0.9 * min(ha, hb) {
                        let lb = Double(b.text.count)
                        a.text = a.text + " " + b.text
                        let total = Double(a.text.count)
                        a.score = (a.score * total + b.score * lb) / (total + lb)
                        a.x0 = min(a.x0, b.x0); a.y0 = min(a.y0, b.y0)
                        a.x1 = max(a.x1, b.x1); a.y1 = max(a.y1, b.y1)
                        boxes.remove(at: j)
                        changed = true
                        break outer
                    }
                }
            }
        }
        return boxes
    }

    static func groupRows(_ items: [WBox]) -> [[WBox]] {
        let sorted = items.sorted { $0.cy < $1.cy }
        var rows: [[WBox]] = []
        for b in sorted {
            if var last = rows.last {
                let rcy = last.map(\.cy).reduce(0, +) / Double(last.count)
                let rh = last.map(\.h).reduce(0, +) / Double(last.count)
                if abs(b.cy - rcy) < 0.45 * max(rh, b.h) {
                    last.append(b)
                    rows[rows.count - 1] = last
                    continue
                }
            }
            rows.append([b])
        }
        return rows.map { $0.sorted { $0.x0 < $1.x0 } }
    }

    static func conf(_ boxes: [WBox], valid: Bool = true) -> Double {
        guard !boxes.isEmpty else { return 0 }
        let mean = boxes.map(\.score).reduce(0, +) / Double(boxes.count)
        return ((mean * (valid ? 1.0 : 0.5)) * 1000).rounded() / 1000
    }

    // MARK: Entrada principal

    /// - Parameters:
    ///   - boxes: líneas OCR con cajas normalizadas a la imagen completa (origen arriba-izquierda).
    ///   - imageWidth/imageHeight: tamaño en píxeles de la imagen (orientada) para conservar la proporción.
    ///   - luma: luminancia reducida del mismo frame; si es nil se usa el respaldo por texto.
    public static func read(
        boxes input: [OCRTextBox],
        imageWidth W: Double,
        imageHeight H: Double,
        luma: LumaGrid? = nil
    ) -> OfferCardReading? {
        let raw = input
            .map { ($0, $0.text.trimmingCharacters(in: .whitespacesAndNewlines)) }
            .filter { !$0.1.isEmpty }
            .map { WBox(text: $0.1, score: $0.0.confidence, x0: $0.0.rect.minX * W, y0: $0.0.rect.minY * H, x1: $0.0.rect.maxX * W, y1: $0.0.rect.maxY * H) }
        guard !raw.isEmpty, W > 0, H > 0 else { return nil }
        let boxes = mergeAdjacent(raw)
        let s = W / 828.0 // constantes en px calibradas a 828 px de ancho

        // --- 1. Tarjeta
        func priceSeed() -> WBox? {
            boxes.filter { $0.text.contains("$") && $0.y0 > 0.2 * H && reDigit.matches($0.text) }.max { $0.h < $1.h }
        }
        var cx0 = 0.0, cy0 = 0.0, cx1 = W - 1, cy1 = H - 1
        var method = "imagen_completa"
        var dark: Bool?
        var located = false
        if let seed = priceSeed() {
            if let luma {
                let pr = OCRRect(minX: seed.x0 / W, minY: seed.y0 / H, maxX: seed.x1 / W, maxY: seed.y1 / H)
                switch OfferCardLocator.locate(in: luma, priceRect: pr) {
                case .success(let loc):
                    cx0 = loc.rect.minX * W; cy0 = loc.rect.minY * H
                    cx1 = loc.rect.maxX * W; cy1 = loc.rect.maxY * H
                    dark = loc.darkMode
                    method = "procesamiento_imagen"
                    located = true
                case .failure(let f):
                    method = f.rawValue
                }
            } else {
                method = "sin_imagen"
            }
        } else {
            method = "sin_precio"
        }
        if !located { // respaldo: caja envolvente del texto desde el encabezado hasta el botón
            var yTop = 0.35 * H
            if let seed = priceSeed() { yTop = seed.y0 - 1.8 * seed.h }
            let low = boxes.filter { $0.y0 > yTop }
            if !low.isEmpty {
                cx0 = 0; cx1 = W - 1
                cy0 = (low.map(\.y0).min() ?? 0) - 20 * s
                cy1 = (low.map(\.y1).max() ?? H) + 20 * s
                method = "respaldo_texto(\(method))"
            } else {
                method = "imagen_completa"
            }
        }
        // Ampliar hacia abajo si hay líneas contiguas dentro del ancho de la tarjeta (tarjetas oscuras/JPEG).
        let heights = boxes.map(\.h).sorted()
        let mh = heights.isEmpty ? 20 * s : heights[heights.count / 2]
        let below = boxes
            .filter { $0.y0 > cy1 - mh && $0.x0 >= cx0 - 5 * s && $0.x1 <= cx1 + 5 * s }
            .sorted { $0.y0 < $1.y0 }
        var ext = cy1
        for b in below {
            if b.y0 - ext < 3.5 * mh {
                ext = max(ext, b.y1 + Double(Int(0.6 * mh)))
                let bc = (b.x0 + b.x1) / 2, ccx = (cx0 + cx1) / 2, ccw = cx1 - cx0
                let alone = !boxes.contains { $0 !== b && abs($0.cy - b.cy) < 0.5 * mh }
                if alone && abs(bc - ccx) < 0.12 * ccw && (b.x1 - b.x0) < 0.5 * ccw { break } // botón alcanzado
            } else {
                break
            }
        }
        if ext > cy1 {
            cy1 = min(H - 1, ext)
            method += "+extendida_por_texto"
        }
        let cw = cx1 - cx0, ch = cy1 - cy0
        func r4(_ v: Double) -> Double { (v * 10_000).rounded() / 10_000 }
        for b in boxes {
            b.n = OCRRect(minX: r4((b.x0 - cx0) / cw), minY: r4((b.y0 - cy0) / ch), maxX: r4((b.x1 - cx0) / cw), maxY: r4((b.y1 - cy0) / ch))
            let bx = (b.x0 + b.x1) / 2
            b.inCard = cx0 - 5 * s <= bx && bx <= cx1 + 5 * s && cy0 - 5 * s <= b.cy && b.cy <= cy1 + 5 * s
        }

        var R = OfferCardReading(
            cardRect: OCRRect(minX: cx0 / W, minY: cy0 / H, maxX: cx1 / W, maxY: cy1 / H),
            method: method,
            darkMode: dark
        )
        var C: [String: Double] = [:]

        // --- Barra de estado (fuera de tarjeta, 6 % superior, columna izquierda) -> hora
        for b in boxes.filter({ !$0.inCard && $0.y1 < 0.06 * H && $0.x0 < 0.35 * W }).sorted(by: { $0.x0 < $1.x0 }) {
            if let m = reClock.firstMatch(b.text), let hh = Int(m[1] ?? ""), let mmStr = m[2], let mm = Int(mmStr), hh <= 23, mm < 60 {
                R.captureTime = "\(hh):\(mmStr)"
                b.field = "hora_captura"
                C["hora_captura"] = conf([b])
                break
            }
        }

        var inside = boxes.filter(\.inCard)
        for b in inside where b.text.count <= 2 && !reDigit.matches(b.text) {
            if ["X", "x", "×"].contains(b.text) && b.n.minX > 0.75 && b.n.minY < 0.25 {
                b.field = "boton_cerrar"
            } else {
                b.field = "icono"
            }
        }
        inside = inside.filter { $0.field == nil }
        let rows = groupRows(inside)

        // --- PRECIO: fila con "$" de mayor altura de letra en la mitad superior de la tarjeta
        var priceRow: Int?
        var best = 0.0
        for (i, row) in rows.enumerated() {
            for b in row where b.text.contains("$") && b.n.minY < 0.6 && b.h > best && reDigit.matches(b.text) {
                best = b.h
                priceRow = i
            }
        }
        if let pi = priceRow, let pb = rows[pi].max(by: { $0.h < $1.h }) {
            pb.field = "precio"
            let txt = pb.text.replacingOccurrences(of: "\u{00A0}", with: " ")
            R.priceText = txt
            R.priceValue = parseAmount(txt)
            R.currency = txt.contains("R$") ? "BRL" : nil
            C["precio"] = conf([pb], valid: rePrice.matches(txt))
        }

        // --- ENCABEZADO (filas sobre el precio): tipo de servicio + etiquetas
        if let pi = priceRow {
            var hdr = rows[..<pi].flatMap { $0 }.filter { $0.field == nil && $0.n.minX < 0.85 }
            func r1(_ v: Double) -> Double { (v * 10).rounded(.toNearestOrEven) / 10 }
            hdr.sort { (r1($0.n.minY), $0.x0) < (r1($1.n.minY), $1.x0) }
            for (j, b) in hdr.enumerated() {
                if j == 0 {
                    R.serviceType = b.text
                    b.field = "tipo_servicio"
                    C["tipo_servicio"] = conf([b])
                } else {
                    R.tags.append(b.text)
                    b.field = "etiqueta"
                }
            }
            if hdr.count > 1 { C["etiquetas"] = conf(Array(hdr.dropFirst())) }
        }

        // --- RUTA: filas "N min (X km)"; la 1.ª es la recogida, la 2.ª el viaje
        let routeRows = rows.indices.filter { i in
            rows[i].contains { reTimeDist.matches($0.text) } && (priceRow == nil || i > priceRow!)
        }

        // --- BOTÓN: última fila de la tarjeta, centrada, en el tercio inferior
        var buttonRow: Int?
        for i in stride(from: rows.count - 1, through: 0, by: -1) {
            let row = rows[i].filter { $0.field == nil }
            if row.isEmpty { continue }
            let nx0 = row.map(\.n.minX).min()!, ny0 = row.map(\.n.minY).min()!, nx1 = row.map(\.n.maxX).max()!
            let cen = (nx0 + nx1) / 2
            if ny0 > 0.65 && cen > 0.3 && cen < 0.7 && !row.contains(where: { reTimeDist.matches($0.text) }) {
                buttonRow = i
            }
            break
        }
        if let bi = buttonRow {
            R.button = rows[bi].map(\.text).joined(separator: " ")
            rows[bi].forEach { $0.field = "boton" }
            C["boton"] = conf(rows[bi])
        }

        func leg(_ k: Int, _ label: String) -> OfferCardLeg? {
            guard k < routeRows.count else { return nil }
            let i = routeRows[k]
            guard let tb = rows[i].first(where: { reTimeDist.matches($0.text) }),
                  let m = reTimeDist.firstMatch(tb.text),
                  let minsStr = m[2], let mins0 = Int(minsStr),
                  let distStr = m[3], let dist = Double(distStr.replacingOccurrences(of: ",", with: ".")),
                  let unitRaw = m[4] else { return nil }
            let mins = (Int(m[1] ?? "") ?? 0) * 60 + mins0
            let unit = unitRaw.lowercased()
            tb.field = "\(label).tiempo_distancia"
            var addr: [WBox] = []
            let end = k + 1 < routeRows.count ? routeRows[k + 1] : (buttonRow ?? rows.count)
            var j = i + 1
            while j < min(end, i + 4) {
                for b in rows[j] where b.field == nil {
                    let aligned = abs(b.n.minX - tb.n.minX) < 0.04
                    if !aligned || reRouteNoise.matches(b.text) || addr.count >= 3 { continue }
                    let prev = addr.last ?? tb
                    if b.y0 - prev.y1 > 1.2 * tb.h { continue }
                    addr.append(b)
                    b.field = "\(label).direccion"
                }
                j += 1
            }
            let km = ((dist * (unit == "mi" ? 1.609344 : 1)) * 100).rounded() / 100
            C[label] = conf([tb] + addr, valid: !addr.isEmpty)
            return OfferCardLeg(
                text: tb.text,
                minutes: mins,
                distance: dist,
                unit: unit,
                km: km,
                address: addr.isEmpty ? nil : addr.map(\.text).joined(separator: " ")
            )
        }
        R.pickup = leg(0, "recogida")
        R.trip = leg(1, "viaje")

        // --- TARIFA y CHIPS: entre el precio y la ruta
        let midEnd = routeRows.first ?? (buttonRow ?? rows.count)
        let midStart = priceRow.map { $0 + 1 } ?? 0
        if midStart < midEnd {
            for i in midStart..<midEnd {
                for b in rows[i] where b.field == nil {
                    let t = b.text
                    if R.ratePerKm == nil && R.ratePerHour == nil, let m = reRate.firstMatch(t), let unitRaw = m[3] {
                        let unit = unitRaw.lowercased()
                        let value = parseAmount(m[2] ?? "")
                        if unit == "km" { R.ratePerKm = value } else if unit != "mi" { R.ratePerHour = value }
                        b.field = "tarifa"
                        C["tarifa"] = conf([b])
                        continue
                    }
                    if let m = reSurge.firstMatch(t) {
                        R.surgeIncludedText = t
                        R.surgeIncluded = parseAmount(m[2] ?? "")
                        b.field = "recargo_incluido"
                        C["recargo_incluido"] = conf([b])
                        continue
                    }
                    if reVerified.matches(t) {
                        R.verified = true
                        b.field = "verificado"
                        C["verificado"] = conf([b])
                        continue
                    }
                    if R.rating == nil, let m = reRating.firstMatch(t),
                       let v = Double((m[1] ?? "").replacingOccurrences(of: ",", with: ".")), v >= 1, v <= 5 {
                        R.rating = v
                        if let g0 = m[2] {
                            let g = g0.trimmingCharacters(in: .whitespaces)
                            if let last = g.last, last == "k" || last == "K" {
                                let num = Double(g.dropLast().trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")) ?? 0
                                R.ratingCount = Int(num * 1000)
                            } else {
                                R.ratingCount = Int(g.filter { $0 != "." && $0 != "," })
                            }
                        }
                        b.field = "calificacion"
                        C["calificacion"] = conf([b])
                        continue
                    }
                    R.otherChips.append(t)
                    b.field = "chip_otro"
                }
            }
        }
        // Chips después de la ruta ("Viaje largo", "Tiempo de espera", ...)
        let tailStart = routeRows.first ?? midEnd
        if tailStart < rows.count {
            for row in rows[tailStart...] {
                for b in row where b.field == nil {
                    R.otherChips.append(b.text)
                    b.field = "chip_otro"
                }
            }
        }

        // Moneda / idioma por contexto
        let allInside = boxes.filter(\.inCard).map(\.text).joined(separator: " ")
        let spanish = reSpanish.matches(allInside)
        if R.priceText != nil && R.currency == nil {
            R.currency = spanish && (R.priceValue ?? 0) >= 500 ? "COP" : (!spanish ? "USD" : "desconocida")
        }
        R.language = spanish ? "es" : "en"
        R.confidence = C

        // Texto completo en orden de lectura
        R.lines = groupRows(boxes).flatMap { $0 }.map { b in
            OfferCardLine(
                text: b.text,
                field: b.field ?? (b.inCard ? "sin_asignar" : "mapa_o_fuera_de_tarjeta"),
                confidence: (b.score * 1000).rounded() / 1000,
                cardRect: b.inCard ? b.n : nil
            )
        }
        return R
    }
}

// MARK: - Conversión al modelo de la app

extension OfferCardReading {
    /// Convierte la lectura por zonas en el `RideOffer` que ya consume `ProfitCalculator`.
    /// Mismas reglas que `OfferParser.parse(lines:)`: tarifa COP 3.500–250.000 y al menos un tramo.
    public func rideOffer(now: Date = Date()) -> RideOffer? {
        guard let fare = priceValue, fare >= 3500, fare <= 250_000 else { return nil }
        guard pickup != nil || trip != nil else { return nil }
        let text = cardText.isEmpty ? allText.joined(separator: "\n") : cardText
        let lower = text.lowercased()
        // Un solo tramo leído: se trata como viaje (misma convención que el parser por líneas).
        let tripLeg = trip ?? pickup!
        let pickupLeg = trip == nil ? nil : pickup
        let platform = OfferParser.detectPlatform(lowerText: lower)
        return RideOffer(
            platform: platform == .unknown ? .uber : platform,
            grossFare: fare,
            pickupKm: pickupLeg?.km ?? 0.8,
            tripKm: tripLeg.km,
            pickupMinutes: pickupLeg.map { Double($0.minutes) } ?? 3,
            tripMinutes: Double(tripLeg.minutes),
            pickupAddress: pickupLeg?.address ?? "",
            dropoffAddress: tripLeg.address ?? "",
            rawText: text,
            detectedAt: now
        )
    }
}

public struct OfferRecognition: Sendable {
    public var offer: RideOffer?
    public var reading: OfferCardReading?
    /// "zonas" si salió del parser por posición, "lineas" si se usó el parser por líneas de respaldo.
    public var source: String
}

extension OfferParser {
    /// Punto de entrada del OCR en tiempo real: zonas primero, parser por líneas como respaldo.
    public static func recognize(
        boxes: [OCRTextBox],
        imageWidth: Double,
        imageHeight: Double,
        luma: LumaGrid? = nil,
        now: Date = Date()
    ) -> OfferRecognition {
        let reading = OfferCardParser.read(boxes: boxes, imageWidth: imageWidth, imageHeight: imageHeight, luma: luma)
        let allLines = reading?.allText ?? boxes.map(\.text)
        let lower = allLines.joined(separator: "\n").lowercased()
        // Nunca leer notificaciones propias ni pantallas de RutaRentable/billeteras (evita bucles).
        if isSelfOrNonOfferText(lower) {
            return OfferRecognition(offer: nil, reading: reading, source: "descartado")
        }
        if let reading, let offer = reading.rideOffer(now: now) {
            return OfferRecognition(offer: offer, reading: reading, source: "zonas")
        }
        let lines = (reading?.cardText.isEmpty == false) ? reading!.cardText.components(separatedBy: "\n") : allLines
        return OfferRecognition(offer: parse(lines: lines, now: now), reading: reading, source: "lineas")
    }
}

// MARK: - Regex mínima compatible con Linux/iOS

struct Rx: @unchecked Sendable {
    let re: NSRegularExpression

    init(_ pattern: String, _ options: NSRegularExpression.Options = []) {
        // Patrones constantes: un fallo aquí es un bug de programación detectado por los tests.
        re = try! NSRegularExpression(pattern: pattern, options: options)
    }

    func matches(_ s: String) -> Bool {
        re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    /// Grupos de la primera coincidencia (índice 0 = coincidencia completa).
    func firstMatch(_ s: String) -> [String?]? {
        guard let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { i in
            Range(m.range(at: i), in: s).map { String(s[$0]) }
        }
    }
}
