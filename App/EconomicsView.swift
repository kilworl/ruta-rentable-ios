import SwiftUI

struct EconomicsView: View {
    @EnvironmentObject private var vm: AppViewModel
    @State private var fuelPricePerGallon: Double = 15800
    @State private var kmPerGallon: Double = 38
    @State private var maintenancePerKm: Double = 330

    private var estimatedCostPerKm: Double {
        (fuelPricePerGallon / max(kmPerGallon, 1)) + maintenancePerKm
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Perfil rápido de vehículo (1 toque)") {
                    HStack(spacing: 10) {
                        Button {
                            vm.economics.costPerKm = 250
                            vm.economics.minNetPerKm = 900
                            vm.economics.minNetPerHour = 18000
                            vm.economics.minGrossFare = 4500
                            vm.economics.maxPickupKm = 2.5
                            vm.saveEconomics()
                        } label: {
                            Label("Moto", systemImage: "bicycle")
                                .font(.subheadline.bold())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(
                                    vm.economics.costPerKm <= 400 ? Color(red: 0.13, green: 0.80, blue: 0.48) : Color.white.opacity(0.08),
                                    in: RoundedRectangle(cornerRadius: 12)
                                )
                                .foregroundStyle(vm.economics.costPerKm <= 400 ? .black : .white)
                        }
                        .buttonStyle(.plain)

                        Button {
                            vm.economics.costPerKm = 750
                            vm.economics.minNetPerKm = 1800
                            vm.economics.minNetPerHour = 28000
                            vm.economics.minGrossFare = 7500
                            vm.economics.maxPickupKm = 3.5
                            vm.saveEconomics()
                        } label: {
                            Label("Carro", systemImage: "car.fill")
                                .font(.subheadline.bold())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(
                                    vm.economics.costPerKm > 400 ? Color(red: 0.13, green: 0.80, blue: 0.48) : Color.white.opacity(0.08),
                                    in: RoundedRectangle(cornerRadius: 12)
                                )
                                .foregroundStyle(vm.economics.costPerKm > 400 ? .black : .white)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 4)
                }

                Section("Tu meta de ganancia NETA (sin perder plata)") {
                    stepperRow(
                        title: "Mínimo neto por km",
                        value: $vm.economics.minNetPerKm,
                        step: 100,
                        range: 500...10000,
                        formatted: "\(CurrencyFormat.cop(vm.economics.minNetPerKm))/km"
                    )
                    stepperRow(
                        title: "Mínimo neto por hora",
                        value: $vm.economics.minNetPerHour,
                        step: 2000,
                        range: 10000...120000,
                        formatted: "\(CurrencyFormat.cop(vm.economics.minNetPerHour))/h"
                    )
                    stepperRow(
                        title: "Tarifa bruta mínima",
                        value: $vm.economics.minGrossFare,
                        step: 500,
                        range: 4000...50000,
                        formatted: CurrencyFormat.cop(vm.economics.minGrossFare)
                    )
                    stepperRow(
                        title: "Recogida máxima",
                        value: $vm.economics.maxPickupKm,
                        step: 0.5,
                        range: 0.5...15,
                        formatted: String(format: "%.1f km", vm.economics.maxPickupKm)
                    )
                }

                Section("Costos reales de tu vehículo") {
                    stepperRow(
                        title: "Costo operativo / km",
                        value: $vm.economics.costPerKm,
                        step: 50,
                        range: 150...3000,
                        formatted: "\(CurrencyFormat.cop(vm.economics.costPerKm))/km"
                    )
                    stepperRow(
                        title: "Comisión inDrive (%)",
                        value: $vm.economics.indriveCommissionPercent,
                        step: 1,
                        range: 0...35,
                        formatted: "\(Int(vm.economics.indriveCommissionPercent))%"
                    )
                }

                Section("Calculadora rápida de costo/km") {
                    HStack {
                        Text("Galón de gasolina")
                        Spacer()
                        Text(CurrencyFormat.cop(fuelPricePerGallon)).bold()
                    }
                    Slider(value: $fuelPricePerGallon, in: 10000...22000, step: 200)

                    HStack {
                        Text("Rendimiento del carro")
                        Spacer()
                        Text("\(Int(kmPerGallon)) km/gal").bold()
                    }
                    Slider(value: $kmPerGallon, in: 20...70, step: 1)

                    HStack {
                        Text("Aceite, llantas y desgaste/km")
                        Spacer()
                        Text(CurrencyFormat.cop(maintenancePerKm)).bold()
                    }
                    Slider(value: $maintenancePerKm, in: 100...900, step: 10)

                    Button {
                        vm.economics.costPerKm = (estimatedCostPerKm / 50).rounded() * 50
                        vm.saveEconomics()
                    } label: {
                        HStack {
                            Text("Aplicar costo calculado")
                            Spacer()
                            Text("\(CurrencyFormat.cop(estimatedCostPerKm))/km")
                                .bold()
                        }
                    }
                }

                Section("Alertas en conducción") {
                    Toggle("Aviso sonoro al evaluar oferta", isOn: $vm.economics.playSoundAlert)
                    Toggle("Notificar también ofertas rechazadas", isOn: $vm.economics.notifyRejectedOffers)
                }
            }
            .onChange(of: vm.economics) { _, _ in
                vm.saveEconomics()
            }
            .navigationTitle("Rentabilidad")
        }
    }

    private func stepperRow(
        title: String,
        value: Binding<Double>,
        step: Double,
        range: ClosedRange<Double>,
        formatted: String
    ) -> some View {
        Stepper(value: value, in: range, step: step) {
            HStack {
                Text(title)
                    .font(.subheadline)
                Spacer()
                Text(formatted)
                    .font(.subheadline.bold())
                    .foregroundStyle(Color(red: 0.13, green: 0.80, blue: 0.48))
            }
        }
    }
}
