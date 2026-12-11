import Foundation

/// Punto geográfico simple (lat/lng en grados) sin depender de CoreLocation,
/// para que la lógica del lazo se pueda probar con \`swift test\` en cualquier plataforma.
public struct GeoPoint: Codable, Equatable, Hashable, Sendable {
    public var lat: Double
    public var lng: Double

    public init(lat: Double, lng: Double) {
        self.lat = lat
        self.lng = lng
    }
}

public enum GeoPolygon {
    /// Indica si un punto está dentro de un polígono (algoritmo de ray casting / regla par-impar).
    /// El polígono puede estar abierto o cerrado (no hace falta repetir el primer vértice).
    /// Con menos de 3 vértices siempre devuelve false. Sirve también para lazos que se cruzan
    /// (figura en 8): cuenta como "dentro" lo que queda con un número impar de cruces.
    public static func contains(_ point: GeoPoint, in polygon: [GeoPoint]) -> Bool {
        var vertices = polygon
        if vertices.count > 1, vertices.first == vertices.last {
            vertices.removeLast()
        }
        guard vertices.count >= 3 else { return false }

        let x = point.lng
        let y = point.lat
        var inside = false
        var j = vertices.count - 1
        for i in 0..<vertices.count {
            let xi = vertices[i].lng, yi = vertices[i].lat
            let xj = vertices[j].lng, yj = vertices[j].lat
            if (yi > y) != (yj > y) {
                let crossX = (xj - xi) * (y - yi) / (yj - yi) + xi
                if x < crossX {
                    inside.toggle()
                }
            }
            j = i
        }
        return inside
    }

    /// Simplifica un trazo a mano alzada: descarta puntos a menos de \`minDistance\` del último
    /// punto conservado (en las mismas unidades que las coordenadas recibidas).
    public static func thinned<P>(_ points: [P], minDistance: Double, x: (P) -> Double, y: (P) -> Double) -> [P] {
        guard var last = points.first else { return [] }
        var result: [P] = [last]
        let minSq = minDistance * minDistance
        for p in points.dropFirst() {
            let dx = x(p) - x(last), dy = y(p) - y(last)
            if dx * dx + dy * dy >= minSq {
                result.append(p)
                last = p
            }
        }
        return result
    }
}

/// Qué hace el dibujo (lazo) sobre los barrios que quedan adentro.
public enum LassoSelectionMode: String, Codable, CaseIterable, Identifiable, Sendable {
    /// Los barrios de adentro pasan a "permitidos" (se quitan de vetados).
    case add
    /// Los barrios de adentro pasan a "vetados".
    case remove
    /// Solo quedan permitidos los barrios de adentro; todo lo demás queda vetado.
    case onlyThese

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .add: return "Agregar"
        case .remove: return "Quitar"
        case .onlyThese: return "Solo estos"
        }
    }

    public var explanation: String {
        switch self {
        case .add: return "Lo que encierres queda permitido"
        case .remove: return "Lo que encierres queda vetado"
        case .onlyThese: return "Solo lo que encierres queda permitido; el resto se veta"
        }
    }
}

/// Lógica pura de selección de barrios. El conjunto "permitido" es todo el catálogo menos
/// \`TargetDestinationConfig.blockedBarrioIds\`, así ProfitCalculator y la extensión de
/// transmisión siguen leyendo exactamente el mismo modelo persistido.
public enum BarrioSelection {
    /// IDs de los barrios cuyo punto (centroide) cae dentro del polígono dibujado.
    public static func barrioIds(inside polygon: [GeoPoint], from barrios: [BarrioItem]) -> Set<String> {
        guard polygon.count >= 3 else { return [] }
        // Descarte rápido por caja envolvente antes del ray casting.
        let minLat = polygon.map(\.lat).min()!, maxLat = polygon.map(\.lat).max()!
        let minLng = polygon.map(\.lng).min()!, maxLng = polygon.map(\.lng).max()!
        var ids = Set<String>()
        for b in barrios where b.lat >= minLat && b.lat <= maxLat && b.lng >= minLng && b.lng <= maxLng {
            if GeoPolygon.contains(GeoPoint(lat: b.lat, lng: b.lng), in: polygon) {
                ids.insert(b.id)
            }
        }
        return ids
    }

    /// Devuelve la nueva lista de vetados tras aplicar el lazo. Conserva el orden de los vetados
    /// que ya existían y agrega los nuevos en el orden del catálogo (\`allIds\`).
    public static func applying(
        _ mode: LassoSelectionMode,
        inside: Set<String>,
        allIds: [String],
        blocked: [String]
    ) -> [String] {
        switch mode {
        case .add:
            return blocked.filter { !inside.contains($0) }
        case .remove:
            var result = blocked
            var seen = Set(blocked)
            for id in allIds where inside.contains(id) && !seen.contains(id) {
                result.append(id)
                seen.insert(id)
            }
            return result
        case .onlyThese:
            // Se respetan también vetados que no están en el catálogo (por compatibilidad).
            let known = Set(allIds)
            var result = blocked.filter { !known.contains($0) }
            result.append(contentsOf: allIds.filter { !inside.contains($0) })
            return result
        }
    }

    /// Permite (quita de vetados) o veta un grupo de barrios de una vez (zona, resultados de búsqueda...).
    public static func setting(_ ids: [String], allowed: Bool, blocked: [String]) -> [String] {
        let group = Set(ids)
        if allowed {
            return blocked.filter { !group.contains($0) }
        }
        var result = blocked
        var seen = Set(blocked)
        for id in ids where !seen.contains(id) {
            result.append(id)
            seen.insert(id)
        }
        return result
    }

    /// Zona general de un barrio: "Industrial de la Bahía · UCG 14" -> "Industrial de la Bahía".
    public static func macroZone(of zone: String) -> String {
        let parts = zone.components(separatedBy: " · ")
        return parts.first?.trimmingCharacters(in: .whitespaces) ?? zone
    }
}
