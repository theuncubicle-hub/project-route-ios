import MapKit
import SwiftUI

struct PlaceSearch: View {
    let title: String
    let select: (Place) -> Void
    @StateObject private var voice = VoiceInput()
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    @AppStorage("learn") private var learn = false
    @AppStorage("recentQueries") private var recent = Data()
    private var suggestions: [String] {
        (try? JSONDecoder().decode([String].self, from: recent)) ?? []
    }
    @AppStorage("preferredStore") private var preferredStore = ""
    @State private var query = ""
    @State private var results: [Place] = []
    @State private var status = "Enter a name or address and tap Search."
    @State private var searchQuery = ""
    @State private var search: MKLocalSearch?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button(voice.active ? "Stop listening" : "Speak destination",
                           systemImage: voice.active ? "stop.circle.fill" : "mic.circle.fill") {
                        if voice.active { voice.stop() } else { voice.begin() }
                    }
                    .font(.title3.bold())
                    .buttonStyle(.borderedProminent)
                    if let message = voice.message { Text(message).font(.caption) }
                    if !voice.active && !query.isEmpty {
                        Button("Search for " + query) { runSearch() }
                    }
                }
                if title == "Add stop" {
                    LocationImport(query: $query)
                    DisclosureGroup("Routine suggestions") {
                        Toggle("Learn on this device", isOn: $learn)
                            .onChange(of: learn) { if !learn { recent = Data() } }
                        Text("Suggest repeated stop searches from the last 20 confirmed stops. Turning this off deletes them.").font(.footnote)
                        if learn {
                            ForEach(suggestions.reduce(into: [String]()) { list, name in
                                if !list.contains(name) && suggestions.filter({ $0 == name }).count > 1 {
                                    list.append(name)
                                }
                            }, id: \.self) { name in
                                Button(name) { query = name }
                            }
                            Button("Delete routine data", role: .destructive) { recent = Data() }
                        }
                    }
                    Section("Preferred store") {
                        if !preferredStore.isEmpty {
                            Button("Search for " + preferredStore) {
                                query = preferredStore
                                Task { @MainActor in
                                    await Task.yield()
                                    runSearch()
                                }
                            }
                            Button("Forget store", role: .destructive) { preferredStore = "" }
                        }
                        if !results.isEmpty {
                            Button("Remember this search on this device") { preferredStore = query }
                        }
                        Text("Choose a result to confirm, or search for alternatives.").font(.caption)
                    }
                }
                if results.isEmpty { Text(status).foregroundStyle(.secondary) }
                ForEach(results) { place in
                    Button {
                        if learn && title == "Add stop" {
                            recent = (try? JSONEncoder().encode(Array(([query] + suggestions).prefix(20)))) ?? Data()
                        }
                        select(place)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading) {
                            Text(place.name)
                            Text(place.item.placemark.title ?? "").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle(title)
            .searchable(text: $query, prompt: "Store, place or address")
            .onSubmit(of: .search) { runSearch() }
            .onChange(of: query) {
                guard searchQuery != query || search == nil else { return }
                search?.cancel()
                search = nil
                results = []
                status = "Tap Search to find matching places."
            }
            .toolbar { Button("Cancel") { dismiss() } }
            .onChange(of: voice.transcript) {
                if !voice.transcript.isEmpty { query = voice.transcript }
            }
            .onChange(of: phase) { if phase == .background { voice.stop() } }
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
