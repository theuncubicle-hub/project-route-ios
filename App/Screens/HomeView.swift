import SwiftUI

/// What opens the place search sheet from Home.
enum AddSource: String, Identifiable {
    case voice, manual, calendar, reminders
    var id: String { rawValue }
}

struct HomeView: View {
    @Environment(TripStore.self) private var trip
    @State private var adding: AddSource?
    @State private var showEditor = false
    @State private var showRoute = false
    @State private var waitingForPlan = false
    @State private var choosing: Endpoint?
    @State private var planningByVoice = false
    @State private var timing = false

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                VStack(spacing: 6) {
                    Text("Plan Your Trip")
                        .font(.largeTitle.bold())
                    Text("Say your errands in your own words, or add stops one at a time.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .padding(.top, 8)

                MicButton { planningByVoice = true }

                HStack(spacing: 12) {
                    ActionTile(title: "Add Stop", systemImage: "plus") { adding = .manual }
                    ActionTile(title: "From Calendar", systemImage: "calendar") { adding = .calendar }
                    ActionTile(title: "From Reminders", systemImage: "list.bullet") { adding = .reminders }
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("Upcoming Trip")
                        .font(.title3.bold())
                    TripCard(choosing: $choosing, timing: $timing) { showEditor = true }
                    if trip.replanOffer {
                        ReplanBanner()
                    }
                    optimizeButton
                    if let note = trip.status ?? trip.progress {
                        Text(note)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .multilineTextAlignment(.center)
                    }
                    if trip.plan != nil {
                        Button("View Optimized Route") { showRoute = true }
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
        .safeAreaInset(edge: .bottom, spacing: 0) { HomeBanner() }
        .navigationTitle("TidyRoute")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showEditor) { TripEditor() }
        .navigationDestination(isPresented: $showRoute) { RouteView() }
        .sheet(item: $adding) { source in
            PlaceSearch(title: "Add Stop", autoVoice: source == .voice, importSource: importSource(source),
                        initialQuery: demoQuery, near: trip.start?.coordinate,
                        selectFlexible: { trip.addStop($0, flexible: $1) }) { place in
                trip.addStop(place)
            }
        }
        .sheet(isPresented: $planningByVoice) {
            VoiceTripSheet(initialText: demoSpoken)
        }
        .onAppear {
            #if DEBUG
            if DemoTrip.screen == "voice" { planningByVoice = true }
            #endif
        }
        .endpointPicker($choosing)
        .sheet(isPresented: $timing) { TimingSheet() }
        .onAppear(perform: openSaved)
        .onChange(of: trip.openRequested) { openSaved() }
        .alert("Couldn't Build Your Route", isPresented: Binding(
            get: { trip.failure != nil && !showRoute },
            set: { if !$0 { trip.failure = nil } }
        )) {
            Button("Try Again") {
                waitingForPlan = true
                trip.calculate()
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text(trip.failure ?? "")
        }
        .onChange(of: trip.plan != nil) { _, ready in
            if ready && waitingForPlan { showRoute = true }
            waitingForPlan = false
        }
        #if DEBUG
        .task {
            DemoTrip.seed(trip)
            if DemoTrip.screen == "editor" { showEditor = true; return }
            if DemoTrip.screen == "search" { adding = .manual; return }
            if DemoTrip.screen == "timing" { timing = true; return }
            if DemoTrip.screen == "trips" { return }
            if let screen = DemoTrip.screen, screen != "home", trip.plan == nil {
                waitingForPlan = true
                trip.calculate()
            }
        }
        #endif
        .onChange(of: trip.isCalculating) { _, busy in
            if !busy && trip.plan == nil { waitingForPlan = false }
        }
    }

    /// A trip opened from Trips is planned right away and its route shown.
    private func openSaved() {
        guard trip.openRequested else { return }
        trip.openRequested = false
        showEditor = false
        guard trip.canPlan else { showRoute = false; return }
        waitingForPlan = true
        trip.calculate()
    }

    private var optimizeButton: some View {
        Button {
            if trip.isCalculating {
                trip.cancel()
            } else if let step = trip.nextStep {
                switch step {
                case .start: choosing = .start
                case .stops: adding = .manual
                case .end: choosing = .end
                }
            } else {
                waitingForPlan = true
                trip.calculate()
            }
        } label: {
            HStack(spacing: 8) {
                if trip.isCalculating { ProgressView().tint(.white) }
                Text(trip.isCalculating ? "Cancel" : (trip.nextStep?.action ?? "Optimize Route"))
                    .font(.headline)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: 14))
        .controlSize(.large)
        .accessibilityHint(trip.canPlan ? "Finds the best order for your stops" : "Next step to set up your trip")
    }

    private var demoSpoken: String {
        #if DEBUG
        DemoTrip.spoken
        #else
        ""
        #endif
    }

    private var demoQuery: String {
        #if DEBUG
        DemoTrip.query
        #else
        ""
        #endif
    }

    private func importSource(_ source: AddSource) -> LocationImport.Source? {
        switch source {
        case .calendar: return .calendar
        case .reminders: return .reminders
        default: return nil
        }
    }
}

private struct MicButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 10) {
                Image(systemName: "mic.fill")
                    .font(.system(size: 52, weight: .medium))
                Text("Tap to Speak")
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(.white)
            .frame(width: 168, height: 168)
            .background(Circle().fill(Color.accentColor))
            .overlay(Circle().stroke(Color.accentColor.opacity(0.18), lineWidth: 12).padding(-8))
            .shadow(color: Color.accentColor.opacity(0.3), radius: 16, y: 8)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 8)
        .accessibilityLabel("Speak your trip")
        .accessibilityHint("Say every stop in your own words, like pick up coffee, then drop it off. You review it before anything is added.")
    }
}

private struct ActionTile: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                    .frame(height: 28)
                Text(title)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity, minHeight: 84)
            .padding(.vertical, 10)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}

/// Trip setup at a glance: Start, Stops and End, each with a check or "Not set".
private struct TripCard: View {
    @Environment(TripStore.self) private var trip
    @Binding var choosing: Endpoint?
    @Binding var timing: Bool
    let editStops: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            row(title: "Start", value: trip.startLabel, done: trip.start != nil) { choosing = .start }
            Divider().padding(.leading, 52)
            row(title: "Stops",
                value: trip.stops.isEmpty ? "None yet" : Format.stops(trip.stops.count),
                done: !trip.stops.isEmpty, action: editStops)
            Divider().padding(.leading, 52)
            row(title: "End", value: trip.endValue, done: trip.endChosen) { choosing = .end }
            Divider().padding(.leading, 52)
            row(title: "When", value: trip.timing.label, done: true) { timing = true }
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private func row(title: String, value: String, done: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(done ? Color.green : Color.secondary)
                    .frame(width: 26)
                Text(title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                Text(value)
                    .font(.subheadline)
                    .foregroundStyle(done ? .secondary : Color.accentColor)
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title): \(value)")
        .accessibilityValue(done ? "Done" : "Not set")
    }
}

/// Offered after an edit when the setting is Ask first.
struct ReplanBanner: View {
    @Environment(TripStore.self) private var trip

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .foregroundStyle(Color.accentColor)
            Text("Your trip changed. Update the route?")
                .font(.subheadline)
            Spacer(minLength: 0)
            Button("Later") { trip.replanOffer = false }
                .font(.subheadline)
            Button("Update") { trip.calculate() }
                .font(.subheadline.weight(.semibold))
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }
}
