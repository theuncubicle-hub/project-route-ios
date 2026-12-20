import MapKit
import RouteCore
import SwiftUI

/// Turn-by-turn driving. The next turn is the biggest thing on screen, the next stop sits at the bottom,
/// and there are no ads.
struct DriveView: View {
    @State var session: DriveSession
    let openInMaps: ([Place]) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var height
    @State private var showStops = false
    @State private var ending = false

    var body: some View {
        Group {
            switch session.phase {
            case .driving: driving
            case .atStop: AtStopView(session: session, showStops: $showStops, ending: $ending)
            case .finished: FinishedView(session: session) { close() }
            }
        }
        // Driving text is already large; past this the map would disappear.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .sheet(isPresented: $showStops) {
            DriveStopsSheet(session: session) {
                let places = session.stops.map(\.place)
                close()
                openInMaps(places)
            }
        }
        .confirmationDialog("End this drive?", isPresented: $ending, titleVisibility: .visible) {
            Button("End drive", role: .destructive) { close() }
            Button("Keep driving", role: .cancel) {}
        } message: {
            Text("Your trip stays on Your route.")
        }
        .onAppear {
            #if DEBUG
            DriveDemo.session = session
            #endif
            session.start()
        }
        .interactiveDismissDisabled()
        #if DEBUG
        .task {
            switch DemoTrip.driveScreen {
            case "offer":
                try? await Task.sleep(for: .seconds(6))
                session.demoOffer()
            case "stops":
                try? await Task.sleep(for: .seconds(6))
                showStops = true
            default: break
            }
        }
        #endif
    }

    private func close() {
        session.end()
        dismiss()
    }

    @ViewBuilder private var driving: some View {
        if height == .compact {
            // Sideways: words on the left, road on the right.
            HStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 12) {
                        TurnCard(session: session)
                        DrivePanel(session: session, showStops: $showStops, ending: $ending)
                            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                    .padding(12)
                }
                .frame(width: 350)
                .background(Theme.ground.ignoresSafeArea())
                DriveMap(session: session)
            }
        } else {
            DriveMap(session: session)
                .safeAreaInset(edge: .top, spacing: 0) {
                    TurnCard(session: session).padding(.horizontal, 12).padding(.top, 4)
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    DrivePanel(session: session, showStops: $showStops, ending: $ending)
                        .background {
                            UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22, style: .continuous)
                                .fill(Theme.surface)
                                .shadow(color: .black.opacity(0.22), radius: 14, y: -4)
                                .ignoresSafeArea()
                        }
                }
        }
    }
}

// MARK: The turn

private struct TurnCard: View {
    let session: DriveSession
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 0) {
            if let trouble = session.trouble {
                troubled(trouble)
            } else if session.rerouting {
                line("arrow.triangle.2.circlepath", "Finding a new way", "Follow the road for now")
            } else if let turn = session.turn {
                HStack(spacing: 16) {
                    Image(systemName: turn.kind.symbol)
                        .font(.system(size: 36, weight: .semibold))
                        .foregroundStyle(Theme.glass)
                        .frame(width: 48)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(DriveDistance.shown(session.metersToTurn))
                            .font(Theme.display(34, .bold, relativeTo: .largeTitle))
                            .monospacedDigit()
                        Text(title(turn)).font(.title3.weight(.semibold)).lineLimit(2)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("In \(DriveDistance.spoken(session.metersToTurn)), \(Speakable.text(turn.kind == .arrive ? "arrive at " + title(turn) : turn.instruction))")
                if let after = session.turnAfter {
                    HStack(spacing: 10) {
                        Text("Then").foregroundStyle(Theme.softOnDeep)
                        Image(systemName: after.kind.symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.glass)
                            .accessibilityHidden(true)
                        Text(title(after)).fontWeight(.semibold).foregroundStyle(.white).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .font(.subheadline)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Color.black.opacity(0.22))
                    .accessibilityElement(children: .combine)
                }
            } else {
                line("location", "Getting directions", session.next?.place.name ?? "")
            }
        }
        .background(LinearGradient(colors: [Theme.deepTop, Theme.deep], startPoint: .top, endPoint: .bottom))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
        .shadow(color: .black.opacity(0.3), radius: 12, y: 8)
    }

    private func title(_ turn: Maneuver) -> String {
        turn.kind == .arrive ? session.next?.place.name ?? "Your stop" : turn.road ?? turn.instruction
    }

    @ViewBuilder private func troubled(_ trouble: DriveSession.Trouble) -> some View {
        switch trouble {
        case .lookingForYou: line("location", "Finding your location", "This is faster outside or by a window")
        case .noRoute: line("wifi.exclamationmark", "Can't reach Apple Maps", "Trying again. Follow the road for now")
        case .noPermission:
            VStack(alignment: .leading, spacing: 10) {
                line("location.slash", "Location is off", "Turn it on for TidyRoute to get directions here")
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .buttonStyle(MainButtonStyle(onDeep: true))
                .padding(.horizontal, 18)
                .padding(.bottom, 16)
            }
        }
    }

    private func line(_ image: String, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 16) {
            Image(systemName: image).font(.system(size: 26, weight: .semibold)).foregroundStyle(Theme.glass).frame(width: 48)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.display(24, .bold, relativeTo: .title2)).foregroundStyle(.white)
                if !detail.isEmpty { Text(detail).font(.subheadline).foregroundStyle(Theme.softOnDeep) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(18)
        .accessibilityElement(children: .combine)
    }
}

extension Maneuver.Kind {
    var symbol: String {
        switch self {
        case .left: return "arrow.turn.up.left"
        case .right: return "arrow.turn.up.right"
        case .slightLeft: return "arrow.up.left"
        case .slightRight, .exit: return "arrow.up.right"
        case .uTurn: return "arrow.uturn.down"
        case .roundabout: return "arrow.triangle.swap"
        case .merge: return "arrow.triangle.merge"
        case .straight: return "arrow.up"
        case .arrive: return "flag.checkered"
        }
    }
}

// MARK: The map

private struct DriveMap: View {
    let session: DriveSession
    @State private var position = MapCameraPosition.automatic
    @State private var whole = false
    /// Where the middle of the followed view is on screen. The car is drawn there, so it never shakes.
    @State private var middle: CGPoint?
    @State private var car = CarStyle.saved
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var following: Bool { !whole && !position.positionedByUser }

    var body: some View {
        MapReader { reader in
            Map(position: $position) {
                if let road = session.road {
                    let line = road.path.rest(from: session.along).map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
                    MapPolyline(coordinates: line).stroke(Theme.surface, style: StrokeStyle(lineWidth: 15, lineCap: .round, lineJoin: .round))
                    MapPolyline(coordinates: line).stroke(Theme.accent, style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
                }
                ForEach(Array(session.stops.enumerated()), id: \.element.id) { index, stop in
                    Annotation(stop.place.name, coordinate: stop.place.coordinate) {
                        Group {
                            if index == session.stops.count - 1 {
                                Image(systemName: "flag.checkered").font(.system(size: 13, weight: .bold))
                            } else {
                                Text("\(session.number + index)").font(.custom(Theme.Weight.bold.rawValue, fixedSize: 15)).padding(.top, 2)
                            }
                        }
                        .foregroundStyle(Theme.onMarker)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Theme.marker))
                        .overlay(Circle().strokeBorder(Theme.surface, lineWidth: 2).padding(-2))
                    }
                }
                if !following, let spot = session.spot {
                    Annotation("You", coordinate: spot) {
                        CarIcon(style: car, height: 44).rotationEffect(.degrees(session.heading))
                    }
                }
            }
            .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll, showsTraffic: true))
            .mapControlVisibility(.hidden)
            // Keeps the car low, with more road ahead than behind.
            .safeAreaPadding(.top, 150)
            .onMapCameraChange(frequency: .continuous) { change in
                if following { middle = reader.convert(change.camera.centerCoordinate, to: .global) }
            }
            .overlay(alignment: .topLeading) {
                // Measured on the whole screen, since the map and this layer start at different heights.
                GeometryReader { box in
                    let corner = box.frame(in: .global).origin
                    if following, session.spot != nil, let middle {
                        CarIcon(style: car).position(x: middle.x - corner.x, y: middle.y - corner.y)
                    }
                }
                .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottomLeading) { if session.car != nil { speed.padding(12).padding(.bottom, 20) } }
        .overlay(alignment: .bottomTrailing) { buttons.padding(12).padding(.bottom, 20) }
        .onChange(of: session.tick, initial: true) { follow() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Map following your car")
    }

    private func follow() {
        guard following, let spot = session.spot else { return }
        // Closer in town and near a turn, farther on a highway.
        let pace = session.speed
        let distance = min(max(420 + pace * 28, session.metersToTurn < 250 ? 420 : 560), 1500)
        let camera = MapCamera(centerCoordinate: spot, distance: distance, heading: session.heading, pitch: reduceMotion ? 0 : 45)
        if reduceMotion {
            position = .camera(camera)
        } else {
            withAnimation(.linear(duration: 1)) { position = .camera(camera) }
        }
    }

    private var speed: some View {
        VStack(spacing: 0) {
            Text("\(Int((session.speed * 2.23694).rounded()))")
                .font(Theme.display(25, .bold, relativeTo: .title2))
                .monospacedDigit()
                .foregroundStyle(Theme.ink)
            Text("mph").font(.caption.weight(.medium)).foregroundStyle(Theme.quiet)
        }
        .frame(minWidth: 62, minHeight: 62)
        .card()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Your speed, \(Int((session.speed * 2.23694).rounded())) miles per hour")
    }

    private var buttons: some View {
        VStack(spacing: 10) {
            round(session.voice.muted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                  session.voice.muted ? "Voice off. Tap to turn on" : "Voice on. Tap to mute") { session.voice.toggle() }
            if following {
                round("arrow.up.left.and.arrow.down.right", "See the whole route") {
                    whole = true
                    withAnimation(reduceMotion ? nil : .easeInOut) { position = overview }
                }
            } else {
                round("location.fill", "Follow my car") {
                    whole = false
                    position = .automatic
                    follow()
                }
            }
        }
    }

    private var overview: MapCameraPosition {
        var area = MKMapRect.null
        for place in session.stops.map(\.place.coordinate) + [session.spot].compactMap({ $0 }) {
            area = area.union(MKMapRect(origin: MKMapPoint(place), size: MKMapSize(width: 1, height: 1)))
        }
        for point in session.road?.path.points ?? [] {
            area = area.union(MKMapRect(origin: MKMapPoint(CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)), size: MKMapSize(width: 1, height: 1)))
        }
        let edge = max(max(area.width, area.height) * 0.28, 2000)
        return .rect(area.insetBy(dx: -edge, dy: -edge))
    }

    private func round(_ image: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: image)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .frame(width: 54, height: 54)
                .card()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

// MARK: The next stop

/// The number of a stop, or a flag for the last one.
struct StopBadge: View {
    let number: Int
    var last = false
    var size: CGFloat = 38

    var body: some View {
        Group {
            if last {
                Image(systemName: "flag.checkered").font(.system(size: size * 0.42, weight: .bold))
            } else {
                Text("\(number)").font(.custom(Theme.Weight.bold.rawValue, fixedSize: size * 0.48)).padding(.top, 2)
            }
        }
        .foregroundStyle(Theme.onMarker)
        .frame(width: size, height: size)
        .background(Circle().fill(Theme.marker))
        .accessibilityHidden(true)
    }
}

private struct DrivePanel: View {
    let session: DriveSession
    @Binding var showStops: Bool
    @Binding var ending: Bool

    var body: some View {
        Group {
            if let offer = session.offer { BetterOrder(session: session, offer: offer) } else { nextStop }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 8)
    }

    private var nextStop: some View {
        VStack(spacing: 12) {
            if let stop = session.next {
                HStack(spacing: 12) {
                    StopBadge(number: session.number, last: session.stops.count == 1)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(stop.place.name).font(Theme.display(20, .bold, relativeTo: .title3)).foregroundStyle(Theme.ink).lineLimit(1)
                        Text(session.standing).font(.subheadline).foregroundStyle(session.isLate ? Theme.danger : Theme.quiet).lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    Button { showStops = true } label: {
                        Text("All stops").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if session.road != nil {
                    Theme.line.frame(height: 1)
                    // Refreshed while waiting at a light, too.
                    TimelineView(.periodic(from: .now, by: 20)) { _ in
                        HStack(alignment: .top) {
                            fact(Format.time(session.arrival), "arrive here")
                            Spacer()
                            fact(Format.duration(max(session.secondsLeft, 60)), "left")
                            Spacer()
                            fact(DriveDistance.shown(session.metersLeft), "to go")
                        }
                        .padding(.horizontal, 4)
                    }
                }
            }
            HStack(spacing: 10) {
                Button { ending = true } label: {
                    Text("End")
                        .font(Theme.display(18, relativeTo: .headline))
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 22)
                        .frame(minHeight: 54)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("End drive")
                Button { session.arrive() } label: { Label("I'm here", systemImage: "checkmark") }
                    .buttonStyle(MainButtonStyle())
                    .accessibilityHint("Marks this stop as reached")
            }
        }
    }

    private func fact(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(Theme.display(22, .bold, relativeTo: .title3)).monospacedDigit().foregroundStyle(Theme.ink)
            Text(label).font(.footnote).foregroundStyle(Theme.quiet)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Traffic made another order faster. Nothing changes without a yes.
private struct BetterOrder: View {
    let session: DriveSession
    let offer: DriveSession.Offer

    private func name(_ id: UUID?) -> String { session.stops.first { $0.id == id }?.place.name ?? "" }

    var body: some View {
        let minutes = Format.duration(offer.saves)
        VStack(spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Theme.danger)
                    .frame(width: 44, height: 44)
                    .background(Theme.danger.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("A faster order").font(Theme.display(20, .bold, relativeTo: .title3)).foregroundStyle(Theme.ink)
                    Text("Go to \(name(offer.order.first)) first and save \(minutes).").foregroundStyle(Theme.quiet)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            VStack(alignment: .leading, spacing: 8) {
                fact("New order", offer.order.map(name).joined(separator: ", "))
                fact("Arrive", "\(Format.time(offer.arrive)) instead of \(Format.time(offer.instead))")
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.well, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            Button("Switch and save \(minutes)") { session.takeOffer() }.buttonStyle(MainButtonStyle())
            Button("Keep my order") { session.keepOrder() }.buttonStyle(QuietButtonStyle())
            Text("Keeps your order if you don't answer.").font(.footnote).foregroundStyle(Theme.quiet)
        }
    }

    private func fact(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent).frame(width: 84, alignment: .leading)
            Text(value).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
        }
        .accessibilityElement(children: .combine)
    }
}
