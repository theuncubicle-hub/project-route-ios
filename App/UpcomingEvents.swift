import EventKit
import MapKit
import Observation
import SwiftUI

/// A calendar event with an address, and when to leave for it.
struct UpcomingEvent: Identifiable {
    let id: String
    let title: String
    let start: Date
    let location: String
    /// The address found in Apple Maps; nil until it's found.
    var spot: MKMapItem?
    var leave: Date?
    /// Where the drive was measured from.
    var origin: Place?
}

/// Events in the next week that have an address. Read only after the user turns this on.
@MainActor
@Observable
final class UpcomingEvents {
    private(set) var events: [UpcomingEvent] = []
    private(set) var allowed = false
    private(set) var loaded = false
    @ObservationIgnored private let store = EKEventStore()
    @ObservationIgnored private var found: [String: (Date, UpcomingEvent)] = [:]

    private static let most = 3

    static var hidden: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: AppSettings.hiddenCalendarsKey) ?? []) }
        set { UserDefaults.standard.set(newValue.sorted(), forKey: AppSettings.hiddenCalendarsKey) }
    }

    var calendars: [EKCalendar] {
        store.calendars(for: .event).sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    /// False when calendar access is off and has to be turned on in the Settings app.
    func allow() async -> Bool { (try? await store.requestFullAccessToEvents()) ?? false }

    func load(home: SavedPlace?) async {
        #if DEBUG
        if let demo = DemoTrip.events {
            allowed = true
            loaded = true
            events = demo
            return
        }
        #endif
        allowed = EKEventStore.authorizationStatus(for: .event) == .fullAccess
        guard allowed else { events = []; return }
        let now = Date()
        guard let week = Calendar.current.date(byAdding: .day, value: 7, to: now) else { return }
        let hidden = Self.hidden
        let shown = calendars.filter { !hidden.contains($0.calendarIdentifier) }
        var list: [UpcomingEvent] = []
        if !shown.isEmpty {
            let matches = store.events(matching: store.predicateForEvents(withStart: now, end: week, calendars: shown))
                .filter { !$0.isAllDay && $0.startDate > now && $0.status != .canceled }
                .sorted { $0.startDate < $1.startDate }
            for event in matches where list.count < Self.most {
                guard let address = Self.address(event.location) else { continue }
                let spot = event.structuredLocation?.geoLocation.map { place -> MKMapItem in
                    let item = MKMapItem(placemark: MKPlacemark(coordinate: place.coordinate))
                    item.name = address.components(separatedBy: ", ").first
                    return item
                }
                list.append(UpcomingEvent(id: "\(event.eventIdentifier ?? address)-\(event.startDate.timeIntervalSince1970)",
                                          title: event.title ?? "Event", start: event.startDate, location: address, spot: spot))
            }
        }
        // Keep leave times already worked out while new ones load.
        events = list.map { event in events.first { $0.id == event.id && $0.location == event.location } ?? event }
        loaded = true

        let origin = Self.origin(home)
        for event in list {
            let key = [event.id, event.location, origin.map { "\($0.coordinate.latitude),\($0.coordinate.longitude)" } ?? ""].joined(separator: "|")
            var result = event
            if let known = found[key], known.0.timeIntervalSinceNow > -1800 {
                result = known.1
            } else {
                result = await Self.measure(event, from: origin)
                guard !Task.isCancelled else { return }
                if result.leave != nil { found[key] = (Date(), result) }
            }
            if let index = events.firstIndex(where: { $0.id == event.id }) { events[index] = result }
        }
    }

    /// An address on one line, or nil for online meetings.
    private static func address(_ text: String?) -> String? {
        guard let text else { return nil }
        let line = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.joined(separator: ", ")
        let lower = line.lowercased()
        guard !line.isEmpty, !lower.contains("://"), !["zoom", "microsoft teams", "google meet", "webex", "facetime"].contains(where: lower.hasPrefix)
        else { return nil }
        return line
    }

    /// Home when it's set, else the last known location if the user already shares it.
    private static func origin(_ home: SavedPlace?) -> Place? {
        if let home {
            let place = Place(saved: home)
            place.item.name = "Home"
            return place
        }
        let manager = CLLocationManager()
        guard [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus), let here = manager.location else { return nil }
        let item = MKMapItem(placemark: MKPlacemark(coordinate: here.coordinate))
        item.name = "Current location"
        return Place(item: item)
    }

    private static func measure(_ event: UpcomingEvent, from origin: Place?) async -> UpcomingEvent {
        var event = event
        event.origin = origin
        if event.spot == nil {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = event.location
            if let origin {
                request.region = MKCoordinateRegion(center: origin.coordinate, latitudinalMeters: 80_000, longitudinalMeters: 80_000)
            }
            event.spot = try? await MKLocalSearch(request: request).start().mapItems.first
        }
        guard let origin, let spot = event.spot else { return event }
        let request = MKDirections.Request()
        request.source = origin.item
        request.destination = spot
        request.transportType = .automobile
        AvoidRoads.usual.apply(to: request)
        let around = event.start.addingTimeInterval(-1800)
        if around > Date() { request.departureDate = around }
        guard let eta = try? await MKDirections(request: request).calculateETA() else { return event }
        let leave = event.start.timeIntervalSinceReferenceDate - eta.expectedTravelTime
        event.leave = Date(timeIntervalSinceReferenceDate: (leave / 60).rounded(.down) * 60)
        return event
    }
}

/// Plan's calendar section: the next few events with an address.
struct CalendarSection: View {
    let calendar: UpcomingEvents
    let add: (UpcomingEvent) -> Void
    let choose: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(spacing: 8) {
            let heading = AnyLayout(textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout()))
            heading {
                SectionTitle("On your calendar")
                Button("Choose calendars", action: choose)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(minHeight: 44)
            }
            .padding(.horizontal, 4)
            VStack(spacing: 0) {
                if calendar.events.isEmpty {
                    Text("No events with an address in the next 7 days.")
                        .foregroundStyle(Theme.quiet)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                }
                ForEach(calendar.events) { event in
                    row(event).overlay(alignment: .bottom) {
                        if event.id != calendar.events.last?.id { Theme.line.frame(height: 1) }
                    }
                }
            }
            .card()
        }
    }

    private func row(_ event: UpcomingEvent) -> some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(Format.capitalized(Format.day(event.start)) + ", " + Format.time(event.start))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                Text(event.title).font(.body.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                Text(Format.shortAddress(event.location)).font(.subheadline).foregroundStyle(Theme.quiet).lineLimit(2)
                if let leave = event.leave {
                    Text(leaveText(event, leave)).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button { add(event) } label: {
                Text("Add")
                    .font(Theme.display(16, relativeTo: .body))
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add \(event.title)")
            .accessibilityHint("Starts a trip that arrives by \(Format.time(event.start))")
        }
        .padding(.leading, 16)
        .padding(.trailing, 12)
        .padding(.vertical, 12)
    }

    private func leaveText(_ event: UpcomingEvent, _ leave: Date) -> String {
        let from = event.origin?.isCurrentLocation == true ? "here" : "home"
        if leave <= Date() { return "Leave now from \(from)" }
        let same = Calendar.current.isDate(leave, inSameDayAs: event.start)
        return "Leave by \(same ? Format.time(leave) : Format.when(leave)) from \(from)"
    }
}

/// Which calendars Plan may show events from.
struct ChooseCalendarsSheet: View {
    let calendar: UpcomingEvents
    @State private var hidden = UpcomingEvents.hidden

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Choose calendars")
            List {
                Section {
                    ForEach(calendar.calendars, id: \.calendarIdentifier) { item in
                        Toggle(isOn: Binding(
                            get: { !hidden.contains(item.calendarIdentifier) },
                            set: { if $0 { hidden.remove(item.calendarIdentifier) } else { hidden.insert(item.calendarIdentifier) } }
                        )) {
                            HStack(spacing: 12) {
                                Circle().fill(Color(cgColor: item.cgColor)).frame(width: 12, height: 12).accessibilityHidden(true)
                                Text(item.title).foregroundStyle(Theme.ink)
                            }
                        }
                        .tint(Theme.toggle)
                    }
                } footer: {
                    Text("Plan shows up to 3 events with an address from the next 7 days.").foregroundStyle(Theme.quiet)
                }
                .listRowBackground(Theme.surface)
            }
            .themedList()
        }
        .background(Theme.ground.ignoresSafeArea())
        .onChange(of: hidden) { UpcomingEvents.hidden = hidden }
    }
}
