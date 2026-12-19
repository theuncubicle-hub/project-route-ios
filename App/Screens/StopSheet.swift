import SwiftUI

struct ArrivalWindow {
    var earliest = Date()
    var latest = Date().addingTimeInterval(3600)
}

/// Everything about one stop: how long, when in the trip, and where.
struct StopSheet: View {
    @Environment(TripStore.self) private var trip
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    /// Choose where the trip ends, when this stop is the end.
    let changeEnd: () -> Void
    @State private var editingArrival = false
    @State private var choosingLocation = false

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: trip.stop(id).map { trip.title($0) } ?? "Stop")
            if let place = trip.stop(id) {
                ScrollView {
                    VStack(spacing: 18) {
                        if !trip.isFinal(place) { howLong(place) }
                        if trip.stops.count > 1 || trip.windows[id] != nil { order(place) } else { setTimeOnly(place) }
                        location(place)
                        Button(role: .destructive) {
                            dismiss()
                            trip.remove(place)
                        } label: {
                            Label("Remove stop", systemImage: "trash")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Theme.danger)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 12)
                }
                Button("Done") { dismiss() }
                    .buttonStyle(MainButtonStyle())
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
            }
        }
        .background(Theme.ground.ignoresSafeArea())
        .sheet(isPresented: $choosingLocation) {
            if let place = trip.stop(id) { ChooseLocationSheet(place: place) }
        }
        .sheet(isPresented: $editingArrival) {
            if let place = trip.stop(id) { ArrivalSheet(place: place).presentationDetents([.medium, .large]) }
        }
    }

    // MARK: How long

    private func howLong(_ place: Place) -> some View {
        let minutes = trip.minutes(at: place)
        return VStack(spacing: 14) {
            Text("How long will you be here?")
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack {
                stepButton("minus", "One minute less") { trip.setMinutes(max(minutes - 1, 0), at: place) }
                    .disabled(minutes == 0)
                Spacer()
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(minutes)").font(Theme.display(50, .medium, relativeTo: .largeTitle)).monospacedDigit()
                    Text("min").font(Theme.display(20, relativeTo: .title3))
                }
                .foregroundStyle(Theme.ink)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(minutes) minutes")
                Spacer()
                stepButton("plus", "One minute more") { trip.setMinutes(min(minutes + 1, 24 * 60), at: place) }
            }
            HStack(spacing: 6) {
                ForEach([5, 10, 15, 20, 30, 60], id: \.self) { choice in
                    Button { trip.setMinutes(choice, at: place) } label: {
                        Text("\(choice)")
                            .font(Theme.display(17, relativeTo: .body))
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)
                            .padding(.top, 2)
                            .foregroundStyle(choice == minutes ? Theme.onMarker : Theme.ink)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(choice == minutes ? Theme.selected : Theme.ground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(choice) minutes")
                    .accessibilityAddTraits(choice == minutes ? .isSelected : [])
                }
            }
        }
        .padding(16)
        .card()
    }

    private func stepButton(_ image: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: image)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(Theme.ink)
                .frame(width: 56, height: 56)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.brassEdge, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
    }

    // MARK: When in the trip

    private func order(_ place: Place) -> some View {
        let others = trip.stops.filter { $0.id != place.id }
        return VStack(spacing: 8) {
            heading("When in the trip")
            VStack(spacing: 0) {
                option("Wherever is fastest", on: trip.isFree(place)) { trip.letAppDecide(place) }
                if trip.stops.count > 1 {
                    if trip.mustFollow(place).isEmpty {
                        option("First", on: trip.isFirst(place)) { trip.goFirst(place) }
                    }
                    if trip.mustPrecede(place).isEmpty {
                        option("Last", detail: "Good for cold or frozen items", on: trip.isLast(place)) { trip.goLast(place) }
                    }
                    ForEach(trip.rules.filter { $0.first == place.id || $0.then == place.id }, id: \.self) { rule in ruleRow(rule) }
                    menu("Before another stop", others, conflict: { trip.wouldConflict(first: place, then: $0) }) {
                        trip.addRule(first: place, then: $0)
                    }
                    menu("After another stop", others, conflict: { trip.wouldConflict(first: $0, then: place) }) {
                        trip.addRule(first: $0, then: place)
                    }
                }
                setTime(place)
            }
            .card()
        }
    }

    private func setTimeOnly(_ place: Place) -> some View {
        VStack(spacing: 0) { setTime(place) }.card()
    }

    private func setTime(_ place: Place) -> some View {
        option("At a set time", detail: trip.windows[place.id].map { "Arrive by " + Format.when($0.latest) },
               on: trip.windows[place.id] != nil, divider: false) { editingArrival = true }
    }

    private func ruleRow(_ rule: OrderRule) -> some View {
        let before = rule.first == id
        let other = trip.displayName(before ? rule.then : rule.first)
        return Menu {
            if rule.backToBack {
                Button("Allow stops in between", systemImage: "arrow.down") { trip.toggleBackToBack(rule) }
            } else if let first = trip.stop(rule.first), let then = trip.stop(rule.then), trip.canLinkBackToBack(first: first, then: then) {
                Button("Go straight there", systemImage: "link") { trip.toggleBackToBack(rule) }
            }
            Button("Remove this order", systemImage: "xmark", role: .destructive) { trip.removeRule(rule) }
        } label: {
            rowLabel((rule.backToBack ? "Right " : "Sometime ") + (before ? "before " : "after ") + other,
                     detail: rule.backToBack ? "Nothing in between" : "Other stops can come between", on: true)
        }
        .accessibilityHint("Change or remove this order")
    }

    private func menu(_ title: String, _ others: [Place], conflict: @escaping (Place) -> Bool, add: @escaping (Place) -> Void) -> some View {
        Menu {
            ForEach(others) { other in
                Button(Format.capitalized(trip.displayName(other.id))) { add(other) }.disabled(conflict(other))
            }
        } label: {
            rowLabel(title, trailing: "chevron.up.chevron.down")
        }
    }

    private func option(_ title: String, detail: String? = nil, on: Bool, divider: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) { rowLabel(title, detail: detail, on: on, divider: divider) }
            .buttonStyle(.plain)
            .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func rowLabel(_ title: String, detail: String? = nil, on: Bool = false, divider: Bool = true, trailing: String? = nil) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(on ? .body.weight(.semibold) : .body).foregroundStyle(Theme.ink)
                if let detail { Text(detail).font(.subheadline).foregroundStyle(Theme.quiet) }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            if on {
                Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(Theme.accent)
            } else if let trailing {
                Image(systemName: trailing).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.quiet)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .frame(minHeight: 48)
        .overlay(alignment: .bottom) { if divider { Theme.line.frame(height: 1) } }
        .contentShape(Rectangle())
    }

    // MARK: Where

    private func location(_ place: Place) -> some View {
        let option = trip.flexible[place.id]
        return VStack(spacing: 8) {
            heading("Where")
            VStack(spacing: 0) {
                if let option {
                    Button { choosingLocation = true } label: {
                        place2("Change location",
                               option.locked || trip.plan != nil ? (place.address.isEmpty ? place.name : place.address) : "The fastest one for your trip")
                    }
                    .buttonStyle(.plain)
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(place.name).foregroundStyle(Theme.ink)
                        if !place.address.isEmpty { Text(place.address).font(.subheadline).foregroundStyle(Theme.quiet) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .accessibilityElement(children: .combine)
                }
                if trip.isFinal(place) {
                    Theme.line.frame(height: 1)
                    Button {
                        dismiss()
                        changeEnd()
                    } label: {
                        place2("End somewhere else", "Your trip ends here now")
                    }
                    .buttonStyle(.plain)
                }
            }
            .card()
        }
    }

    private func place2(_ title: String, _ detail: String) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(Theme.ink)
                Text(detail).font(.subheadline).foregroundStyle(Theme.quiet)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            Chevron()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.quiet)
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 4)
    }
}

/// An earliest and latest arrival for one stop.
private struct ArrivalSheet: View {
    @Environment(TripStore.self) private var trip
    @Environment(\.dismiss) private var dismiss
    let place: Place
    @State private var window = ArrivalWindow()

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Set a time")
            ScrollView {
                VStack(spacing: 14) {
                    VStack(spacing: 0) {
                        DatePicker("Not before", selection: Binding(
                            get: { window.earliest },
                            set: { window = ArrivalWindow(earliest: $0, latest: max(window.latest, $0)) }
                        ))
                        .padding(14)
                        Theme.line.frame(height: 1)
                        DatePicker("Arrive by", selection: Binding(
                            get: { window.latest },
                            set: { window = ArrivalWindow(earliest: window.earliest, latest: max(window.earliest, $0)) }
                        ), in: window.earliest...)
                        .padding(14)
                    }
                    .card()
                    Text("For appointments or store hours you know. Traffic can change.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.quiet)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                    if trip.windows[place.id] != nil {
                        Button("Remove this time") {
                            trip.setWindow(nil, for: place)
                            dismiss()
                        }
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.danger)
                        .frame(minHeight: 44)
                    }
                }
                .padding(.horizontal, 16)
            }
            Button("Save time") {
                trip.setWindow(window, for: place)
                dismiss()
            }
            .buttonStyle(MainButtonStyle())
            .padding(16)
        }
        .background(Theme.ground.ignoresSafeArea())
        .onAppear {
            if let saved = trip.windows[place.id] {
                window = saved
            } else if let day = trip.timing.date {
                window = ArrivalWindow(earliest: day.addingTimeInterval(-3600), latest: day)
            }
        }
    }
}
