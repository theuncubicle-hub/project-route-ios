import RouteCore
import SwiftUI

private enum EditorSearch: String, Identifiable {
    case start = "Choose Start"
    case stop = "Add Stop"
    case home = "Home"
    case work = "Work"
    case custom = "Where to End"

    var id: String { rawValue }
}

/// Start, stops, end and options for the current trip.
struct TripEditor: View {
    @Environment(TripStore.self) private var trip
    @StateObject private var location = StartLocation()
    @State private var search: EditorSearch?

    var body: some View {
        List {
            Section("Start") {
                Button {
                    search = .start
                } label: {
                    Label(trip.start?.name ?? "Choose a start", systemImage: "mappin.circle")
                }
                Button {
                    location.request()
                } label: {
                    Label("Use Current Location", systemImage: "location")
                }
                if let message = location.message {
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                }
            }

            Section {
                ForEach(trip.stops) { place in
                    StopOptions(place: place, window: Binding(
                        get: { trip.windows[place.id] },
                        set: { trip.setWindow($0, for: place) }
                    )) {
                        trip.makeLast(place)
                    }
                }
                .onDelete { trip.removeStops(at: $0) }
                .onMove { trip.moveStops(from: $0, to: $1) }
                Button {
                    search = .stop
                } label: {
                    Label("Add Stop", systemImage: "plus.circle.fill")
                }
            } header: {
                Text("Stops")
            } footer: {
                Text("Use Edit to reorder. Your order is compared with the optimized order.")
            }

            Section("Keep in Place") {
                Toggle("Keep first stop first", isOn: Binding(get: { trip.lockFirst }, set: { trip.setLockFirst($0) }))
                Toggle("Keep last stop last", isOn: Binding(get: { trip.lockLast }, set: { trip.setLockLast($0) }))
            }

            Section {
                ForEach(TripEnd.allCases) { kind in
                    Button {
                        switch kind {
                        case .open: trip.setEnd(.open)
                        case .home: search = .home
                        case .work: search = .work
                        case .custom: search = .custom
                        }
                    } label: {
                        HStack {
                            Label(label(for: kind), systemImage: icon(for: kind))
                                .foregroundStyle(.primary)
                            Spacer()
                            if trip.endKind == kind {
                                Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                    .accessibilityAddTraits(trip.endKind == kind ? .isSelected : [])
                }
            } header: {
                Text("Where should the trip end?")
            } footer: {
                Text("Home and Work ask for an address each time.")
            }

            Section {
                Picker("Optimize for", selection: Binding(get: { trip.objective }, set: { trip.setObjective($0) })) {
                    ForEach(Plan.Objective.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .disabled(!trip.windows.isEmpty)
            } footer: {
                Text(trip.windows.isEmpty
                     ? "Fuel cost uses your vehicle MPG and gas price from Settings."
                     : "Trips with arrival times optimize for time, for up to 15 stops.")
            }

            if !trip.stops.isEmpty {
                Section {
                    Button("Clear Trip", role: .destructive) { trip.clear() }
                }
            }
        }
        .navigationTitle("Trip")
        .toolbar { EditButton() }
        .sheet(item: $search) { role in
            PlaceSearch(title: role.rawValue) { place in
                switch role {
                case .start: location.cancel(); trip.setStart(place)
                case .stop: trip.addStop(place)
                case .home: trip.setEnd(.home, place: place)
                case .work: trip.setEnd(.work, place: place)
                case .custom: trip.setEnd(.custom, place: place)
                }
            }
        }
        .onChange(of: location.place?.id) {
            if let place = location.place { trip.setStart(place) }
        }
    }

    private func label(for kind: TripEnd) -> String {
        switch kind {
        case .open: return "At my last stop"
        case .home: return trip.endKind == .home ? "Home · " + (trip.end?.name ?? "") : "Home"
        case .work: return trip.endKind == .work ? "Work · " + (trip.end?.name ?? "") : "Work"
        case .custom: return trip.endKind == .custom ? (trip.end?.name ?? "Somewhere else") : "Somewhere else"
        }
    }

    private func icon(for kind: TripEnd) -> String {
        switch kind {
        case .open: return "flag.checkered"
        case .home: return "house"
        case .work: return "briefcase"
        case .custom: return "mappin.and.ellipse"
        }
    }
}
