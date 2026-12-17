import MapKit
import RouteCore
import SwiftUI

/// "Optimized Route": map, timeline and Apple Maps handoff. No ads on this screen.
struct RouteView: View {
    @Environment(TripStore.self) private var trip
    @AppStorage(AppSettings.mpgKey) private var mpg = 0.0
    @AppStorage(AppSettings.priceKey) private var price = 0.0
    @AppStorage(AppSettings.tripsKey) private var savedData = Data()
    @State private var showEditor = false
    @State private var showComparison = false
    @State private var saved = false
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
        .navigationDestination(isPresented: $showComparison) { ComparisonView() }
        .sheet(item: $demoLocations) { ChooseLocationSheet(place: $0) }
        #if DEBUG
        .task {
            if DemoTrip.screen == "locations" {
                while trip.plan == nil { try? await Task.sleep(for: .seconds(1)) }
                demoLocations = trip.stops.first { trip.flexible[$0.id] != nil }
            }
            if DemoTrip.screen == "comparison" {
                try? await Task.sleep(for: .seconds(1))
                showComparison = true
            }
        }
        #endif
    }

    private func planned(_ plan: Plan) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                RouteMap()
                    .frame(height: 300)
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
                    objectivePicker
                    if trip.replanOffer { ReplanBanner() }
                    VStack(alignment: .leading, spacing: 16) {
                        timeline
                        savingsButton(plan)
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
                    HStack {
                        Text("Tap a stop for directions to just that stop.")
                        Spacer()
                        Button(saved ? "Saved" : "Save Trip", systemImage: saved ? "checkmark" : "square.and.arrow.down") {
                            savedData = SavedTrip.encode([trip.snapshot()] + SavedTrip.load(savedData))
                            saved = true
                        }
                        .disabled(saved)
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
                .padding(20)
            }
        }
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
                if row.id != trip.timeline.last?.id {
                    Divider().padding(.leading, 56)
                }
            }
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder private func savingsButton(_ plan: Plan) -> some View {
        Button { showComparison = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "leaf.fill")
                    .foregroundStyle(.green)
                if let original = plan.original, original.seconds - plan.estimate.seconds >= 60 {
                    Text("Saves \(Format.duration(original.seconds - plan.estimate.seconds)) vs. your order")
                } else {
                    Text("Compare with your order")
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .font(.body.weight(.semibold))
            .foregroundStyle(.primary)
            .padding(16)
            .background(Color.green.opacity(0.14), in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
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
        var parts = [Format.stops(trip.stops.count), Format.miles(plan.estimate.miles), Format.duration(plan.estimate.seconds)]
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
