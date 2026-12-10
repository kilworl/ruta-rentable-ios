import SwiftUI

struct SectorsView: View {
    @EnvironmentObject private var vm: AppViewModel
    @State private var searchText = ""
    @State private var showAddSheet = false
    @State private var newName = ""
    @State private var newCity = "Cartagena"
    @State private var newKeywords = ""
    @State private var newStatus: SectorStatus = .allowed

    private var filtered: [SectorZone] {
        guard !searchText.trimmingCharacters(in: .whitespaces).isEmpty else { return vm.sectors }
        let q = SectorMatcher.normalize(searchText)
        return vm.sectors.filter { zone in
            SectorMatcher.normalize(zone.name).contains(q)
                || zone.keywords.contains { SectorMatcher.normalize($0).contains(q) }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Reglas de sector") {
                    Toggle(isOn: Binding(
                        get: { vm.sectorFilter.strictMode },
                        set: { vm.sectorFilter.strictMode = $0; vm.saveSectorFilter() }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Solo aceptar en mis sectores")
                                .font(.subheadline.bold())
                            Text("Rechaza ofertas que caigan fuera de los sectores marcados en verde.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Toggle("Validar sector de recogida", isOn: Binding(
                        get: { vm.sectorFilter.checkPickup },
                        set: { vm.sectorFilter.checkPickup = $0; vm.saveSectorFilter() }
                    ))

                    Toggle("Validar sector de destino", isOn: Binding(
                        get: { vm.sectorFilter.checkDropoff },
                        set: { vm.sectorFilter.checkDropoff = $0; vm.saveSectorFilter() }
                    ))

                    Toggle("Rechazar si no reconoce el barrio", isOn: Binding(
                        get: { vm.sectorFilter.rejectWhenSectorUnknown },
                        set: { vm.sectorFilter.rejectWhenSectorUnknown = $0; vm.saveSectorFilter() }
                    ))
                }

                Section {
                    ForEach(filtered) { zone in
                        Button {
                            vm.cycleSectorStatus(zone)
                        } label: {
                            HStack(spacing: 12) {
                                Circle()
                                    .fill(statusColor(zone.status))
                                    .frame(width: 12, height: 12)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(zone.name)
                                        .font(.subheadline.bold())
                                        .foregroundStyle(.white)
                                    Text(zone.keywords.prefix(4).joined(separator: ", "))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Text(zone.status.label)
                                    .font(.caption.bold())
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(statusColor(zone.status).opacity(0.2), in: Capsule())
                                    .foregroundStyle(statusColor(zone.status))
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                vm.deleteSector(zone)
                            } label: {
                                Label("Borrar", systemImage: "trash")
                            }
                        }
                    }
                } header: {
                    Text("Toca un sector para cambiar (Permitido / Vetado / Neutro)")
                }

                Section {
                    Button("Restaurar sectores base de Cartagena") {
                        vm.resetDefaultSectors()
                    }
                    .foregroundStyle(.orange)
                }
            }
            .searchable(text: $searchText, prompt: "Buscar barrio o sector")
            .navigationTitle("Sectores")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAddSheet = true
                    } label: {
                        Label("Agregar", systemImage: "plus.circle.fill")
                    }
                }
            }
            .sheet(isPresented: $showAddSheet) {
                NavigationStack {
                    Form {
                        Section("Nuevo sector") {
                            TextField("Nombre del sector (ej. El Poblado)", text: $newName)
                            TextField("Ciudad", text: $newCity)
                            TextField("Palabras clave separadas por coma", text: $newKeywords)
                            Picker("Estado", selection: $newStatus) {
                                ForEach(SectorStatus.allCases, id: \.self) { status in
                                    Text(status.label).tag(status)
                                }
                            }
                        }
                        Section {
                            Text("Agrega nombres de avenidas, centros comerciales o barrios del sector para que el OCR lo detecte en menos de 2 milisegundos sin internet.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .navigationTitle("Agregar sector")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancelar") { showAddSheet = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Guardar") {
                                vm.addSector(
                                    name: newName,
                                    city: newCity,
                                    rawKeywords: newKeywords,
                                    status: newStatus
                                )
                                newName = ""
                                newKeywords = ""
                                showAddSheet = false
                            }
                            .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }
                }
            }
        }
    }

    private func statusColor(_ status: SectorStatus) -> Color {
        switch status {
        case .allowed: return Color(red: 0.13, green: 0.80, blue: 0.48)
        case .blocked: return Color(red: 0.95, green: 0.30, blue: 0.32)
        case .neutral: return Color.gray
        }
    }
}
