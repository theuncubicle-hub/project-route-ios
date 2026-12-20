import SwiftUI

@main
struct ProjectRouteApp: App {
    @State private var trip = TripStore()

    init() {
        Theme.registerFonts()
        Theme.styleBars()
        LeaveAlerts.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(trip)
                .tint(Theme.accent)
                .task { await AdsController.shared.gatherConsent() }
        }
    }
}

struct RootView: View {
    enum Tab: Hashable { case home, trips, routines, settings }
    @State private var tab = Tab.home
    @Environment(TripStore.self) private var trip

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { HomeView() }
                .tabItem { Label("Plan", systemImage: "point.topleft.down.to.point.bottomright.curvepath") }
                .tag(Tab.home)
            NavigationStack { TripsView { tab = .home } }
                .tabItem { Label("Trips", systemImage: "bookmark") }
                .tag(Tab.trips)
            NavigationStack { RoutinesView() }
                .tabItem { Label("Routines", systemImage: "clock") }
                .tag(Tab.routines)
            NavigationStack { SettingsView() }
                .tabItem { Label("Settings", systemImage: "slider.horizontal.3") }
                .tag(Tab.settings)
        }
        .onChange(of: LeaveAlerts.shared.opened, initial: true) { _, id in
            guard let id else { return }
            LeaveAlerts.shared.opened = nil
            guard let saved = SavedTrip.stored(id) else { return }
            trip.load(saved, fromAlert: true)
            tab = .home
        }
        #if DEBUG
        .onAppear {
            DemoTrip.seedSaved()
            switch DemoTrip.screen {
            case "trips": tab = .trips
            case "routines": tab = .routines
            case "settings": tab = .settings
            default: break
            }
        }
        #endif
    }
}
