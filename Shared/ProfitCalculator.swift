import Foundation

/// Evalúa la ganancia neta real (descontando gasolina/desgaste y comisión) + destino elegido en 210 barrios + sectores.
public enum ProfitCalculator {
    public static func evaluate(
        offer: RideOffer,
        economics: DriverEconomics,
        zones: [SectorZone],
        filterSettings: SectorFilterSettings,
        targetConfig: TargetDestinationConfig? = nil,
        catalog: BarrioCatalog = .shared
    ) -> RideVerdict {
        let operatingCost = offer.totalKm * economics.costPerKm
        let platformFee: Double = offer.platform == .indrive
            ? offer.grossFare * (economics.indriveCommissionPercent / 100.0)
            : 0.0

        let netProfit = offer.grossFare - operatingCost - platformFee
        let netPerKm = netProfit / offer.totalKm
        let netPerHour = (netProfit / offer.totalMinutes) * 60.0

        let sectorMatch: SectorMatchResult
        if let targetConfig {
            sectorMatch = evaluateTargetDestination(
                offer: offer,
                config: targetConfig,
                catalog: catalog
            )
        } else {
            sectorMatch = SectorMatcher.evaluate(
                pickupAddress: offer.pickupAddress,
                dropoffAddress: offer.dropoffAddress,
                zones: zones,
                settings: filterSettings
            )
        }

        var reasons: [String] = []
        var hardReject = false

        if !sectorMatch.passed, let sectorReason = sectorMatch.reason {
            reasons.append(sectorReason)
            hardReject = true
        }

        if netProfit <= 0 {
            reasons.append("Pierdes dinero (\(CurrencyFormat.cop(netProfit)) neto)")
            hardReject = true
        }

        if offer.grossFare < economics.minGrossFare {
            reasons.append("Tarifa menor al mínimo (\(CurrencyFormat.cop(economics.minGrossFare)))")
            hardReject = true
        }

        if offer.pickupKm > economics.maxPickupKm {
            reasons.append("Recogida muy lejos (\(String(format: "%.1f", offer.pickupKm)) km)")
            hardReject = true
        }

        let kmOk = netPerKm >= economics.minNetPerKm
        let hourOk = netPerHour >= economics.minNetPerHour

        if !kmOk {
            reasons.append("Renta/km baja (\(CurrencyFormat.cop(netPerKm))/km < \(CurrencyFormat.cop(economics.minNetPerKm)))")
        }
        if !hourOk {
            reasons.append("Renta/hora baja (\(CurrencyFormat.cop(netPerHour))/h < \(CurrencyFormat.cop(economics.minNetPerHour)))")
        }

        let decision: VerdictDecision
        if hardReject || (!kmOk && !hourOk) {
            decision = .reject
        } else if kmOk && hourOk {
            decision = .accept
        } else {
            decision = .caution
        }

        let sectorTag = [sectorMatch.pickupSector, sectorMatch.dropoffSector]
            .compactMap { $0 }
            .uniqued()
            .joined(separator: " → ")

        let headline: String
        switch decision {
        case .accept:
            let zoneSuffix = sectorTag.isEmpty ? "" : " · \(sectorTag)"
            headline = "¡ACEPTA! \(CurrencyFormat.cop(netProfit)) netos (\(CurrencyFormat.cop(netPerKm))/km)\(zoneSuffix)"
        case .caution:
            headline = "REVISA: \(CurrencyFormat.cop(netProfit)) netos · \(reasons.first ?? "Límite de renta")"
        case .reject:
            headline = "RECHAZA: \(reasons.first ?? "Baja rentabilidad")"
        }

        return RideVerdict(
            offer: offer,
            decision: decision,
            operatingCost: operatingCost,
            platformFee: platformFee,
            netProfit: netProfit,
            netPerKm: netPerKm,
            netPerHour: netPerHour,
            sectorMatch: sectorMatch,
            headline: headline,
            reasons: reasons
        )
    }

    /// Evalúa con precisión GPS sobre los 210 barrios de Cartagena si la oferta lleva hacia el sector elegido.
    private static func evaluateTargetDestination(
        offer: RideOffer,
        config: TargetDestinationConfig,
        catalog: BarrioCatalog
    ) -> SectorMatchResult {
        let pickupBarrio = catalog.matchBarrio(in: offer.pickupAddress)
        let dropoffBarrio = catalog.matchBarrio(in: offer.dropoffAddress)
        let blockedSet = Set(config.blockedBarrioIds)

        if let dropoff = dropoffBarrio, blockedSet.contains(dropoff.id) {
            return SectorMatchResult(
                pickupSector: pickupBarrio?.name,
                pickupStatus: pickupBarrio.map { blockedSet.contains($0.id) ? .blocked : .neutral },
                dropoffSector: dropoff.name,
                dropoffStatus: .blocked,
                passed: false,
                reason: "Destino en barrio vetado (\(dropoff.name))"
            )
        }
        if let pickup = pickupBarrio, blockedSet.contains(pickup.id) {
            return SectorMatchResult(
                pickupSector: pickup.name,
                pickupStatus: .blocked,
                dropoffSector: dropoffBarrio?.name,
                dropoffStatus: .neutral,
                passed: false,
                reason: "Recogida en barrio vetado (\(pickup.name))"
            )
        }

        // Si el conductor eligió "Voy hacia [Barrio destino]", validamos que la oferta realmente vaya hacia allá.
        if let targetId = config.targetBarrioId, let target = catalog.barrio(id: targetId) {
            guard let dropoff = dropoffBarrio else {
                return SectorMatchResult(
                    pickupSector: pickupBarrio?.name,
                    pickupStatus: .neutral,
                    dropoffSector: nil,
                    dropoffStatus: nil,
                    passed: true,
                    reason: nil
                )
            }

            let distDropoffToTarget = BarrioCatalog.distanceKm(
                lat1: dropoff.lat, lng1: dropoff.lng,
                lat2: target.lat, lng2: target.lng
            )

            // 1) Llega directamente al barrio destino o dentro del radio permitido.
            if dropoff.id == target.id || distDropoffToTarget <= config.targetRadiusKm {
                return SectorMatchResult(
                    pickupSector: pickupBarrio?.name,
                    pickupStatus: .allowed,
                    dropoffSector: dropoff.name,
                    dropoffStatus: .allowed,
                    passed: true,
                    reason: nil
                )
            }

            // 2) Opcional: si "Aceptar en ruta" está activo, verificar si el viaje acerca al conductor al destino elegido.
            if config.allowOnTheWay {
                let startLat = config.currentLat ?? pickupBarrio?.lat
                let startLng = config.currentLng ?? pickupBarrio?.lng
                if let startLat, let startLng {
                    let distBefore = BarrioCatalog.distanceKm(
                        lat1: startLat, lng1: startLng,
                        lat2: target.lat, lng2: target.lng
                    )
                    // Si la carrera reduce la distancia hacia el destino en al menos 35%, va en tu ruta.
                    if distBefore > config.targetRadiusKm && distDropoffToTarget <= distBefore * 0.65 {
                        return SectorMatchResult(
                            pickupSector: pickupBarrio?.name,
                            pickupStatus: .allowed,
                            dropoffSector: "\(dropoff.name) (en ruta a \(target.name))",
                            dropoffStatus: .allowed,
                            passed: true,
                            reason: nil
                        )
                    }
                }
            }

            return SectorMatchResult(
                pickupSector: pickupBarrio?.name,
                pickupStatus: .neutral,
                dropoffSector: dropoff.name,
                dropoffStatus: .blocked,
                passed: false,
                reason: "No va hacia \(target.name) (va a \(dropoff.name), a \(String(format: "%.1f", distDropoffToTarget)) km)"
            )
        }

        // Modo libre (sin destino fijo): acepta cualquier barrio no vetado.
        return SectorMatchResult(
            pickupSector: pickupBarrio?.name,
            pickupStatus: .allowed,
            dropoffSector: dropoffBarrio?.name,
            dropoffStatus: .allowed,
            passed: true,
            reason: nil
        )
    }
}

public enum CurrencyFormat {
    public static func cop(_ amount: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = "."
        formatter.maximumFractionDigits = 0
        let rounded = Int(amount.rounded())
        let text = formatter.string(from: NSNumber(value: abs(rounded))) ?? "\(abs(rounded))"
        return rounded < 0 ? "-$\(text)" : "$\(text)"
    }
}

private extension Array where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
