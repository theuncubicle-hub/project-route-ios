import SwiftUI

/// Leave now, leave at a time, or arrive by a time. Arriving works backward to when to leave.
struct TimingSheet: View {
    @Environment(TripStore.self) private var trip
    @Environment(\.dismiss) private var dismiss
    @State private var mode = Mode.now
    @State private var date = Date()
    @State private var finalStop: UUID?

    private enum Mode: Hashable { case now, leave, arrive }

    /// With no separate end, the arrival time applies to a stop the user picks.
    private var picksFinalStop: Bool {
        mode == .arrive && !trip.stops.isEmpty && (trip.endKind == .open || trip.endKind == nil)
    }

    private var finalName: String? {
        if picksFinalStop { return finalStop.map { trip.displayName($0) } }
        return trip.endChosen ? trip.end?.name : nil
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "When?")
            ScrollView {
                VStack(spacing: 16) {
                    ChoiceBar(options: [(.now, "Leave now"), (.leave, "Leave at"), (.arrive, "Arrive by")], selection: $mode)
                    if mode != .now { clock }
                    Text(footer)
                        .font(.subheadline)
                        .foregroundStyle(Theme.quiet)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }
            Button(mode == .now ? "Leave now" : (mode == .leave ? "Set leave time" : "Set arrival time")) { save() }
                .buttonStyle(MainButtonStyle())
                .padding(16)
        }
        .background(Theme.ground.ignoresSafeArea())
        .onAppear(perform: fill)
    }

    private var clock: some View {
        VStack(spacing: 0) {
            VStack(spacing: 2) {
                Text(mode == .arrive ? "Be at \(finalName ?? "your last stop") by" : "Leave at")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center)
                Text(Format.time(date))
                    .font(Theme.display(56, .medium, relativeTo: .largeTitle))
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            .padding(.horizontal, 16)
            .padding(.top, 20)
            .accessibilityElement(children: .combine)
            DatePicker("Time", selection: $date, displayedComponents: .hourAndMinute)
                .datePickerStyle(.wheel)
                .labelsHidden()
                .frame(height: 150)
                .clipped()
            Theme.line.frame(height: 1)
            DatePicker(selection: $date, in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date) {
                Text("Day").lineLimit(1).minimumScaleFactor(0.5)
            }
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
            if picksFinalStop {
                Theme.line.frame(height: 1)
                HStack {
                    Text("Final stop").foregroundStyle(Theme.ink)
                    Spacer()
                    Picker("Final stop", selection: $finalStop) {
                        ForEach(trip.stops) { Text(Format.capitalized(trip.displayName($0.id))).tag(Optional($0.id)) }
                    }
                    .labelsHidden()
                }
                .padding(.leading, 16)
                .padding(.trailing, 6)
                .frame(minHeight: 50)
            }
        }
        .card()
    }

    private var past: Bool { mode != .now && date <= Date() }

    private var footer: String {
        if past { return "That time has passed, so it will be set for tomorrow." }
        switch mode {
        case .now: return "Times start when you tap Find the best route."
        case .leave: return "The route shows when you'll reach each stop."
        case .arrive: return "The route shows when to leave, counting your drives and the time at each stop."
        }
    }

    private func fill() {
        date = max(trip.timing.date ?? Date().addingTimeInterval(3600), Date())
        switch trip.timing {
        case .now: mode = .now
        case .leaveAt: mode = .leave
        case .arriveBy: mode = .arrive
        }
        #if DEBUG
        if DemoTrip.screen == "when" { mode = .arrive }
        #endif
        finalStop = (trip.finalPlace.flatMap { trip.stop($0.id) } ?? trip.stops.last)?.id
    }

    private func save() {
        // Whole minutes, so "12:45" means 12:45:00.
        var chosen = Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
        if past {
            let parts = Calendar.current.dateComponents([.hour, .minute], from: chosen)
            chosen = Calendar.current.nextDate(after: Date(), matching: parts, matchingPolicy: .nextTime) ?? chosen
        }
        switch mode {
        case .now: trip.setTiming(.now)
        case .leave: trip.setTiming(.leaveAt(chosen))
        case .arrive: trip.setTiming(.arriveBy(chosen), finalStop: picksFinalStop ? finalStop : nil)
        }
        dismiss()
    }
}

/// Saves the trip with everything needed to plan it again. Changing a saved trip can update it or make a new one.
private struct SaveTripDialog: ViewModifier {
    @Environment(TripStore.self) private var trip
    @AppStorage(AppSettings.tripsKey) private var savedData = Data()
    @Binding var isPresented: Bool
    @State private var name = ""

    func body(content: Content) -> some View {
        content
            .onChange(of: isPresented) { if isPresented { name = trip.suggestedName } }
            .alert("Save trip", isPresented: $isPresented) {
                TextField("Trip name", text: $name)
                if let id = existing {
                    Button("Update saved trip") { save(id: id) }
                    Button("Save as new trip") { save(id: UUID()) }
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
        // A copy starts without an alert, so one drive never alerts twice.
        if let old = existing, old != id { trip.copyWithoutAlert() }
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let saved = trip.snapshot(id: id, name: typed.isEmpty ? nil : typed)
        savedData = SavedTrip.encode([saved] + SavedTrip.load(savedData).filter { $0.id != id })
        trip.markSaved(saved)
    }
}

extension View {
    func saveTripDialog(_ isPresented: Binding<Bool>) -> some View {
        modifier(SaveTripDialog(isPresented: isPresented))
    }
}
