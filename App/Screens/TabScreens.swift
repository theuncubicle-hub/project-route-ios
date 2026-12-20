import RouteCore
import SwiftUI

/// Saved trips, stored only on this device. The next planned trip is on top with its leave time.
struct TripsView: View {
    @Environment(TripStore.self) private var trip
    @AppStorage(AppSettings.tripsKey) private var data = Data()
    @State private var deleting: SavedTrip?
    let openPlan: () -> Void

    var body: some View {
        let all = SavedTrip.load(data)
        let next = SavedTrip.next(data)
        let rest = all.filter { $0.id != next?.id }
            .sorted { ($0.upcoming == nil ? .distantFuture : $0.leaves ?? .distantFuture) < ($1.upcoming == nil ? .distantFuture : $1.leaves ?? .distantFuture) }
        ScrollView {
            VStack(spacing: 0) {
                DeepHeader {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Trips")
                            .font(Theme.display(32, relativeTo: .largeTitle))
                            .foregroundStyle(.white)
                            .accessibilityAddTraits(.isHeader)
                        if let next { nextUp(next) }
                    }
                    .padding(.top, 4)
                    .padding(.bottom, 20)
                }
                VStack(spacing: 12) {
                    if all.isEmpty {
                        VStack(spacing: 8) {
                            MiniRoute(stops: 3)
                            Text("No saved trips yet")
                                .font(Theme.display(22, relativeTo: .title3))
                                .foregroundStyle(Theme.ink)
                            Text("Plan a trip for now or later, then tap Save to keep it here.")
                                .foregroundStyle(Theme.quiet)
                                .multilineTextAlignment(.center)
                            Button("Plan a trip", action: openPlan)
                                .buttonStyle(MainButtonStyle())
                                .padding(.top, 14)
                        }
                        .padding(.top, 60)
                        .padding(.horizontal, 24)
                    }
                    if !rest.isEmpty {
                        SectionTitle("Saved").padding(.leading, 4)
                        VStack(spacing: 0) {
                            ForEach(rest) { saved in
                                row(saved).overlay(alignment: .bottom) { if saved.id != rest.last?.id { Theme.line.frame(height: 1) } }
                            }
                        }
                        .card()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity)
                .background(Theme.ground)
            }
        }
        .page()
        .navigationTitle("TidyRoute")
        .navigationBarTitleDisplayMode(.inline)
        .deepBar()
        .confirmationDialog("Delete \u{201C}\(deleting?.title ?? "")\u{201D}?", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), titleVisibility: .visible, presenting: deleting) { saved in
            Button("Delete trip", role: .destructive) {
                LeaveAlerts.cancel(saved.id)
                data = SavedTrip.encode(all.filter { $0.id != saved.id })
            }
        }
    }

    private func open(_ saved: SavedTrip) {
        trip.load(saved)
        openPlan()
    }

    private func nextUp(_ saved: SavedTrip) -> some View {
        Button { open(saved) } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Next up" + (saved.leaves.map { ", " + Format.day($0) } ?? ""))
                            .font(.subheadline)
                            .foregroundStyle(Theme.softOnDeep)
                        Text(saved.title).font(.title3.weight(.semibold)).foregroundStyle(.white)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Chevron(color: Theme.glass)
                }
                if !saved.parts.isEmpty { TripDial(parts: saved.parts) }
                HStack {
                    if let leaves = saved.leaves { time("Leave", leaves, .leading) }
                    Spacer()
                    if let arrives = saved.arrives { time("Arrive", arrives, .trailing) }
                }
            }
            .padding(16)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
        .deepPanel()
        .contextMenu { deleteButton(saved) }
        .accessibilityHint("Opens this trip and updates its drive times")
        .accessibilityAction(named: "Delete trip") { deleting = saved }
    }

    private func time(_ label: String, _ date: Date, _ side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 0) {
            Text(label).font(.subheadline).foregroundStyle(Theme.softOnDeep)
            Text(Format.time(date)).font(Theme.display(23, relativeTo: .title2)).monospacedDigit().foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.5)
        }
    }

    private func row(_ saved: SavedTrip) -> some View {
        HStack(spacing: 4) {
            Button { open(saved) } label: {
                HStack(spacing: 14) {
                    MiniRoute(stops: saved.stops.count)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(saved.title).font(.body.weight(.semibold)).foregroundStyle(Theme.ink)
                        Text(saved.upcoming ?? saved.stopNames).font(.subheadline).foregroundStyle(Theme.quiet).lineLimit(2)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
                .accessibilityElement(children: .combine)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens this trip and updates its drive times")
            Menu { deleteButton(saved) } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(Theme.quiet)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("More for \(saved.title)")
        }
        .padding(.leading, 16)
        .padding(.trailing, 4)
        .padding(.vertical, 10)
    }

    private func deleteButton(_ saved: SavedTrip) -> some View {
        Button("Delete trip", systemImage: "trash", role: .destructive) { deleting = saved }
    }
}

/// Usual stops and the favorite store. Learning is off by default and stays on the device.
struct RoutinesView: View {
    @Environment(TripStore.self) private var trip
    @AppStorage(AppSettings.learnKey) private var learn = false
    @AppStorage(AppSettings.recentKey) private var recent = Data()
    @AppStorage(AppSettings.storeKey) private var favorite = ""
    @State private var searching: SearchText?
    @State private var added: String?

    private struct SearchText: Identifiable { let id: String }

    var body: some View {
        let usual = learn ? Routines.repeated(recent) : []
        ScrollView {
            VStack(spacing: 0) {
                DeepHeader {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Routines")
                            .font(Theme.display(32, relativeTo: .largeTitle))
                            .foregroundStyle(.white)
                            .accessibilityAddTraits(.isHeader)
                        Text("Add your usual stops without typing them again.").foregroundStyle(Theme.softOnDeep)
                    }
                    .padding(.top, 4)
                    .padding(.bottom, 20)
                }
                VStack(spacing: 12) {
                    if learn {
                        SectionTitle("Places you go a lot").padding(.leading, 4)
                        VStack(spacing: 0) {
                            if usual.isEmpty {
                                Text("Stops you add more than once will show up here.")
                                    .foregroundStyle(Theme.quiet)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(16)
                            }
                            ForEach(usual, id: \.self) { name in
                                addRow(name).overlay(alignment: .bottom) { if name != usual.last { Theme.line.frame(height: 1) } }
                            }
                        }
                        .card()
                    }
                    SectionTitle("Favorite store").padding(.leading, 4).padding(.top, learn ? 6 : 0)
                    VStack(spacing: 0) {
                        if favorite.isEmpty {
                            Text("None yet. Search for a stop, then tap Make it my favorite store.")
                                .foregroundStyle(Theme.quiet)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(16)
                        } else {
                            addRow(favorite)
                            Theme.line.frame(height: 1)
                            Button { favorite = "" } label: {
                                Text("Forget this store")
                                    .foregroundStyle(Theme.danger)
                                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                    .padding(.horizontal, 16)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .card()
                    Toggle(isOn: $learn) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Learn my routines").foregroundStyle(Theme.ink)
                            Text("Remembers your last 20 stops on this iPhone only. Turning it off deletes them.")
                                .font(.subheadline)
                                .foregroundStyle(Theme.quiet)
                        }
                    }
                    .tint(Theme.toggle)
                    .padding(16)
                    .card()
                    .padding(.top, 6)
                    .onChange(of: learn) { if !learn { recent = Data() } }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity)
                .background(Theme.ground)
            }
        }
        .page()
        .navigationTitle("TidyRoute")
        .navigationBarTitleDisplayMode(.inline)
        .deepBar()
        .sheet(item: $searching) { item in
            PlaceSearch(title: "Add a stop", initialQuery: item.id, near: trip.start?.coordinate,
                        selectFlexible: { trip.addStop($0, flexible: $1); added = item.id }) {
                trip.addStop($0)
                added = item.id
            }
        }
    }

    private func addRow(_ name: String) -> some View {
        Button { searching = SearchText(id: name) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).foregroundStyle(Theme.ink)
                    if added == name { Text("Added to your trip").font(.subheadline).foregroundStyle(Theme.quiet) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: added == name ? "checkmark" : "plus")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Find this stop and add it to your trip")
    }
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
    @State private var choosingCar = false
    @AppStorage(AppSettings.carKey) private var car = Data()
    @ObservedObject private var ads = AdsController.shared

    private enum SavedSpot: String, Identifiable {
        case home = "Set Home", work = "Set Work"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            DeepHeader {
                Text("Settings")
                    .font(Theme.display(32, relativeTo: .largeTitle))
                    .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 4)
                    .padding(.bottom, 16)
            }
            form
        }
        .background(Theme.ground.ignoresSafeArea())
        .navigationTitle("TidyRoute")
        .navigationBarTitleDisplayMode(.inline)
        .deepBar()
        .sheet(isPresented: $choosingCar) { CarSheet() }
        .sheet(item: $setting) { spot in
            PlaceSearch(title: spot.rawValue) { place in
                let data = PlaceBook.encode(place.saved)
                if spot == .home { homeData = data } else { workData = data }
            }
        }
        .confirmationDialog("Delete all app data?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { AppSettings.deleteAll() }
        } message: {
            Text("Saved trips, Home and Work, recent places, routines, your favorite store and fuel settings are removed from this iPhone. This can't be undone.")
        }
    }

    private var form: some View {
        Form {
            Section {
                savedPlaceRow("Home", data: $homeData) { setting = .home }
                savedPlaceRow("Work", data: $workData) { setting = .work }
            } header: { heading("Your places") }
            .listRowBackground(Theme.surface)

            Section {
                Picker("Best route means", selection: $objective) {
                    Text("Least time").tag(Plan.Objective.time.rawValue)
                    Text("Fewest miles").tag(Plan.Objective.distance.rawValue)
                    Text("Least fuel").tag(Plan.Objective.fuel.rawValue)
                }
                Picker("New stops start at", selection: $stopMinutes) {
                    ForEach(StopMinutes.choices(including: stopMinutes), id: \.self) { Text(StopMinutes.label($0)).tag($0) }
                }
                Picker("When a trip changes", selection: $mode) {
                    ForEach(AppSettings.ReplanMode.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
            } header: { heading("How trips are planned") } footer: {
                Text(AppSettings.ReplanMode(rawValue: mode)?.detail ?? "").foregroundStyle(Theme.quiet)
            }
            .listRowBackground(Theme.surface)

            Section {
                Button { choosingCar = true } label: {
                    let style = CarStyle.saved
                    HStack(spacing: 12) {
                        CarIcon(style: style, height: 44).rotationEffect(.degrees(90)).frame(width: 46, height: 30).id(car)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Your car").foregroundStyle(Theme.ink)
                            Text(Format.capitalized(style.label)).font(.subheadline).foregroundStyle(Theme.quiet)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text("Change").font(.body.weight(.semibold)).foregroundStyle(Theme.accent)
                    }
                }
            } header: { heading("Driving") }
            .listRowBackground(Theme.surface)

            Section {
                LabeledContent("Miles per gallon") {
                    TextField("Add", value: Binding(get: { mpg > 0 ? mpg : nil }, set: { mpg = $0 ?? 0 }), format: .number,
                              prompt: Text("Add").foregroundStyle(Theme.quiet))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }
                LabeledContent("Gas price per gallon") {
                    TextField("Add", value: Binding(get: { price > 0 ? price : nil }, set: { price = $0 ?? 0 }), format: .currency(code: "USD"),
                              prompt: Text("Add").foregroundStyle(Theme.quiet))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }
            } header: { heading("Fuel cost") } footer: {
                Text("An estimate shown on your route. Leave blank to hide it.").foregroundStyle(Theme.quiet)
            }
            .listRowBackground(Theme.surface)

            Section {
                NavigationLink("What leaves this iPhone") { PrivacyView() }
                if ads.privacyChoicesRequired {
                    Button("Ad privacy choices") { Task { await ads.showPrivacyChoices() } }
                }
                if !PlaceBook.recents(recentPlaces).isEmpty {
                    Button("Clear recent places") { recentPlaces = Data() }
                }
                Button("Delete all app data", role: .destructive) { confirmDelete = true }
                    .foregroundStyle(Theme.danger)
            } header: { heading("Privacy") }
            .listRowBackground(Theme.surface)

            Section {
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                #if DEBUG && targetEnvironment(simulator) && canImport(GoogleMobileAds)
                NavigationLink("Simulator purchase and ad tests") { CommerceLab() }
                #endif
            } footer: {
                Text("Drive times and directions come from Apple Maps. Traffic is checked again as you drive. Store hours aren't watched. Headings use Overpass, under the SIL Open Font License.")
                    .foregroundStyle(Theme.quiet)
            }
            .listRowBackground(Theme.surface)
        }
        .foregroundStyle(Theme.ink)
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 14, for: .scrollContent)
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.quiet).textCase(nil)
    }

    private func savedPlaceRow(_ title: String, data: Binding<Data>, set: @escaping () -> Void) -> some View {
        let saved = PlaceBook.place(data.wrappedValue)
        return Button(action: set) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(Theme.ink)
                    if let saved {
                        Text(Format.shortAddress(saved.address ?? saved.name)).font(.subheadline).foregroundStyle(Theme.quiet).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(saved == nil ? "Set" : "Change").font(.body.weight(.semibold)).foregroundStyle(Theme.accent)
            }
        }
        .swipeActions {
            if saved != nil {
                Button("Remove", role: .destructive) { data.wrappedValue = Data() }
            }
        }
    }
}

/// Plain-language privacy summary, matching the published policy.
private struct PrivacyView: View {
    var body: some View {
        List {
            Section {
                Text("What you search for, your route points and the time you plan to drive go to Apple Maps to find places and drive times.")
                Text("While you drive with TidyRoute, your location goes to Apple Maps for directions and traffic, also with the screen locked. It stops when you end the drive, and no history is kept.")
                Text("If you show your calendar, the addresses of upcoming events and where you'd leave from also go to Apple Maps. Event names don't.")
                Text("Saved trips, Home and Work, recent places, routines and settings stay on this iPhone. No account is needed.")
                Text("The Plan tab can show a Google ad. Your trips, stops and searches aren't shared with Google.")
                if let terms = URL(string: "https://theuncubicle-hub.github.io/project-route-ios/terms.html") {
                    Link("Read the terms of use", destination: terms)
                }
                if let policy = URL(string: "https://theuncubicle-hub.github.io/project-route-ios/privacy.html") {
                    Link("Read the privacy policy", destination: policy)
                }
            }
            .foregroundStyle(Theme.ink)
            .listRowBackground(Theme.surface)
        }
        .themedList()
        .navigationTitle("What leaves this iPhone")
        .navigationBarTitleDisplayMode(.inline)
        .deepBar()
    }
}
