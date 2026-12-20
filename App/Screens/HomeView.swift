import SwiftUI

/// What opens the place search sheet from Plan.
enum AddSource: String, Identifiable {
    case manual, reminders
    var id: String { rawValue }
}

/// The Plan tab: the trip itself, from the first stop to the best route.
struct HomeView: View {
    @Environment(TripStore.self) private var trip
    @AppStorage(AppSettings.tripsKey) private var savedData = Data()
    @State private var adding: AddSource?
    @State private var showRoute = false
    @State private var waitingForPlan = false
    @State private var choosing: Endpoint?
    @State private var planningByVoice = false
    @State private var timing = false
    @State private var editing: EditedStop?
    @State private var saving = false
    @State private var clearing = false
    @State private var dragging = false
    @State private var calendar = UpcomingEvents()
    @State private var choosingCalendars = false
    @State private var calendarOff = false
    @State private var finding: UpcomingEvent?
    @AppStorage(AppSettings.homeKey) private var homeData = Data()
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var textSize

    private struct EditedStop: Identifiable { let id: UUID }

    var body: some View {
        // The ad sits under the scrolling page in its own space, so it never covers anything.
        VStack(spacing: 0) {
            ScrollView {
                if trip.stops.isEmpty { empty } else { building }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDisabled(dragging)
            HomeBanner()
        }
        .page()
        .navigationTitle("TidyRoute")
        .navigationBarTitleDisplayMode(.inline)
        .deepBar()
        .toolbar {
            if !trip.stops.isEmpty {
                Menu("More", systemImage: "ellipsis") {
                    Button(trip.isSaved ? "Saved in Trips" : "Save trip", systemImage: trip.isSaved ? "checkmark" : "bookmark") { saving = true }
                        .disabled(trip.isSaved)
                    Button("Clear trip", systemImage: "trash", role: .destructive) { clearing = true }
                }
            }
        }
        .confirmationDialog("Clear this trip?", isPresented: $clearing, titleVisibility: .visible) {
            Button("Clear trip", role: .destructive) { trip.clear() }
        }
        .navigationDestination(isPresented: $showRoute) { RouteView() }
        .sheet(item: $adding) { source in
            PlaceSearch(title: "Add a stop", importSource: importSource(source),
                        initialQuery: demoQuery, near: trip.start?.coordinate,
                        selectFlexible: { trip.addStop($0, flexible: $1) }) { trip.addStop($0) }
        }
        .sheet(isPresented: $planningByVoice) {
            VoiceTripSheet(initialText: demoSpoken) { afterVoice() }
        }
        .sheet(item: $editing) { stop in
            StopSheet(id: stop.id) {
                choose(.end)
            }
        }
        .sheet(isPresented: $timing) { TimingSheet() }
        .saveTripDialog($saving)
        .endpointPicker($choosing)
        .alert("Couldn't build your route", isPresented: Binding(
            get: { trip.failure != nil && !showRoute },
            set: { if !$0 { trip.failure = nil } }
        )) {
            Button("Try again") { plan() }
            Button("OK", role: .cancel) {}
        } message: {
            Text(trip.failure ?? "")
        }
        .sheet(isPresented: $choosingCalendars, onDismiss: { Task { await loadCalendar() } }) { ChooseCalendarsSheet(calendar: calendar) }
        .sheet(item: $finding) { event in
            PlaceSearch(title: "Where is it?", initialQuery: event.location, near: event.origin?.coordinate) {
                trip.begin(event.title, at: $0, by: event.start, from: event.origin)
            }
        }
        .alert("Calendar access is off", isPresented: $calendarOff) {
            Button("Open Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
            Button("Not now", role: .cancel) {}
        } message: {
            Text("Turn on Calendars for TidyRoute to see events with an address here.")
        }
        .task(id: [phase == .active, trip.stops.isEmpty]) { if phase == .active && trip.stops.isEmpty { await loadCalendar() } }
        .onChange(of: homeData) { Task { await loadCalendar() } }
        .onAppear(perform: openSaved)
        .onChange(of: trip.openRequested) { openSaved() }
        .onChange(of: trip.plan != nil) { _, ready in
            if ready && waitingForPlan { showRoute = true }
            waitingForPlan = false
        }
        .onChange(of: trip.isCalculating) { _, busy in
            if !busy && trip.plan == nil { waitingForPlan = false }
        }
        #if DEBUG
        .task { openDemo() }
        #endif
    }

    // MARK: Nothing planned

    private var empty: some View {
        VStack(spacing: 0) {
            DeepHeader {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Where do you need to be?")
                        .font(Theme.display(calendar.allowed ? 28 : 34, relativeTo: .largeTitle))
                        .foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.trailing, calendar.allowed ? 0 : 60)
                    // With events to show, the header stays short so they're in view.
                    if !calendar.allowed {
                        Text("Say your stops and when to arrive. TidyRoute works out the order and when to leave.")
                            .foregroundStyle(Theme.softOnDeep)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button { planningByVoice = true } label: {
                        Label("Say your trip", systemImage: "mic")
                            .font(Theme.display(21, relativeTo: .title3))
                            .frame(minHeight: 46)
                    }
                    .buttonStyle(MainButtonStyle(onDeep: true))
                    .padding(.top, 6)
                    .accessibilityHint("Say every stop in your own words. You check it before anything is added.")
                }
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            VStack(spacing: 12) {
                VStack(spacing: 0) {
                    entry("Type a stop", "magnifyingglass") { adding = .manual }
                    Theme.line.frame(height: 1)
                    entry("Pick from reminders", "list.bullet") { adding = .reminders }
                    if !calendar.allowed {
                        Theme.line.frame(height: 1)
                        entry("Show my calendar events", "calendar", action: showCalendar)
                    }
                }
                .card()
                if calendar.allowed && calendar.loaded {
                    CalendarSection(calendar: calendar, add: add) { choosingCalendars = true }
                }
                if let next = SavedTrip.next(savedData) {
                    SectionTitle("Coming up").padding(.top, 6).padding(.leading, 4)
                    comingUp(next)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .background(Theme.ground)
        }
    }

    private func showCalendar() {
        Task {
            if await calendar.allow() { await loadCalendar() } else { calendarOff = true }
        }
    }

    private func loadCalendar() async { await calendar.load(home: PlaceBook.place(homeData)) }

    /// The event becomes the final stop, to arrive by its start time.
    private func add(_ event: UpcomingEvent) {
        if let spot = event.spot {
            trip.begin(event.title, at: Place(item: spot), by: event.start, from: event.origin)
        } else {
            finding = event
        }
    }

    private func entry(_ title: String, _ image: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: image)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                Text(title).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
                Chevron()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func comingUp(_ saved: SavedTrip) -> some View {
        Button { trip.load(saved) } label: {
            HStack(spacing: 16) {
                if let leaves = saved.leaves {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Leave").font(.subheadline).foregroundStyle(Theme.quiet)
                        Text(Format.time(leaves))
                            .font(Theme.display(24, relativeTo: .title2))
                            .monospacedDigit()
                            .foregroundStyle(Theme.ink)
                    }
                    .fixedSize()
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(saved.title).font(.body.weight(.semibold)).foregroundStyle(Theme.ink)
                    if let arrives = saved.arrives {
                        Text(Format.capitalized(Format.day(arrives)) + ", there by " + Format.time(arrives))
                            .font(.subheadline)
                            .foregroundStyle(Theme.quiet)
                    }
                    if saved.leaveAlert == true {
                        Label("Alert on", systemImage: "bell").font(.subheadline).foregroundStyle(Theme.quiet)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                Chevron()
            }
            .padding(16)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
        .card()
        .accessibilityHint("Opens this trip and updates its drive times")
    }

    // MARK: Building a trip

    private var building: some View {
        VStack(spacing: 0) {
            DeepHeader {
                VStack(spacing: 12) {
                    HStack {
                        Text("Your trip")
                            .font(Theme.display(30, relativeTo: .largeTitle))
                            .foregroundStyle(.white)
                            .accessibilityAddTraits(.isHeader)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button { planningByVoice = true } label: {
                            Image(systemName: "mic")
                                .font(.system(size: 20, weight: .medium))
                                .foregroundStyle(Theme.deep)
                                .frame(width: 48, height: 48)
                                .background(LinearGradient(colors: [Theme.ivoryTop, Theme.ivory], startPoint: .top, endPoint: .bottom),
                                            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Add stops by voice")
                    }
                    whenPanel
                }
                .padding(.top, 8)
                .padding(.bottom, 18)
            }
            VStack(spacing: 14) {
                if trip.stops.count > 1 {
                    ChoiceBar(options: [(false, "Best order"), (true, "My order")],
                              selection: Binding(get: { trip.ownOrder }, set: { trip.keepOrder($0) }))
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel("Order of stops")
                }
                stops
                Button { adding = .manual } label: { Label("Add a stop", systemImage: "plus") }
                    .buttonStyle(QuietButtonStyle())
                if trip.replanOffer { ReplanBanner() }
                mainButton
                Text(trip.status ?? trip.progress ?? orderHint)
                    .font(.subheadline)
                    .foregroundStyle(Theme.quiet)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 8)
            }
            .padding(16)
            .background(Theme.ground)
        }
    }

    private var orderHint: String {
        if trip.stops.count < 2 { return "Tap a stop to set a time or change its location." }
        return trip.ownOrder
            ? "You'll visit your stops in this order. Drag the lines beside a stop to move it."
            : "TidyRoute finds the fastest order. To set it yourself, drag the lines beside a stop."
    }

    private var whenPanel: some View {
        Button { timing = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "clock").foregroundStyle(Theme.glass).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(trip.timing.shortLabel).font(.body.weight(.semibold)).foregroundStyle(.white)
                    Text(whenDetail).font(.subheadline).foregroundStyle(Theme.softOnDeep)
                    if textSize.isAccessibilitySize { change }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                if !textSize.isAccessibilitySize { change }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
        .deepPanel()
        .accessibilityHint("Leave now, leave at a time, or arrive by a time")
    }

    private var change: some View {
        Text("Change").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.glass)
    }

    private var whenDetail: String {
        switch trip.timing {
        case .now: return "Or set when you need to arrive"
        case .leaveAt(let date): return Format.capitalized(Format.day(date))
        case .arriveBy(let date):
            return Format.capitalized(Format.day(date)) + (trip.finalPlace.map { ", at " + $0.name } ?? ", at your last stop")
        }
    }

    private var stops: some View {
        VStack(spacing: 0) {
            RailRow(mark: .start, above: false, title: trip.start?.name ?? "Where are you starting?",
                    details: [trip.start == nil ? "Tap to choose" : "Start"], divider: true,
                    action: { choosing = .start }, hint: "Choose where the trip starts") { Chevron() }
            ReorderStack(items: trip.stops, id: \.id, name: { trip.title($0) }, dragging: $dragging,
                         moved: { trip.setOrder($0) }) { place, index, handle in
                // While dragging, whichever stop is at the bottom shows as the last one.
                let last = trip.endsAtPinnedStop && index == trip.stops.count - 1
                RailRow(mark: last ? .end : (trip.ownOrder ? .number(index + 1) : .stop), below: !last, title: trip.title(place),
                        details: details(place, last), divider: !last, action: { editing = EditedStop(id: place.id) },
                        hint: "Time here, order and location") {
                    HStack(spacing: 2) {
                        if !last { StopMinutesButton(name: place.name, minutes: trip.minutesBinding(place)) }
                        if trip.stops.count > 1 { handle } else if last { Chevron() }
                    }
                }
            }
            if !trip.endsAtPinnedStop {
                RailRow(mark: .end, below: false, title: endTitle, details: [trip.endChosen ? (trip.endKind == .open ? "End. Tap to choose your final stop" : "End") : "Tap to choose"],
                        action: { choosing = .end }, hint: "Choose where the trip ends") { Chevron() }
            }
        }
        .padding(.vertical, 4)
        .card()
    }

    private var endTitle: String {
        guard trip.endChosen else { return "Where does the trip end?" }
        switch trip.endKind {
        case .open: return "Wherever is fastest"
        case .start: return "Back to " + (trip.start?.name ?? "start")
        default: return trip.endValue
        }
    }

    private func details(_ place: Place, _ last: Bool) -> [String] {
        var lines: [String] = []
        if last { lines.append("Final stop") } else if trip.isFirst(place) { lines.append("First") } else if trip.isLast(place) { lines.append("Last") }
        for rule in trip.rules {
            if rule.first == place.id { lines.append((rule.backToBack ? "Right before " : "Sometime before ") + trip.displayName(rule.then)) }
            if rule.then == place.id { lines.append((rule.backToBack ? "Right after " : "Sometime after ") + trip.displayName(rule.first)) }
        }
        if let window = trip.windows[place.id] { lines.append("Arrive by " + Format.when(window.latest)) }
        if lines.isEmpty {
            if let option = trip.flexible[place.id], !option.locked {
                lines.append("The fastest one for your trip")
            } else if !place.address.isEmpty {
                lines.append(place.address)
            }
        }
        return lines
    }

    private var mainButton: some View {
        Button {
            if trip.isCalculating {
                trip.cancel()
            } else if trip.plan != nil {
                showRoute = true
            } else if let step = trip.nextStep {
                switch step {
                case .start: choosing = .start
                case .stops: adding = .manual
                case .end: choosing = .end
                }
            } else {
                plan()
            }
        } label: {
            HStack(spacing: 10) {
                if trip.isCalculating {
                    ProgressView().tint(Theme.brass)
                    Text("Cancel")
                } else {
                    if trip.nextStep == nil { Image(systemName: "point.topleft.down.to.point.bottomright.curvepath").accessibilityHidden(true) }
                    Text(trip.plan != nil ? "See your route" : (trip.nextStep?.action ?? (trip.ownOrder ? "See times for my order" : "Find the best route")))
                }
            }
        }
        .buttonStyle(MainButtonStyle())
    }

    /// Opens the start or end choice once the current sheet has closed.
    private func choose(_ endpoint: Endpoint) {
        Task { try? await Task.sleep(for: .seconds(0.6)); choosing = endpoint }
    }

    /// Spoken stops go straight to the route, or to the one question still open.
    private func afterVoice() {
        switch trip.nextStep {
        case .start: choose(.start)
        case .end: choose(.end)
        default: if trip.canPlan { plan() }
        }
    }

    private func plan() {
        waitingForPlan = true
        trip.calculate()
    }

    /// A trip opened from Trips is planned right away and its route shown.
    private func openSaved() {
        guard trip.openRequested else { return }
        trip.openRequested = false
        guard trip.canPlan else { showRoute = false; return }
        plan()
    }

    private func importSource(_ source: AddSource) -> LocationImport.Source? {
        switch source {
        case .reminders: return .reminders
        case .manual: return nil
        }
    }

    // MARK: Screenshots

    private var demoSpoken: String {
        #if DEBUG
        DemoTrip.spoken
        #else
        ""
        #endif
    }

    private var demoQuery: String {
        #if DEBUG
        DemoTrip.query
        #else
        ""
        #endif
    }

    #if DEBUG
    private func openDemo() {
        DemoTrip.seed(trip)
        switch DemoTrip.screen {
        case "stop": editing = trip.stops.first.map { EditedStop(id: $0.id) }
        case "search": adding = .manual
        case "voice", "finish": planningByVoice = true
        case "when": timing = true
        case "end": choosing = .end
        case "route", "routeend", "locations", "avoid", "alert", "close", "routeclose", "drive", "driveoffer", "drivestops": if trip.plan == nil { plan() }
        default: break
        }
    }
    #endif
}

/// Offered after an edit when the setting is Ask first.
struct ReplanBanner: View {
    @Environment(TripStore.self) private var trip

    var body: some View {
        HStack(spacing: 8) {
            Text("Your trip changed. Update the route?")
                .font(.subheadline)
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Later") { trip.replanOffer = false }
                .font(.subheadline)
                .frame(minWidth: 44, minHeight: 44)
            Button("Update") { trip.calculate() }
                .font(.subheadline.weight(.semibold))
                .frame(minWidth: 44, minHeight: 44)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .card()
    }
}
