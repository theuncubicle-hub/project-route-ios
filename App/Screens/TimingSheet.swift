import SwiftUI

/// Leave now, leave at a time, or arrive by a time. Arriving works backward to when to leave.
struct TimingSheet: View {
    @Environment(TripStore.self) private var trip
    @Environment(\.dismiss) private var dismiss
    @State private var mode = Mode.now
    @State private var date = Date()
    @State private var finalStop: UUID?

    private enum Mode: String, CaseIterable, Identifiable {
        case now = "Leave Now", leave = "Leave At", arrive = "Arrive By"
        var id: String { rawValue }
    }

    /// With no separate end, the arrival time applies to a stop the user picks.
    private var picksFinalStop: Bool {
        mode == .arrive && !trip.stops.isEmpty && (trip.endKind == .open || trip.endKind == nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("When", selection: $mode) {
                        ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if mode != .now {
                        DatePicker(mode == .arrive ? "Arrive by" : "Leave at", selection: $date, in: Date()...)
                    }
                    if picksFinalStop {
                        Picker("Final stop", selection: $finalStop) {
                            ForEach(trip.stops) { Text(trip.displayName($0.id)).tag(Optional($0.id)) }
                        }
                    } else if mode == .arrive, trip.endChosen, let end = trip.end {
                        LabeledContent("Final stop", value: end.name)
                    }
                } footer: {
                    Text(footer)
                }
            }
            .navigationTitle("When")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
            }
            .onAppear(perform: fill)
        }
        .presentationDetents([.medium, .large])
    }

    private var footer: String {
        switch mode {
        case .now: return "Times are worked out from the moment you tap Optimize Route."
        case .leave: return "Shows when you'll reach each stop if you leave at this time."
        case .arrive: return "TidyRoute works backward from this time, using drive times and the time at each stop, to tell you when to leave. The final stop is always last."
        }
    }

    private func fill() {
        let soon = Date().addingTimeInterval(3600)
        date = max(trip.timing.date ?? soon, Date())
        switch trip.timing {
        case .now: mode = .now
        case .leaveAt: mode = .leave
        case .arriveBy: mode = .arrive
        }
        #if DEBUG
        if DemoTrip.screen == "timing" { mode = .arrive }
        #endif
        finalStop = (trip.finalPlace.flatMap { trip.stop($0.id) } ?? trip.stops.last)?.id
    }

    private func save() {
        // Whole minutes, so "12:45" means 12:45:00.
        let minute = Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
        switch mode {
        case .now: trip.setTiming(.now)
        case .leave: trip.setTiming(.leaveAt(minute))
        case .arrive: trip.setTiming(.arriveBy(minute), finalStop: picksFinalStop ? finalStop : nil)
        }
        dismiss()
    }
}

/// Saves the trip with everything needed to plan it again. Changing a saved trip can update it or make a new one.
struct SaveTripButton: View {
    @Environment(TripStore.self) private var trip
    @AppStorage(AppSettings.tripsKey) private var savedData = Data()
    @State private var naming = false
    @State private var name = ""

    var body: some View {
        Button(trip.isSaved ? "Saved in Trips" : "Save Trip",
               systemImage: trip.isSaved ? "checkmark" : "square.and.arrow.down") {
            name = trip.suggestedName
            naming = true
        }
        .disabled(trip.isSaved || trip.stops.isEmpty)
        .alert("Save Trip", isPresented: $naming) {
            TextField("Trip name", text: $name)
            if let id = existing {
                Button("Update Saved Trip") { save(id: id) }
                Button("Save as New Trip") { save(id: UUID()) }
            } else {
                Button("Save") { save(id: UUID()) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Keeps the stops, order, times and time at each stop on this iPhone. Open it any time from Trips.")
        }
    }

    private var existing: UUID? {
        trip.savedID.flatMap { id in SavedTrip.load(savedData).contains { $0.id == id } ? id : nil }
    }

    private func save(id: UUID) {
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let saved = trip.snapshot(id: id, name: typed.isEmpty ? nil : typed)
        savedData = SavedTrip.encode([saved] + SavedTrip.load(savedData).filter { $0.id != id })
        trip.markSaved(saved)
    }
}

/// A button showing the time at one stop. Tap it to pick a length or type any number of minutes.
struct StopMinutesMenu<Title: View>: View {
    let name: String
    @Binding var minutes: Int
    @ViewBuilder let title: () -> Title
    @State private var typing = false
    @State private var typed = ""

    var body: some View {
        Menu {
            Picker("Time at \(name)", selection: $minutes) {
                ForEach(StopMinutes.choices(including: minutes), id: \.self) { Text(StopMinutes.label($0)).tag($0) }
            }
            Button("Other…", systemImage: "keyboard") {
                typed = ""
                typing = true
            }
        } label: {
            title()
        }
        .accessibilityLabel("Time at \(name): \(StopMinutes.label(minutes))")
        .accessibilityHint("Changes how long you stay")
        .alert("Time at \(name)", isPresented: $typing) {
            TextField("Minutes", text: $typed).keyboardType(.numberPad)
            Button("Set") { if let value = Int(typed) { minutes = min(max(value, 0), 24 * 60) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("How many minutes will you be there?")
        }
    }
}

/// The compact time button on a stop row: "5 min" with a menu arrow.
struct StopMinutesButton: View {
    let name: String
    @Binding var minutes: Int

    var body: some View {
        StopMinutesMenu(name: name, minutes: $minutes) {
            HStack(spacing: 4) {
                Text(minutes == 0 ? "Add time" : Format.duration(Double(minutes) * 60))
                    .monospacedDigit()
                Image(systemName: "chevron.up.chevron.down").font(.caption2)
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Color.accentColor)
            .fixedSize()
            .padding(.horizontal, 10)
            .frame(minHeight: 44)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8))
        }
    }
}
