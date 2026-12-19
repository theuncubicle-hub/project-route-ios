import SwiftUI

/// Which end of the trip is being chosen.
enum Endpoint: String, Identifiable {
    case start, end
    var id: String { rawValue }
}

private enum EndpointSearch: String, Identifiable {
    case start, end, setHome, setWork
    var id: String { rawValue }
}

extension View {
    /// A pop-up to choose the start, and a page to choose the end.
    func endpointPicker(_ choosing: Binding<Endpoint?>) -> some View {
        modifier(EndpointPicker(choosing: choosing))
    }
}

private struct EndpointPicker: ViewModifier {
    @Binding var choosing: Endpoint?
    @Environment(TripStore.self) private var trip
    @StateObject private var location = StartLocation()
    @AppStorage(AppSettings.homeKey) private var homeData = Data()
    @AppStorage(AppSettings.workKey) private var workData = Data()
    @State private var search: EndpointSearch?
    @State private var pendingEnd: Endpoint?
    /// Picked on the end page, done once that page has closed.
    @State private var next: EndSheet.Choice?
    @State private var showLocationProblem = false

    private var home: SavedPlace? { PlaceBook.place(homeData) }
    private var work: SavedPlace? { PlaceBook.place(workData) }

    func body(content: Content) -> some View {
        content
            .confirmationDialog("Where are you starting?",
                                isPresented: Binding(get: { choosing == .start }, set: { if !$0 && choosing == .start { choosing = nil } }),
                                titleVisibility: .visible) {
                Button("My current location") { location.request() }
                Button(home.map { "Home, \($0.name)" } ?? "Home (set it once)") { choose(.home, .start) }
                Button(work.map { "Work, \($0.name)" } ?? "Work (set it once)") { choose(.work, .start) }
                Button("Search for a place") { search = .start }
            }
            .sheet(isPresented: Binding(get: { choosing == .end }, set: { if !$0 && choosing == .end { choosing = nil } }), onDismiss: {
                switch next {
                case .home: choose(.home, .end)
                case .work: choose(.work, .end)
                case .search: search = .end
                case nil: break
                }
                next = nil
            }) {
                EndSheet(home: home, work: work) { next = $0 }
            }
            .sheet(item: $search) { role in
                PlaceSearch(title: title(role), near: trip.start?.coordinate) { place in
                    apply(role, place)
                }
            }
            .onChange(of: location.place?.id) {
                if let place = location.place { trip.setStart(place) }
            }
            .onChange(of: location.message) {
                if let message = location.message, message.hasPrefix("Location access") || message.hasPrefix("Couldn") {
                    showLocationProblem = true
                }
            }
            .alert("Current location unavailable", isPresented: $showLocationProblem) {
                Button("Search for a place") { search = .start }
                Button("OK", role: .cancel) {}
            } message: {
                Text(location.message ?? "")
            }
    }

    private enum Saved { case home, work }

    private func choose(_ saved: Saved, _ endpoint: Endpoint) {
        let place = saved == .home ? home : work
        guard let place else {
            pendingEnd = endpoint
            search = saved == .home ? .setHome : .setWork
            return
        }
        use(Place(saved: place), saved: saved, for: endpoint)
    }

    private func use(_ place: Place, saved: Saved?, for endpoint: Endpoint) {
        location.cancel()
        if endpoint == .start {
            trip.setStart(place)
        } else {
            switch saved {
            case .home: trip.setEnd(.home, place: place)
            case .work: trip.setEnd(.work, place: place)
            case nil: trip.setEnd(.custom, place: place)
            }
        }
    }

    private func title(_ role: EndpointSearch) -> String {
        switch role {
        case .start: return "Choose your start"
        case .end: return "Choose the end"
        case .setHome: return "Set Home"
        case .setWork: return "Set Work"
        }
    }

    private func apply(_ role: EndpointSearch, _ place: Place) {
        switch role {
        case .start: use(place, saved: nil, for: .start)
        case .end: use(place, saved: nil, for: .end)
        case .setHome:
            homeData = PlaceBook.encode(place.saved)
            use(place, saved: .home, for: pendingEnd ?? .end)
        case .setWork:
            workData = PlaceBook.encode(place.saved)
            use(place, saved: .work, for: pendingEnd ?? .end)
        }
    }
}
