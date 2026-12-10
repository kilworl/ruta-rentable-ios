import CoreLocation
import Foundation

@MainActor
final class LocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var coordinate: CLLocationCoordinate2D?
    @Published var authorizationStatus: CLAuthorizationStatus = .notDetermined
    @Published var statusText: String = "Buscando tu ubicación…"

    private let manager = CLLocationManager()
    var onLocationUpdate: ((Double, Double) -> Void)?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        authorizationStatus = manager.authorizationStatus
    }

    func requestLocation() {
        switch manager.authorizationStatus {
        case .notDetermined:
            statusText = "Toca para activar GPS"
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            statusText = "Actualizando GPS…"
            manager.requestLocation()
        case .denied, .restricted:
            statusText = "Activa GPS en Ajustes de iPhone"
        @unknown default:
            break
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorizationStatus = status
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                self.statusText = "Actualizando GPS…"
                self.manager.requestLocation()
            } else if status == .denied || status == .restricted {
                self.statusText = "Activa GPS en Ajustes de iPhone"
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        let lat = loc.coordinate.latitude
        let lng = loc.coordinate.longitude
        Task { @MainActor in
            self.coordinate = loc.coordinate
            self.statusText = "GPS activo"
            self.onLocationUpdate?(lat, lng)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.statusText = "No se pudo leer GPS (toca reintentar)"
        }
    }
}
