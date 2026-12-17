import SwiftUI
import MapKit
import RouteCore

@main
struct ProjectRouteApp: App {
    var body: some Scene {
        WindowGroup {
            NavigationStack {
                Map().navigationTitle("Project Route")
            }
        }
    }
}
