import MapKit
import RouteCore
import SwiftUI

/// "Tell me your stops": speak the whole trip once, review what was understood, then confirm.
struct VoiceTripSheet: View {
    /// Text to understand right away instead of listening (used for previews and screenshots).
    var initialText = ""
    /// Runs after the stops are added, to plan the route right away.
    var done: () -> Void = {}

    @Environment(TripStore.self) private var trip
    @Environment(\.dismiss) private var dismiss
    @StateObject private var voice = VoiceInput()
    @State private var text = ""
    @State private var phase = Phase.listening
    @State private var heard: [Heard] = []
    @State private var rules: [PickedRule] = []
    @State private var usedAppleIntelligence = false
    @State private var changing: Heard?
    @State private var started = false
    /// Adding to the stops already heard instead of starting over.
    @State private var appending = false
    /// Everything said so far, across "Add More by Voice" rounds.
    @State private var saidBefore = ""
    @State private var addingManually = false
    /// A clock time that was said: arrive by (at the final stop) or leave at.
    @State private var timing: TripTiming?
    /// Where the trip ends. Nothing is assumed: until it's said or picked, the review asks.
    @State private var ending: Ending?
    /// Visit the stops in the order they were said.
    @State private var asSaid = false

    private enum Ending: Hashable { case stop(UUID), start, fastest }
    private var finalStop: UUID? { if case .stop(let id) = ending { return id } else { return nil } }

    private enum Phase { case listening, thinking, review }

    struct Heard: Identifiable {
        var id = UUID()
        var query: String
        var errand: String
        var place: Place?
        /// Set when any of several locations will do; the route picks the best one.
        var option: FlexibleStop?
        var keep = true
        /// Minutes to spend there, when said.
        var minutes: Int?
    }

    struct PickedRule: Identifiable {
        let id = UUID()
        var first: UUID
        var then: UUID
        var backToBack: Bool
        var keep = true
    }

    private var reference: CLLocation? {
        if let start = trip.start {
            return CLLocation(latitude: start.coordinate.latitude, longitude: start.coordinate.longitude)
        }
        let manager = CLLocationManager()
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: return manager.location
        default: return nil
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: phase == .review ? "Here's your trip" : "Say your trip", close: close)
            Group {
                switch phase {
                case .listening: listening
                case .thinking: thinking
                case .review: review
                }
            }
            .frame(maxHeight: .infinity)
            .sheet(isPresented: $addingManually) {
                PlaceSearch(title: "Add a stop", near: reference?.coordinate,
                            selectFlexible: { place, option in
                                heard.append(Heard(query: place.name, errand: "", place: place, option: option))
                            }) { place in
                    heard.append(Heard(query: place.name, errand: "", place: place))
                }
            }
            .sheet(item: $changing) { item in
                PlaceSearch(title: "Choose the place", initialQuery: item.query, near: reference?.coordinate,
                            selectFlexible: { place, option in
                                if let index = heard.firstIndex(where: { $0.id == item.id }) {
                                    heard[index].place = place
                                    heard[index].option = option
                                    heard[index].keep = true
                                }
                            }) { place in
                    if let index = heard.firstIndex(where: { $0.id == item.id }) {
                        heard[index].place = place
                        heard[index].option = nil
                        heard[index].keep = true
                    }
                }
            }
        }
        .background(Theme.ground.ignoresSafeArea())
        .onAppear {
            guard !started else { return }
            started = true
            voice.keepFullText = true
            voice.limit = nil
            if initialText.isEmpty {
                voice.begin()
            } else {
                text = initialText
                Task { await understand() }
            }
        }
        .onChange(of: voice.transcript) { if !voice.transcript.isEmpty { text = voice.transcript } }
        .onDisappear { voice.stop() }
    }

    /// Closing while adding more goes back to the stops already heard.
    private func close() {
        voice.stop()
        if appending && phase == .listening {
            appending = false
            phase = .review
        } else {
            dismiss()
        }
    }

    // MARK: Listening

    private var listening: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 22) {
                    Button {
                        if voice.active { voice.stop() } else { voice.begin() }
                    } label: {
                        Image(systemName: voice.active ? "waveform" : "mic")
                            .font(.system(size: 42, weight: .medium))
                            .symbolEffect(.variableColor.iterative, isActive: voice.active)
                            .foregroundStyle(voice.active ? Theme.glass : .white)
                            .frame(width: 116, height: 116)
                            .background(Circle().fill(LinearGradient(colors: [Theme.deepTop, Theme.deep], startPoint: .top, endPoint: .bottom)))
                            .overlay(Circle().strokeBorder(voice.active ? Theme.brassEdge : Theme.line, lineWidth: 1.5).padding(-7))
                            .shadow(color: .black.opacity(0.2), radius: 12, y: 8)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(voice.active ? "Stop listening" : "Start listening")
                    .padding(.top, 26)
                    Text(appending ? "Say just the stops to add." : (voice.message ?? "Say every stop, how long you'll be there, and when you need to arrive."))
                        .foregroundStyle(Theme.quiet)
                        .multilineTextAlignment(.center)
                    TextField("Pick up Sam at 12 Main St, then Alex at 40 Oak Ave, and be at the movie theater by 12:45",
                              text: $text, axis: .vertical)
                        .lineLimit(3...8)
                        .foregroundStyle(Theme.ink)
                        .padding(16)
                        .card()
                        .accessibilityLabel("What you said")
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
            Button("Done") {
                voice.stop()
                Task { await understand() }
            }
            .buttonStyle(MainButtonStyle())
            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .padding(16)
        }
    }

    private var thinking: some View {
        VStack(spacing: 16) {
            ProgressView().controlSize(.large)
            Text("Finding your stops").foregroundStyle(Theme.quiet)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Review

    private var review: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 14) {
                    said
                    if timing != nil { time }
                    if readyCount > 1 && trip.stops.isEmpty {
                        ChoiceBar(options: [(false, "Best order"), (true, "As I said it")], selection: $asSaid)
                            .accessibilityElement(children: .contain)
                            .accessibilityLabel("Order of stops")
                    }
                    heardStops
                    endsAt
                    if !rules.isEmpty && !asSaid { order }
                    Button {
                        appending = true
                        text = ""
                        phase = .listening
                        voice.begin()
                    } label: { Label("Add something I missed", systemImage: "mic") }
                        .buttonStyle(QuietButtonStyle())
                        .accessibilityHint("Keeps these stops and adds what you say next")
                    HStack {
                        Button("Type a stop") { addingManually = true }.frame(minHeight: 44)
                        Spacer()
                        Button("Start over") { startOver() }.frame(minHeight: 44)
                    }
                    .font(.body.weight(.semibold))
                    .padding(.horizontal, 8)
                    Text(usedAppleIntelligence
                         ? "Understood with Apple Intelligence on this iPhone. Nothing you said was sent anywhere."
                         : "Understood on this iPhone with basic matching, so check each stop.")
                        .font(.footnote)
                        .foregroundStyle(Theme.quiet)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            Button(action: confirm) { Text(addTitle) }
                .buttonStyle(MainButtonStyle())
                .disabled(readyCount == 0)
                .padding(16)
        }
    }

    private var said: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("You said").font(.subheadline.weight(.medium)).foregroundStyle(Theme.softOnDeep)
            Text("\u{201C}\(saidBefore)\u{201D}").foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(LinearGradient(colors: [Theme.deepTop, Theme.deep], startPoint: .top, endPoint: .bottom),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var time: some View {
        if let timing, let date = timing.date {
            let arriving = timing.kind == "arrive"
            VStack(spacing: 0) {
                DatePicker(arriving ? "Arrive by" : "Leave at", selection: Binding(
                    get: { date }, set: { self.timing = TripTiming(kind: timing.kind, date: $0) }
                ), in: min(date, Date())...)
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                Theme.line.frame(height: 1)
                HStack {
                    if arriving, let name = endName { Text("At " + name).foregroundStyle(Theme.quiet).lineLimit(1) }
                    Spacer(minLength: 12)
                    Button("No set time") { self.timing = nil }.font(.subheadline.weight(.semibold)).fixedSize()
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 48)
            }
            .card()
        }
    }

    /// The place the trip ends, if it's known.
    private var endName: String? {
        switch ending {
        case .stop(let id): return heard.first { $0.id == id }.map { title($0) }
        case .start: return "your start"
        case .fastest: return "whichever stop is last"
        case nil: return trip.endChosen ? (trip.finalPlace?.name ?? trip.endValue) : nil
        }
    }

    private var endsAt: some View {
        Menu {
            Picker("Where does the trip end?", selection: $ending) {
                ForEach(heard.filter { $0.place != nil }) { Text(title($0)).tag(Optional(Ending.stop($0.id))) }
                Text("Back to my start").tag(Optional(Ending.start))
                if readyCount > 1 && !asSaid { Text("Wherever is fastest").tag(Optional(Ending.fastest)) }
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "flag.checkered").font(.title3).foregroundStyle(Theme.accent).frame(width: 26).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Where does the trip end?").font(.subheadline).foregroundStyle(Theme.quiet)
                    Text(endName.map { Format.capitalized($0) } ?? "Choose your final stop").font(.body.weight(.semibold)).foregroundStyle(Theme.ink)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.accent)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(minHeight: 60)
            .contentShape(Rectangle())
        }
        .card()
    }

    private var heardStops: some View {
        VStack(spacing: 0) {
            ForEach($heard) { $item in
                let final = item.id == finalStop
                HStack(spacing: 10) {
                    Menu {
                        Button("Choose a different place", systemImage: "mappin.and.ellipse") { changing = item }
                        Button("Remove", systemImage: "trash", role: .destructive) { remove(item.id) }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: item.place == nil ? "questionmark.circle" : (final ? "flag.checkered" : "mappin.circle"))
                                .font(.title3)
                                .foregroundStyle(item.place == nil ? Theme.danger : Theme.accent)
                                .frame(width: 26)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(title(item)).font(.body.weight(.semibold)).foregroundStyle(Theme.ink)
                                Text(final ? "Final stop" : detail(item)).font(.subheadline).foregroundStyle(Theme.quiet).lineLimit(2)
                            }
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .contentShape(Rectangle())
                    }
                    .accessibilityHint("Choose a different place or remove it")
                    if item.place != nil && !final {
                        StopMinutesButton(name: title(item), minutes: Binding(
                            get: { item.minutes ?? StopMinutes.usual }, set: { item.minutes = $0 }
                        ))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .frame(minHeight: 60)
                .overlay(alignment: .bottom) { if item.id != heard.last?.id { Theme.line.frame(height: 1) } }
            }
        }
        .card()
    }

    private var order: some View {
        VStack(spacing: 0) {
            ForEach($rules) { $rule in
                Toggle(isOn: $rule.keep) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ruleText(rule)).foregroundStyle(Theme.ink)
                        Button(rule.backToBack ? "Nothing in between" : "Other stops can come between") { rule.backToBack.toggle() }
                            .font(.subheadline.weight(.semibold))
                            .buttonStyle(.borderless)
                            .frame(minHeight: 30)
                            .accessibilityHint("Switches whether other stops can come between")
                    }
                }
                .tint(Theme.accent)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .overlay(alignment: .bottom) { if rule.id != rules.last?.id { Theme.line.frame(height: 1) } }
            }
        }
        .card()
    }

    private func remove(_ id: UUID) {
        heard.removeAll { $0.id == id }
        rules.removeAll { $0.first == id || $0.then == id }
        if finalStop == id { ending = nil }
    }

    private func startOver() {
        heard = []
        rules = []
        text = ""
        saidBefore = ""
        timing = nil
        ending = nil
        asSaid = false
        appending = false
        phase = .listening
        voice.begin()
    }

    private var readyCount: Int { heard.filter { $0.keep && $0.place != nil }.count }

    private var addTitle: String {
        if trip.start != nil && (trip.endChosen || ending != nil) { return asSaid ? "See times for my order" : "Find the best route" }
        return readyCount == 1 ? "Add 1 stop" : "Add \(readyCount) stops"
    }

    private func title(_ item: Heard) -> String {
        if let option = item.option { return "Any " + option.label }
        return item.place?.name ?? "\u{201C}\(item.query)\u{201D} not found"
    }

    private func detail(_ item: Heard) -> String {
        guard let place = item.place else { return "Tap to search for it" }
        if let option = item.option { return "The fastest of \(option.pool.count) nearby" }
        if !place.address.isEmpty { return place.address }
        return item.errand.isEmpty ? "Tap to change" : Format.capitalized(item.errand)
    }

    private func ruleText(_ rule: PickedRule) -> String {
        let name: (UUID) -> String = { id in
            heard.first { $0.id == id }.map { $0.option.map { "any " + $0.label } ?? $0.place?.name ?? $0.query } ?? ""
        }
        let text = "\(name(rule.first)) before \(name(rule.then))"
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    // MARK: Understanding

    private func understand() async {
        let spoken = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !spoken.isEmpty else { return }
        phase = .thinking
        saidBefore = appending && !saidBefore.isEmpty ? saidBefore + " " + spoken : spoken
        let result = await TripUnderstanding.understand(spoken)
        usedAppleIntelligence = usedAppleIntelligence || result.usedAppleIntelligence
        var items = result.trip.stops.enumerated().map { index, query in
            Heard(query: query, errand: result.errands.indices.contains(index) ? result.errands[index] : "",
                  minutes: result.trip.minutes[index])
        }
        for index in items.indices {
            let kind = result.kinds.indices.contains(index) ? result.kinds[index] : .unknown
            if let found = await PlaceLookup.resolve(items[index].query, kind: kind, near: reference) {
                items[index].place = found.0
                items[index].option = found.1
            }
            items[index].keep = items[index].place != nil
        }
        let newRules = result.trip.rules.map {
            PickedRule(first: items[$0.first].id, then: items[$0.then].id, backToBack: $0.backToBack)
        }
        // Two names run together ("UPS Target"): split into two stops when both are real places nearby.
        // A split stop's order rules move to its first half.
        var expanded: [Heard] = []
        for item in items {
            if item.option == nil, let parts = await PlaceLookup.splitRunTogether(item.query, found: item.place, near: reference) {
                var first = true
                for part in parts {
                    // The first half keeps the original id so its order rules still point at it.
                    var piece = Heard(query: part.0, errand: first ? item.errand : "", place: part.1, option: part.2, minutes: item.minutes)
                    if first { piece.id = item.id }
                    expanded.append(piece)
                    first = false
                }
            } else {
                expanded.append(item)
            }
        }
        if appending {
            // Keep what was already heard; skip anything said twice.
            let fresh = expanded.filter { new in
                !heard.contains { old in
                    guard let a = old.place, let b = new.place else { return false }
                    return CLLocation(latitude: a.coordinate.latitude, longitude: a.coordinate.longitude)
                        .distance(from: CLLocation(latitude: b.coordinate.latitude, longitude: b.coordinate.longitude)) < 30
                        || (old.option != nil && old.option?.label == new.option?.label)
                }
            }
            let kept = Set(fresh.map(\.id))
            heard += fresh
            rules += newRules.filter { kept.contains($0.first) && kept.contains($0.then) }
        } else {
            heard = expanded
            rules = newRules
        }
        if let date = result.trip.arrive?.date(now: Date(), calendar: .current) {
            timing = .arriveBy(date)
        } else if let date = result.trip.leave?.date(now: Date(), calendar: .current) {
            timing = .leaveAt(date)
        }
        // "End at the movies", or the stop an arrival time was said about. Otherwise the review asks.
        let usable = heard.filter { $0.keep && $0.place != nil }
        let said = (result.trip.finalStop ?? result.trip.arriveStop).flatMap { items.indices.contains($0) ? items[$0].id : nil }
        if let said, usable.contains(where: { $0.id == said }) { ending = .stop(said) }
        if ending == nil, !trip.endChosen, trip.stops.isEmpty, usable.count == 1, let only = usable.first { ending = .stop(only.id) }
        appending = false
        phase = .review
    }

    private func confirm() {
        var added: [UUID: Place] = [:]
        for item in heard where item.keep {
            guard let place = item.place else { continue }
            trip.addStop(place, flexible: item.option)
            if let minutes = item.minutes { trip.setMinutes(minutes, at: place) }
            added[item.id] = place
        }
        for rule in rules where rule.keep && !asSaid {
            if let first = added[rule.first], let then = added[rule.then] {
                trip.addRule(first: first, then: then, backToBack: rule.backToBack)
            }
        }
        switch ending {
        case .stop(let id): if let last = added[id] { trip.endAt(last) }
        case .start: trip.setEnd(.start)
        case .fastest: trip.setEnd(.open)
        case nil: break
        }
        if asSaid { trip.setOrder(trip.stops.map(\.id)) }
        if let timing { trip.setTiming(timing) }
        dismiss()
        done()
    }
}
