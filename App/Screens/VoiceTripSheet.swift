import MapKit
import RouteCore
import SwiftUI

/// "Tell me your stops": speak the whole trip once, review what was understood, then confirm.
struct VoiceTripSheet: View {
    /// Text to understand right away instead of listening (used for previews and screenshots).
    var initialText = ""

    @Environment(TripStore.self) private var trip
    @Environment(\.dismiss) private var dismiss
    @StateObject private var voice = VoiceInput()
    @State private var text = ""
    @State private var phase = Phase.listening
    @State private var heard: [Heard] = []
    @State private var rules: [PickedRule] = []
    @State private var usedAppleIntelligence = false
    @State private var changing: Heard?
    @State private var started = false
    /// Adding to the stops already heard instead of starting over.
    @State private var appending = false
    /// Everything said so far, across "Add More by Voice" rounds.
    @State private var saidBefore = ""
    @State private var addingManually = false
    /// A clock time that was said: arrive by (at `finalStop`) or leave at.
    @State private var timing: TripTiming?
    @State private var finalStop: UUID?

    private enum Phase { case listening, thinking, review }

    struct Heard: Identifiable {
        var id = UUID()
        var query: String
        var errand: String
        var place: Place?
        /// Set when any of several locations will do; the route picks the best one.
        var option: FlexibleStop?
        var keep = true
        /// Minutes to spend there, when said.
        var minutes: Int?
    }

    struct PickedRule: Identifiable {
        let id = UUID()
        var first: UUID
        var then: UUID
        var backToBack: Bool
        var keep = true
    }

    private var reference: CLLocation? {
        if let start = trip.start {
            return CLLocation(latitude: start.coordinate.latitude, longitude: start.coordinate.longitude)
        }
        let manager = CLLocationManager()
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: return manager.location
        default: return nil
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                switch phase {
                case .listening: listening
                case .thinking: thinking
                case .review: review
                }
            }
            .navigationTitle("Plan by Voice")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(appending && phase == .listening ? "Back" : "Cancel") {
                        voice.stop()
                        if appending && phase == .listening {
                            appending = false
                            phase = .review
                        } else {
                            dismiss()
                        }
                    }
                }
            }
            .sheet(isPresented: $addingManually) {
                PlaceSearch(title: "Add Stop", near: reference?.coordinate,
                            selectFlexible: { place, option in
                                heard.append(Heard(query: place.name, errand: "", place: place, option: option))
                            }) { place in
                    heard.append(Heard(query: place.name, errand: "", place: place))
                }
            }
            .sheet(item: $changing) { item in
                PlaceSearch(title: "Choose Stop", initialQuery: item.query, near: reference?.coordinate,
                            selectFlexible: { place, option in
                                if let index = heard.firstIndex(where: { $0.id == item.id }) {
                                    heard[index].place = place
                                    heard[index].option = option
                                    heard[index].keep = true
                                }
                            }) { place in
                    if let index = heard.firstIndex(where: { $0.id == item.id }) {
                        heard[index].place = place
                        heard[index].option = nil
                        heard[index].keep = true
                    }
                }
            }
        }
        .onAppear {
            guard !started else { return }
            started = true
            voice.keepFullText = true
            voice.limit = nil
            if initialText.isEmpty {
                voice.begin()
            } else {
                text = initialText
                Task { await understand() }
            }
        }
        .onChange(of: voice.transcript) { if !voice.transcript.isEmpty { text = voice.transcript } }
        .onDisappear { voice.stop() }
    }

    // MARK: Listening

    private var listening: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 12)
            Button {
                if voice.active { voice.stop() } else { voice.begin() }
            } label: {
                Image(systemName: voice.active ? "waveform" : "mic.fill")
                    .font(.system(size: 44, weight: .medium))
                    .symbolEffect(.variableColor.iterative, isActive: voice.active)
                    .foregroundStyle(.white)
                    .frame(width: 112, height: 112)
                    .background(Circle().fill(Color.accentColor))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(voice.active ? "Stop listening" : "Start listening")

            Text(appending ? "Say just the stops to add." : (voice.message ?? "Tell me every stop, and what has to happen first."))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            TextField("For example: Grab a coffee at Dunkin', drop it off at the school, then Hobby Lobby and the UPS Store.",
                      text: $text, axis: .vertical)
                .lineLimit(3...8)
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
                .accessibilityLabel("What you said")

            Button {
                voice.stop()
                Task { await understand() }
            } label: {
                Text("Done")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.roundedRectangle(radius: 14))
            .controlSize(.large)
            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Spacer()
        }
        .padding(.horizontal, 20)
        .background(Color(.systemGroupedBackground))
    }

    private var thinking: some View {
        VStack(spacing: 16) {
            ProgressView()
            Text("Finding your stops…")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
    }

    // MARK: Review

    private var review: some View {
        List {
            Section {
                ForEach($heard) { $item in
                    HStack(spacing: 12) {
                        Button {
                            item.keep.toggle()
                        } label: {
                            Image(systemName: item.keep ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(item.keep ? Color.accentColor : Color(.tertiaryLabel))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.keep ? "Included" : "Not included")

                        Button {
                            changing = item
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(title(item))
                                    .foregroundStyle(Color(.label))
                                Text(detail(item))
                                    .font(.footnote)
                                    .foregroundStyle(item.place == nil ? Color.accentColor : Color(.secondaryLabel))
                                    .lineLimit(2)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Choose a different location")

                        if item.place != nil {
                            StopMinutesButton(name: title(item), minutes: Binding(
                                get: { item.minutes ?? StopMinutes.usual }, set: { item.minutes = $0 }
                            ))
                        }
                    }
                }
            } header: {
                Text("Stops I heard")
            } footer: {
                Text("“Best on route” stops let TidyRoute pick the location that saves the most time. Tap a stop to choose one location instead, or tap the minutes to set how long you'll be there.")
            }

            if !rules.isEmpty {
                Section {
                    ForEach($rules) { $rule in
                        Toggle(isOn: $rule.keep) {
                            VStack(alignment: .leading, spacing: 4) {
                                Label(ruleText(rule), systemImage: rule.backToBack ? "link" : "arrow.down")
                                Button(rule.backToBack ? "Back-to-back · nothing in between" : "Anytime before · other stops can come between") {
                                    rule.backToBack.toggle()
                                }
                                .font(.footnote)
                                .buttonStyle(.borderless)
                                .accessibilityHint("Switches between back-to-back and anytime before")
                            }
                        }
                    }
                } header: {
                    Text("Order")
                } footer: {
                    Text("Everything else is reordered to save you time.")
                }
            }

            if let timing, let date = timing.date {
                Section {
                    let arriving = timing.kind == "arrive"
                    DatePicker(arriving ? "Arrive by" : "Leave at", selection: Binding(
                        get: { date }, set: { self.timing = TripTiming(kind: timing.kind, date: $0) }
                    ), in: min(date, Date())...)
                    if arriving {
                        Picker("Final stop", selection: $finalStop) {
                            ForEach(heard.filter { $0.keep && $0.place != nil }) { Text(title($0)).tag(Optional($0.id)) }
                        }
                    }
                    Button("Don't Use a Time", role: .destructive) { self.timing = nil }
                } header: {
                    Text("Time")
                } footer: {
                    Text(timing.kind == "arrive"
                         ? "The trip ends at this stop. Optimize Route shows when to leave."
                         : "Optimize Route shows when you reach each stop.")
                }
            }

            Section {
                Button("Add More by Voice", systemImage: "mic.badge.plus") {
                    appending = true
                    text = ""
                    phase = .listening
                    voice.begin()
                }
                .accessibilityHint("Keeps these stops and adds what you say next")
                Button("Add a Stop", systemImage: "plus.circle") { addingManually = true }
                    .accessibilityHint("Search for a place to add")
            } footer: {
                Text("Missed one? Say just the missing stops, or type one in.")
            }

            Section {
                Text(saidBefore).foregroundStyle(.secondary)
                Button("Start Over", systemImage: "arrow.counterclockwise") {
                    heard = []
                    rules = []
                    text = ""
                    saidBefore = ""
                    timing = nil
                    finalStop = nil
                    appending = false
                    phase = .listening
                    voice.begin()
                }
            } header: {
                Text("What you said")
            } footer: {
                Text(usedAppleIntelligence
                     ? "Understood with Apple Intelligence on this iPhone. Nothing was sent anywhere."
                     : "Understood with basic voice matching on this iPhone. Check each stop.")
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                confirm()
            } label: {
                Text(addTitle)
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.roundedRectangle(radius: 14))
            .controlSize(.large)
            .disabled(readyCount == 0)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(.bar)
        }
    }

    private var readyCount: Int { heard.filter { $0.keep && $0.place != nil }.count }

    private var addTitle: String {
        readyCount == 1 ? "Add 1 Stop" : "Add \(readyCount) Stops"
    }

    private func title(_ item: Heard) -> String {
        if let option = item.option { return "Any " + option.label }
        return item.place?.name ?? "“\(item.query)” not found"
    }

    private func detail(_ item: Heard) -> String {
        guard let place = item.place else { return "Tap to search" }
        var parts: [String] = []
        if !item.errand.isEmpty { parts.append(item.errand.prefix(1).uppercased() + item.errand.dropFirst()) }
        if let option = item.option {
            parts.append("Best on route · \(option.pool.count) nearby")
            return parts.joined(separator: " · ")
        }
        if !place.address.isEmpty { parts.append(place.address) }
        if let reference {
            let miles = reference.distance(from: CLLocation(latitude: place.coordinate.latitude, longitude: place.coordinate.longitude)) / 1609.344
            parts.append(Format.miles(miles))
        }
        return parts.joined(separator: " · ")
    }

    private func ruleText(_ rule: PickedRule) -> String {
        let name: (UUID) -> String = { id in
            heard.first { $0.id == id }.map { $0.option.map { "any " + $0.label } ?? $0.place?.name ?? $0.query } ?? ""
        }
        let text = "\(name(rule.first)) before \(name(rule.then))"
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    // MARK: Understanding

    private func understand() async {
        let spoken = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !spoken.isEmpty else { return }
        phase = .thinking
        saidBefore = appending && !saidBefore.isEmpty ? saidBefore + " · " + spoken : spoken
        let result = await TripUnderstanding.understand(spoken)
        usedAppleIntelligence = usedAppleIntelligence || result.usedAppleIntelligence
        var items = result.trip.stops.enumerated().map { index, query in
            Heard(query: query, errand: result.errands.indices.contains(index) ? result.errands[index] : "",
                  minutes: result.trip.minutes[index])
        }
        for index in items.indices {
            let kind = result.kinds.indices.contains(index) ? result.kinds[index] : .unknown
            if let found = await PlaceLookup.resolve(items[index].query, kind: kind, near: reference) {
                items[index].place = found.0
                items[index].option = found.1
            }
            items[index].keep = items[index].place != nil
        }
        let newRules = result.trip.rules.map {
            PickedRule(first: items[$0.first].id, then: items[$0.then].id, backToBack: $0.backToBack)
        }
        // Two names run together ("UPS Target"): split into two stops when both are real places nearby.
        // A split stop's order rules move to its first half.
        var expanded: [Heard] = []
        for item in items {
            if item.option == nil, let parts = await PlaceLookup.splitRunTogether(item.query, found: item.place, near: reference) {
                var first = true
                for part in parts {
                    // The first half keeps the original id so its order rules still point at it.
                    var piece = Heard(query: part.0, errand: first ? item.errand : "", place: part.1, option: part.2, minutes: item.minutes)
                    if first { piece.id = item.id }
                    expanded.append(piece)
                    first = false
                }
            } else {
                expanded.append(item)
            }
        }
        if appending {
            // Keep what was already heard; skip anything said twice.
            let fresh = expanded.filter { new in
                !heard.contains { old in
                    guard let a = old.place, let b = new.place else { return false }
                    return CLLocation(latitude: a.coordinate.latitude, longitude: a.coordinate.longitude)
                        .distance(from: CLLocation(latitude: b.coordinate.latitude, longitude: b.coordinate.longitude)) < 30
                        || (old.option != nil && old.option?.label == new.option?.label)
                }
            }
            let kept = Set(fresh.map(\.id))
            heard += fresh
            rules += newRules.filter { kept.contains($0.first) && kept.contains($0.then) }
        } else {
            heard = expanded
            rules = newRules
        }
        if let date = result.trip.arrive?.date(now: Date(), calendar: .current) {
            timing = .arriveBy(date)
            finalStop = result.trip.arriveStop.flatMap { items.indices.contains($0) ? items[$0].id : nil }
        } else if let date = result.trip.leave?.date(now: Date(), calendar: .current) {
            timing = .leaveAt(date)
        }
        // The time applies to a stop that was found, else the last one heard.
        let usable = heard.filter { $0.keep && $0.place != nil }
        if !usable.contains(where: { $0.id == finalStop }) { finalStop = usable.last?.id }
        appending = false
        phase = .review
    }

    private func confirm() {
        var added: [UUID: Place] = [:]
        for item in heard where item.keep {
            guard let place = item.place else { continue }
            trip.addStop(place, flexible: item.option)
            if let minutes = item.minutes { trip.setMinutes(minutes, at: place) }
            added[item.id] = place
        }
        for rule in rules where rule.keep {
            if let first = added[rule.first], let then = added[rule.then] {
                trip.addRule(first: first, then: then, backToBack: rule.backToBack)
            }
        }
        if let timing {
            if timing.kind == "arrive" {
                let last = finalStop.flatMap { added[$0] } ?? heard.last { added[$0.id] != nil }.flatMap { added[$0.id] }
                if trip.endKind != .open { trip.setEnd(.open) }
                trip.setTiming(timing, finalStop: last?.id)
            } else {
                trip.setTiming(timing)
            }
        }
        dismiss()
    }
}
