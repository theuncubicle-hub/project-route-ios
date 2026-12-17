import MapKit
import SwiftUI

/// Suggestions from Apple Maps while the user types, biased to nearby places.
@MainActor
final class SearchCompleter: NSObject, ObservableObject, @preconcurrency MKLocalSearchCompleterDelegate {
    @Published private(set) var results: [MKLocalSearchCompletion] = []
    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.pointOfInterest, .address, .query]
    }

    func update(_ fragment: String, near region: MKCoordinateRegion?) {
        if let region { completer.region = region }
        let text = fragment.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            completer.cancel()
            results = []
        } else {
            completer.queryFragment = text
        }
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        results = Array(completer.results.prefix(8))
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        results = []
    }
}

/// Find a place by typing, voice, Calendar or Reminders. Nothing is added until the user picks a result.
struct PlaceSearch: View {
    let title: String
    var autoVoice = false
    var importSource: LocationImport.Source?
    var initialQuery = ""
    /// Results are ranked by distance from here (the trip start), else from the device's last known location.
    var near: CLLocationCoordinate2D?
    /// When set, a chain or kind of place ("Starbucks", "coffee") can be added as "any location":
    /// the optimizer then picks the one that fits the route best.
    var selectFlexible: ((Place, FlexibleStop) -> Void)? = nil
    let select: (Place) -> Void

    @StateObject private var voice = VoiceInput()
    @StateObject private var completer = SearchCompleter()
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AppSettings.learnKey) private var learn = false
    @AppStorage(AppSettings.recentKey) private var recentQueries = Data()
    @AppStorage(AppSettings.recentPlacesKey) private var recentPlaces = Data()
    @AppStorage(AppSettings.storeKey) private var preferredStore = ""
    @FocusState private var focused: Bool
    @State private var query = ""
    @State private var results: [Place] = []
    @State private var resultsFor = ""
    @State private var searching = false
    @State private var note: String?
    @State private var search: MKLocalSearch?
    @State private var started = false

    private var isStop: Bool { title == "Add Stop" }

    private var reference: CLLocation? {
        if let near { return CLLocation(latitude: near.latitude, longitude: near.longitude) }
        let manager = CLLocationManager()
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: return manager.location
        default: return nil
        }
    }

    private var region: MKCoordinateRegion? {
        reference.map { MKCoordinateRegion(center: $0.coordinate, latitudinalMeters: 40_000, longitudinalMeters: 40_000) }
    }

    /// Places used before whose name or address matches what's typed.
    private var matchingRecents: [SavedPlace] {
        let all = PlaceBook.recents(recentPlaces)
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !text.isEmpty else { return Array(all.prefix(6)) }
        return Array(all.filter { $0.name.lowercased().contains(text) || ($0.address ?? "").lowercased().contains(text) }.prefix(4))
    }

    private var usualStops: [String] {
        let ideas = ([preferredStore] + (learn ? Routines.repeated(recentQueries) : [])).filter { !$0.isEmpty }
        return Array(Set(ideas)).sorted()
    }

    var body: some View {
        NavigationStack {
            List {
                if !results.isEmpty {
                    resultsSection
                } else {
                    if let note {
                        Section { Text(note).foregroundStyle(.secondary) }
                    }
                    if !matchingRecents.isEmpty {
                        Section(query.isEmpty ? "Recent" : "Used Before") {
                            ForEach(matchingRecents, id: \.self) { saved in
                                Button { choose(Place(saved: saved)) } label: {
                                    row(saved.name, saved.address ?? "", systemImage: "clock.arrow.circlepath")
                                }
                            }
                        }
                    }
                    if !completer.results.isEmpty && !query.isEmpty {
                        Section("Suggestions") {
                            ForEach(completer.results, id: \.self) { completion in
                                Button { open(completion) } label: {
                                    row(completion.title, completion.subtitle,
                                        systemImage: completion.subtitle.isEmpty ? "magnifyingglass" : "mappin.circle.fill")
                                }
                            }
                        }
                    }
                    if query.isEmpty && isStop && !usualStops.isEmpty {
                        Section("Your Usual Stops") {
                            ForEach(usualStops, id: \.self) { name in
                                Button { runSearch(name) } label: {
                                    row(name, "", systemImage: name == preferredStore ? "star.fill" : "arrow.triangle.2.circlepath")
                                }
                            }
                        }
                    }
                    if let importSource, query.isEmpty {
                        LocationImport(source: importSource) { runSearch($0) }
                    }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) { searchBar }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onChange(of: query) {
                if query != resultsFor {
                    results = []
                    note = nil
                }
                completer.update(query, near: region)
            }
            .onChange(of: voice.transcript) {
                if !voice.transcript.isEmpty { query = voice.transcript }
            }
            .onChange(of: voice.active) {
                if !voice.active, !voice.transcript.isEmpty { runSearch(voice.transcript) }
            }
            .onChange(of: phase) { if phase == .background { voice.stop() } }
            .onAppear {
                guard !started else { return }
                started = true
                if autoVoice {
                    voice.begin()
                } else if !initialQuery.isEmpty {
                    runSearch(initialQuery)
                } else if importSource == nil {
                    focused = true
                }
            }
            .onDisappear { search?.cancel(); voice.stop() }
        }
    }

    private var searchBar: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Store, place or address", text: $query)
                    .focused($focused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .onSubmit { runSearch(query) }
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .accessibilityLabel("Clear search")
                }
                Button {
                    if voice.active { voice.stop() } else { focused = false; voice.begin() }
                } label: {
                    Image(systemName: voice.active ? "stop.circle.fill" : "mic.fill")
                        .font(.title3)
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 36, height: 36)
                }
                .accessibilityLabel(voice.active ? "Stop listening" : "Speak a place")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12))
            if voice.active || voice.message != nil || searching {
                Text(searching ? "Searching…" : (voice.active ? "Listening… say a store or address" : (voice.message ?? "")))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var flexibleOption: FlexibleStop? {
        guard selectFlexible != nil else { return nil }
        return PlaceLookup.flexibleOption(query: resultsFor, items: results.map(\.item), near: reference, anyOfType: false)
    }

    private var resultsSection: some View {
        Section {
            if let option = flexibleOption, let selectFlexible {
                Button {
                    recentPlaces = PlaceBook.adding(Place(item: option.pool[0]).saved, to: recentPlaces)
                    selectFlexible(Place(item: option.pool[0]), option)
                    dismiss()
                } label: {
                    row("Any \(option.label)", "Best one on your route · \(option.pool.count) nearby",
                        systemImage: "sparkle.magnifyingglass")
                }
                .accessibilityHint("TidyRoute picks the location that saves the most time")
            }
            ForEach(results) { place in
                Button { choose(place) } label: {
                    HStack {
                        row(place.name, place.address, systemImage: "mappin.circle.fill")
                        if let miles = miles(to: place) {
                            Text(miles)
                                .font(.footnote)
                                .foregroundStyle(Color(.secondaryLabel))
                                .monospacedDigit()
                        }
                    }
                }
                .accessibilityHint("Adds this location")
            }
        } header: {
            Text(reference == nil ? "Choose the right location" : "Nearest first")
        } footer: {
            if isStop && resultsFor != preferredStore && results.count > 1 {
                Button("Remember \u{201C}\(resultsFor)\u{201D} as My Preferred Store") { preferredStore = resultsFor }
                    .font(.footnote)
            }
        }
    }

    private func row(_ title: String, _ subtitle: String, systemImage: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .foregroundStyle(Color.accentColor)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(Color(.label))
                if !subtitle.isEmpty {
                    Text(subtitle).font(.footnote).foregroundStyle(Color(.secondaryLabel)).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    private func miles(to place: Place) -> String? {
        guard let reference else { return nil }
        let distance = reference.distance(from: CLLocation(latitude: place.coordinate.latitude, longitude: place.coordinate.longitude))
        return Format.miles(distance / 1609.344)
    }

    private func choose(_ place: Place) {
        recentPlaces = PlaceBook.adding(place.saved, to: recentPlaces)
        if learn && isStop && !resultsFor.isEmpty {
            recentQueries = Routines.record(resultsFor, in: recentQueries)
        }
        select(place)
        dismiss()
    }

    /// A suggestion with an address goes straight in; a general one (like "Walmart") lists nearby matches.
    private func open(_ completion: MKLocalSearchCompletion) {
        run(MKLocalSearch.Request(completion: completion), label: completion.title, pickSingle: !completion.subtitle.isEmpty)
    }

    private func runSearch(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = trimmed
        run(request, label: trimmed, pickSingle: false)
    }

    private func run(_ request: MKLocalSearch.Request, label: String, pickSingle: Bool) {
        voice.stop()
        focused = false
        search?.cancel()
        if let region { request.region = region }
        request.resultTypes = [.pointOfInterest, .address]
        let current = MKLocalSearch(request: request)
        search = current
        searching = true
        note = nil
        resultsFor = label
        query = label
        Task { @MainActor in
            defer { if current === search { searching = false } }
            do {
                let response = try await current.start()
                guard current === search else { return }
                var places = response.mapItems.map { Place(item: $0) }
                if let reference {
                    places.sort {
                        reference.distance(from: CLLocation(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude))
                            < reference.distance(from: CLLocation(latitude: $1.coordinate.latitude, longitude: $1.coordinate.longitude))
                    }
                }
                if pickSingle, places.count == 1, let only = places.first {
                    choose(only)
                    return
                }
                results = places
                if places.isEmpty { note = "No matches for \u{201C}\(label)\u{201D}. Try adding a city or street." }
            } catch {
                guard current === search else { return }
                note = "Couldn't search Apple Maps. Check your connection and try again."
            }
        }
    }
}
