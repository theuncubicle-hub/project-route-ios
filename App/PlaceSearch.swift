import MapKit
import SwiftUI

struct PlaceSearch: View {
    let title: String
    let select: (Place) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [Place] = []
    @State private var status = "Enter a name or address and tap Search."
    @State private var search: MKLocalSearch?

    var body: some View {
        NavigationStack {
            List {
                if results.isEmpty { Text(status).foregroundStyle(.secondary) }
                ForEach(results) { place in
                    Button {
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
                search?.cancel()
                search = nil
                results = []
                status = "Tap Search to find matching places."
            }
            .toolbar { Button("Cancel") { dismiss() } }
            .onDisappear { search?.cancel() }
        }
    }

    private func runSearch() {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        search?.cancel()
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
