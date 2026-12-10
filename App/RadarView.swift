import SwiftUI

struct RadarView: View {
    @EnvironmentObject private var vm: AppViewModel
    @State private var showGuide = true

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if showGuide {
                        quickGuideCard
                    }
                    routeSelectorCard
                    radarHeroCard

                    if let last = vm.lastVerdict {
                        verdictCard(last)
                    }

                    simulatorCard
                }
                .padding(16)
            }
            .background(Color(red: 0.05, green: 0.07, blue: 0.11))
            .navigationTitle("RutaRentable")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showGuide.toggle()
                    } label: {
                        Label("Guía", systemImage: "questionmark.circle")
                            .font(.subheadline)
                    }
                }
            }
        }
    }

    private var quickGuideCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Cómo funciona (ya viene configurado)", systemImage: "sparkles")
                    .font(.subheadline.bold())
                    .foregroundStyle(Color(red: 0.25, green: 0.90, blue: 0.60))
                Spacer()
                Button("Entendido") {
                    withAnimation { showGuide = false }
                }
                .font(.caption.bold())
                .foregroundStyle(.white.opacity(0.65))
            }

            guideStep("1", "Tomamos tu ubicación GPS para saber en qué barrio estás.")
            guideStep("2", "Elige abajo hacia qué sector de Cartagena quieres ir (210 barrios cargados).")
            guideStep("3", "Activa el Radar y pasa a Uber, DiDi o inDrive: te llega una notificación push en 🟢 verde solo si va hacia tu sector y te deja ganancia real.")
        }
        .padding(15)
        .background(Color(red: 0.08, green: 0.16, blue: 0.18), in: RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(Color(red: 0.13, green: 0.80, blue: 0.48).opacity(0.35), lineWidth: 1)
        )
    }

    private func guideStep(_ num: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(num)
                .font(.caption2.weight(.black))
                .frame(width: 20, height: 20)
                .background(Color(red: 0.13, green: 0.80, blue: 0.48), in: Circle())
                .foregroundStyle(.black)
            Text(text)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.88))
        }
    }

    private var routeSelectorCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Paso 1: Mi ubicación GPS
            HStack(spacing: 12) {
                Image(systemName: "location.fill")
                    .font(.title3)
                    .foregroundStyle(.cyan)
                    .frame(width: 38, height: 38)
                    .background(.cyan.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))

                VStack(alignment: .leading, spacing: 2) {
                    Text("PASO 1 · ESTOY EN")
                        .font(.caption2.bold())
                        .foregroundStyle(.white.opacity(0.55))
                    Text(vm.currentBarrio?.name ?? "Detectando barrio…")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text(vm.locationManager.statusText)
                        .font(.caption2)
                        .foregroundStyle(.cyan.opacity(0.85))
                }
                Spacer()
                Button {
                    vm.locationManager.requestLocation()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.subheadline.bold())
                        .padding(10)
                        .background(.white.opacity(0.08), in: Circle())
                        .foregroundStyle(.white)
                }
            }

            Divider().overlay(.white.opacity(0.1))

            // Paso 2: Destino elegido
            HStack(spacing: 12) {
                Image(systemName: "flag.checkered.circle.fill")
                    .font(.title3)
                    .foregroundStyle(Color(red: 0.13, green: 0.80, blue: 0.48))
                    .frame(width: 38, height: 38)
                    .background(Color.green.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))

                VStack(alignment: .leading, spacing: 2) {
                    Text("PASO 2 · VOY PARA ESTE SECTOR")
                        .font(.caption2.bold())
                        .foregroundStyle(.white.opacity(0.55))
                    Text(vm.targetBarrio?.name ?? "Modo libre (cualquier sector rentable)")
                        .font(.headline)
                        .foregroundStyle(.white)
                    if let target = vm.targetBarrio {
                        let distText = vm.distanceToTargetKm.map { String(format: "A %.1f km de ti · ", $0) } ?? ""
                        Text("\(distText)Radio \(String(format: "%.1f", vm.targetConfig.targetRadiusKm)) km · \(target.zone)")
                            .font(.caption2)
                            .foregroundStyle(.green.opacity(0.85))
                    } else {
                        Text("Toca un sector abajo o abre el mapa de 210 barrios")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                Spacer()
                if vm.targetBarrio != nil {
                    Button {
                        vm.selectTargetBarrio(nil)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.white.opacity(0.45))
                    }
                }
            }

            // Chips rápidos 1 toque
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(vm.catalog.popularBarrios) { barrio in
                        let selected = vm.targetConfig.targetBarrioId == barrio.id
                        Button {
                            vm.selectTargetBarrio(selected ? nil : barrio)
                        } label: {
                            Text(barrio.name)
                                .font(.caption.bold())
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(
                                    selected ? Color(red: 0.13, green: 0.80, blue: 0.48) : Color.white.opacity(0.08),
                                    in: Capsule()
                                )
                                .foregroundStyle(selected ? .black : .white)
                        }
                    }
                }
            }

            Button {
                vm.selectedTab = 1
            } label: {
                Label("Ver mapa de Cartagena y elegir entre 210 barrios", systemImage: "map.fill")
                    .font(.subheadline.bold())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
                    .foregroundStyle(.white)
            }
        }
        .padding(16)
        .background(Color(red: 0.09, green: 0.12, blue: 0.18), in: RoundedRectangle(cornerRadius: 20))
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(.white.opacity(0.08), lineWidth: 1)
        )
    }

    private var radarHeroCard: some View {
        VStack(spacing: 14) {
            HStack {
                HStack(spacing: 8) {
                    Circle()
                        .fill(vm.isRadarActive ? Color.green : Color.orange)
                        .frame(width: 10, height: 10)
                    Text(vm.isRadarActive ? "PASO 3 · RADAR ACTIVO" : "PASO 3 · ACTIVA EL RADAR")
                        .font(.caption.bold())
                        .foregroundStyle(vm.isRadarActive ? .green : .orange)
                }
                Spacer()
                Text("Push < 0.3s")
                    .font(.caption2.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.white.opacity(0.1), in: Capsule())
                    .foregroundStyle(.white.opacity(0.8))
            }

            HStack(spacing: 16) {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 0.08, green: 0.72, blue: 0.45), Color(red: 0.04, green: 0.45, blue: 0.35)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 72, height: 72)
                    BroadcastPickerButton(
                        preferredExtensionBundleId: "\(Bundle.main.bundleIdentifier ?? "co.rutarentable.app").broadcast"
                    )
                        .frame(width: 64, height: 64)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Toca aquí para encender el Radar")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text("Elige «RutaRentable Radar» y pasa a Uber, DiDi o inDrive. Recibirás Push Notifications arriba con el semáforo.")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.75))
                }
            }

            if !vm.notificationsAuthorized {
                Button {
                    Task { await vm.requestNotificationPermission() }
                } label: {
                    Label("Activar Push Notifications (obligatorio para ver alertas)", systemImage: "bell.badge.fill")
                        .font(.caption.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.orange.opacity(0.2), in: RoundedRectangle(cornerRadius: 12))
                        .foregroundStyle(.orange)
                }
            }
        }
        .padding(18)
        .background(Color(red: 0.09, green: 0.12, blue: 0.18), in: RoundedRectangle(cornerRadius: 22))
        .overlay(
            RoundedRectangle(cornerRadius: 22)
                .stroke(.white.opacity(0.08), lineWidth: 1)
        )
    }

    private func verdictCard(_ v: RideVerdict) -> some View {
        let accent: Color = switch v.decision {
        case .accept: Color(red: 0.10, green: 0.78, blue: 0.45)
        case .caution: Color.orange
        case .reject: Color(red: 0.92, green: 0.25, blue: 0.28)
        }

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(v.decision.title)
                    .font(.title2.weight(.black))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .background(accent, in: Capsule())
                Text(v.offer.platform.rawValue)
                    .font(.caption.bold())
                    .foregroundStyle(.white.opacity(0.75))
                Spacer()
                Text(CurrencyFormat.cop(v.offer.grossFare))
                    .font(.title3.bold())
                    .foregroundStyle(.white)
            }

            Text(v.headline)
                .font(.subheadline.bold())
                .foregroundStyle(accent)

            HStack(spacing: 10) {
                metricPill(label: "Ganancia neta", value: CurrencyFormat.cop(v.netProfit))
                metricPill(label: "Neto / km", value: CurrencyFormat.cop(v.netPerKm))
                metricPill(label: "Neto / hora", value: CurrencyFormat.cop(v.netPerHour))
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Recogida: \(v.sectorMatch.pickupSector ?? v.offer.pickupAddress)")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.85))
                Text("Destino: \(v.sectorMatch.dropoffSector ?? v.offer.dropoffAddress)")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.85))
            }

            if !v.reasons.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(v.reasons, id: \.self) { reason in
                        Text("• \(reason)")
                            .font(.caption.bold())
                            .foregroundStyle(.white.opacity(0.9))
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(accent.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(16)
        .background(Color(red: 0.09, green: 0.12, blue: 0.18), in: RoundedRectangle(cornerRadius: 20))
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(accent.opacity(0.6), lineWidth: 1.5)
        )
    }

    private func metricPill(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.55))
            Text(value)
                .font(.caption.bold())
                .foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
    }

    private var simulatorCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Probar Push Notification ahora")
                .font(.subheadline.bold())
                .foregroundStyle(.white)
            Text("Toca para simular una oferta real desde tu ubicación actual y ver cómo te avisa la notificación arriba:")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.65))

            Button {
                vm.simulateOfferToSelectedTarget()
            } label: {
                let dest = vm.targetBarrio?.name ?? "Manga"
                Text("🟢 Probar buena oferta hacia \(dest)")
                    .font(.caption.bold())
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Color.green.opacity(0.18), in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(.white)
            }

            Button {
                vm.simulateBadOfferOutsideSector()
            } label: {
                Text("🔴 Probar oferta mala / fuera de sector")
                    .font(.caption.bold())
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Color.red.opacity(0.18), in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(.white)
            }
        }
        .padding(16)
        .background(Color(red: 0.09, green: 0.12, blue: 0.18), in: RoundedRectangle(cornerRadius: 18))
    }
}
