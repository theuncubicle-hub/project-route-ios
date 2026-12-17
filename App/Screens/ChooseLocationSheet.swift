import MapKit
import RouteCore
import SwiftUI

/// Every location of a "best on route" stop (every UPS Store near the trip, say), nearest to the start
/// first, with how much each adds to the whole trip compared with the best one.
struct ChooseLocationSheet: View {
    let place: Place
    @Environment(TripStore.self) private var trip
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let option = trip.flexible[place.id]
        let choices = trip.locations(for: place)
        NavigationStack {
            List {
                Section {
                    Button {
                        trip.useBestLocation(for: place)
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "sparkle.magnifyingglass")
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Best on Route")
                                    .foregroundStyle(Color(.label))
                                Text("TidyRoute picks the \(option?.label ?? "location") that makes your whole trip fastest.")
                                    .font(.footnote)
                                    .foregroundStyle(Color(.secondaryLabel))
                            }
                            Spacer()
                            if option?.locked == false {
                                Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                    .accessibilityAddTraits(option?.locked == false ? .isSelected : [])
                }

                Section {
                    ForEach(choices) { choice in
                        Button {
                            trip.useLocation(choice.item, for: place)
                            dismiss()
                        } label: {
                            row(choice, lockedPick: option?.locked == true)
                        }
                    }
                } header: {
                    HStack {
                        Text("\(choices.count) nearby · closest to your start first")
                        Spacer()
                        if trip.refiningLocations {
                            ProgressView().controlSize(.small)
                        }
                    }
                } footer: {
                    Text(trip.plan == nil
                         ? "Plan the route to see how each location changes your trip."
                         : "Times compare your whole trip with the current pick, using Apple Maps drive times. “About” means an estimate.")
                }
            }
            .task { await trip.refineLocations(for: place) }
            .navigationTitle(option.map { "Choose \($0.label)" } ?? "Choose Location")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func row(_ choice: LocationChoice, lockedPick: Bool) -> some View {
        let spot = Place(item: choice.item)
        return HStack(spacing: 12) {
            Image(systemName: choice.isPick ? "mappin.circle.fill" : "mappin.circle")
                .foregroundStyle(choice.isPick ? Color.accentColor : Color(.secondaryLabel))
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(spot.name)
                    .foregroundStyle(Color(.label))
                if !spot.address.isEmpty {
                    Text(spot.address)
                        .font(.footnote)
                        .foregroundStyle(Color(.secondaryLabel))
                        .lineLimit(2)
                }
                if choice.isPick {
                    Text(lockedPick ? "Your pick" : "Picked for this trip")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                if let miles = choice.milesFromStart {
                    Text(Format.miles(miles))
                        .font(.footnote)
                        .foregroundStyle(Color(.secondaryLabel))
                }
                if choice.isPick {
                    Text(lockedPick ? "Chosen" : "Picked")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.green)
                } else if let extra = choice.extra {
                    Text(extraText(extra, exact: choice.exact))
                        .font(.footnote.weight(extra < 0 && choice.exact ? .semibold : .regular))
                        .foregroundStyle(extra < 0 && choice.exact ? Color.green : Color(.secondaryLabel))
                }
            }
            .monospacedDigit()
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Uses this location for the stop")
    }

    private func extraText(_ extra: Double, exact: Bool) -> String {
        let about = exact ? "" : "About "
        // An estimate is never trusted to say "faster"; real drive times are fetched for the likeliest ones.
        if !exact && extra < 60 && trip.objective == .time { return trip.refiningLocations ? "Checking…" : "About the same" }
        if !exact && extra < 0.1 && trip.objective != .time { return trip.refiningLocations ? "Checking…" : "About the same" }
        if trip.objective == .time {
            if abs(extra) < 60 { return "Same time" }
            return about + (extra > 0 ? "+" + Format.duration(extra) : Format.duration(-extra) + " faster")
        }
        if abs(extra) < 0.1 { return "Same distance" }
        return about + (extra > 0 ? "+" + Format.miles(extra) : Format.miles(-extra) + " shorter")
    }
}
