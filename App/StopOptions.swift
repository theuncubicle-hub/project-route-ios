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
    @State private var choosingLocation = false

    var body: some View {
        Menu {
            if trip.stops.count > 1 {
                let others = trip.stops.filter { $0.id != place.id }
                Menu {
                    ForEach(others) { other in
                        Button(trip.displayName(other.id)) { trip.addRule(first: place, then: other) }
                            .disabled(trip.wouldConflict(first: place, then: other))
                    }
                } label: {
                    Label("Go Here Before…", systemImage: "arrow.down.to.line")
                }
                Menu {
                    ForEach(others) { other in
                        Button(trip.displayName(other.id)) { trip.addRule(first: other, then: place) }
                            .disabled(trip.wouldConflict(first: other, then: place))
                    }
                } label: {
                    Label("Go Here After…", systemImage: "arrow.up.to.line")
                }
                ForEach(trip.rules.filter { $0.first == place.id || $0.then == place.id }, id: \.self) { rule in
                    if let first = trip.stop(rule.first), let then = trip.stop(rule.then) {
                        Section("\(first.name) → \(then.name)") {
                            if rule.backToBack {
                                Button("Allow Stops in Between", systemImage: "arrow.down") { trip.toggleBackToBack(rule) }
                            } else if trip.canLinkBackToBack(first: first, then: then) {
                                Button("Go Straight There (Back-to-Back)", systemImage: "link") { trip.toggleBackToBack(rule) }
                            }
                            Button("Remove This Order", systemImage: "xmark.circle") { trip.removeRule(rule) }
                        }
                    }
                }
                if trip.isFirst(place) || trip.isLast(place) {
                    Button("Let App Decide", systemImage: "arrow.triangle.swap") { trip.letAppDecide(place) }
                }
                if !trip.isFirst(place) && trip.mustFollow(place).isEmpty {
                    Button("Go Here First", systemImage: "1.circle") { trip.goFirst(place) }
                }
                if !trip.isLast(place) && trip.mustPrecede(place).isEmpty {
                    Button("Go Here Last", systemImage: "flag.checkered") { trip.goLast(place) }
                }
            }
            if trip.flexible[place.id] != nil {
                Button("Choose Location…", systemImage: "mappin.and.ellipse") { choosingLocation = true }
            }
            StopMinutesPicker(place: place)
                .pickerStyle(.menu)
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
                    let option = trip.flexible[place.id]
                    Text(option.map { $0.locked ? place.name : "Any " + $0.label } ?? place.name)
                        .foregroundStyle(Color(.label))
                    if let option, option.locked {
                        Label("Your pick · " + (place.address.isEmpty ? "Choose Location to change" : place.address),
                              systemImage: "mappin")
                            .font(.footnote)
                            .foregroundStyle(Color(.secondaryLabel))
                            .lineLimit(1)
                    } else if option != nil {
                        Label(trip.plan == nil ? "Best location on your route" : "Best on route: \(place.address.isEmpty ? place.name : place.address)",
                              systemImage: "sparkle.magnifyingglass")
                            .font(.footnote)
                            .foregroundStyle(Color(.secondaryLabel))
                            .lineLimit(1)
                    } else if !place.address.isEmpty {
                        Text(place.address)
                            .font(.footnote)
                            .foregroundStyle(Color(.secondaryLabel))
                            .lineLimit(1)
                    }
                    ForEach(trip.rules.filter { $0.first == place.id }, id: \.self) { rule in
                        Label(rule.backToBack ? "Right before " + trip.displayName(rule.then)
                                              : "Sometime before " + trip.displayName(rule.then) + " · stops can come between",
                              systemImage: rule.backToBack ? "link" : "arrow.down")
                            .font(.footnote)
                            .foregroundStyle(Color.accentColor)
                            .lineLimit(2)
                    }
                    ForEach(trip.rules.filter { $0.then == place.id }, id: \.self) { rule in
                        Label(rule.backToBack ? "Right after " + trip.displayName(rule.first)
                                              : "Sometime after " + trip.displayName(rule.first) + " · stops can come between",
                              systemImage: rule.backToBack ? "link" : "arrow.up")
                            .font(.footnote)
                            .foregroundStyle(Color.accentColor)
                            .lineLimit(2)
                    }
                    if trip.minutes(at: place) > 0 && !(trip.isLast(place) && trip.endKind == .open) {
                        Label(StopMinutes.label(trip.minutes(at: place)) + " here", systemImage: "hourglass")
                            .font(.footnote)
                            .foregroundStyle(Color(.secondaryLabel))
                    }
                    if let window = trip.windows[place.id] {
                        Label("Arrive by \(Format.when(window.latest))", systemImage: "clock")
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
        .accessibilityHint("Options for this stop: go before or after another stop, go first or last, time here, arrival time, remove")
        .sheet(isPresented: $choosingLocation) {
            ChooseLocationSheet(place: place)
        }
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
                    Text("For appointments or store hours you know. Includes the time at each stop. Traffic can change.")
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
            .onAppear {
                if let saved = trip.windows[place.id] {
                    window = saved
                } else if let day = trip.timing.date {
                    window = ArrivalWindow(earliest: day.addingTimeInterval(-3600), latest: day)
                }
            }
        }
    }
}
