import Foundation

/// Compara direcciones detectadas por OCR contra los sectores configurados 100% en memoria (< 2 ms).
public enum SectorMatcher {
    public static func normalize(_ text: String) -> String {
        text
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_CO"))
            .replacingOccurrences(of: "[^a-z0-9 ]", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func findSector(in address: String, zones: [SectorZone]) -> SectorZone? {
        let normalized = " \(normalize(address)) "
        guard normalized.count > 2 else { return nil }

        // Prioridad 1: coincidencia exacta de palabra/frase completa con keywords o nombre del sector.
        var bestZone: SectorZone?
        var bestScore = 0

        for zone in zones {
            let candidates = [zone.name] + zone.keywords
            for rawKey in candidates {
                let key = normalize(rawKey)
                guard key.count >= 3 else { continue }
                if normalized.contains(" \(key) ") {
                    let score = key.count + 100
                    if score > bestScore {
                        bestScore = score
                        bestZone = zone
                    }
                } else if normalized.contains(key) {
                    let score = key.count
                    if score > bestScore {
                        bestScore = score
                        bestZone = zone
                    }
                }
            }
        }
        return bestZone
    }

    public static func evaluate(
        pickupAddress: String,
        dropoffAddress: String,
        zones: [SectorZone],
        settings: SectorFilterSettings
    ) -> SectorMatchResult {
        let pickup = findSector(in: pickupAddress, zones: zones)
        let dropoff = findSector(in: dropoffAddress, zones: zones)

        // Regla 1: cualquier zona vetada rechaza siempre.
        if settings.checkPickup, let pickup, pickup.status == .blocked {
            return SectorMatchResult(
                pickupSector: pickup.name,
                pickupStatus: pickup.status,
                dropoffSector: dropoff?.name,
                dropoffStatus: dropoff?.status,
                passed: false,
                reason: "Recogida en sector vetado (\(pickup.name))"
            )
        }
        if settings.checkDropoff, let dropoff, dropoff.status == .blocked {
            return SectorMatchResult(
                pickupSector: pickup?.name,
                pickupStatus: pickup?.status,
                dropoffSector: dropoff.name,
                dropoffStatus: dropoff.status,
                passed: false,
                reason: "Destino en sector vetado (\(dropoff.name))"
            )
        }

        // Regla 2: si el modo estricto está activo, solo pasan ofertas dentro de sectores permitidos.
        let hasAllowedZones = zones.contains { $0.status == .allowed }
        if settings.strictMode && hasAllowedZones {
            if settings.checkPickup {
                if let pickup, pickup.status != .allowed {
                    return SectorMatchResult(
                        pickupSector: pickup.name,
                        pickupStatus: pickup.status,
                        dropoffSector: dropoff?.name,
                        dropoffStatus: dropoff?.status,
                        passed: false,
                        reason: "Recogida fuera de tus sectores (\(pickup.name))"
                    )
                }
                if pickup == nil && settings.rejectWhenSectorUnknown {
                    return SectorMatchResult(
                        pickupSector: nil,
                        pickupStatus: nil,
                        dropoffSector: dropoff?.name,
                        dropoffStatus: dropoff?.status,
                        passed: false,
                        reason: "Recogida en sector no reconocido"
                    )
                }
            }
            if settings.checkDropoff {
                if let dropoff, dropoff.status != .allowed {
                    return SectorMatchResult(
                        pickupSector: pickup?.name,
                        pickupStatus: pickup?.status,
                        dropoffSector: dropoff.name,
                        dropoffStatus: dropoff.status,
                        passed: false,
                        reason: "Destino fuera de tus sectores (\(dropoff.name))"
                    )
                }
                if dropoff == nil && settings.rejectWhenSectorUnknown {
                    return SectorMatchResult(
                        pickupSector: pickup?.name,
                        pickupStatus: pickup?.status,
                        dropoffSector: nil,
                        dropoffStatus: nil,
                        passed: false,
                        reason: "Destino en sector no reconocido"
                    )
                }
            }
        }

        return SectorMatchResult(
            pickupSector: pickup?.name,
            pickupStatus: pickup?.status,
            dropoffSector: dropoff?.name,
            dropoffStatus: dropoff?.status,
            passed: true,
            reason: nil
        )
    }
}
