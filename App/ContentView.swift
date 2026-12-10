import SwiftUI

struct ContentView: View {
    var body: some View {
        TabView {
            RadarView()
                .tabItem {
                    Label("Radar", systemImage: "dot.radiowaves.left.and.right")
                }

            SectorsView()
                .tabItem {
                    Label("Sectores", systemImage: "map.fill")
                }

            EconomicsView()
                .tabItem {
                    Label("Renta", systemImage: "dollarsign.circle.fill")
                }

            HistoryView()
                .tabItem {
                    Label("Historial", systemImage: "clock.arrow.circlepath")
                }
        }
        .tint(Color(red: 0.13, green: 0.80, blue: 0.48))
    }
}
