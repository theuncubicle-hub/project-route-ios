import MapKit
import RouteCore
import SwiftUI

/// Every location of an "any" stop (every UPS Store near the trip, say). The best three come first,
/// with how much each adds to the whole trip; the rest are one tap away.
struct ChooseLocationSheet: View {
    let place: Place
    @Environment(TripStore.self) private var trip
    @Environment(\.dismiss) private var dismiss
    @State private var showAll = false

    var body: some View {
        let option = trip.flexible[place.id]
        let choices = trip.locations(for: place)
        let best = Self.best(choices)
        VStack(spacing: 0) {
            SheetHeader(title: option.map { "Which \($0.label)?" } ?? "Choose a location")
            ScrollView {
                VStack(spacing: 14) {
                    map(best)
                    VStack(spacing: 10) {
                        HStack {
                            SectionTitle("Best for this trip")
                            if trip.refiningLocations { ProgressView().controlSize(.small) }
                        }
                        .padding(.horizontal, 4)
                        rows(best, locked: option?.locked == true)
                        Text(trip.plan == nil
                             ? "Find your route first to see how each one changes your trip."
                             : "Extra time is for your whole trip, not just the drive there. “About” means an estimate.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.quiet)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                        if option?.locked == true {
                            Button("Let TidyRoute pick") {
                                trip.useBestLocation(for: place)
                                dismiss()
                            }
                            .buttonStyle(QuietButtonStyle())
                        }
                        if choices.count > best.count {
                            Button {
                                showAll.toggle()
                            } label: {
                                HStack {
                                    Text(showAll ? "Show fewer" : "See all \(choices.count) nearby")
                                    Spacer()
                                    Image(systemName: showAll ? "chevron.up" : "chevron.down").font(.system(size: 13, weight: .semibold))
                                }
                            }
                            .buttonStyle(QuietButtonStyle())
                            if showAll {
                                Text("Closest to your start first")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Theme.quiet)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 4)
                                rows(choices, locked: option?.locked == true)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }
            }
        }
        .background(Theme.ground.ignoresSafeArea())
        .task { await trip.refineLocations(for: place) }
    }

    /// The current pick, then the two that change the trip least.
    private static func best(_ choices: [LocationChoice]) -> [LocationChoice] {
        let others = choices.filter { !$0.isPick }.sorted {
            ($0.extra ?? .infinity, $0.milesFromStart ?? .infinity) < ($1.extra ?? .infinity, $1.milesFromStart ?? .infinity)
        }
        return Array((choices.filter(\.isPick).prefix(1) + others).prefix(3))
    }

    private func map(_ best: [LocationChoice]) -> some View {
        Map(initialPosition: .automatic) {
            ForEach(Array(trip.routeLines.enumerated()), id: \.offset) { item in
                MapPolyline(item.element).stroke(Theme.accent, lineWidth: 4)
            }
            ForEach(best) { choice in
                Annotation(choice.item.name ?? "", coordinate: choice.item.placemark.coordinate) {
                    if choice.isPick {
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Theme.onMarker)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(Theme.marker))
                            .overlay(Circle().strokeBorder(Theme.surface, lineWidth: 2).padding(-2))
                    } else {
                        Circle().strokeBorder(Theme.marker, lineWidth: 3)
                            .background(Circle().fill(Theme.surface))
                            .frame(width: 18, height: 18)
                    }
                }
            }
        }
        .mapStyle(.standard(emphasis: .muted))
        .frame(height: 190)
        .overlay(alignment: .top) { Theme.line.frame(height: 1) }
        .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
        .accessibilityLabel("Map of the best locations")
    }

    private func rows(_ choices: [LocationChoice], locked: Bool) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(choices) { choice in
                Button {
                    trip.useLocation(choice.item, for: place)
                    dismiss()
                } label: {
                    row(choice, locked: locked)
                        .overlay(alignment: .bottom) { if choice.id != choices.last?.id { Theme.line.frame(height: 1) } }
                }
                .buttonStyle(.plain)
            }
        }
        .card()
    }

    private func row(_ choice: LocationChoice, locked: Bool) -> some View {
        let spot = Place(item: choice.item)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(spot.name).font(choice.isPick ? .body.weight(.semibold) : .body).foregroundStyle(Theme.ink)
                Text([spot.address, choice.milesFromStart.map { Format.miles($0) + " from start" } ?? ""].filter { !$0.isEmpty }.joined(separator: "\n"))
                    .font(.subheadline)
                    .foregroundStyle(Theme.quiet)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            if choice.isPick {
                Text(locked ? "Your pick" : trip.objective == .time ? "Fastest" : "Shortest").font(Theme.display(16, relativeTo: .body)).foregroundStyle(Theme.accent)
                Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(Theme.accent).accessibilityHidden(true)
            } else if let extra = choice.extra {
                Text(extraText(extra, exact: choice.exact))
                    .font(Theme.display(16, relativeTo: .body))
                    .foregroundStyle(extra < 0 && choice.exact ? Theme.accent : Theme.ink)
                    .multilineTextAlignment(.trailing)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(choice.isPick ? Theme.accent.opacity(0.08) : .clear)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(choice.isPick ? .isSelected : [])
        .accessibilityHint("Uses this location for the stop")
    }

    private func extraText(_ extra: Double, exact: Bool) -> String {
        let about = exact ? "" : "About "
        // An estimate is never trusted to say "faster"; real drive times are fetched for the likeliest ones.
        if !exact && extra < 60 && trip.objective == .time { return trip.refiningLocations ? "Checking" : "About the same" }
        if !exact && extra < 0.1 && trip.objective != .time { return trip.refiningLocations ? "Checking" : "About the same" }
        if trip.objective == .time {
            if abs(extra) < 60 { return "Same time" }
            return about + (extra > 0 ? "+" + Format.duration(extra) : Format.duration(-extra) + " faster")
        }
        if abs(extra) < 0.1 { return "Same distance" }
        return about + (extra > 0 ? "+" + Format.miles(extra) : Format.miles(-extra) + " shorter")
    }
}
