import Foundation

public enum RidePlatform: String, Codable, CaseIterable, Sendable {
    case uber = "Uber"
    case didi = "DiDi"
    case indrive = "inDrive"
    case unknown = "App"
}

public enum SectorStatus: String, Codable, CaseIterable, Sendable {
    case allowed
    case neutral
    case blocked

    public var label: String {
        switch self {
        case .allowed: return "Permitido"
        case .neutral: return "Neutro"
        case .blocked: return "Vetado"
        }
    }

    public var next: SectorStatus {
        switch self {
        case .allowed: return .blocked
        case .blocked: return .neutral
        case .neutral: return .allowed
        }
    }
}

public struct SectorZone: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var city: String
    public var keywords: [String]
    public var status: SectorStatus

    public init(
        id: UUID = UUID(),
        name: String,
        city: String = "Cartagena",
        keywords: [String],
        status: SectorStatus
    ) {
        self.id = id
        self.name = name
        self.city = city
        self.keywords = keywords
        self.status = status
    }

    public static let defaultCartagena: [SectorZone] = [
        SectorZone(
            name: "Bocagrande",
            keywords: ["bocagrande", "san martin", "av san martin", "carrera 2", "carrera 3", "plaza bocagrande", "naos"],
            status: .allowed
        ),
        SectorZone(
            name: "Castillogrande & El Laguito",
            keywords: ["castillogrande", "castillo grande", "laguito", "el laguito", "hilton", "paseo peatonal"],
            status: .allowed
        ),
        SectorZone(
            name: "Centro Histórico & Getsemaní",
            keywords: ["centro historico", "centro", "getsemani", "torre del reloj", "ciudad amurallada", "san diego", "la matuna", "serrezuela"],
            status: .allowed
        ),
        SectorZone(
            name: "Manga",
            keywords: ["manga", "calle real", "cuarta avenida", "tercera avenida", "paseo bolivar", "club de pesca", "caribe plaza"],
            status: .allowed
        ),
        SectorZone(
            name: "Crespo & Aeropuerto",
            keywords: ["crespo", "aeropuerto", "rafael nunez", "marbella", "el cabrero", "cabrero", "tunel de crespo"],
            status: .allowed
        ),
        SectorZone(
            name: "Pie de la Popa & Torices",
            keywords: ["pie de la popa", "popa", "torices", "lo amador", "espinal", "mall plaza", "mallplaza"],
            status: .allowed
        ),
        SectorZone(
            name: "Zona Norte & Serena del Mar",
            keywords: ["zona norte", "serena del mar", "la boquilla", "boquilla", "morros", "manzanillo", "barcelona de indias", "las americas"],
            status: .neutral
        ),
        SectorZone(
            name: "Ronda Real & Bomba El Amparo",
            keywords: ["ronda real", "el amparo", "bomba el amparo", "la plazuela", "san fernando", "alpes", "los alpes", "providencia"],
            status: .neutral
        ),
        SectorZone(
            name: "Bazurto & Olaya",
            keywords: ["bazurto", "mercado de bazurto", "olaya", "olaya herrera", "la esperanza", "boston"],
            status: .blocked
        ),
        SectorZone(
            name: "El Pozón & Nelson Mandela",
            keywords: ["pozon", "el pozon", "nelson mandela", "mandela", "pasacaballos", "mamonal"],
            status: .blocked
        )
    ]
}

public struct SectorFilterSettings: Codable, Equatable, Sendable {
    public var strictMode: Bool
    public var checkPickup: Bool
    public var checkDropoff: Bool
    public var rejectWhenSectorUnknown: Bool

    public init(
        strictMode: Bool = true,
        checkPickup: Bool = true,
        checkDropoff: Bool = true,
        rejectWhenSectorUnknown: Bool = false
    ) {
        self.strictMode = strictMode
        self.checkPickup = checkPickup
        self.checkDropoff = checkDropoff
        self.rejectWhenSectorUnknown = rejectWhenSectorUnknown
    }
}

public struct DriverEconomics: Codable, Equatable, Sendable {
    /// Costo real por kilómetro en COP (gasolina + aceite + llantas + mantenimiento).
    public var costPerKm: Double
    /// Comisión adicional a descontar si la plataforma no muestra el valor neto (ej. inDrive ~10%).
    public var indriveCommissionPercent: Double
    /// Ganancia NETA mínima aceptable por kilómetro total (recogida + viaje).
    public var minNetPerKm: Double
    /// Ganancia NETA mínima aceptable por hora proyectada.
    public var minNetPerHour: Double
    /// Tarifa bruta mínima absoluta para no aceptar carreras demasiado pequeñas.
    public var minGrossFare: Double
    /// Distancia máxima de recogida (km) sin recargo.
    public var maxPickupKm: Double
    /// Reproducir aviso sonoro diferenciado al evaluar oferta.
    public var playSoundAlert: Bool
    /// Mostrar alertas incluso cuando la oferta es rechazada.
    public var notifyRejectedOffers: Bool

    public init(
        costPerKm: Double = 750,
        indriveCommissionPercent: Double = 10,
        minNetPerKm: Double = 1800,
        minNetPerHour: Double = 28000,
        minGrossFare: Double = 7500,
        maxPickupKm: Double = 3.5,
        playSoundAlert: Bool = true,
        notifyRejectedOffers: Bool = true
    ) {
        self.costPerKm = costPerKm
        self.indriveCommissionPercent = indriveCommissionPercent
        self.minNetPerKm = minNetPerKm
        self.minNetPerHour = minNetPerHour
        self.minGrossFare = minGrossFare
        self.maxPickupKm = maxPickupKm
        self.playSoundAlert = playSoundAlert
        self.notifyRejectedOffers = notifyRejectedOffers
    }
}

public struct RideOffer: Codable, Equatable, Sendable {
    public let id: UUID
    public let platform: RidePlatform
    public let grossFare: Double
    public let pickupKm: Double
    public let tripKm: Double
    public let pickupMinutes: Double
    public let tripMinutes: Double
    public let pickupAddress: String
    public let dropoffAddress: String
    public let rawText: String
    public let detectedAt: Date

    public var totalKm: Double { max(pickupKm + tripKm, 0.1) }
    public var totalMinutes: Double { max(pickupMinutes + tripMinutes, 1.0) }

    public var fingerprint: String {
        let fareBucket = Int(grossFare.rounded())
        let kmBucket = Int((totalKm * 10).rounded())
        let minBucket = Int(totalMinutes.rounded())
        return "\(platform.rawValue)|\(fareBucket)|\(kmBucket)|\(minBucket)|\(pickupAddress.prefix(24).lowercased())"
    }

    public init(
        id: UUID = UUID(),
        platform: RidePlatform,
        grossFare: Double,
        pickupKm: Double,
        tripKm: Double,
        pickupMinutes: Double,
        tripMinutes: Double,
        pickupAddress: String,
        dropoffAddress: String,
        rawText: String,
        detectedAt: Date = Date()
    ) {
        self.id = id
        self.platform = platform
        self.grossFare = grossFare
        self.pickupKm = pickupKm
        self.tripKm = tripKm
        self.pickupMinutes = pickupMinutes
        self.tripMinutes = tripMinutes
        self.pickupAddress = pickupAddress
        self.dropoffAddress = dropoffAddress
        self.rawText = rawText
        self.detectedAt = detectedAt
    }
}

public enum VerdictDecision: String, Codable, Sendable {
    case accept
    case caution
    case reject

    public var title: String {
        switch self {
        case .accept: return "ACEPTA"
        case .caution: return "REVISA"
        case .reject: return "RECHAZA"
        }
    }
}

public struct SectorMatchResult: Codable, Equatable, Sendable {
    public let pickupSector: String?
    public let pickupStatus: SectorStatus?
    public let dropoffSector: String?
    public let dropoffStatus: SectorStatus?
    public let passed: Bool
    public let reason: String?

    public init(
        pickupSector: String?,
        pickupStatus: SectorStatus?,
        dropoffSector: String?,
        dropoffStatus: SectorStatus?,
        passed: Bool,
        reason: String?
    ) {
        self.pickupSector = pickupSector
        self.pickupStatus = pickupStatus
        self.dropoffSector = dropoffSector
        self.dropoffStatus = dropoffStatus
        self.passed = passed
        self.reason = reason
    }
}

public struct RideVerdict: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let offer: RideOffer
    public let decision: VerdictDecision
    public let operatingCost: Double
    public let platformFee: Double
    public let netProfit: Double
    public let netPerKm: Double
    public let netPerHour: Double
    public let sectorMatch: SectorMatchResult
    public let headline: String
    public let reasons: [String]
    public let evaluatedAt: Date

    public init(
        id: UUID = UUID(),
        offer: RideOffer,
        decision: VerdictDecision,
        operatingCost: Double,
        platformFee: Double,
        netProfit: Double,
        netPerKm: Double,
        netPerHour: Double,
        sectorMatch: SectorMatchResult,
        headline: String,
        reasons: [String],
        evaluatedAt: Date = Date()
    ) {
        self.id = id
        self.offer = offer
        self.decision = decision
        self.operatingCost = operatingCost
        self.platformFee = platformFee
        self.netProfit = netProfit
        self.netPerKm = netPerKm
        self.netPerHour = netPerHour
        self.sectorMatch = sectorMatch
        self.headline = headline
        self.reasons = reasons
        self.evaluatedAt = evaluatedAt
    }
}
