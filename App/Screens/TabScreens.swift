import RouteCore
import SwiftUI

/// Saved trips, stored only on this device.
struct TripsView: View {
    @Environment(TripStore.self) private var trip
    @AppStorage(AppSettings.tripsKey) private var data = Data()
    let openHome: () -> Void

    /// Planned trips still ahead come first, soonest at the top, then the rest, newest first.
    private var trips: [SavedTrip] {
        let all = SavedTrip.load(data)
        let ahead = all.filter { $0.upcoming != nil }.sorted { ($0.leaves ?? .distantFuture) < ($1.leaves ?? .distantFuture) }
        return ahead + all.filter { $0.upcoming == nil }
    }

    var body: some View {
        List {
            ForEach(trips) { saved in
                Button {
                    trip.load(saved)
                    openHome()
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(saved.title)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                        if let upcoming = saved.upcoming {
                            Label(upcoming, systemImage: "clock")
                                .font(.subheadline)
                                .foregroundStyle(Color.accentColor)
                        }
                        Text(Format.stops(saved.stops.count) + " · Saved " + saved.date.formatted(date: .abbreviated, time: .omitted))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }
                .accessibilityHint("Opens this trip and updates its drive times")
            }
            .onDelete { offsets in
                var list = trips
                list.remove(atOffsets: offsets)
                data = SavedTrip.encode(list)
            }
        }
        .overlay {
            if trips.isEmpty {
                ContentUnavailableView("No Saved Trips", systemImage: "map",
                                       description: Text("Plan a trip for now or later, then tap Save Trip to keep it here."))
            }
        }
        .navigationTitle("Trips")
        .toolbar { if !trips.isEmpty { EditButton() } }
    }
}

/// Routine learning and the preferred store. Off by default, on-device only.
struct RoutinesView: View {
    @Environment(TripStore.self) private var trip
    @AppStorage(AppSettings.learnKey) private var learn = false
    @AppStorage(AppSettings.recentKey) private var recent = Data()
    @AppStorage(AppSettings.storeKey) private var preferredStore = ""
    @State private var searching: String?

    var body: some View {
        List {
            Section {
                Toggle("Learn My Routines", isOn: $learn)
                    .onChange(of: learn) { if !learn { recent = Data() } }
            } footer: {
                Text("Suggests stops you add more than once, from your last 20 confirmed stops. Kept on this iPhone. Turning this off deletes them.")
            }

            if learn {
                Section("Suggested Stops") {
                    let suggestions = Routines.repeated(recent)
                    if suggestions.isEmpty {
                        Text("Stops you add more than once will appear here.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(suggestions, id: \.self) { name in
                        Button {
                            searching = name
                        } label: {
                            Label(name, systemImage: "plus.circle")
                        }
                        .accessibilityHint("Search for this stop and add it to your trip")
                    }
                }
            }

            Section {
                if preferredStore.isEmpty {
                    Text("None yet. When you search for a stop, tap Remember This Search.")
                        .foregroundStyle(.secondary)
                } else {
                    Button {
                        searching = preferredStore
                    } label: {
                        Label(preferredStore, systemImage: "star")
                    }
                    Button("Forget Preferred Store", role: .destructive) { preferredStore = "" }
                }
            } header: {
                Text("Preferred Store")
            }

            if learn || !preferredStore.isEmpty {
                Section {
                    Button("Delete Routine Data", role: .destructive) {
                        recent = Data()
                        preferredStore = ""
                    }
                }
            }
        }
        .navigationTitle("Routines")
        .sheet(item: Binding(get: { searching.map(SearchText.init) }, set: { searching = $0?.id })) { item in
            PlaceSearch(title: "Add Stop", initialQuery: item.id,
                        selectFlexible: { trip.addStop($0, flexible: $1) }) { trip.addStop($0) }
        }
    }

    private struct SearchText: Identifiable { let id: String }
}

struct SettingsView: View {
    @AppStorage(AppSettings.objectiveKey) private var objective = Plan.Objective.time.rawValue
    @AppStorage(AppSettings.modeKey) private var mode = AppSettings.ReplanMode.ask.rawValue
    @AppStorage(AppSettings.stopMinutesKey) private var stopMinutes = StopMinutes.standard
    @AppStorage(AppSettings.mpgKey) private var mpg = 0.0
    @AppStorage(AppSettings.priceKey) private var price = 0.0
    @AppStorage(AppSettings.homeKey) private var homeData = Data()
    @AppStorage(AppSettings.workKey) private var workData = Data()
    @AppStorage(AppSettings.recentPlacesKey) private var recentPlaces = Data()
    @State private var confirmDelete = false
    @State private var setting: SavedSpot?
    @ObservedObject private var ads = AdsController.shared

    private enum SavedSpot: String, Identifiable {
        case home = "Set Home", work = "Set Work"
        var id: String { rawValue }
    }

    var body: some View {
        Form {
            Section {
                Picker("Optimize for", selection: $objective) {
                    ForEach(Plan.Objective.allCases, id: \.self) { Text($0.rawValue).tag($0.rawValue) }
                }
            } footer: {
                Text("Used for new trips. You can change it on any trip.")
            }

            Section {
                Picker("Usual time at a stop", selection: $stopMinutes) {
                    ForEach(StopMinutes.choices(including: stopMinutes), id: \.self) { Text(StopMinutes.label($0)).tag($0) }
                }
            } footer: {
                Text("Added to every stop unless you set its own time. Counts toward arrival times and when to leave.")
            }

            Section {
                LabeledContent("Miles per gallon") {
                    TextField("MPG", value: $mpg, format: .number)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }
                LabeledContent("Gas price per gallon") {
                    TextField("USD", value: $price, format: .currency(code: "USD"))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }
            } header: {
                Text("Fuel")
            } footer: {
                Text("Fuel cost is an estimate: miles divided by MPG, times your gas price. Leave blank to hide fuel cost.")
            }

            Section {
                savedPlaceRow("Home", systemImage: "house", data: $homeData) { setting = .home }
                savedPlaceRow("Work", systemImage: "briefcase", data: $workData) { setting = .work }
            } header: {
                Text("Saved Places")
            } footer: {
                Text("Pick Home or Work as your start or end with one tap. Saved only on this iPhone.")
            }

            Section {
                Picker("When my trip changes", selection: $mode) {
                    ForEach(AppSettings.ReplanMode.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
            } footer: {
                Text(AppSettings.ReplanMode(rawValue: mode)?.detail ?? "")
            }

            Section {
                Text("Searches and route points are sent to Apple Maps to find places and drive times. Trips, saved and recent places, routines and settings stay on this iPhone. No account is needed.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if ads.privacyChoicesRequired {
                    Button("Privacy Choices") { Task { await ads.showPrivacyChoices() } }
                }
                if !PlaceBook.recents(recentPlaces).isEmpty {
                    Button("Clear Recent Places") { recentPlaces = Data() }
                }
                Button("Delete All App Data", role: .destructive) { confirmDelete = true }
            } header: {
                Text("Privacy")
            }

            Section {
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                Text("Drive times and distances come from Apple Maps when you plan. Live traffic, closures and store hours are not monitored.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text("About")
            }

            #if DEBUG && targetEnvironment(simulator) && canImport(GoogleMobileAds)
            NavigationLink("Simulator purchase and ad tests") { CommerceLab() }
            #endif
        }
        .navigationTitle("Settings")
        .sheet(item: $setting) { spot in
            PlaceSearch(title: spot.rawValue) { place in
                let data = PlaceBook.encode(place.saved)
                if spot == .home { homeData = data } else { workData = data }
            }
        }
        .confirmationDialog("Delete all app data?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { AppSettings.deleteAll() }
        } message: {
            Text("Saved trips, Home and Work, recent places, routines, your preferred store and fuel settings are removed from this iPhone. This can't be undone.")
        }
    }

    private func savedPlaceRow(_ title: String, systemImage: String, data: Binding<Data>, set: @escaping () -> Void) -> some View {
        let saved = PlaceBook.place(data.wrappedValue)
        return Button(action: set) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(.primary)
                    if let saved {
                        Text(saved.address ?? saved.name).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer()
                Text(saved == nil ? "Set" : "Change")
                    .foregroundStyle(Color.accentColor)
            }
        }
        .swipeActions {
            if saved != nil {
                Button("Remove", role: .destructive) { data.wrappedValue = Data() }
            }
        }
    }
}
