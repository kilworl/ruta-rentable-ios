import Foundation

public struct BarrioItem: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let slug: String
    public let name: String
    public let aliases: [String]
    public let zone: String
    public let populationHint: String?
    public let lat: Double
    public let lng: Double

    public init(
        id: String,
        slug: String,
        name: String,
        aliases: [String],
        zone: String,
        populationHint: String? = nil,
        lat: Double,
        lng: Double
    ) {
        self.id = id
        self.slug = slug
        self.name = name
        self.aliases = aliases
        self.zone = zone
        self.populationHint = populationHint
        self.lat = lat
        self.lng = lng
    }
}

public struct TargetDestinationConfig: Codable, Equatable, Sendable {
    /// Barrio destino elegido por el conductor ("Voy hacia..."). Nil = libre (acepta cualquier sector permitido).
    public var targetBarrioId: String?
    /// Radio de aceptación alrededor del destino elegido en kilómetros (ej. 2.5 km).
    public var targetRadiusKm: Double
    /// También aceptar carreras en ruta que te acerquen al destino elegido.
    public var allowOnTheWay: Bool
    /// IDs de barrios vetados (nunca aceptar hacia allá).
    public var blockedBarrioIds: [String]
    /// Última ubicación conocida del conductor (lat/lng) guardada por GPS.
    public var currentLat: Double?
    public var currentLng: Double?
    public var currentBarrioId: String?

    public init(
        targetBarrioId: String? = nil,
        targetRadiusKm: Double = 2.5,
        allowOnTheWay: Bool = true,
        blockedBarrioIds: [String] = ["pozon", "nelson-mandela", "bazurto"],
        currentLat: Double? = nil,
        currentLng: Double? = nil,
        currentBarrioId: String? = nil
    ) {
        self.targetBarrioId = targetBarrioId
        self.targetRadiusKm = targetRadiusKm
        self.allowOnTheWay = allowOnTheWay
        self.blockedBarrioIds = blockedBarrioIds
        self.currentLat = currentLat
        self.currentLng = currentLng
        self.currentBarrioId = currentBarrioId
    }
}

/// Catálogo offline de los 210 barrios de Cartagena (`barrios-se-fue.json`) con búsqueda por GPS y OCR (< 2 ms).
public final class BarrioCatalog: @unchecked Sendable {
    public static let shared = BarrioCatalog()

    public let barrios: [BarrioItem]
    private let byId: [String: BarrioItem]
    private let indexedKeywords: [(normalizedKey: String, barrio: BarrioItem)]

    public init(barrios: [BarrioItem]? = nil) {
        let loaded = barrios ?? Self.loadBundledBarrios()
        self.barrios = loaded
        var map: [String: BarrioItem] = [:]
        var index: [(String, BarrioItem)] = []

        for item in loaded {
            map[item.id] = item
            let rawKeys = [item.name] + item.aliases
            for raw in rawKeys {
                let norm = SectorMatcher.normalize(raw)
                if norm.count >= 3 {
                    index.append((norm, item))
                }
            }
        }
        // Priorizar coincidencias más largas y específicas primero.
        index.sort { $0.0.count > $1.0.count }
        self.byId = map
        self.indexedKeywords = index
    }

    private static func loadBundledBarrios() -> [BarrioItem] {
        var candidateBundles: [Bundle] = [Bundle.main, Bundle(for: BarrioCatalog.self)]
        #if SWIFT_PACKAGE
        candidateBundles.insert(Bundle.module, at: 0)
        #endif

        for bundle in candidateBundles {
            if let url = bundle.url(forResource: "barrios-se-fue", withExtension: "json"),
               let data = try? Data(contentsOf: url),
               let items = try? JSONDecoder().decode([BarrioItem].self, from: data),
               !items.isEmpty {
                return items
            }
        }
        return Self.fallbackBarrios
    }

    public func barrio(id: String?) -> BarrioItem? {
        guard let id else { return nil }
        return byId[id]
    }

    /// Encuentra el barrio más cercano a una coordenada GPS (fórmula de Haversine).
    public func nearestBarrio(lat: Double, lng: Double) -> (barrio: BarrioItem, distanceKm: Double)? {
        var best: BarrioItem?
        var bestDist = Double.greatestFiniteMagnitude
        for item in barrios {
            let d = Self.distanceKm(lat1: lat, lng1: lng, lat2: item.lat, lng2: item.lng)
            if d < bestDist {
                bestDist = d
                best = item
            }
        }
        guard let best else { return nil }
        return (best, bestDist)
    }

    /// Detecta qué barrio de los 210 aparece en un texto OCR de Uber, DiDi o inDrive.
    public func matchBarrio(in addressText: String) -> BarrioItem? {
        let normalized = " \(SectorMatcher.normalize(addressText)) "
        guard normalized.count > 2 else { return nil }

        // Pasada 1: coincidencia exacta de palabra/frase completa.
        for (key, barrio) in indexedKeywords {
            if normalized.contains(" \(key) ") {
                return barrio
            }
        }
        // Pasada 2: subcadena de al menos 5 caracteres (para nombres compuestos o truncados en OCR).
        for (key, barrio) in indexedKeywords where key.count >= 5 {
            if normalized.contains(key) {
                return barrio
            }
        }
        return nil
    }

    /// Barrios dentro de un radio en kilómetros respecto a un barrio objetivo.
    public func barriosWithin(radiusKm: Double, of center: BarrioItem) -> [BarrioItem] {
        barrios.filter { item in
            Self.distanceKm(lat1: center.lat, lng1: center.lng, lat2: item.lat, lng2: item.lng) <= radiusKm
        }
    }

    /// Destinos populares en Cartagena para acceso rápido en 1 toque.
    public var popularBarrios: [BarrioItem] {
        let preferredKeywords = [
            "bocagrande", "centro", "manga", "crespo", "castillogrande",
            "pie de la popa", "serena del mar", "la plazuela", "la castellana", "boquilla"
        ]
        var picked: [BarrioItem] = []
        var seen = Set<String>()
        for key in preferredKeywords {
            if let found = matchBarrio(in: key), seen.insert(found.id).inserted {
                picked.append(found)
            }
        }
        return picked.isEmpty ? Array(barrios.prefix(8)) : picked
    }

    /// Distancia Haversine en kilómetros.
    public static func distanceKm(lat1: Double, lng1: Double, lat2: Double, lng2: Double) -> Double {
        let r = 6371.0
        let dLat = (lat2 - lat1) * .pi / 180.0
        let dLng = (lng2 - lng1) * .pi / 180.0
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(lat1 * .pi / 180.0) * cos(lat2 * .pi / 180.0) * sin(dLng / 2) * sin(dLng / 2)
        let c = 2 * atan2(sqrt(a), sqrt(max(1 - a, 0)))
        return r * c
    }

    private static let fallbackBarrios: [BarrioItem] = [
        BarrioItem(id: "bocagrande", slug: "bocagrande", name: "Bocagrande", aliases: ["bocagrande", "av san martin"], zone: "Zona Turística", lat: 10.4021, lng: -75.5546),
        BarrioItem(id: "manga", slug: "manga", name: "Manga", aliases: ["manga", "calle real"], zone: "Centro · Isla", lat: 10.4136, lng: -75.5364),
        BarrioItem(id: "centro", slug: "centro", name: "Centro Histórico", aliases: ["centro", "centro historico", "getsemani"], zone: "Centro", lat: 10.4236, lng: -75.5499),
        BarrioItem(id: "crespo", slug: "crespo", name: "Crespo", aliases: ["crespo", "aeropuerto"], zone: "Norte Costero", lat: 10.4437, lng: -75.5152)
    ]
}
