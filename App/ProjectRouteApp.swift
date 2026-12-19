import SwiftUI

@main
struct ProjectRouteApp: App {
    @State private var trip = TripStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(trip)
                .task { await AdsController.shared.gatherConsent() }
        }
    }
}

struct RootView: View {
    enum Tab: Hashable { case home, trips, routines, settings }
    @State private var tab = Tab.home

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { HomeView() }
                .tabItem { Label("Home", systemImage: "house.fill") }
                .tag(Tab.home)
            NavigationStack { TripsView { tab = .home } }
                .tabItem { Label("Trips", systemImage: "map") }
                .tag(Tab.trips)
            NavigationStack { RoutinesView() }
                .tabItem { Label("Routines", systemImage: "clock.arrow.circlepath") }
                .tag(Tab.routines)
            NavigationStack { SettingsView() }
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(Tab.settings)
        }
        #if DEBUG
        .onAppear { if DemoTrip.seedTrips() { tab = .trips } }
        #endif
    }
}
