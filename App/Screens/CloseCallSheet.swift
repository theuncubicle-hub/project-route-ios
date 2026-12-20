import MapKit
import RouteCore
import SwiftUI

/// Two or three locations of a chain suit the trip about equally well, so the user picks.
struct CloseCallSheet: View {
    let choice: CloseChoice
    @Environment(TripStore.self) private var trip
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize

    /// In the order you'd reach them.
    private var options: [CloseChoice.Option] { choice.options.sorted { $0.position < $1.position } }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Which \(choice.label)?")
            ScrollView {
                VStack(spacing: 14) {
                    map
                    VStack(alignment: .leading, spacing: 12) {
                        Text("It\u{2019}s a close call, so you choose.")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                            .padding(.horizontal, 4)
                        VStack(spacing: 0) {
                            ForEach(options) { option in
                                Button {
                                    trip.choose(option, for: choice.id)
                                    dismiss()
                                } label: { row(option) }
                                .buttonStyle(.plain)
                                .accessibilityHint("Uses this location for the stop")
                                if option.id != options.last?.id { Theme.line.frame(height: 1) }
                            }
                        }
                        .card()
                        Text("Differences are for your whole trip. You can switch later on Your route.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.quiet)
                            .padding(.horizontal, 4)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }
            }
        }
        .background(Theme.ground.ignoresSafeArea())
    }

    /// A, B, C: matches each row to its pin. Two locations can both be stop 1.
    private func letter(_ option: CloseChoice.Option) -> some View {
        let index = options.firstIndex { $0.id == option.id } ?? 0
        return Text(["A", "B", "C"][min(index, 2)])
            .font(.custom(Theme.Weight.bold.rawValue, fixedSize: 14))
            .padding(.top, 2)
            .foregroundStyle(Theme.onMarker)
            .frame(width: 26, height: 26)
            .background(Circle().fill(Theme.marker))
            .accessibilityHidden(true)
    }

    private func row(_ option: CloseChoice.Option) -> some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 12))
        return HStack(alignment: .top, spacing: 12) {
            letter(option)
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Stop \(option.position)").font(Theme.display(20, relativeTo: .title3)).foregroundStyle(Theme.ink)
                    Text(Place(item: option.item).address.isEmpty ? option.item.name ?? choice.label : Place(item: option.item).address)
                        .foregroundStyle(Theme.ink)
                    if let miles = option.milesFromStart {
                        Text(Format.miles(miles) + " from your start").font(.subheadline).foregroundStyle(Theme.quiet)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(option.isPick ? pickLabel : option.difference(trip.objective))
                    .font(Theme.display(17, relativeTo: .body))
                    .foregroundStyle(option.isPick ? Theme.accent : Theme.ink)
                    .multilineTextAlignment(.trailing)
            }
        }
        .padding(16)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var pickLabel: String {
        let best = !choice.options.contains { trip.objective == .time ? $0.extraSeconds <= -30 : $0.extraMiles <= -0.05 }
        return best ? (trip.objective == .time ? "Fastest" : "Shortest") : "In your route"
    }

    private var map: some View {
        Map(initialPosition: .automatic) {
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
            ForEach(options) { option in
                Annotation(option.street ?? choice.label, coordinate: option.item.placemark.coordinate) {
                    letter(option)
                        .overlay(Circle().strokeBorder(Theme.surface, lineWidth: 2).padding(-2))
                }
            }
        }
        .mapStyle(.standard(emphasis: .muted))
        .safeAreaPadding(.bottom, 22)
        .frame(height: 210)
        .overlay(alignment: .top) { Theme.line.frame(height: 1) }
        .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
        .accessibilityLabel("Map of the locations to choose from")
    }
}

extension CloseChoice.Option {
    var street: String? { item.placemark.thoroughfare }

    /// "+1 min", "Same time", "0.2 mi shorter". On Distance and Fuel the time is added when it differs.
    func difference(_ objective: Plan.Objective) -> String {
        let time = abs(extraSeconds) < 30 ? "Same time"
            : extraSeconds > 0 ? "+" + Format.duration(extraSeconds) : Format.duration(extraSeconds) + " faster"
        guard objective != .time else { return time }
        let miles = abs(extraMiles) < 0.05 ? "Same distance"
            : extraMiles > 0 ? "+" + Format.miles(extraMiles) : Format.miles(extraMiles) + " shorter"
        return abs(extraSeconds) < 30 ? miles : miles + "\n" + time
    }

    /// "Starbucks on E Woodmen Rd adds about 1 min"
    func sentence(_ label: String, _ objective: Plan.Objective) -> String {
        let name = street.map { "\(Format.capitalized(label)) on \($0)" } ?? "Another \(label)"
        if objective == .time {
            if abs(extraSeconds) < 30 { return name + " takes the same time" }
            return name + (extraSeconds > 0 ? " adds about " : " saves about ") + Format.duration(extraSeconds)
        }
        if abs(extraMiles) < 0.05 { return name + " is the same distance" }
        return name + (extraMiles > 0 ? " adds " : " saves ") + Format.miles(extraMiles)
    }
}
