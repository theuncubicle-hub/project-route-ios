import SwiftUI

/// Parked at a stop: how long is left here, and what's next.
struct AtStopView: View {
    let session: DriveSession
    @Binding var showStops: Bool
    @Binding var ending: Bool

    var body: some View {
        let here = session.stops.first
        let next = session.stops.dropFirst().first
        ScrollView {
            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    Text("You're at \(here?.place.name ?? "your stop")")
                        .font(Theme.display(30, .bold, relativeTo: .largeTitle))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        ring(left: session.leaveBy.timeIntervalSince(context.date))
                    }
                    .padding(.top, 24)
                    HStack(spacing: 10) { more(5); more(10) }.padding(.top, 22)
                }
                .padding(.horizontal, 20)
                .padding(.top, 24)
                .padding(.bottom, 26)
                .frame(maxWidth: .infinity)
                .background(LinearGradient(colors: [Theme.deepTop, Theme.deep], startPoint: .top, endPoint: .bottom))
                VStack(spacing: 14) {
                    if let next {
                        HStack(spacing: 12) {
                            StopBadge(number: session.number + 1, last: session.stops.count == 2)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Next: \(next.place.name)").font(Theme.display(19, .bold, relativeTo: .title3)).foregroundStyle(Theme.ink)
                                Text(session.nextLeg.map { "\(Format.duration($0.seconds)) drive, \(Format.miles($0.miles))" } ?? "Checking the drive…")
                                    .font(.subheadline).foregroundStyle(Theme.quiet)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityElement(children: .combine)
                            Button { showStops = true } label: {
                                Text("All stops").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                                    .frame(minHeight: 44).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(16)
                        .card()
                    }
                    Text(session.standing)
                        .foregroundStyle(session.isLate ? Theme.danger : Theme.ink)
                        .multilineTextAlignment(.center)
                }
                .padding(16)
            }
        }
        .background {
            VStack(spacing: 0) { Theme.deepTop.frame(height: 300); Theme.ground }.ignoresSafeArea()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 10) {
                Button("End") { ending = true }
                    .font(Theme.display(18, relativeTo: .headline))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 22)
                    .frame(minHeight: 54)
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
                    .accessibilityLabel("End drive")
                Button { session.goOn() } label: { Label("Go to \(next?.place.name ?? "the next stop")", systemImage: "location") }
                    .buttonStyle(MainButtonStyle())
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Theme.surface.ignoresSafeArea())
            .overlay(alignment: .top) { Theme.line.frame(height: 1) }
        }
    }

    private func more(_ minutes: Int) -> some View {
        Button { session.stay(minutes) } label: {
            Text("\(minutes) more min")
                .font(Theme.display(16, relativeTo: .body))
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .frame(minHeight: 46)
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.white.opacity(0.3), lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func ring(left: TimeInterval) -> some View {
        let whole = max(session.leaveBy.timeIntervalSince(session.stayed), 1)
        let over = left <= 0
        let seconds = Int(abs(left).rounded(.up))
        return ZStack {
            Circle().stroke(Color.white.opacity(0.14), lineWidth: 9)
            Circle().trim(from: 0, to: over ? 1 : left / whole)
                .stroke(over ? Theme.softOnDeep : Theme.brass, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                if over {
                    Text("Time to go").font(Theme.display(28, .bold, relativeTo: .title))
                    Text("Planned until \(Format.time(session.leaveBy))").font(.subheadline).foregroundStyle(Theme.softOnDeep)
                } else {
                    Text(String(format: "%d:%02d", seconds / 60, seconds % 60))
                        .font(Theme.display(54, .medium, relativeTo: .largeTitle))
                        .monospacedDigit()
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                    Text("left here").font(.subheadline).foregroundStyle(Theme.softOnDeep)
                }
            }
            .foregroundStyle(.white)
            .padding(24)
        }
        .frame(width: 208, height: 208)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(over ? "Time to go. Planned until \(Format.time(session.leaveBy))" : "\(Format.duration(max(left, 60))) left here")
    }
}

/// The end of the trip.
struct FinishedView: View {
    let session: DriveSession
    let close: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            CarIcon(style: .saved, height: 120)
            Text("You've arrived").font(Theme.display(34, .bold, relativeTo: .largeTitle)).foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            if let last = session.done.last {
                Text("\(last.name) at \(Format.time(last.time)). \(session.done.count == 1 ? "1 stop" : "\(session.done.count) stops") done.")
                    .foregroundStyle(Theme.softOnDeep)
            }
            Spacer()
            Button("Done", action: close).buttonStyle(MainButtonStyle(onDeep: true))
        }
        .multilineTextAlignment(.center)
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(LinearGradient(colors: [Theme.deepTop, Theme.deep], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
    }
}

/// Every stop of the drive: skip, move, add, or hand over to Apple Maps.
struct DriveStopsSheet: View {
    let session: DriveSession
    let openInMaps: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var dragging = false
    @State private var adding = false

    var body: some View {
        let times = session.arrivals
        let parked = session.phase == .atStop
        let moving = session.movable
        VStack(spacing: 0) {
            SheetHeader(title: "Stops left")
            ScrollView {
                VStack(spacing: 14) {
                    VStack(spacing: 0) {
                        ForEach(session.done) { stop in
                            RailRow(mark: .stop, above: stop.id != session.done.first?.id, title: stop.name, details: ["Done at \(Format.time(stop.time))"], divider: true) {
                                Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(Theme.accent).accessibilityHidden(true)
                            }
                        }
                        if parked, let here = session.stops.first {
                            RailRow(mark: .number(session.number), above: !session.done.isEmpty, title: here.place.name, details: ["You're here"], divider: true)
                        }
                        ReorderStack(items: moving, id: \.id, name: { $0.place.name }, dragging: $dragging, moved: { session.setOrder($0) }) { stop, index, handle in
                            let last = index == moving.count - 1
                            RailRow(mark: last ? .end : .number(session.number + index + (parked ? 1 : 0)),
                                    above: index > 0 || parked || !session.done.isEmpty, below: !last, title: stop.place.name,
                                    details: [detail(index, last, times[stop.id])], divider: !last) {
                                HStack(spacing: 2) {
                                    if !last {
                                        Button { session.skip(stop.id) } label: {
                                            Text("Skip").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                                                .padding(.horizontal, 14)
                                                .frame(minHeight: 44)
                                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line))
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("Skip \(stop.place.name)")
                                    }
                                    if moving.count > 1 { handle }
                                }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    .card()
                    Button { adding = true } label: { Label("Add a stop on the way", systemImage: "plus") }.buttonStyle(QuietButtonStyle())
                    VStack(spacing: 0) {
                        if moving.count > 1 {
                            action("Find the fastest order again", "point.topleft.down.to.point.bottomright.curvepath") { session.findFastest() }
                            Theme.line.frame(height: 1)
                        }
                        action("Open in Apple Maps", "location") {
                            dismiss()
                            openInMaps()
                        }
                    }
                    .card()
                    if session.searching {
                        HStack(spacing: 8) { ProgressView(); Text("Checking traffic for every order") }.font(.subheadline).foregroundStyle(Theme.quiet)
                    } else if let note = session.note {
                        Text(note).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    }
                    Text("Pull over or ask a passenger before making changes.")
                        .font(.subheadline).foregroundStyle(Theme.quiet).multilineTextAlignment(.center)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }
            .scrollDisabled(dragging)
            Button { dismiss() } label: { Text(parked ? "Done" : "Back to driving") }
                .buttonStyle(MainButtonStyle())
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
        }
        .background(Theme.ground.ignoresSafeArea())
        .onAppear { session.note = nil }
        .sheet(isPresented: $adding) {
            PlaceSearch(title: "Add a stop", near: session.spot ?? session.stops.first?.place.coordinate) { session.add($0) }
        }
    }

    private func detail(_ index: Int, _ last: Bool, _ time: Date?) -> String {
        let name = last ? "Final stop" : index == 0 ? "Next" : "Arrive"
        guard let time else { return name }
        return name == "Arrive" ? "Arrive \(Format.time(time))" : "\(name), \(Format.time(time))"
    }

    private func action(_ title: String, _ image: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 14) {
                Image(systemName: image).font(.system(size: 18)).foregroundStyle(Theme.accent).frame(width: 26).accessibilityHidden(true)
                Text(title).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
                Chevron()
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Shown once, before the first drive.
struct SafetySheet: View {
    let start: () -> Void
    let useAppleMaps: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var accepted = false

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Before you drive")
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 18) {
                        point("speaker.wave.2", "Listen, don't read", "Turns are spoken. Set your phone in a mount before you go.")
                        point("exclamationmark.triangle", "Follow the road, not the app", "Signs, closures and police come first. Directions can be wrong.")
                        point("car", "Let a passenger make changes", "Or pull over first.")
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Your use of this real-time route guidance application is at your sole risk. Location data may not be accurate.")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(Theme.ink)
                        if let terms = URL(string: "https://theuncubicle-hub.github.io/project-route-ios/terms.html") {
                            Link("Read the terms of use", destination: terms)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Theme.accent)
                                .frame(minHeight: 44)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
                    Button { accepted.toggle() } label: {
                        HStack(spacing: 12) {
                            Image(systemName: accepted ? "checkmark.square.fill" : "square")
                                .font(.system(size: 25))
                                .foregroundStyle(accepted ? Theme.accent : Theme.quiet)
                            Text("I understand and accept the terms").foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                        }
                        .frame(minHeight: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 4)
                    .accessibilityAddTraits(.isToggle)
                    .accessibilityValue(accepted ? "Checked" : "Not checked")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }
            VStack(spacing: 10) {
                Button("Start driving") {
                    UserDefaults.standard.set(AppSettings.driveTerms, forKey: AppSettings.driveTermsKey)
                    dismiss()
                    start()
                }
                .buttonStyle(MainButtonStyle())
                .disabled(!accepted)
                Button("Use Apple Maps instead") {
                    dismiss()
                    useAppleMaps()
                }
                .buttonStyle(QuietButtonStyle())
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(Theme.ground.ignoresSafeArea())
    }

    private func point(_ image: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: image)
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(Theme.accent)
                .frame(width: 44, height: 44)
                .background(Theme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold)).foregroundStyle(Theme.ink)
                Text(detail).font(.subheadline).foregroundStyle(Theme.quiet)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
