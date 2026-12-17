import SwiftUI

struct ArrivalWindow {
    var earliest = Date()
    var latest = Date().addingTimeInterval(3600)
}

/// One stop in the trip. Tapping it opens a menu: first, last, arrival time, cold items, remove.
struct StopRow: View {
    @Environment(TripStore.self) private var trip
    let place: Place
    @State private var editingArrival = false

    var body: some View {
        Menu {
            if trip.stops.count > 1 {
                if trip.isFirst(place) || trip.isLast(place) {
                    Button("Let App Decide", systemImage: "arrow.triangle.swap") { trip.letAppDecide(place) }
                }
                if !trip.isFirst(place) {
                    Button("Go Here First", systemImage: "1.circle") { trip.goFirst(place) }
                }
                if !trip.isLast(place) {
                    Button("Go Here Last", systemImage: "flag.checkered") { trip.goLast(place) }
                }
            }
            Button(trip.windows[place.id] == nil ? "Arrive By…" : "Change Arrival Time…", systemImage: "clock") {
                editingArrival = true
            }
            if trip.stops.count > 1 && !trip.isLast(place) {
                Button("Cold or Frozen Items (Go Last)", systemImage: "snowflake") { trip.goLast(place) }
            }
            Button("Remove Stop", systemImage: "trash", role: .destructive) { trip.remove(place) }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(place.name)
                        .foregroundStyle(Color(.label))
                    if !place.address.isEmpty {
                        Text(place.address)
                            .font(.footnote)
                            .foregroundStyle(Color(.secondaryLabel))
                            .lineLimit(1)
                    }
                    if let window = trip.windows[place.id] {
                        Label("Arrive by \(Format.time(window.latest))", systemImage: "clock")
                            .font(.footnote)
                            .foregroundStyle(Color.accentColor)
                    }
                }
                Spacer(minLength: 8)
                if trip.isFirst(place) { PinTag(text: "First") }
                if trip.isLast(place) { PinTag(text: "Last") }
                Image(systemName: "ellipsis.circle")
                    .foregroundStyle(Color(.tertiaryLabel))
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .accessibilityHint("Options for this stop: go first, go last, arrival time, remove")
        .sheet(isPresented: $editingArrival) {
            ArrivalSheet(place: place)
                .presentationDetents([.medium])
        }
    }
}

/// Small non-interactive tag for a pinned stop.
struct PinTag: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "pin.fill")
            .labelStyle(.titleAndIcon)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color.accentColor)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
            .accessibilityLabel("Pinned \(text.lowercased())")
    }
}

private struct ArrivalSheet: View {
    @Environment(TripStore.self) private var trip
    @Environment(\.dismiss) private var dismiss
    let place: Place
    @State private var window = ArrivalWindow()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Arrive after", selection: Binding(
                        get: { window.earliest },
                        set: { window = ArrivalWindow(earliest: $0, latest: max(window.latest, $0)) }
                    ))
                    DatePicker("Arrive by", selection: Binding(
                        get: { window.latest },
                        set: { window = ArrivalWindow(earliest: window.earliest, latest: max(window.earliest, $0)) }
                    ), in: window.earliest...)
                } footer: {
                    Text("For appointments or store hours you know. Uses drive time only, not time spent at each stop or future traffic.")
                }
                if trip.windows[place.id] != nil {
                    Section {
                        Button("Remove Arrival Time", role: .destructive) {
                            trip.setWindow(nil, for: place)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(place.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        trip.setWindow(window, for: place)
                        dismiss()
                    }
                }
            }
            .onAppear { if let saved = trip.windows[place.id] { window = saved } }
        }
    }
}
