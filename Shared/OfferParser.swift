import Foundation

/// Extrae tarifa, distancia, tiempo, plataforma y direcciones SOLO desde tarjetas reales de oferta
/// de Uber Driver (Aceptar / Me interesa / Moto / UberX), DiDi Conductor e inDrive (Colombia/LATAM).
public enum OfferParser {
    /// Textos propios de RutaRentable, sus notificaciones o resúmenes de ganancias (bloquea falsos positivos y bucles).
    private static let selfOrNonOfferSignals = [
        "rutarentable",
        "neto/km",
        "neto / km",
        "neto/hora",
        "neto / hora",
        "netos",
        "recogida muy lejos",
        "pierdes dinero",
        "ganancia neta",
        "simulador",
        "probar push",
        "paso 1",
        "paso 2",
        "paso 3",
        "mapa y 210",
        "mostrar menos",
        "ganancias de hoy",
        "saldo actual",
        "billetera",
        "resumen semanal"
    ]

    /// Señales reales que aparecen en tarjetas entrantes de Uber Driver, DiDi Conductor o inDrive.
    private static let offerCardSignals = [
        "me interesa",
        "aceptar",
        "accept",
        "exclusivo",
        "exclusive",
        "/km est",
        "incluido",
        "verificado",
        "uberx",
        "uber moto",
        "uber flash",
        "moto",
        "comfort",
        "flash",
        "radar de viajes",
        "trip radar",
        "didi express",
        "didi moto",
        "didi entrega",
        "didi",
        "pon tu precio",
        "indrive",
        "ofrecer tarifa",
        "ofrecer",
        "aceptar por",
        "toca para aceptar",
        "solicitud de viaje",
        "viaje de ",
        "de distancia",
        "recogida",
        "recojo"
    ]

    /// true si el texto (en minúsculas) es de RutaRentable, una notificación propia o una pantalla que no es oferta.
    static func isSelfOrNonOfferText(_ lower: String) -> Bool {
        selfOrNonOfferSignals.contains(where: { lower.contains($0) })
    }

    public static func parse(lines: [String], now: Date = Date()) -> RideOffer? {
        let cleaned = lines
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard cleaned.count >= 3 else { return nil }

        let fullText = cleaned.joined(separator: "\n")
        let lower = fullText.lowercased()

        // 1. Nunca leer notificaciones propias ni pantallas de RutaRentable o billeteras.
        if isSelfOrNonOfferText(lower) {
            return nil
        }

        // 2. Exigir al menos una señal inequívoca de tarjeta real de oferta de conducción.
        guard offerCardSignals.contains(where: { lower.contains($0) }) else {
            return nil
        }

        // 3. Extraer tarifa real ignorando montos con "/km", "/h" o bonos "+$ 400".
        guard let fare = extractFare(from: fullText), fare >= 3500, fare <= 250_000 else {
            return nil
        }

        let distances = extractDistancesKm(from: fullText)
        let durations = extractDurationsMinutes(from: fullText)

        // Exigimos al menos una distancia o duración real en la tarjeta.
        guard !distances.isEmpty || !durations.isEmpty else {
            return nil
        }

        let platform = detectPlatform(lowerText: lower)
        let pickupKm: Double
        let tripKm: Double
        if distances.count >= 2 {
            pickupKm = distances[0]
            tripKm = distances[1]
        } else if let onlyKm = distances.first {
            pickupKm = 0.8
            tripKm = onlyKm
        } else {
            pickupKm = 0.8
            tripKm = max((durations.last ?? 10) * 0.45, 1.0)
        }

        let pickupMin: Double
        let tripMin: Double
        if durations.count >= 2 {
            pickupMin = durations[0]
            tripMin = durations[1]
        } else if let onlyMin = durations.first {
            pickupMin = 3
            tripMin = onlyMin
        } else {
            pickupMin = max(pickupKm * 2.5, 2)
            tripMin = max(tripKm * 2.5, 4)
        }

        let addresses = extractAddresses(from: cleaned)
        let pickupAddress = addresses.first ?? ""
        let dropoffAddress = addresses.count > 1 ? addresses[1] : (addresses.first ?? "")

        return RideOffer(
            platform: platform,
            grossFare: fare,
            pickupKm: pickupKm,
            tripKm: tripKm,
            pickupMinutes: pickupMin,
            tripMinutes: tripMin,
            pickupAddress: pickupAddress,
            dropoffAddress: dropoffAddress,
            rawText: fullText,
            detectedAt: now
        )
    }

    static func detectPlatform(lowerText: String) -> RidePlatform {
        if lowerText.contains("indrive") || lowerText.contains("ofrecer tarifa") || lowerText.contains("aceptar por") {
            return .indrive
        }
        if lowerText.contains("didi") || lowerText.contains("pon tu precio") {
            return .didi
        }
        if lowerText.contains("uber") || lowerText.contains("me interesa") || lowerText.contains("/km est")
            || lowerText.contains("verificado") || lowerText.contains("exclusivo") || lowerText.contains("exclusive")
            || lowerText.contains("comfort") || lowerText.contains("radar de viajes") || lowerText.contains("trip radar")
            || lowerText.contains("moto") || lowerText.contains("viaje de ") || lowerText.contains("de distancia") {
            return .uber
        }
        return .unknown
    }

    /// Soporta formatos colombianos: "$ 8.585", "$ 18.500", "COP 14.200", "$12,500".
    /// Ignora números con `/km`, `/h` (ej. "$885/km est.") y bonos "+$ 400 incluido".
    public static func extractFare(from text: String) -> Double? {
        let pattern = #"(?<!\+)(?:COP|\$)\s*([0-9]{1,3}(?:[.,][0-9]{3})+|[0-9]{4,6})(?:[.,][0-9]{2})?(?!\s*(?:/\s*(?:km|h|hr|hora)\b|km\b|min\b))"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let range = NSRange(text.startIndex..., in: text)
        let matches = regex.matches(in: text, range: range)
        var candidates: [Double] = []
        for match in matches {
            guard let valueRange = Range(match.range(at: 1), in: text) else { continue }
            let digitsOnly = text[valueRange].replacingOccurrences(of: "[.,]", with: "", options: .regularExpression)
            if let value = Double(digitsOnly), value >= 3000, value <= 300_000 {
                candidates.append(value)
            }
        }
        return candidates.max()
    }

    /// Extrae distancias en km (convirtiendo metros como "650 m" a 0.65 km).
    public static func extractDistancesKm(from text: String) -> [Double] {
        let pattern = #"(?<!/)\b([0-9]+(?:[.,][0-9]+)?)\s*(km|m)\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return []
        }
        let range = NSRange(text.startIndex..., in: text)
        var results: [Double] = []
        for match in regex.matches(in: text, range: range) {
            guard
                let numRange = Range(match.range(at: 1), in: text),
                let unitRange = Range(match.range(at: 2), in: text)
            else { continue }
            let normalizedNum = text[numRange].replacingOccurrences(of: ",", with: ".")
            guard let raw = Double(normalizedNum) else { continue }
            let unit = text[unitRange].lowercased()
            let km = unit == "m" ? raw / 1000.0 : raw
            if km > 0.05 && km < 80 {
                results.append(km)
            }
        }
        return results
    }

    /// Extrae duraciones en minutos ("4 min", "22 min", "18 mins").
    public static func extractDurationsMinutes(from text: String) -> [Double] {
        let pattern = #"([0-9]{1,3})\s*(?:min|mins|minutos?)\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return []
        }
        let range = NSRange(text.startIndex..., in: text)
        var results: [Double] = []
        for match in regex.matches(in: text, range: range) {
            guard let numRange = Range(match.range(at: 1), in: text),
                  let mins = Double(text[numRange]),
                  mins >= 1 && mins <= 180
            else { continue }
            results.append(mins)
        }
        return results
    }

    /// Extrae recogida y destino; primero busca las líneas justo debajo de cada "X min (Y km)" (layout exacto de Uber/DiDi).
    private static func extractAddresses(from lines: [String]) -> [String] {
        let ignoreExact: Set<String> = [
            "aceptar", "accept", "me interesa", "rechazar", "ofrecer", "exclusivo", "exclusive",
            "efectivo", "tarjeta", "uberx", "uber moto", "moto", "didi", "didi express",
            "comfort", "flash", "verificado", "radar de viajes", "trip radar"
        ]

        func isTimingLine(_ line: String) -> Bool {
            let low = line.lowercased()
            return (low.contains("min") && low.contains("km")) || low.range(of: #"\b\d+\s*min\b"#, options: .regularExpression) != nil
        }

        func isMetaOrButton(_ line: String) -> Bool {
            let low = line.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            if ignoreExact.contains(low) { return true }
            if low.contains("/km") || low.contains("incluido") || low.contains("verificado") { return true }
            if low.hasPrefix("$") || low.hasPrefix("+$") || low.hasPrefix("cop") { return true }
            return false
        }

        // Estrategia 1 (precisión máxima para Uber / DiDi): recoger líneas entre cada bloque de tiempo/km.
        var groupedAfterTiming: [String] = []
        var i = 0
        while i < lines.count {
            if isTimingLine(lines[i]) {
                var parts: [String] = []
                var j = i + 1
                while j < lines.count && !isTimingLine(lines[j]) && !isMetaOrButton(lines[j]) && parts.count < 2 {
                    parts.append(lines[j])
                    j += 1
                }
                if !parts.isEmpty {
                    groupedAfterTiming.append(parts.joined(separator: " "))
                }
                i = j
            } else {
                i += 1
            }
        }
        if groupedAfterTiming.count >= 2 {
            return [groupedAfterTiming[0], groupedAfterTiming[1]]
        }

        // Estrategia 2 (respaldo por palabras clave de dirección).
        let addressHints = [
            "cl ", "cl.", "calle", "cra", "kr", "carrera", "av", "avenida", "tv", "transversal",
            "dg", "dg.", "diagonal", "variante", "barrio", "centro", "bocagrande", "manga", "crespo",
            "laguito", "castillo", "popa", "torices", "pozon", "bazurto", "olaya", "boquilla", "marbella",
            "cabrero", "aeropuerto", "terminal", "plaza", "mall", "hotel", "mamonal", "tacarigua", "cartagena", ","
        ]

        var scored: [String] = []
        for line in lines {
            let low = line.lowercased()
            if line.count < 5 || isMetaOrButton(line) || isTimingLine(line) { continue }
            if addressHints.contains(where: { low.contains($0) }) {
                scored.append(line)
            }
        }

        if scored.count >= 2 { return [scored[0], scored[1]] }
        if !groupedAfterTiming.isEmpty { return groupedAfterTiming }
        if scored.count == 1 { return [scored[0]] }

        let fallback = lines.filter { line in
            line.rangeOfCharacter(from: .letters) != nil && line.count >= 8 && !isMetaOrButton(line) && !isTimingLine(line)
        }
        return Array(fallback.prefix(2))
    }
}
