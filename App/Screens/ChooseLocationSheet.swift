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
                    Text("\(choices.count) nearby · closest to your start first")
                } footer: {
                    Text(trip.plan == nil
                         ? "Plan the route to see how much time each location adds."
                         : "“+ min” is extra time for the whole trip compared with the best location. “About” means an estimate; the rest use Apple Maps drive times.")
                }
            }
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
                if let extra = choice.extra {
                    Text(extraText(extra, exact: choice.exact))
                        .font(.footnote.weight(extra < 30 ? .semibold : .regular))
                        .foregroundStyle(extra < 30 ? Color.green : Color(.secondaryLabel))
                }
            }
            .monospacedDigit()
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Uses this location for the stop")
    }

    private func extraText(_ extra: Double, exact: Bool) -> String {
        let objective = trip.objective
        if objective == .time {
            if extra < 30 { return "Best" }
            return (exact ? "+" : "About +") + Format.duration(extra)
        }
        if extra < 0.05 { return "Best" }
        return (exact ? "+" : "About +") + Format.miles(extra)
    }
}
