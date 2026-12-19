import RouteCore
import SwiftUI

/// Start, stops, end and options for the current trip.
struct TripEditor: View {
    @Environment(TripStore.self) private var trip
    @State private var choosing: Endpoint?
    @State private var addingStop = false
    @State private var timing = false

    var body: some View {
        List {
            Section {
                EndpointRow(title: "Start", value: trip.startLabel, systemImage: "location.circle",
                            isSet: trip.start != nil) { choosing = .start }
            }

            Section {
                ForEach(trip.stops) { place in
                    StopRow(place: place)
                }
                .onDelete { trip.removeStops(at: $0) }
                .onMove { trip.moveStops(from: $0, to: $1) }
                Button {
                    addingStop = true
                } label: {
                    Label("Add Stop", systemImage: "plus.circle.fill")
                }
            } header: {
                Text("Stops")
            } footer: {
                Text(trip.stops.count > 1
                     ? "Tap the minutes to set how long you'll be at each stop. Tap a stop to set what must come first. We reorder everything else to save you time."
                     : "Add the places you need to go, in any order. Tap the minutes to set how long you'll be there.")
            }

            Section {
                EndpointRow(title: "End", value: trip.endValue, systemImage: "flag.checkered",
                            isSet: trip.endChosen) { choosing = .end }
                EndpointRow(title: "When", value: trip.timing.label, systemImage: "clock",
                            isSet: true, hint: "Leave now, leave at a time, or arrive by a time") { timing = true }
            } footer: {
                Text("Set an arrival time and TidyRoute tells you when to leave.")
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
                    SaveTripButton()
                    Button("Clear Trip", role: .destructive) { trip.clear() }
                }
            }
        }
        .navigationTitle("Your Trip")
        .toolbar {
            if trip.stops.count > 1 { EditButton() }
        }
        .endpointPicker($choosing)
        .sheet(isPresented: $timing) { TimingSheet() }
        .sheet(isPresented: $addingStop) {
            PlaceSearch(title: "Add Stop", near: trip.start?.coordinate,
                        selectFlexible: { trip.addStop($0, flexible: $1) }) { trip.addStop($0) }
        }
    }
}

/// A tappable Start or End row that opens the same pop-up.
struct EndpointRow: View {
    let title: String
    let value: String
    let systemImage: String
    let isSet: Bool
    var hint = "Choose current location, home, work or search"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 28)
                Text(title)
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                Text(value)
                    .foregroundStyle(isSet ? .secondary : Color.accentColor)
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title): \(value)")
        .accessibilityHint(hint)
    }
}
