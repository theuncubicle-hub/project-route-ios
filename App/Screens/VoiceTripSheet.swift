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

    private enum Phase { case listening, thinking, review }

    struct Heard: Identifiable {
        let id = UUID()
        var query: String
        var errand: String
        var place: Place?
        var keep = true
    }

    struct PickedRule: Identifiable {
        let id = UUID()
        var first: UUID
        var then: UUID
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
                    Button("Cancel") { voice.stop(); dismiss() }
                }
            }
            .sheet(item: $changing) { item in
                PlaceSearch(title: "Choose Stop", initialQuery: item.query, near: reference?.coordinate) { place in
                    if let index = heard.firstIndex(where: { $0.id == item.id }) {
                        heard[index].place = place
                        heard[index].keep = true
                    }
                }
            }
        }
        .onAppear {
            guard !started else { return }
            started = true
            voice.keepFullText = true
            voice.limit = 60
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

            Text(voice.message ?? "Tell me every stop, and what has to happen first.")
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
                                Text(item.place?.name ?? "“\(item.query)” not found")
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
                    }
                }
            } header: {
                Text("Stops I heard")
            } footer: {
                Text("Tap a stop to pick a different location. Nearest matches are chosen first.")
            }

            if !rules.isEmpty {
                Section {
                    ForEach($rules) { $rule in
                        Toggle(isOn: $rule.keep) {
                            Label(ruleText(rule), systemImage: "arrow.down")
                        }
                    }
                } header: {
                    Text("Order")
                } footer: {
                    Text("Everything else is reordered to save you time.")
                }
            }

            Section {
                Text(text).foregroundStyle(.secondary)
                Button("Speak Again", systemImage: "mic") {
                    heard = []
                    rules = []
                    text = ""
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

    private func detail(_ item: Heard) -> String {
        guard let place = item.place else { return "Tap to search" }
        var parts: [String] = []
        if !item.errand.isEmpty { parts.append(item.errand.prefix(1).uppercased() + item.errand.dropFirst()) }
        if !place.address.isEmpty { parts.append(place.address) }
        if let reference {
            let miles = reference.distance(from: CLLocation(latitude: place.coordinate.latitude, longitude: place.coordinate.longitude)) / 1609.344
            parts.append(Format.miles(miles))
        }
        return parts.joined(separator: " · ")
    }

    private func ruleText(_ rule: PickedRule) -> String {
        let name: (UUID) -> String = { id in
            heard.first { $0.id == id }.map { $0.place?.name ?? $0.query } ?? ""
        }
        return "\(name(rule.first)) before \(name(rule.then))"
    }

    // MARK: Understanding

    private func understand() async {
        let spoken = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !spoken.isEmpty else { return }
        phase = .thinking
        let result = await TripUnderstanding.understand(spoken)
        usedAppleIntelligence = result.usedAppleIntelligence
        var items = result.trip.stops.enumerated().map { index, query in
            Heard(query: query, errand: result.errands.indices.contains(index) ? result.errands[index] : "")
        }
        for index in items.indices {
            items[index].place = await nearest(items[index].query)
            items[index].keep = items[index].place != nil
        }
        heard = items
        rules = result.trip.rules.map { PickedRule(first: items[$0.first].id, then: items[$0.then].id) }
        phase = .review
    }

    /// Nearest Apple Maps match to the trip start, or to this iPhone's last known location.
    private func nearest(_ query: String) async -> Place? {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.resultTypes = [.pointOfInterest, .address]
        if let reference {
            request.region = MKCoordinateRegion(center: reference.coordinate, latitudinalMeters: 40_000, longitudinalMeters: 40_000)
        }
        guard let items = try? await MKLocalSearch(request: request).start().mapItems, !items.isEmpty else { return nil }
        guard let reference else { return Place(item: items[0]) }
        let best = items.min {
            reference.distance(from: CLLocation(latitude: $0.placemark.coordinate.latitude, longitude: $0.placemark.coordinate.longitude))
                < reference.distance(from: CLLocation(latitude: $1.placemark.coordinate.latitude, longitude: $1.placemark.coordinate.longitude))
        }
        return best.map { Place(item: $0) }
    }

    private func confirm() {
        var added: [UUID: Place] = [:]
        for item in heard where item.keep {
            guard let place = item.place else { continue }
            trip.addStop(place)
            added[item.id] = place
        }
        for rule in rules where rule.keep {
            if let first = added[rule.first], let then = added[rule.then] {
                trip.addRule(first: first, then: then)
            }
        }
        dismiss()
    }
}
