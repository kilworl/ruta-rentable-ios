import MapKit
import SwiftUI

/// Pantalla para elegir barrios dibujando con el dedo sobre el mapa (lazo a mano alzada).
/// Lo que se elige aquí se guarda en \`TargetDestinationConfig.blockedBarrioIds\`, el mismo
/// modelo que usan ProfitCalculator y la extensión de transmisión.
struct BarrioLassoMapView: View {
    @EnvironmentObject private var vm: AppViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var cameraPosition: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 10.400, longitude: -75.505),
            span: MKCoordinateSpan(latitudeDelta: 0.14, longitudeDelta: 0.14)
        )
    )
    @State private var isDrawing = true
    @State private var mode: LassoSelectionMode = .onlyThese
    @State private var strokePoints: [CGPoint] = []
    @State private var lastLasso: [CLLocationCoordinate2D] = []
    @State private var lastLassoMode: LassoSelectionMode = .onlyThese
    @State private var toast: String?
    @State private var toastTask: Task<Void, Never>?
    @State private var confirmBlockAll = false

    private static let mapSpace = "lassoMap"
    private let background = Color(red: 0.05, green: 0.07, blue: 0.11)

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                modePicker
                MapReader { proxy in
                    ZStack {
                        map
                        if isDrawing {
                            drawingLayer(proxy: proxy)
                        }
                    }
                    .coordinateSpace(name: Self.mapSpace)
                    .overlay(alignment: .top) { hintOrToast }
                }
                bottomBar
            }
            .background(background)
            .navigationTitle("Dibujar sectores")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Listo") { dismiss() }
                        .bold()
                }
            }
            .confirmationDialog(
                "¿Vetar los \(vm.catalog.barrios.count) barrios?",
                isPresented: $confirmBlockAll,
                titleVisibility: .visible
            ) {
                Button("Vetar todos", role: .destructive) {
                    vm.blockAllBarrios()
                    showToast("Ningún barrio permitido. Dibuja dónde sí quieres ir.")
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Luego puedes dibujar con \"Agregar\" las zonas donde sí quieres trabajar. Puedes deshacerlo.")
            }
        }
    }

    // MARK: - Mapa

    private var map: some View {
        let blocked = Set(vm.targetConfig.blockedBarrioIds)
        let targetId = vm.targetConfig.targetBarrioId
        return Map(position: $cameraPosition, interactionModes: isDrawing ? [] : .all) {
            if lastLasso.count >= 3 {
                MapPolygon(coordinates: lastLasso)
                    .foregroundStyle(color(for: lastLassoMode).opacity(0.16))
                    .stroke(color(for: lastLassoMode), lineWidth: 2)
            }

            ForEach(vm.catalog.barrios) { barrio in
                let isBlocked = blocked.contains(barrio.id)
                let isTarget = barrio.id == targetId
                Annotation(barrio.name, coordinate: CLLocationCoordinate2D(latitude: barrio.lat, longitude: barrio.lng), anchor: .center) {
                    Button {
                        toggle(barrio)
                    } label: {
                        ZStack {
                            Circle()
                                .fill(isTarget ? Color.cyan : (isBlocked ? Color.red : Color.green))
                                .frame(width: isTarget ? 16 : 11, height: isTarget ? 16 : 11)
                                .overlay(Circle().stroke(.white.opacity(0.9), lineWidth: 1.5))
                        }
                        .frame(width: 26, height: 26)
                        .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(barrio.name), \(isBlocked ? "vetado" : "permitido")")
                }
                .annotationTitles(.hidden)
            }

            if let lat = vm.targetConfig.currentLat, let lng = vm.targetConfig.currentLng {
                Annotation("Estoy aquí", coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng)) {
                    Circle().fill(.blue).frame(width: 12, height: 12)
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
    }

    /// Capa transparente que captura el dedo y dibuja el trazo encima del mapa.
    private func drawingLayer(proxy: MapProxy) -> some View {
        ZStack {
            Color.black.opacity(0.001)
            Path { path in
                guard let first = strokePoints.first else { return }
                path.move(to: first)
                path.addLines(strokePoints)
                if strokePoints.count > 2 {
                    path.closeSubpath()
                }
            }
            .fill(color(for: mode).opacity(0.15))
            Path { path in
                guard let first = strokePoints.first else { return }
                path.move(to: first)
                path.addLines(strokePoints)
            }
            .stroke(color(for: mode), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.mapSpace))
                .onChanged { value in
                    if let last = strokePoints.last {
                        let dx = value.location.x - last.x, dy = value.location.y - last.y
                        if dx * dx + dy * dy < 9 { return }
                    }
                    strokePoints.append(value.location)
                }
                .onEnded { _ in
                    finishStroke(proxy: proxy)
                }
        )
    }

    private func finishStroke(proxy: MapProxy) {
        defer { strokePoints = [] }
        let thin = GeoPolygon.thinned(strokePoints, minDistance: 6, x: { Double($0.x) }, y: { Double($0.y) })
        guard thin.count >= 3 else {
            showToast("Dibuja una figura cerrada alrededor de los barrios")
            return
        }
        let coords = thin.compactMap { proxy.convert($0, from: .named(Self.mapSpace)) }
        guard coords.count >= 3 else { return }
        let polygon = coords.map { GeoPoint(lat: $0.latitude, lng: $0.longitude) }
        let count = vm.applyLasso(polygon, mode: mode)
        lastLasso = coords
        lastLassoMode = mode
        let plural = count == 1 ? "barrio" : "barrios"
        switch mode {
        case .add: showToast("+\(count) \(plural) permitidos")
        case .remove: showToast("\(count) \(plural) vetados")
        case .onlyThese: showToast("Solo \(count) \(plural) permitidos")
        }
    }

    private func toggle(_ barrio: BarrioItem) {
        vm.toggleBlockedBarrio(barrio)
        showToast("\(barrio.name): \(vm.isBlocked(barrio) ? "vetado" : "permitido")")
    }

    private func color(for mode: LassoSelectionMode) -> Color {
        switch mode {
        case .add: return .green
        case .remove: return .red
        case .onlyThese: return .cyan
        }
    }

    private func showToast(_ text: String) {
        toastTask?.cancel()
        withAnimation { toast = text }
        toastTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            guard !Task.isCancelled else { return }
            withAnimation { toast = nil }
        }
    }

    // MARK: - Controles

    private var modePicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("Qué hace el dibujo", selection: $mode) {
                ForEach(LassoSelectionMode.allCases) { m in
                    Text(m.label).tag(m)
                }
            }
            .pickerStyle(.segmented)
            Text(mode.explanation)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.75))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color(red: 0.08, green: 0.11, blue: 0.16))
    }

    private var hintOrToast: some View {
        Group {
            if let toast {
                Text(toast)
                    .foregroundStyle(.white)
            } else if isDrawing {
                Text("Dibuja con el dedo alrededor de los barrios")
                    .foregroundStyle(.white.opacity(0.9))
            } else {
                Text("Mueve el mapa o toca un punto para cambiarlo")
                    .foregroundStyle(.white.opacity(0.9))
            }
        }
        .font(.caption.bold())
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(.black.opacity(0.75), in: Capsule())
        .padding(.top, 10)
        .allowsHitTesting(false)
    }

    private var bottomBar: some View {
        VStack(spacing: 10) {
            HStack {
                Label("\(vm.allowedBarrioCount) de \(vm.catalog.barrios.count) barrios permitidos", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.bold())
                    .foregroundStyle(.green)
                Spacer()
                HStack(spacing: 8) {
                    legendDot(.green, "Sí")
                    legendDot(.red, "No")
                }
            }

            HStack(spacing: 8) {
                Button {
                    isDrawing.toggle()
                    strokePoints = []
                } label: {
                    Label(isDrawing ? "Mover mapa" : "Dibujar", systemImage: isDrawing ? "hand.draw" : "lasso")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(isDrawing ? .gray : color(for: mode))

                Button {
                    vm.undoBarrioSelection()
                    lastLasso = []
                    showToast("Cambio deshecho")
                } label: {
                    Label("Deshacer", systemImage: "arrow.uturn.backward")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(!vm.canUndoSelection)
            }

            HStack(spacing: 8) {
                Button {
                    vm.allowAllBarrios()
                    lastLasso = []
                    showToast("Todos los barrios permitidos")
                } label: {
                    Text("Seleccionar todo").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(.green)

                Button {
                    confirmBlockAll = true
                } label: {
                    Text("Ninguno").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(.red)
            }
        }
        .font(.subheadline)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color(red: 0.08, green: 0.11, blue: 0.16))
    }

    private func legendDot(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 9, height: 9)
            Text(text).font(.caption2).foregroundStyle(.white.opacity(0.75))
        }
    }
}
