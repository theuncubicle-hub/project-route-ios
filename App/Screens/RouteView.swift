import MapKit
import RouteCore
import SwiftUI

/// The finished route: when to leave, the trip to scale, the map and every stop. No ads on this screen.
struct RouteView: View {
    @Environment(TripStore.self) private var trip
    @AppStorage(AppSettings.mpgKey) private var mpg = 0.0
    @AppStorage(AppSettings.priceKey) private var price = 0.0
    @State private var timing = false
    @State private var saving = false
    @State private var dragging = false
    @State private var demoLocations: Place?
    @State private var avoiding = false
    @State private var safety = false
    @State private var drive: DriveSession?
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var textSize

    private var fuel: FuelSettings { FuelSettings(mpg: mpg, price: price) }

    var body: some View {
        Group {
            if let plan = trip.plan { planned(plan) } else { needsUpdate }
        }
        .navigationTitle("Your route")
        .navigationBarTitleDisplayMode(.inline)
        .deepBar()
        .toolbar {
            Button(trip.isSaved ? "Saved" : "Save", systemImage: trip.isSaved ? "bookmark.fill" : "bookmark") { saving = true }
                .labelStyle(.titleAndIcon)
                .disabled(trip.isSaved || trip.plan == nil || trip.isRefreshing)
        }
        .sheet(isPresented: $timing) { TimingSheet() }
        .sheet(item: $demoLocations) { ChooseLocationSheet(place: $0) }
        .saveTripDialog($saving)
        .sheet(isPresented: $avoiding) { AvoidSheet() }
        .sheet(isPresented: $safety) {
            SafetySheet(start: { drive = DriveSession(trip) },
                        useAppleMaps: { openInAppleMaps(trip.timeline.map(\.place), from: trip.start) })
        }
        .fullScreenCover(item: $drive) { session in
            DriveView(session: session) { openInAppleMaps($0, from: nil) }
        }
        .sheet(item: Binding(get: { trip.question }, set: { trip.question = $0 })) { CloseCallSheet(choice: $0) }
        .task { await LeaveAlerts.shared.refresh() }
        #if DEBUG
        .task {
            if DemoTrip.screen == "avoid" {
                while trip.plan == nil { try? await Task.sleep(for: .seconds(1)) }
                avoiding = true
            }
            if DemoTrip.driveScreen != nil {
                while trip.plan == nil { try? await Task.sleep(for: .seconds(1)) }
                drive = DriveSession(trip)
            }
            if DemoTrip.screen == "locations" {
                while trip.plan == nil { try? await Task.sleep(for: .seconds(1)) }
                demoLocations = trip.stops.first { trip.flexible[$0.id] != nil }
            }
        }
        #endif
    }

    private func planned(_ plan: Plan) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                DeepHeader { summary(plan).padding(.top, 6).padding(.bottom, 14) }
                    .opacity(trip.isRefreshing ? 0.6 : 1)
                RouteMap().frame(height: 190)
                VStack(spacing: 12) {
                    notes(plan)
                    options
                    if trip.ownOrder { ownOrder } else if trip.windows.isEmpty {
                        ChoiceBar(options: [(Plan.Objective.time, "Time"), (.distance, "Distance"), (.fuel, "Fuel")],
                                  selection: Binding(get: { trip.objective }, set: { trip.switchObjective($0) }))
                            .disabled(trip.isCalculating)
                            .accessibilityElement(children: .contain)
                            .accessibilityLabel("Best route by")
                    }
                    if trip.replanOffer { ReplanBanner() }
                    timeline
                        .opacity(trip.isRefreshing ? 0.35 : 1)
                        .allowsHitTesting(!trip.isRefreshing)
                        .overlay(alignment: .top) { if trip.isRefreshing { refreshing } }
                        .animation(.easeInOut(duration: 0.2), value: trip.isRefreshing)
                    Text("Drag the lines beside a stop to change the order. Tap a stop for directions to just that stop. Times are estimates from Apple Maps, and traffic can change. Check again before you leave.")
                        .font(.footnote)
                        .foregroundStyle(Theme.quiet)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                    Button { openInAppleMaps(trip.timeline.map(\.place), from: trip.start) } label: {
                        Label("Open in Apple Maps instead", systemImage: "arrow.up.right.square")
                    }
                    .buttonStyle(QuietButtonStyle())
                    .disabled(trip.isRefreshing)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Theme.ground)
            }
        }
        .page()
        .scrollDisabled(dragging)
        #if DEBUG
        .defaultScrollAnchor(["routeend", "routeclose"].contains(DemoTrip.screen) ? .bottom : .top)
        #endif
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button { startNavigation() } label: { Label("Start navigation", systemImage: "location") }
                .buttonStyle(MainButtonStyle())
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Theme.surface.ignoresSafeArea())
                .overlay(alignment: .top) { Theme.line.frame(height: 1) }
                .accessibilityHint("Spoken directions to every stop in this order")
        }
    }

    // MARK: When to leave

    private func summary(_ plan: Plan) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom) { leave; Spacer(minLength: 12); arrive(.trailing) }
                VStack(alignment: .leading, spacing: 8) { leave; arrive(.leading) }
            }
            TripDial(parts: trip.dial)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { key; Spacer(minLength: 8); distance(plan) }
                VStack(alignment: .leading, spacing: 4) { key; distance(plan) }
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.white)
        }
    }

    private var leave: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(leaveLabel).font(.body.weight(.semibold)).foregroundStyle(Theme.softOnDeep)
            Text(Format.time(trip.departure))
                .font(Theme.display(50, .medium, relativeTo: .largeTitle))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func arrive(_ side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 0) {
            if let last = trip.timeline.last {
                VStack(alignment: side, spacing: 0) {
                    Text("Arrive").font(.subheadline).foregroundStyle(Theme.softOnDeep)
                    Text(Format.time(last.arrival))
                        .font(Theme.display(21, relativeTo: .title3))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }
                .accessibilityElement(children: .combine)
            }
            Button { timing = true } label: {
                Text("Change time")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.glass)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(trip.isRefreshing)
        }
        .fixedSize()
    }

    private var leaveLabel: String {
        if case .now = trip.timing { return "Leave now" }
        if trip.lateBy != nil { return "Leave now" }
        let day = Calendar.current.isDateInToday(trip.departure) ? "" : " " + Format.day(trip.departure)
        if case .leaveAt = trip.timing { return "Leave\(day) at" }
        return "Leave\(day) by"
    }

    @ViewBuilder private var key: some View {
        keyItem(Theme.glass, Format.duration(trip.driveSeconds) + " driving")
        let stopped = trip.dial.filter(\.isStop).reduce(0) { $0 + $1.minutes } * 60
        if stopped >= 60 { keyItem(Theme.brass, Format.duration(stopped) + " at stops") }
    }

    private func keyItem(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 9, height: 9).accessibilityHidden(true)
            Text(text).lineLimit(1)
        }
    }

    private func distance(_ plan: Plan) -> some View {
        Text(Format.miles(plan.estimate.miles) + (fuel.cost(plan.estimate).map { ", about " + Format.money($0) } ?? ""))
            .lineLimit(1)
    }

    // MARK: Alert and roads

    private var options: some View {
        VStack(spacing: 0) {
            if trip.canAlert || trip.leaveAlert {
                Toggle(isOn: Binding(get: { trip.leaveAlert }, set: { setAlert($0) })) {
                    optionLabel("Tell me when to leave", alertDetail, "bell")
                }
                .tint(Theme.toggle)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                if LeaveAlerts.shared.blocked {
                    Button("Notifications are off. Open Settings") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .padding(.leading, 56)
                    .padding(.trailing, 16)
                }
                Theme.line.frame(height: 1)
            }
            Button { avoiding = true } label: {
                HStack {
                    optionLabel("Roads to avoid", trip.avoid.label, "road.lanes")
                    Chevron()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .disabled(trip.isRefreshing)
        .card()
    }

    private func optionLabel(_ title: String, _ detail: String, _ image: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: image).font(.system(size: 19)).foregroundStyle(Theme.accent).frame(width: 26).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold)).foregroundStyle(Theme.ink)
                Text(detail).font(.subheadline).foregroundStyle(Theme.quiet)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var alertDetail: String {
        let day = Calendar.current.isDateInToday(trip.departure) ? "" : " " + Format.day(trip.departure)
        let time = Format.time(trip.departure) + day
        return trip.departure.timeIntervalSinceNow > LeaveAlerts.early ? "15 minutes before, then at " + time : Format.capitalized("at " + time)
    }

    private func setAlert(_ on: Bool) {
        guard on else { trip.setLeaveAlert(false); return }
        Task { if await LeaveAlerts.shared.allow() { trip.setLeaveAlert(true) } }
    }

    // MARK: Notes

    @ViewBuilder private func notes(_ plan: Plan) -> some View {
        if let late = trip.lateBy, case .arriveBy(let wanted) = trip.timing {
            VStack(alignment: .leading, spacing: 2) {
                Label("You'll be \(Format.duration(late)) late", systemImage: "exclamationmark.triangle")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.danger)
                Text("You wanted to arrive by \(Format.when(wanted)). Pick a later time or shorten your stops.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.ink)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .card()
            .accessibilityElement(children: .combine)
        }
        if let note = trip.note { small(note) }
        if trip.estimatedLegs > 0 {
            small("Apple Maps was busy, so \(trip.estimatedLegs == 1 ? "one drive time is" : "\(trip.estimatedLegs) drive times are") estimated.")
        }
        if plan.approximate { small("Large trip: best order found quickly, not guaranteed shortest.") }
        if !trip.windows.isEmpty { small("Some stops have set times, so this route is planned for time.") }
    }

    private func small(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Theme.quiet)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }

    // MARK: Stops

    private var timeline: some View {
        VStack(spacing: 0) {
            if let start = trip.start {
                RailRow(mark: .start, above: false, title: start.name, details: ["Start"],
                        action: { start.openInMaps() }, hint: "Opens directions in Apple Maps") { clock(trip.departure) }
            }
            let moving = trip.timeline.filter { $0.number != nil }
            ReorderStack(items: moving, id: \.place.id, name: { $0.place.name }, dragging: $dragging,
                         moved: { trip.setOrder($0) }) { row, index, handle in
                VStack(spacing: 0) {
                    // Drive times belong to the old order until the new one is worked out.
                    drive(row, hidden: dragging || trip.isRefreshing)
                    stopRow(row, number: index + 1, last: trip.end == nil && index == moving.count - 1,
                            handle: moving.count > 1 ? handle : nil)
                    if let choice = trip.closeChoices[row.place.id], let other = choice.runnerUp, !trip.isRefreshing {
                        switchRow(choice, other, last: trip.end == nil && index == moving.count - 1)
                    }
                }
            }
            if let end = trip.timeline.last, end.number == nil {
                drive(end, hidden: dragging || trip.isRefreshing)
                RailRow(mark: .end, below: false, title: end.place.name, details: ["End"],
                        action: { end.place.openInMaps() }, hint: "Opens directions in Apple Maps") { clock(end.arrival) }
            }
        }
        .padding(.vertical, 4)
        .card()
    }

    private func stopRow(_ row: TimelineStop, number: Int, last: Bool, handle: DragHandle?) -> some View {
        RailRow(mark: last ? .end : .number(number), below: !last, title: row.place.name, details: details(row, last),
                action: { row.place.openInMaps() }, hint: "Opens directions in Apple Maps") {
            HStack(spacing: 2) {
                if last {
                    clock(row.arrival).opacity(dragging ? 0 : 1)
                } else if let place = trip.stop(row.place.id) {
                    StopMinutesButton(name: place.name, minutes: trip.minutesBinding(place))
                }
                if let handle { handle }
            }
        }
    }

    private var ownOrder: some View {
        HStack(spacing: 12) {
            Text("This is your order.").foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
            Button("Use best order") { trip.keepOrder(false) }
                .font(.body.weight(.semibold))
                .frame(minHeight: 44)
                .disabled(trip.isCalculating)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .card()
    }

    private func clock(_ date: Date) -> some View {
        Text(Format.time(date))
            .font(Theme.display(18, relativeTo: .body))
            .monospacedDigit()
            .foregroundStyle(Theme.ink)
            .fixedSize()
    }

    private func details(_ row: TimelineStop, _ last: Bool) -> [String] {
        if last { return ["Final stop"] }
        if dragging { return [" "] }
        let text = (row.minutes ?? 0) > 0
            ? (row.arrival..<row.leaves).formatted(date: .omitted, time: .shortened)
            : "Arrive " + Format.time(row.arrival)
        return [text] + (trip.flexible[row.place.id]?.locked == false ? [trip.objective == .time ? "Fastest location for this trip" : "Shortest location for this trip"] : [])
    }

    /// Another location of the same chain that suits the trip about as well.
    private func switchRow(_ choice: CloseChoice, _ other: CloseChoice.Option, last: Bool) -> some View {
        // Very large text puts the button under the words.
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
        return HStack(spacing: 12) {
            RouteRail(mark: .none, below: !last)
            layout {
                Text(other.sentence(choice.label, trip.objective))
                    .font(.subheadline)
                    .foregroundStyle(Theme.quiet)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { trip.choose(other, for: choice.id) } label: {
                    Text("Switch")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Switch to the \(choice.label) \(other.street.map { "on " + $0 } ?? "that is stop \(other.position)")")
            }
            .padding(.bottom, 6)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 14)
        .opacity(dragging ? 0 : 1)
    }

    private func drive(_ row: TimelineStop, hidden: Bool) -> some View {
        HStack(spacing: 12) {
            RouteRail(mark: .none)
            Text("Drive \(Format.duration(row.leg.seconds)), \(Format.miles(row.leg.miles))")
                .font(.subheadline)
                .foregroundStyle(Theme.quiet)
                .opacity(hidden ? 0 : 1)
                .padding(.vertical, 3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 14)
    }

    private var refreshing: some View {
        HStack(spacing: 10) {
            ProgressView()
            Text("Updating your route").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .card()
        .padding(.top, 40)
        .accessibilityElement(children: .combine)
    }

    /// Directions inside TidyRoute, after the safety page the first time.
    private func startNavigation() {
        if UserDefaults.standard.string(forKey: AppSettings.driveTermsKey) == AppSettings.driveTerms {
            drive = DriveSession(trip)
        } else {
            safety = true
        }
    }

    /// Apple Maps takes every stop in order on iOS 18.4 and later; earlier versions get the first stop.
    /// `from` is nil to start where the phone is.
    private func openInAppleMaps(_ stops: [Place], from: Place?) {
        guard let destination = stops.last else { return }
        if #available(iOS 18.4, *), stops.count > 1, var parts = URLComponents(string: "https://maps.apple.com/directions") {
            func point(_ place: Place) -> String {
                "\(place.coordinate.latitude),\(place.coordinate.longitude)"
            }
            var items: [URLQueryItem] = []
            if let from, !from.isCurrentLocation {
                items.append(URLQueryItem(name: "source", value: point(from)))
            }
            items += stops.dropLast().map { URLQueryItem(name: "waypoint", value: point($0)) }
            items.append(URLQueryItem(name: "destination", value: point(destination)))
            items.append(URLQueryItem(name: "mode", value: "driving"))
            if let avoid = trip.avoid.query { items.append(URLQueryItem(name: "avoid", value: avoid)) }
            parts.queryItems = items
            if let url = parts.url {
                openURL(url)
                return
            }
        }
        stops.first?.openInMaps()
    }

    private var needsUpdate: some View {
        VStack(spacing: 16) {
            Spacer()
            if trip.isCalculating { ProgressView().controlSize(.large) }
            Text(trip.isCalculating ? "Finding the best route" : "Your route needs an update")
                .font(Theme.display(24, relativeTo: .title2))
                .foregroundStyle(Theme.ink)
            Text(trip.status ?? trip.progress ?? trip.missing ?? "Your trip changed since the last route.")
                .foregroundStyle(Theme.quiet)
            Spacer()
            Button(trip.isCalculating ? "Cancel" : "Find the best route") {
                if trip.isCalculating { trip.cancel() } else { trip.calculate() }
            }
            .buttonStyle(MainButtonStyle())
            .disabled(!trip.canPlan && !trip.isCalculating)
        }
        .multilineTextAlignment(.center)
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(Theme.ground.ignoresSafeArea())
    }
}

/// Numbered pins and drive lines for the planned order.
struct RouteMap: View {
    @Environment(TripStore.self) private var trip

    var body: some View {
        Map(initialPosition: .automatic) {
            ForEach(Array(trip.routeLines.enumerated()), id: \.offset) { item in
                MapPolyline(item.element).stroke(Theme.surface, lineWidth: 8)
            }
            ForEach(Array(trip.routeLines.enumerated()), id: \.offset) { item in
                MapPolyline(item.element).stroke(Theme.accent, lineWidth: 4)
            }
            if let start = trip.start {
                Annotation("Start", coordinate: start.coordinate) {
                    Circle().strokeBorder(Theme.marker, lineWidth: 4)
                        .background(Circle().fill(Theme.surface))
                        .frame(width: 20, height: 20)
                }
            }
            ForEach(trip.timeline.filter { $0.number != nil || !sameAsStart($0.place) }) { row in
                Annotation(row.place.name, coordinate: row.place.coordinate) {
                    Group {
                        if row.id == trip.timeline.last?.id {
                            Image(systemName: "flag.checkered").font(.system(size: 12, weight: .bold))
                        } else {
                            Text("\(row.number ?? 0)").font(.custom(Theme.Weight.bold.rawValue, fixedSize: 14)).padding(.top, 2)
                        }
                    }
                    .foregroundStyle(Theme.onMarker)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Theme.marker))
                    .overlay(Circle().strokeBorder(Theme.surface, lineWidth: 2).padding(-2))
                }
            }
        }
        .mapStyle(.standard(emphasis: .muted))
        .mapControls { MapCompass() }
        // Room for the name under the lowest pin.
        .safeAreaPadding(.bottom, 22)
        .id(trip.timeline.map(\.id))
        .accessibilityLabel("Map of the route")
    }

    /// A round trip ends where it starts, so the start pin stands for both.
    private func sameAsStart(_ place: Place) -> Bool {
        guard let start = trip.start else { return false }
        return abs(start.coordinate.latitude - place.coordinate.latitude) < 0.0001
            && abs(start.coordinate.longitude - place.coordinate.longitude) < 0.0001
    }
}
