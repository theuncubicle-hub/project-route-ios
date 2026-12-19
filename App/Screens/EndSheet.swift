import SwiftUI

/// Where the trip finishes: one of its stops, back at the start, a saved place, or wherever is fastest.
struct EndSheet: View {
    enum Choice { case home, work, search }

    @Environment(TripStore.self) private var trip
    @Environment(\.dismiss) private var dismiss
    let home: SavedPlace?
    let work: SavedPlace?
    let choose: (Choice) -> Void

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Where does the trip end?")
            ScrollView {
                VStack(spacing: 18) {
                    if !trip.stops.isEmpty {
                        section("At one of your stops") {
                            ForEach(trip.stops) { place in
                                row(trip.title(place), place.address.isEmpty ? nil : place.address, "flag.checkered", on: trip.isFinal(place)) {
                                    trip.endAt(place)
                                }
                            }
                        }
                    }
                    section("Somewhere else") {
                        row("Back to my start", trip.start?.name, "arrow.uturn.backward", on: trip.endKind == .start) { trip.setEnd(.start) }
                        row("Home", home?.name ?? "Set it once", "house", on: trip.endKind == .home) { choose(.home) }
                        row("Work", work?.name ?? "Set it once", "briefcase", on: trip.endKind == .work) { choose(.work) }
                        row("Search for a place", trip.endKind == .custom ? trip.end?.name : nil, "magnifyingglass",
                            on: trip.endKind == .custom) { choose(.search) }
                    }
                    if trip.stops.count > 1 && !trip.ownOrder {
                        section("No preference") {
                            row("Wherever is fastest", "TidyRoute picks which stop is last", "point.topleft.down.to.point.bottomright.curvepath",
                                on: trip.endKind == .open && !trip.endsAtPinnedStop) { trip.setEnd(.open) }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 24)
            }
        }
        .background(Theme.ground.ignoresSafeArea())
    }

    private func section(_ title: String, @ViewBuilder rows: () -> some View) -> some View {
        VStack(spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.quiet)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 4)
            // The line above each row but the first is hidden under the card's edge.
            VStack(spacing: 0) { rows() }.padding(.top, -1).clipped().card()
        }
    }

    private func row(_ title: String, _ detail: String?, _ image: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button {
            action()
            dismiss()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: image).font(.system(size: 18)).foregroundStyle(Theme.accent).frame(width: 26).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(on ? .body.weight(.semibold) : .body).foregroundStyle(Theme.ink)
                    if let detail { Text(detail).font(.subheadline).foregroundStyle(Theme.quiet).lineLimit(2) }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                if on { Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(Theme.accent) }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 54)
            .overlay(alignment: .top) { Theme.line.frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
