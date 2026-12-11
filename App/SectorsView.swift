import MapKit
import SwiftUI

struct SectorsView: View {
    @EnvironmentObject private var vm: AppViewModel
    @State private var searchText = ""
    @State private var showLassoMap = false
    @State private var expandedZones: Set<String> = []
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
                drawButton
                controlsStrip
                barrioList
            }
            .background(Color(red: 0.05, green: 0.07, blue: 0.11))
            .navigationTitle("Mapa y 210 Sectores")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "Buscar barrio o zona (ej. Manga, Zona Sur)")
            .fullScreenCover(isPresented: $showLassoMap) {
                BarrioLassoMapView()
                    .environmentObject(vm)
            }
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
            quickActionsSection

            Section {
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
            } header: {
                Text(searchText.isEmpty ? "Barrios" : "Resultados (\(filteredBarrios.count))")
            }
        }
        .listStyle(.plain)
    }

    // MARK: - Selección rápida (dibujo, zonas y búsqueda)

    private var drawButton: some View {
        Button {
            showLassoMap = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "lasso")
                    .font(.title3)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Dibujar en el mapa")
                        .font(.subheadline.bold())
                    Text("Encierra con el dedo los barrios donde sí quieres trabajar")
                        .font(.caption2)
                        .opacity(0.8)
                }
                Spacer()
                Text("\(vm.allowedBarrioCount)/\(vm.catalog.barrios.count)")
                    .font(.caption.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.25), in: Capsule())
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color(red: 0.10, green: 0.45, blue: 0.32))
        }
        .buttonStyle(.plain)
    }

    private struct ZoneGroup: Identifiable {
        let id: String
        let ids: [String]
        let subzones: [(name: String, ids: [String])]
    }

    private var zoneGroups: [ZoneGroup] {
        var macroOrder: [String] = []
        var byMacro: [String: [BarrioItem]] = [:]
        for b in vm.catalog.barrios {
            let macro = BarrioSelection.macroZone(of: b.zone)
            if byMacro[macro] == nil { macroOrder.append(macro) }
            byMacro[macro, default: []].append(b)
        }
        return macroOrder.sorted().map { macro in
            let items = byMacro[macro] ?? []
            var subOrder: [String] = []
            var bySub: [String: [String]] = [:]
            for b in items {
                if bySub[b.zone] == nil { subOrder.append(b.zone) }
                bySub[b.zone, default: []].append(b.id)
            }
            let subs = subOrder.sorted().map { (name: $0, ids: bySub[$0] ?? []) }
            return ZoneGroup(id: macro, ids: items.map(\.id), subzones: subs.count > 1 ? subs : [])
        }
    }

    private func allowedCount(_ ids: [String]) -> Int {
        let blocked = Set(vm.targetConfig.blockedBarrioIds)
        return ids.reduce(0) { $0 + (blocked.contains($1) ? 0 : 1) }
    }

    private var quickActionsSection: some View {
        Section {
            HStack(spacing: 8) {
                Text("\(vm.allowedBarrioCount) de \(vm.catalog.barrios.count) permitidos")
                    .font(.caption.bold())
                    .foregroundStyle(.green)
                Spacer()
                smallButton("Todos", .green) { vm.allowAllBarrios() }
                smallButton("Ninguno", .red) { vm.blockAllBarrios() }
                Button {
                    vm.undoBarrioSelection()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.caption.bold())
                }
                .buttonStyle(.bordered)
                .disabled(!vm.canUndoSelection)
                .accessibilityLabel("Deshacer")
            }

            if !searchText.isEmpty && !filteredBarrios.isEmpty {
                let ids = filteredBarrios.map(\.id)
                HStack(spacing: 8) {
                    Text("\(allowedCount(ids))/\(ids.count) resultados permitidos")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.8))
                    Spacer()
                    smallButton("Permitir", .green) { vm.setBarrios(ids, allowed: true) }
                    smallButton("Vetar", .red) { vm.setBarrios(ids, allowed: false) }
                }
            }

            ForEach(zoneGroups) { group in
                zoneRow(name: group.id, ids: group.ids, bold: true, expandable: !group.subzones.isEmpty)
                if expandedZones.contains(group.id) {
                    ForEach(group.subzones, id: \.name) { sub in
                        zoneRow(name: sub.name, ids: sub.ids, bold: false, expandable: false)
                            .padding(.leading, 18)
                    }
                }
            }
        } header: {
            Text("Selección rápida por zona")
        }
    }

    private func zoneRow(name: String, ids: [String], bold: Bool, expandable: Bool) -> some View {
        HStack(spacing: 8) {
            Button {
                guard expandable else { return }
                withAnimation {
                    if expandedZones.contains(name) { expandedZones.remove(name) } else { expandedZones.insert(name) }
                }
            } label: {
                HStack(spacing: 6) {
                    if expandable {
                        Image(systemName: expandedZones.contains(name) ? "chevron.down" : "chevron.right")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(name)
                            .font(bold ? .caption.bold() : .caption)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text("\(allowedCount(ids)) de \(ids.count) permitidos")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .buttonStyle(.plain)
            Spacer()
            smallButton("Permitir", .green) { vm.setBarrios(ids, allowed: true) }
            smallButton("Vetar", .red) { vm.setBarrios(ids, allowed: false) }
        }
    }

    private func smallButton(_ title: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption2.bold())
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(color.opacity(0.22), in: Capsule())
                .foregroundStyle(color)
        }
        .buttonStyle(.plain)
    }
}
