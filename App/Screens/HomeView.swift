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

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                VStack(spacing: 6) {
                    Text("Plan Your Trip")
                        .font(.largeTitle.bold())
                    Text("Tell me your stops, or add them manually.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .padding(.top, 8)

                MicButton { adding = .voice }

                HStack(spacing: 12) {
                    ActionTile(title: "Add Stop", systemImage: "plus") { adding = .manual }
                    ActionTile(title: "From Calendar", systemImage: "calendar") { adding = .calendar }
                    ActionTile(title: "From Reminders", systemImage: "list.bullet") { adding = .reminders }
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("Upcoming Trip")
                        .font(.title3.bold())
                    UpcomingCard { showEditor = true }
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
        .navigationTitle("Project Route")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showEditor) { TripEditor() }
        .navigationDestination(isPresented: $showRoute) { RouteView() }
        .sheet(item: $adding) { source in
            PlaceSearch(title: "Add Stop", autoVoice: source == .voice, importSource: importSource(source)) { place in
                trip.addStop(place)
            }
        }
        .onChange(of: trip.plan != nil) { _, ready in
            if ready && waitingForPlan { showRoute = true }
            waitingForPlan = false
        }
        #if DEBUG
        .task {
            DemoTrip.seed(trip)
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

    private var optimizeButton: some View {
        Button {
            if trip.isCalculating {
                trip.cancel()
            } else if trip.canPlan {
                waitingForPlan = true
                trip.calculate()
            } else {
                showEditor = true
            }
        } label: {
            HStack(spacing: 8) {
                if trip.isCalculating { ProgressView().tint(.white) }
                Text(trip.isCalculating ? "Cancel" : "Optimize Route")
                    .font(.headline)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: 14))
        .controlSize(.large)
        .accessibilityHint(trip.canPlan ? "Finds the best order for your stops" : (trip.missing ?? ""))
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
        .accessibilityLabel("Speak a stop")
        .accessibilityHint("Say a store or address. You review it before it is added.")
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

private struct UpcomingCard: View {
    @Environment(TripStore.self) private var trip
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(trip.stops.isEmpty ? "No stops yet" : Format.stops(trip.stops.count) + " · " + trip.endLabel)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(trip.start.map { "From " + $0.name } ?? "Tap to choose a start and end")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Edit start, stops and end")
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
