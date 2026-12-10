import Foundation

/// Evalúa la ganancia neta real (descontando gasolina/desgaste y comisión) + filtro de sectores.
public enum ProfitCalculator {
    public static func evaluate(
        offer: RideOffer,
        economics: DriverEconomics,
        zones: [SectorZone],
        filterSettings: SectorFilterSettings
    ) -> RideVerdict {
        let operatingCost = offer.totalKm * economics.costPerKm
        let platformFee: Double = offer.platform == .indrive
            ? offer.grossFare * (economics.indriveCommissionPercent / 100.0)
            : 0.0

        let netProfit = offer.grossFare - operatingCost - platformFee
        let netPerKm = netProfit / offer.totalKm
        let netPerHour = (netProfit / offer.totalMinutes) * 60.0

        let sectorMatch = SectorMatcher.evaluate(
            pickupAddress: offer.pickupAddress,
            dropoffAddress: offer.dropoffAddress,
            zones: zones,
            settings: filterSettings
        )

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
