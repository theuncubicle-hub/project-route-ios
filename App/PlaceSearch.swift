import MapKit
import SwiftUI

/// Find a place by voice, typing, Calendar or Reminders. Nothing is added until the user picks a result.
struct PlaceSearch: View {
    let title: String
    var autoVoice = false
    var importSource: LocationImport.Source?
    var initialQuery = ""
    let select: (Place) -> Void

    @StateObject private var voice = VoiceInput()
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AppSettings.learnKey) private var learn = false
    @AppStorage(AppSettings.recentKey) private var recent = Data()
    @AppStorage(AppSettings.storeKey) private var preferredStore = ""
    @State private var query = ""
    @State private var results: [Place] = []
    @State private var status = "Type a store, place or address, then tap Search."
    @State private var searchQuery = ""
    @State private var search: MKLocalSearch?
    @State private var started = false

    private var isStop: Bool { title == "Add Stop" }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        if voice.active { voice.stop() } else { voice.begin() }
                    } label: {
                        Label(voice.active ? "Stop Listening" : "Speak a Place",
                              systemImage: voice.active ? "stop.circle.fill" : "mic.circle.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.roundedRectangle(radius: 12))
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    if let message = voice.message {
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    }
                    if !voice.active && !query.isEmpty && searchQuery != query {
                        Button("Search for “\(query)”", systemImage: "magnifyingglass") { runSearch() }
                    }
                }

                if let importSource {
                    LocationImport(source: importSource, query: $query)
                }

                if isStop && results.isEmpty && query.isEmpty {
                    let suggestions = ([preferredStore] + (learn ? Routines.repeated(recent) : []))
                        .filter { !$0.isEmpty }
                    if !suggestions.isEmpty {
                        Section("Suggestions") {
                            ForEach(Array(Set(suggestions)).sorted(), id: \.self) { name in
                                Button {
                                    query = name
                                    Task { @MainActor in
                                        await Task.yield()
                                        runSearch()
                                    }
                                } label: {
                                    Label(name, systemImage: name == preferredStore ? "star" : "clock.arrow.circlepath")
                                }
                            }
                        }
                    }
                }

                Section {
                    if results.isEmpty {
                        Text(status).foregroundStyle(.secondary)
                    }
                    ForEach(results) { place in
                        Button {
                            if learn && isStop {
                                recent = Routines.record(searchQuery, in: recent)
                            }
                            select(place)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(place.name).foregroundStyle(.primary)
                                Text(place.address).font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityHint("Adds this location")
                    }
                } header: {
                    if !results.isEmpty { Text("Choose the right location") }
                } footer: {
                    if isStop && !results.isEmpty && searchQuery != preferredStore {
                        Button("Remember This Search as My Preferred Store") { preferredStore = searchQuery }
                            .font(.footnote)
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Store, place or address")
            .onSubmit(of: .search) { runSearch() }
            .onChange(of: query) {
                guard searchQuery != query || search == nil else { return }
                search?.cancel()
                search = nil
                results = []
                status = "Tap Search to find matching places."
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onChange(of: voice.transcript) {
                if !voice.transcript.isEmpty { query = voice.transcript }
            }
            .onChange(of: phase) { if phase == .background { voice.stop() } }
            .onAppear {
                guard !started else { return }
                started = true
                if autoVoice { voice.begin() }
                if !initialQuery.isEmpty {
                    query = initialQuery
                    Task { @MainActor in
                        await Task.yield()
                        runSearch()
                    }
                }
            }
            .onDisappear { search?.cancel(); voice.stop() }
        }
    }

    private func runSearch() {
        guard !voice.active, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        search?.cancel()
        searchQuery = query
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        let current = MKLocalSearch(request: request)
        search = current
        results = []
        status = "Searching…"
        Task { @MainActor in
            do {
                let response = try await current.start()
                guard current === search else { return }
                results = response.mapItems.map { Place(item: $0) }
                status = "No matches. Try a more specific address."
            } catch {
                guard current === search else { return }
                status = "Search unavailable or no matches. Try again."
            }
        }
    }
}
