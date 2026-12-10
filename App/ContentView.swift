import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var vm: AppViewModel

    var body: some View {
        TabView(selection: $vm.selectedTab) {
            RadarView()
                .tabItem {
                    Label("Inicio", systemImage: "dot.radiowaves.left.and.right")
                }
                .tag(0)

            SectorsView()
                .tabItem {
                    Label("Mapa y Sectores", systemImage: "map.fill")
                }
                .tag(1)

            EconomicsView()
                .tabItem {
                    Label("Renta", systemImage: "dollarsign.circle.fill")
                }
                .tag(2)

            HistoryView()
                .tabItem {
                    Label("Historial", systemImage: "clock.arrow.circlepath")
                }
                .tag(3)
        }
        .tint(Color(red: 0.13, green: 0.80, blue: 0.48))
        .onAppear {
            vm.locationManager.requestLocation()
        }
    }
}
