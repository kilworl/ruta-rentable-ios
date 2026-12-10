import Foundation

/// Extrae tarifa, distancia, tiempo, plataforma y direcciones SOLO desde tarjetas reales de oferta
/// de Uber Driver, DiDi Conductor e inDrive (Colombia/LATAM). Bloquea falsos positivos y notificaciones propias.
public enum OfferParser {
    /// Textos que indican que estamos leyendo la propia app RutaRentable, sus notificaciones o resúmenes de ganancias.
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

    /// Señales que SÍ aparecen en una tarjeta real de solicitud entrante de Uber, DiDi o inDrive.
    private static let offerCardSignals = [
        "aceptar",
        "accept",
        "exclusivo",
        "exclusive",
        "uberx",
        "uber moto",
        "uber flash",
        "comfort",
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

    public static func parse(lines: [String], now: Date = Date()) -> RideOffer? {
        let cleaned = lines
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard cleaned.count >= 3 else { return nil }

        let fullText = cleaned.joined(separator: "\n")
        let lower = fullText.lowercased()

        // 1. Nunca leer notificaciones propias ni pantallas de RutaRentable o billeteras.
        if selfOrNonOfferSignals.contains(where: { lower.contains($0) }) {
            return nil
        }

        // 2. Exigir al menos una señal inequívoca de tarjeta real de oferta de conducción.
        guard offerCardSignals.contains(where: { lower.contains($0) }) else {
            return nil
        }

        // 3. Extraer tarifa real ignorando montos con "/km" o "/h".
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

    private static func detectPlatform(lowerText: String) -> RidePlatform {
        if lowerText.contains("indrive") || lowerText.contains("ofrecer tarifa") || lowerText.contains("aceptar por") {
            return .indrive
        }
        if lowerText.contains("didi") || lowerText.contains("pon tu precio") {
            return .didi
        }
        if lowerText.contains("uber") || lowerText.contains("exclusivo") || lowerText.contains("exclusive")
            || lowerText.contains("comfort") || lowerText.contains("radar de viajes") || lowerText.contains("trip radar")
            || lowerText.contains("viaje de ") || lowerText.contains("de distancia") {
            return .uber
        }
        return .unknown
    }

    /// Soporta formatos colombianos: "$ 18.500", "COP 14.200", "$12,500", "COP 12.500,00".
    /// Ignora números seguidos de `/km`, `/h`, `km` o `min`.
    public static func extractFare(from text: String) -> Double? {
        let pattern = #"(?:COP|\$)\s*([0-9]{1,3}(?:[.,][0-9]{3})+|[0-9]{4,6})(?:[.,][0-9]{2})?(?!\s*(?:/\s*(?:km|h|hr|hora)\b|km\b|min\b))"#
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

    /// Extrae duraciones en minutos ("5 min", "18 mins", "12 minutos").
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

    /// Selecciona las líneas más probables de dirección (recogida y destino).
    private static func extractAddresses(from lines: [String]) -> [String] {
        let addressHints = [
            "cl ", "cl.", "calle", "cra", "kr", "carrera", "av", "avenida", "tv", "transversal",
            "dg", "diagonal", "barrio", "centro", "bocagrande", "manga", "crespo", "laguito",
            "castillo", "popa", "torices", "pozon", "bazurto", "olaya", "boquilla", "marbella",
            "cabrero", "aeropuerto", "terminal", "plaza", "mall", "hotel", "cartagena", "medellin",
            "bogota", "barranquilla", "cali", ","
        ]
        let ignoreHints = [
            "aceptar", "accept", "rechazar", "ofrecer", "exclusivo", "exclusive",
            "efectivo", "tarjeta", "uberx", "uber moto", "didi", "didi express", "comfort", "radar de viajes"
        ]

        var scored: [(index: Int, line: String)] = []
        for (idx, line) in lines.enumerated() {
            let low = line.lowercased()
            if line.count < 5 { continue }
            if ignoreHints.contains(where: { low == $0 }) { continue }
            if low.hasPrefix("$") || low.hasPrefix("cop") { continue }
            if addressHints.contains(where: { low.contains($0) }) {
                scored.append((idx, line))
            }
        }

        if scored.count >= 2 {
            return [scored[0].line, scored[1].line]
        }
        if scored.count == 1 {
            return [scored[0].line]
        }

        let fallback = lines.filter { line in
            let low = line.lowercased()
            let hasLetters = line.rangeOfCharacter(from: .letters) != nil
            return hasLetters && line.count >= 10
                && !ignoreHints.contains(where: { low.contains($0) })
                && !low.contains("min") && !low.contains("km") && !low.contains("$") && !low.contains("cop")
        }
        return Array(fallback.prefix(2))
    }
}
