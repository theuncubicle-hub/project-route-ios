import SwiftUI
import RouteCore
import MapKit

private enum SearchRole: String, Identifiable {
    case start = "Choose start", stop = "Add stop", home = "Home", work = "Work", end = "Custom end"
    var id: String { rawValue }
}

struct Dashboard: View {
    @StateObject private var location = StartLocation()
    @State private var roads = RoadService()
    @State private var start: Place?
    @State private var stops: [Place] = []
    @State private var windows: [UUID: ArrivalWindow] = [:]
    @State private var end: Place?
    @State private var ending = "Choose end"
    @State private var search: SearchRole?
    @State private var objective = Plan.Objective.time
    @State private var first = false
    @State private var last = false
    @State private var plan: Plan?
    @State private var task: Task<Void, Never>?
    @State private var status: String?
    @AppStorage("replan") private var mode = "Ask first"
    @State private var offer = false
    @State private var previousPlan = false
    @AppStorage("mpg") private var mpg = 0.0
    @AppStorage("price") private var price = 0.0

    private var pins: [Place] {
        [start].compactMap { $0 } + stops + [end].compactMap { $0 }
    }

    var body: some View {
        List {
            Map {
                ForEach(pins) { place in
                    Marker(place.name, coordinate: place.coordinate)
                }
            }
            .id(pins.map(\.id))
            .frame(height: 210)
            .listRowInsets(EdgeInsets())
            endpoints
            #if DEBUG && targetEnvironment(simulator) && canImport(GoogleMobileAds)
            NavigationLink("Simulator purchase and ad tests") { CommerceLab() }
            #endif
            itinerary
            options
            Section {
                if let status { Text(status).foregroundStyle(.secondary) }
                if task != nil {
                    Button("Cancel calculation", role: .cancel) { invalidate() }
                } else {
                    Button("Plan route", systemImage: "point.topleft.down.to.point.bottomright.curvepath") { calculate() }
                        .disabled(start == nil || stops.isEmpty || ending == "Choose end")
                }
            } footer: {
                Text("Apple Maps receives searches and road estimate requests. Plan while parked.")
            }
            if offer {
                Section {
                    Button("Recalculate after edits?") { calculate() }
                    Button("Later") { offer = false }
                }
            }
            if let plan {
                Summary(plan: plan, mpg: mpg, price: price)
                Section("Upcoming stops") {
                    ForEach(Array(plan.order.enumerated()), id: \.offset) { position, index in
                        if stops.indices.contains(index - 1) {
                            navigationButton(stops[index - 1], position: position + 1)
                        }
                    }
                    if let end { navigationButton(end) }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Project Route")
        .toolbar { EditButton() }
        .sheet(item: $search) { role in
            PlaceSearch(title: role.rawValue) { place in
                invalidate()
                switch role {
                case .start: location.cancel(); start = place
                case .stop:
                    if last && !stops.isEmpty {
                        stops.insert(place, at: stops.count - 1)
                    } else {
                        stops.append(place)
                    }
                default: end = place; ending = role.rawValue
                }
            }
        }
        .onChange(of: pins.map(\.id)) {
            guard previousPlan, start != nil, !stops.isEmpty, ending != "Choose end" else { return }
            if mode == "Automatic" { calculate() }
            if mode == "Ask first" { offer = true }
        }
        .onChange(of: mode) { offer = false }
        .onChange(of: location.place?.id) { invalidate(); start = location.place }
        .onChange(of: objective) { invalidate() }
        .onChange(of: first) { invalidate() }
        .onChange(of: last) { invalidate() }
    }

    private var endpoints: some View {
        Section("Start and end") {
            Button(start?.name ?? "Choose start", systemImage: "mappin") { search = .start }
            Button("Use current location", systemImage: "location") { location.request() }
            if let message = location.message { Text(message) }
            Menu {
                Button("Open route") { invalidate(); end = nil; ending = "Open route" }
                Button("Home") { search = .home }
                Button("Work") { search = .work }
                Button("Custom end") { search = .end }
            } label: {
                Label([ending, end?.name].compactMap { $0 }.joined(separator: " · "), systemImage: "flag")
            }
        }
    }

    private var itinerary: some View {
        Section("Original order") {
            ForEach(stops) { place in
                StopOptions(place: place, window: Binding(
                    get: { windows[place.id] },
                    set: { value in
                        invalidate()
                        windows[place.id] = value
                        if value != nil { objective = .time }
                    }
                )) {
                    invalidate()
                    stops.removeAll { $0.id == place.id }
                    stops.append(place)
                    last = true
                }
            }
            .onDelete { offsets in
                invalidate()
                if offsets.contains(0) { first = false }
                if offsets.contains(stops.count - 1) { last = false }
                for index in offsets { windows[stops[index].id] = nil }
                stops.remove(atOffsets: offsets)
            }
            .onMove { from, to in invalidate(); stops.move(fromOffsets: from, toOffset: to) }
            Button("Add stop", systemImage: "plus.circle") { search = .stop }
            Toggle("Keep first stop", isOn: $first)
            Toggle("Keep last stop", isOn: $last)
        }
    }

    private var options: some View {
        Section {
            Picker("Minimize", selection: $objective) {
                ForEach(Plan.Objective.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .disabled(!windows.isEmpty)
            if !windows.isEmpty {
                Text("Arrival windows use elapsed time, including waits, for up to 15 stops. Departure is assumed at calculation completion.")
            }
            Picker("After trip edits", selection: $mode) {
                ForEach(["Ask first", "Automatic", "Off"], id: \.self) { Text($0) }
            }
            DisclosureGroup("Fuel preferences") {
                LabeledContent("Miles per gallon") {
                    TextField("MPG", value: $mpg, format: .number).keyboardType(.decimalPad)
                }
                LabeledContent("USD per gallon") {
                    TextField("Price", value: $price, format: .number).keyboardType(.decimalPad)
                }
            }
        } footer: {
            Text("Fuel planning minimizes miles at constant efficiency. Enter positive values to estimate cost.")
        }
    }

    private func navigationButton(_ place: Place, position: Int? = nil) -> some View {
        Button((position.map { "\($0). " } ?? "End · ") + place.name, systemImage: "arrow.triangle.turn.up.right.diamond") {
            place.item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
        }
        .accessibilityValue(place.item.placemark.title ?? "")
        .accessibilityHint("Opens driving directions from your location in Apple Maps")
    }

    private func invalidate() {
        offer = false
        task?.cancel()
        roads.cancel()
        task = nil
        plan = nil
        status = nil
    }

    private func calculate() {
        invalidate()
        guard windows.isEmpty || stops.count <= 15 else {
            status = "Scheduled routes support up to 15 stops. Reduce stops or remove time windows."
            return
        }
        let schedule = windows
        let points = pins
        let fixed = end != nil
        let goal = objective, keepFirst = first, keepLast = last
        task = Task { @MainActor in
            defer { if !Task.isCancelled { task = nil } }
            do {
                let (matrix, nearby) = try await roads.matrix(points, fixedEnd: fixed, lockFirst: keepFirst, lockLast: keepLast) { done, count in
                    status = "Checking roads · \(done) of \(count)"
                }
                try Task.checkCancellation()
                let departure = Date()
                var times: [Int: ClosedRange<Double>] = [:]
                for (index, place) in points.enumerated() {
                    if let window = schedule[place.id] {
                        let startTime = window.earliest.timeIntervalSince(departure)
                        times[index] = startTime...window.latest.timeIntervalSince(departure)
                    }
                }
                let constraints = times
                let result = try await Task.detached(priority: .userInitiated) {
                    try Plan(matrix: matrix, fixedEnd: fixed, objective: goal,
                             lockFirst: keepFirst, lockLast: keepLast, windows: constraints, nearby: nearby)
                }.value
                try Task.checkCancellation()
                previousPlan = true
                plan = result
                status = nil
            } catch {
                guard !Task.isCancelled else { return }
                if error is OptimizationError {
                    status = "No route found. Check stops, timing and locks."
                } else if (error as? MKError)?.code == .loadingThrottled {
                    status = "Apple Maps request limit reached. Try again in a minute."
                } else {
                    status = "Road estimates unavailable. Check your connection and retry."
                }
            }
        }
    }
}

private struct Summary: View {
    let plan: Plan
    let mpg: Double
    let price: Double

    var body: some View {
        Section(plan.approximate ? "Estimated trip · approximate order" : "Estimated trip") {
            metrics(plan.estimate)
            if let original = plan.original {
                DisclosureGroup("Original trip estimate") { metrics(original) }
                Text("Savings · negative values indicate an increase").font(.caption)
                metrics(Leg(seconds: original.seconds - plan.estimate.seconds, miles: original.miles - plan.estimate.miles))
            } else {
                Text("Original route unavailable. Savings unknown.")
            }
        }
    }

    @ViewBuilder private func metrics(_ leg: Leg) -> some View {
        Text("\(leg.seconds / 60, specifier: "%.1f") min · \(leg.miles, specifier: "%.1f") mi")
        if let cost = leg.fuelCost(mpg: mpg, dollarsPerGallon: price) {
            Text("\(leg.miles / mpg, specifier: "%.2f") gal · \(cost, format: .currency(code: "USD"))")
        } else {
            Text("Fuel cost unavailable").foregroundStyle(.secondary)
        }
    }
}
