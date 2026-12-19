import MapKit
import RouteCore
import SwiftUI

/// "Optimized Route": map, timeline and Apple Maps handoff. No ads on this screen.
struct RouteView: View {
    @Environment(TripStore.self) private var trip
    @AppStorage(AppSettings.mpgKey) private var mpg = 0.0
    @AppStorage(AppSettings.priceKey) private var price = 0.0
    @State private var showEditor = false
    @State private var timing = false
    @State private var demoLocations: Place?
    @Environment(\.openURL) private var openURL

    private var fuel: FuelSettings { FuelSettings(mpg: mpg, price: price) }

    var body: some View {
        Group {
            if let plan = trip.plan {
                planned(plan)
            } else {
                needsUpdate
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Optimized Route")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Edit") { showEditor = true }
        }
        .sheet(isPresented: $showEditor) {
            NavigationStack {
                TripEditor()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showEditor = false }
                        }
                    }
            }
        }
        .sheet(isPresented: $timing) { TimingSheet() }
        .sheet(item: $demoLocations) { ChooseLocationSheet(place: $0) }
        #if DEBUG
        .task {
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
                RouteMap()
                    .frame(height: 260)
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Your Optimized Trip")
                            .font(.title2.bold())
                        Text(summary(plan))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        if trip.estimatedLegs > 0 {
                            Label("Apple Maps was busy, so \(trip.estimatedLegs == 1 ? "one drive time is" : "\(trip.estimatedLegs) drive times are") estimated.",
                                  systemImage: "exclamationmark.circle")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        if plan.approximate {
                            Text("Large trip: best order found quickly, not guaranteed shortest.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    timingCard
                    objectivePicker
                    if trip.replanOffer { ReplanBanner() }
                    VStack(alignment: .leading, spacing: 16) {
                        timeline
                    }
                    .opacity(trip.isRefreshing ? 0.35 : 1)
                    .allowsHitTesting(!trip.isRefreshing)
                    .overlay(alignment: .top) {
                        if trip.isRefreshing {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text("Re-optimizing…")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 12)
                            .background(.regularMaterial, in: Capsule())
                            .padding(.top, 40)
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .animation(.easeInOut(duration: 0.2), value: trip.isRefreshing)
                    SaveTripButton()
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
                        .disabled(trip.isRefreshing)
                    Text("Tap a stop for directions to just that stop. Times are estimates from Apple Maps, and traffic can change. Check again before you leave.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(20)
            }
        }
        #if DEBUG
        .defaultScrollAnchor(DemoTrip.screen == "stops" ? .bottom : .top)
        #endif
        .safeAreaInset(edge: .bottom) {
            Button {
                startNavigation()
            } label: {
                Label("Start Navigation", systemImage: "location.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.roundedRectangle(radius: 14))
            .controlSize(.large)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(.bar)
            .accessibilityHint("Opens Apple Maps with every stop in this order")
        }
    }

    /// When to leave and when you arrive. Tap to change the time.
    private var timingCard: some View {
        Button { timing = true } label: {
            HStack(spacing: 14) {
                Image(systemName: trip.lateBy == nil ? "clock" : "exclamationmark.triangle")
                    .font(.title2)
                    .foregroundStyle(trip.lateBy == nil ? Color.accentColor : Color(.label))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(headline)
                        .font(.title3.bold())
                        .foregroundStyle(Color(.label))
                    if let last = trip.timeline.last {
                        Text(arrival(last))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Text(breakdown)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if let late = trip.lateBy, case .arriveBy(let wanted) = trip.timing {
                        Text("That's \(Format.duration(late)) after \(Format.when(wanted)). Pick a later time or shorten your stops.")
                            .font(.footnote)
                            .foregroundStyle(Color(.label))
                    }
                    if let note = trip.note {
                        Text(note)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                Text("Change")
                    .font(.subheadline)
                    .foregroundStyle(Color.accentColor)
            }
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(trip.isRefreshing ? 0.35 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Change when you leave or arrive")
    }

    private var headline: String {
        if trip.lateBy != nil { return "Leave now, but you'll be late" }
        switch trip.timing {
        case .now: return "Leave now"
        case .leaveAt: return "Leave at " + Format.time(trip.departure)
        case .arriveBy: return "Leave by " + Format.time(trip.departure)
        }
    }

    private func arrival(_ last: TimelineStop) -> String {
        let text = "Arrive at \(last.place.name) at \(Format.time(last.arrival))"
        guard !Calendar.current.isDateInToday(trip.departure) else { return text }
        let day = Format.day(trip.departure)
        return day.prefix(1).uppercased() + day.dropFirst() + " · " + text.prefix(1).lowercased() + text.dropFirst()
    }

    private var breakdown: String {
        guard let last = trip.timeline.last else { return "" }
        let total = last.arrival.timeIntervalSince(trip.departure)
        let waiting = total - trip.driveSeconds - trip.stopSeconds
        var parts = [Format.duration(trip.driveSeconds) + " driving"]
        if trip.stopSeconds > 0 { parts.append(Format.duration(trip.stopSeconds) + " at stops") }
        if waiting >= 60 { parts.append(Format.duration(waiting) + " waiting") }
        return parts.joined(separator: " + ")
    }

    /// Time / Distance / Fuel, right on the route. Changing it re-optimizes in place.
    @ViewBuilder private var objectivePicker: some View {
        if trip.windows.isEmpty {
            Picker("Optimize for", selection: Binding(get: { trip.objective }, set: { trip.switchObjective($0) })) {
                Text("Time").tag(Plan.Objective.time)
                Text("Distance").tag(Plan.Objective.distance)
                Text("Fuel").tag(Plan.Objective.fuel)
            }
            .pickerStyle(.segmented)
            .disabled(trip.isCalculating)
            .accessibilityHint("Re-optimizes the route for fastest time, fewest miles or lowest fuel cost")
        } else {
            Text("Arrival times are set, so this route is planned for time.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var timeline: some View {
        VStack(spacing: 0) {
            if let start = trip.start {
                TimelineRow(badge: .start, title: "Start: " + start.name, detail: nil,
                            time: Format.time(trip.departure)) { start.openInMaps() }
                Divider().padding(.leading, 56)
            }
            ForEach(trip.timeline) { row in
                TimelineRow(badge: row.number.map { .number($0) } ?? .end,
                            title: row.number == nil ? "End: " + row.place.name : row.place.name,
                            detail: (trip.flexible[row.place.id] != nil ? "Best on your route · " : "")
                                + Format.duration(row.leg.seconds) + " · " + Format.miles(row.leg.miles),
                            time: Format.time(row.arrival)) { row.place.openInMaps() }
                if row.minutes != nil, let place = trip.stop(row.place.id) { stopTime(row, place) }
                if row.id != trip.timeline.last?.id {
                    Divider().padding(.leading, 56)
                }
            }
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    /// "5 min here · leave 12:09 PM", changeable in place.
    private func stopTime(_ row: TimelineStop, _ place: Place) -> some View {
        Menu {
            StopMinutesPicker(place: place)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "hourglass")
                Text((row.minutes ?? 0) == 0 ? "Add time here" : "\(StopMinutes.label(row.minutes ?? 0)) here · leave \(Format.time(row.leaves))")
                Image(systemName: "chevron.up.chevron.down").font(.caption2)
                Spacer(minLength: 0)
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(Color.accentColor)
            .padding(.leading, 56)
            .padding(.trailing, 14)
            .frame(minHeight: 44, alignment: .top)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Time at \(place.name): \(StopMinutes.label(row.minutes ?? 0)). Leave at \(Format.time(row.leaves))")
        .accessibilityHint("Changes how long you stay")
    }

    /// Apple Maps takes every stop in order on iOS 18.4 and later; earlier versions get the first stop.
    private func startNavigation() {
        let stops = trip.timeline.map(\.place)
        guard let destination = stops.last else { return }
        if #available(iOS 18.4, *), stops.count > 1, var parts = URLComponents(string: "https://maps.apple.com/directions") {
            func point(_ place: Place) -> String {
                "\(place.coordinate.latitude),\(place.coordinate.longitude)"
            }
            var items: [URLQueryItem] = []
            if let start = trip.start, !start.isCurrentLocation {
                items.append(URLQueryItem(name: "source", value: point(start)))
            }
            items += stops.dropLast().map { URLQueryItem(name: "waypoint", value: point($0)) }
            items.append(URLQueryItem(name: "destination", value: point(destination)))
            items.append(URLQueryItem(name: "mode", value: "driving"))
            parts.queryItems = items
            if let url = parts.url {
                openURL(url)
                return
            }
        }
        stops.first?.openInMaps()
    }

    private func summary(_ plan: Plan) -> String {
        let total = trip.timeline.last.map { $0.arrival.timeIntervalSince(trip.departure) } ?? plan.estimate.seconds
        var parts = [Format.stops(trip.stops.count), Format.miles(plan.estimate.miles), Format.duration(total) + " total"]
        if let cost = fuel.cost(plan.estimate) { parts.append("est. " + Format.money(cost)) }
        return parts.joined(separator: " · ")
    }

    private var needsUpdate: some View {
        ContentUnavailableView {
            Label("Route Needs Updating", systemImage: "arrow.triangle.2.circlepath")
        } description: {
            Text(trip.status ?? trip.progress ?? trip.missing ?? "Your trip changed since the last route.")
        } actions: {
            Button(trip.isCalculating ? "Cancel" : "Optimize Route") {
                if trip.isCalculating { trip.cancel() } else { trip.calculate() }
            }
            .buttonStyle(.borderedProminent)
            .disabled(!trip.canPlan && !trip.isCalculating)
        }
    }
}

private struct TimelineRow: View {
    enum Badge { case start, number(Int), end }

    let badge: Badge
    let title: String
    let detail: String?
    let time: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                badgeView
                    .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    if let detail {
                        Text(detail)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                Text(time)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens directions in Apple Maps")
    }

    @ViewBuilder private var badgeView: some View {
        switch badge {
        case .start:
            Image(systemName: "house.fill").font(.title3).foregroundStyle(.secondary)
        case .number(let value):
            Text("\(value)")
                .font(.subheadline.bold())
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.accentColor))
                .accessibilityLabel("Stop \(value)")
        case .end:
            Image(systemName: "flag.checkered").font(.title3).foregroundStyle(.secondary)
        }
    }
}

/// Numbered pins and drive lines for the planned order.
struct RouteMap: View {
    @Environment(TripStore.self) private var trip

    var body: some View {
        Map(initialPosition: .automatic) {
            ForEach(Array(trip.routeLines.enumerated()), id: \.offset) { item in
                MapPolyline(item.element)
                    .stroke(Color.accentColor, lineWidth: 5)
            }
            if let start = trip.start {
                Annotation("Start", coordinate: start.coordinate) {
                    Image(systemName: "house.fill")
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Color.accentColor))
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                }
            }
            ForEach(trip.timeline.filter { $0.number != nil || !sameAsStart($0.place) }) { row in
                Annotation(row.place.name, coordinate: row.place.coordinate) {
                    Group {
                        if let number = row.number {
                            Text("\(number)").font(.subheadline.bold())
                        } else {
                            Image(systemName: "flag.checkered").font(.caption.bold())
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Color.accentColor))
                    .overlay(Circle().stroke(.white, lineWidth: 2))
                }
            }
        }
        .mapControls { MapCompass() }
        .id(trip.timeline.map(\.id))
        .accessibilityLabel("Map of the optimized route")
    }

    /// A round trip ends where it starts, so the start pin stands for both.
    private func sameAsStart(_ place: Place) -> Bool {
        guard let start = trip.start else { return false }
        return abs(start.coordinate.latitude - place.coordinate.latitude) < 0.0001
            && abs(start.coordinate.longitude - place.coordinate.longitude) < 0.0001
    }
}
