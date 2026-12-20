import SwiftUI

/// Toll roads and highways, with what avoiding each does to this trip.
struct AvoidSheet: View {
    @Environment(TripStore.self) private var trip
    @Environment(\.dismiss) private var dismiss
    @State private var roads = AvoidRoads()
    @State private var everyTrip = false
    /// Driving time of the current order for each set of choices.
    @State private var times: [AvoidRoads: Double] = [:]
    @State private var failed: Set<AvoidRoads> = []
    @State private var ready = false

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Roads to avoid")
            ScrollView {
                VStack(spacing: 14) {
                    VStack(spacing: 0) {
                        choice("Toll roads", "dollarsign.circle", $roads.tolls, effect(\.tolls))
                        Theme.line.frame(height: 1)
                        choice("Highways", "road.lanes", $roads.highways, effect(\.highways))
                    }
                    .card()
                    Text("Apple Maps avoids these when it can. Sometimes there is no other way.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.quiet)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                    Toggle(isOn: $everyTrip) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Use for every new trip").font(.body.weight(.semibold)).foregroundStyle(Theme.ink)
                            Text("You can still change one trip").font(.subheadline).foregroundStyle(Theme.quiet)
                        }
                    }
                    .tint(Theme.toggle)
                    .padding(16)
                    .card()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }
            Button("Done", action: save)
                .buttonStyle(MainButtonStyle())
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
        }
        .background(Theme.ground.ignoresSafeArea())
        .onAppear {
            guard !ready else { return }
            roads = trip.avoid
            everyTrip = !trip.avoid.isEmpty && AvoidRoads.usual == trip.avoid
            ready = true
        }
        .task(id: ready ? roads : nil) {
            guard ready else { return }
            for wanted in [roads, flipped(\.tolls), flipped(\.highways)] where times[wanted] == nil {
                let seconds = await trip.driveSeconds(avoiding: wanted)
                guard !Task.isCancelled else { return }
                if let seconds { times[wanted] = seconds } else { failed.insert(wanted) }
            }
        }
    }

    private func flipped(_ road: WritableKeyPath<AvoidRoads, Bool>) -> AvoidRoads {
        var other = roads
        other[keyPath: road].toggle()
        return other
    }

    private func effect(_ road: WritableKeyPath<AvoidRoads, Bool>) -> String {
        let other = flipped(road)
        guard let now = times[roads], let then = times[other] else {
            return failed.contains(roads) || failed.contains(other) ? "Time difference isn't available right now" : "Checking the difference…"
        }
        let on = roads[keyPath: road]
        let added = on ? now - then : then - now
        if added < 60 { return on ? "Adds no time to this trip" : "Would add no time to this trip" }
        return (on ? "Adds about " : "Would add about ") + Format.duration(added)
    }

    private func choice(_ title: String, _ image: String, _ on: Binding<Bool>, _ detail: String) -> some View {
        Toggle(isOn: on) {
            HStack(spacing: 14) {
                Image(systemName: image).font(.system(size: 19)).foregroundStyle(Theme.accent).frame(width: 26).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text(detail).font(.subheadline).foregroundStyle(Theme.quiet)
                }
            }
        }
        .tint(Theme.toggle)
        .padding(16)
    }

    private func save() {
        if everyTrip {
            AvoidRoads.usual = roads
        } else if AvoidRoads.usual == trip.avoid || AvoidRoads.usual == roads {
            AvoidRoads.usual = AvoidRoads()
        }
        trip.setAvoid(roads)
        dismiss()
    }
}
