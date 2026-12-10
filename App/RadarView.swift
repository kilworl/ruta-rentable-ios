import SwiftUI

struct RadarView: View {
    @EnvironmentObject private var vm: AppViewModel

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    radarHeroCard
                    activeSectorSummaryCard

                    if let last = vm.lastVerdict {
                        verdictCard(last)
                    } else {
                        emptyVerdictCard
                    }

                    simulatorCard
                    howItWorksCard
                }
                .padding(16)
            }
            .background(Color(red: 0.05, green: 0.07, blue: 0.11))
            .navigationTitle("RutaRentable")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        vm.startLiveActivity()
                    } label: {
                        Label("Isla / Widget", systemImage: "platter.filled.top.iphone")
                            .font(.caption.bold())
                    }
                }
            }
        }
    }

    private var radarHeroCard: some View {
        VStack(spacing: 14) {
            HStack {
                HStack(spacing: 8) {
                    Circle()
                        .fill(vm.isRadarActive ? Color.green : Color.orange)
                        .frame(width: 10, height: 10)
                    Text(vm.isRadarActive ? "RADAR ACTIVO EN PANTALLA" : "RADAR EN ESPERA")
                        .font(.caption.bold())
                        .foregroundStyle(vm.isRadarActive ? .green : .orange)
                }
                Spacer()
                Text("OCR < 0.3s")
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
                    Text("Toca el botón para iniciar")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text("Selecciona «RutaRentable Radar» y pasa a Uber, DiDi o inDrive. Te avisamos en verde solo si conviene y está en tu sector.")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.75))
                }
            }

            if !vm.notificationsAuthorized {
                Button {
                    Task { await vm.requestNotificationPermission() }
                } label: {
                    Label("Activar notificaciones para ver el semáforo encima de Uber/DiDi", systemImage: "bell.badge.fill")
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

    private var activeSectorSummaryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(
                    vm.sectorFilter.strictMode ? "Filtro estricto de sector ACTIVO" : "Filtro estricto desactivado",
                    systemImage: "scope"
                )
                .font(.subheadline.bold())
                .foregroundStyle(vm.sectorFilter.strictMode ? .green : .secondary)
                Spacer()
                Text("\(vm.allowedSectors.count) permitidos")
                    .font(.caption.bold())
                    .foregroundStyle(.white.opacity(0.7))
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(vm.allowedSectors) { zone in
                        Text(zone.name)
                            .font(.caption.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.green.opacity(0.18), in: Capsule())
                            .foregroundStyle(Color(red: 0.45, green: 0.95, blue: 0.65))
                    }
                    ForEach(vm.blockedSectors) { zone in
                        Text("⛔ \(zone.name)")
                            .font(.caption.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.red.opacity(0.18), in: Capsule())
                            .foregroundStyle(Color(red: 1.0, green: 0.55, blue: 0.55))
                    }
                }
            }

            HStack(spacing: 12) {
                metricPill(label: "Mín. neto/km", value: CurrencyFormat.cop(vm.economics.minNetPerKm))
                metricPill(label: "Mín. neto/h", value: CurrencyFormat.cop(vm.economics.minNetPerHour))
                metricPill(label: "Costo/km", value: CurrencyFormat.cop(vm.economics.costPerKm))
            }
        }
        .padding(16)
        .background(Color(red: 0.09, green: 0.12, blue: 0.18), in: RoundedRectangle(cornerRadius: 18))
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
                Text("Recogida: \(v.offer.pickupAddress.isEmpty ? "—" : v.offer.pickupAddress) (\(v.sectorMatch.pickupSector ?? "Sin sector"))")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.8))
                Text("Destino: \(v.offer.dropoffAddress.isEmpty ? "—" : v.offer.dropoffAddress) (\(v.sectorMatch.dropoffSector ?? "Sin sector"))")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.8))
                Text("Distancia total: \(String(format: "%.1f", v.offer.totalKm)) km · Tiempo: \(Int(v.offer.totalMinutes)) min · Costo gas/desgaste: \(CurrencyFormat.cop(v.operatingCost))")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.55))
            }

            if !v.reasons.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(v.reasons, id: \.self) { reason in
                        Text("• \(reason)")
                            .font(.caption.bold())
                            .foregroundStyle(.white.opacity(0.85))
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

    private var emptyVerdictCard: some View {
        VStack(spacing: 8) {
            Image(systemName: "car.front.waves.up")
                .font(.largeTitle)
                .foregroundStyle(.white.opacity(0.4))
            Text("Aún no se ha evaluado ninguna oferta")
                .font(.subheadline.bold())
                .foregroundStyle(.white)
            Text("Activa el Radar arriba o usa el Simulador aquí abajo para probar cómo responde el semáforo y la notificación.")
                .font(.caption)
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity)
        .padding(22)
        .background(Color(red: 0.09, green: 0.12, blue: 0.18), in: RoundedRectangle(cornerRadius: 18))
    }

    private var simulatorCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Probar motor ahora (Simulador)")
                .font(.subheadline.bold())
                .foregroundStyle(.white)
            Text("Simula tarjetas reales de Uber, DiDi o inDrive para verificar tu filtro de sectores y el banner de notificación.")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.65))

            VStack(spacing: 8) {
                simButton(
                    title: "🟢 Rentable en sector (Bocagrande → Manga · $16.500)",
                    color: .green
                ) {
                    vm.simulateOffer(ocrLines: [
                        "UberX · Exclusivo",
                        "$ 16.500",
                        "4 min (1.1 km)",
                        "Av San Martin, Bocagrande",
                        "11 min (3.8 km)",
                        "Calle Real, Manga"
                    ])
                }

                simButton(
                    title: "🔴 Sector vetado aunque pague bien (Centro → El Pozón · $28.000)",
                    color: .red
                ) {
                    vm.simulateOffer(ocrLines: [
                        "DiDi Express",
                        "$ 28.000",
                        "3 min (0.9 km)",
                        "Centro Historico, Torre del Reloj",
                        "26 min (12.5 km)",
                        "El Pozon, Cartagena"
                    ])
                }

                simButton(
                    title: "🔴 Pérdida de dinero (inDrive · $7.000 · 9.5 km)",
                    color: .orange
                ) {
                    vm.simulateOffer(ocrLines: [
                        "inDrive · Ofrecer tarifa",
                        "COP 7.000",
                        "6 min (2.5 km)",
                        "Crespo, Cartagena",
                        "19 min (7.0 km)",
                        "Bocagrande, Carrera 3"
                    ])
                }
            }
        }
        .padding(16)
        .background(Color(red: 0.09, green: 0.12, blue: 0.18), in: RoundedRectangle(cornerRadius: 18))
    }

    private func simButton(title: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.bold())
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                .foregroundStyle(.white)
        }
    }

    private var howItWorksCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("¿Por qué es tan rápido?")
                .font(.caption.bold())
                .foregroundStyle(.white.opacity(0.85))
            Text("Todo el OCR (Apple Vision), el cálculo neto y el filtro de sectores corren 100% offline dentro de tu iPhone sin llamar servidores externos (~0.25s). Tú siempre decides tocar Aceptar para proteger tu cuenta de Uber/DiDi/inDrive.")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.6))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 14))
    }
}
