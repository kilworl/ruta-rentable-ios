import Foundation

/// Extrae tarifa, distancia, tiempo, plataforma y direcciones desde texto OCR de Uber, DiDi e inDrive (Colombia/LATAM).
public enum OfferParser {
    public static func parse(lines: [String], now: Date = Date()) -> RideOffer? {
        let cleaned = lines
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard cleaned.count >= 2 else { return nil }

        let fullText = cleaned.joined(separator: "\n")
        let lower = fullText.lowercased()

        // Evita falsos positivos en pantallas normales (sin señales de tarjeta de oferta).
        guard let fare = extractFare(from: fullText), fare >= 3000, fare <= 500_000 else {
            return nil
        }

        let distances = extractDistancesKm(from: fullText)
        let durations = extractDurationsMinutes(from: fullText)

        // Exigimos al menos una distancia o tiempo para confirmar que es una oferta real de viaje.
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
        if lowerText.contains("didi") || lowerText.contains("express") || lowerText.contains("pon tu precio") {
            return .didi
        }
        if lowerText.contains("uber") || lowerText.contains("uberx") || lowerText.contains("comfort") || lowerText.contains("exclusivo") {
            return .uber
        }
        return .unknown
    }

    /// Soporta formatos colombianos: "$ 18.500", "COP 14.200", "$12,500", "$ 22.000".
    public static func extractFare(from text: String) -> Double? {
        let pattern = #"(?:COP|\$)\s*([0-9]{1,3}(?:[.,][0-9]{3})+|[0-9]{4,6})"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let range = NSRange(text.startIndex..., in: text)
        let matches = regex.matches(in: text, range: range)
        var candidates: [Double] = []
        for match in matches {
            guard let valueRange = Range(match.range(at: 1), in: text) else { continue }
            let digitsOnly = text[valueRange].replacingOccurrences(of: "[.,]", with: "", options: .regularExpression)
            if let value = Double(digitsOnly) {
                candidates.append(value)
            }
        }
        return candidates.max()
    }

    /// Extrae distancias en km (convirtiendo metros como "650 m" a 0.65 km).
    public static func extractDistancesKm(from text: String) -> [Double] {
        let pattern = #"([0-9]+(?:[.,][0-9]+)?)\s*(km|m)\b"#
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
            if km > 0.05 && km < 150 {
                results.append(km)
            }
        }
        return results
    }

    /// Extrae duraciones en minutos ("5 min", "18 mins", "1 h 10 min").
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
        let ignoreHints = ["aceptar", "rechazar", "ofrecer", "exclusivo", "efectivo", "tarjeta", "uberx", "didi"]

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

        // Respaldo: líneas con letras de al menos 10 caracteres que no sean botones/tarifas.
        let fallback = lines.filter { line in
            let low = line.lowercased()
            let hasLetters = line.rangeOfCharacter(from: .letters) != nil
            return hasLetters && line.count >= 10 && !low.contains("min") && !low.contains("km") && !low.contains("$")
        }
        return Array(fallback.prefix(2))
    }
}
