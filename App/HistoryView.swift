import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var vm: AppViewModel

    private var acceptedCount: Int {
        vm.history.filter { $0.decision == .accept }.count
    }

    private var rejectedCount: Int {
        vm.history.filter { $0.decision == .reject }.count
    }

    private var avgAcceptedNetPerKm: Double {
        let accepted = vm.history.filter { $0.decision == .accept }
        guard !accepted.isEmpty else { return 0 }
        return accepted.map(\.netPerKm).reduce(0, +) / Double(accepted.count)
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Resumen de ofertas evaluadas") {
                    HStack {
                        kpi("Analizadas", "\(vm.history.count)", .white)
                        kpi("Rentables", "\(acceptedCount)", .green)
                        kpi("Rechazadas", "\(rejectedCount)", .red)
                        kpi("Prom. /km", CurrencyFormat.cop(avgAcceptedNetPerKm), .cyan)
                    }
                    .padding(.vertical, 6)
                }

                Section("Últimas ofertas") {
                    if vm.history.isEmpty {
                        Text("Aún no hay ofertas registradas. Usa el Radar o el Simulador para empezar.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(vm.history) { verdict in
                            HStack(spacing: 12) {
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(color(for: verdict.decision))
                                    .frame(width: 6, height: 46)
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack {
                                        Text("\(verdict.decision.title) · \(verdict.offer.platform.rawValue)")
                                            .font(.subheadline.bold())
                                            .foregroundStyle(color(for: verdict.decision))
                                        Spacer()
                                        Text("\(CurrencyFormat.cop(verdict.netProfit)) netos")
                                            .font(.subheadline.bold())
                                    }
                                    Text("\(CurrencyFormat.cop(verdict.offer.grossFare)) bruto · \(String(format: "%.1f", verdict.offer.totalKm)) km · \(CurrencyFormat.cop(verdict.netPerKm))/km")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    if let reason = verdict.reasons.first {
                                        Text(reason)
                                            .font(.caption2)
                                            .foregroundStyle(.orange)
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .navigationTitle("Historial")
            .toolbar {
                if !vm.history.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Limpiar") {
                            vm.clearHistory()
                        }
                        .foregroundStyle(.red)
                    }
                }
            }
            .refreshable {
                vm.reloadFromSharedStore()
            }
        }
    }

    private func kpi(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.headline.bold())
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func color(for decision: VerdictDecision) -> Color {
        switch decision {
        case .accept: return .green
        case .caution: return .orange
        case .reject: return .red
        }
    }
}
