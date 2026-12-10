import MapKit
import SwiftUI

struct SectorsView: View {
    @EnvironmentObject private var vm: AppViewModel
    @State private var searchText = ""
    @State private var cameraPosition: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 10.415, longitude: -75.525),
            span: MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08)
        )
    )

    private var filteredBarrios: [BarrioItem] {
        let query = SectorMatcher.normalize(searchText)
        let list: [BarrioItem]
        if query.isEmpty {
            list = vm.catalog.barrios
        } else {
            list = vm.catalog.barrios.filter { b in
                SectorMatcher.normalize(b.name).contains(query)
                    || SectorMatcher.normalize(b.zone).contains(query)
                    || b.aliases.contains { SectorMatcher.normalize($0).contains(query) }
            }
        }

        // Ordenar: destino elegido primero, luego los más cercanos a tu GPS.
        let myLat = vm.targetConfig.currentLat ?? 10.415
        let myLng = vm.targetConfig.currentLng ?? -75.525
        return list.sorted { a, b in
            if a.id == vm.targetConfig.targetBarrioId { return true }
            if b.id == vm.targetConfig.targetBarrioId { return false }
            let da = BarrioCatalog.distanceKm(lat1: myLat, lng1: myLng, lat2: a.lat, lng2: a.lng)
            let db = BarrioCatalog.distanceKm(lat1: myLat, lng1: myLng, lat2: b.lat, lng2: b.lng)
            return da < db
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                mapHeader
                controlsStrip
                barrioList
            }
            .background(Color(red: 0.05, green: 0.07, blue: 0.11))
            .navigationTitle("Mapa y 210 Sectores")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "Buscar barrio (ej. Bocagrande, Manga, Crespo)")
        }
    }

    private var mapHeader: some View {
        ZStack(alignment: .bottomLeading) {
            Map(position: $cameraPosition) {
                if let lat = vm.targetConfig.currentLat, let lng = vm.targetConfig.currentLng {
                    Annotation("Estoy aquí", coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng)) {
                        ZStack {
                            Circle().fill(.cyan.opacity(0.28)).frame(width: 28, height: 28)
                            Circle().fill(.cyan).frame(width: 12, height: 12)
                                .overlay(Circle().stroke(.white, lineWidth: 2))
                        }
                    }
                }

                if let target = vm.targetBarrio {
                    let coord = CLLocationCoordinate2D(latitude: target.lat, longitude: target.lng)
                    MapCircle(center: coord, radius: vm.targetConfig.targetRadiusKm * 1000)
                        .foregroundStyle(Color.green.opacity(0.20))
                        .stroke(Color.green, lineWidth: 2)

                    Annotation("Voy hacia \(target.name)", coordinate: coord) {
                        Image(systemName: "flag.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.green)
                            .background(Circle().fill(.black))
                    }
                }

                ForEach(vm.blockedBarrios) { blocked in
                    Annotation(blocked.name, coordinate: CLLocationCoordinate2D(latitude: blocked.lat, longitude: blocked.lng)) {
                        Image(systemName: "nosign")
                            .font(.caption.bold())
                            .padding(5)
                            .background(.red, in: Circle())
                            .foregroundStyle(.white)
                    }
                }
            }
            .frame(height: 230)

            HStack {
                if let target = vm.targetBarrio {
                    Text("🎯 Destino: \(target.name) (\(String(format: "%.1f", vm.targetConfig.targetRadiusKm)) km)")
                        .font(.caption.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.black.opacity(0.78), in: Capsule())
                        .foregroundStyle(.green)
                } else {
                    Text("Toca cualquier barrio abajo para fijar tu sector destino")
                        .font(.caption.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.black.opacity(0.78), in: Capsule())
                        .foregroundStyle(.white)
                }
                Spacer()
            }
            .padding(10)
        }
    }

    private var controlsStrip: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Radio alrededor del destino:")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.75))
                Spacer()
                Text(String(format: "%.1f km", vm.targetConfig.targetRadiusKm))
                    .font(.caption.bold())
                    .foregroundStyle(.green)
            }
            Slider(
                value: Binding(
                    get: { vm.targetConfig.targetRadiusKm },
                    set: { vm.targetConfig.targetRadiusKm = $0; vm.saveTargetConfig() }
                ),
                in: 0.5...5.0,
                step: 0.5
            )
            .tint(.green)

            Toggle(isOn: Binding(
                get: { vm.targetConfig.allowOnTheWay },
                set: { vm.targetConfig.allowOnTheWay = $0; vm.saveTargetConfig() }
            )) {
                Text("Aceptar también carreras en ruta hacia mi destino")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.85))
            }
            .tint(.green)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(red: 0.08, green: 0.11, blue: 0.16))
    }

    private var barrioList: some View {
        List {
            ForEach(filteredBarrios) { barrio in
                let isTarget = vm.targetConfig.targetBarrioId == barrio.id
                let isBlocked = vm.isBlocked(barrio)
                let distKm: Double? = {
                    guard let lat = vm.targetConfig.currentLat, let lng = vm.targetConfig.currentLng else { return nil }
                    return BarrioCatalog.distanceKm(lat1: lat, lng1: lng, lat2: barrio.lat, lng2: barrio.lng)
                }()

                HStack(spacing: 10) {
                    Button {
                        vm.selectTargetBarrio(isTarget ? nil : barrio)
                        withAnimation {
                            cameraPosition = .region(
                                MKCoordinateRegion(
                                    center: CLLocationCoordinate2D(latitude: barrio.lat, longitude: barrio.lng),
                                    span: MKCoordinateSpan(latitudeDelta: 0.045, longitudeDelta: 0.045)
                                )
                            )
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: isTarget ? "checkmark.circle.fill" : (isBlocked ? "nosign" : "mappin.circle"))
                                .font(.title3)
                                .foregroundStyle(isTarget ? .green : (isBlocked ? .red : .white.opacity(0.55)))

                            VStack(alignment: .leading, spacing: 2) {
                                Text(barrio.name)
                                    .font(.subheadline.bold())
                                    .foregroundStyle(.white)
                                Text(
                                    [
                                        barrio.zone,
                                        distKm.map { String(format: "%.1f km", $0) }
                                    ].compactMap { $0 }.joined(separator: " · ")
                                )
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    }

                    Button {
                        vm.toggleBlockedBarrio(barrio)
                    } label: {
                        Text(isBlocked ? "Vetado" : "Vetar")
                            .font(.caption2.bold())
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(isBlocked ? Color.red.opacity(0.25) : Color.white.opacity(0.08), in: Capsule())
                            .foregroundStyle(isBlocked ? .red : .white.opacity(0.7))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .listStyle(.plain)
    }
}
