import EventKit
import SwiftUI

/// Reads locations from today's events or incomplete reminders, only after the user asks.
struct LocationImport: View {
    enum Source {
        case calendar, reminders

        var title: String { self == .calendar ? "Today's calendar" : "Reminders" }
    }

    let source: Source
    /// Searches for the chosen location so the user can confirm the right match.
    let choose: (String) -> Void
    @State private var store = EKEventStore()
    @State private var locations: [String] = []
    @State private var message = "Checking for locations"
    @State private var loaded = false

    var body: some View {
        Section {
            if locations.isEmpty {
                Text(message).foregroundStyle(Theme.quiet)
            }
            ForEach(locations, id: \.self) { address in
                Button {
                    choose(address)
                } label: {
                    Label(address, systemImage: source == .calendar ? "calendar" : "list.bullet")
                }
            }
        } header: {
            Text(source.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.quiet).textCase(nil)
        } footer: {
            Text("Choose one to search for it. You pick the exact match before it's added.").foregroundStyle(Theme.quiet)
        }
        .listRowBackground(Theme.surface)
        .task {
            guard !loaded else { return }
            loaded = true
            await load()
        }
    }

    private func load() async {
        do {
            let values: [String]
            switch source {
            case .calendar:
                guard try await store.requestFullAccessToEvents() else {
                    message = "Calendar access is off. Allow it in Settings or type a place."
                    return
                }
                let today = Calendar.current.startOfDay(for: Date())
                guard let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today) else { return }
                let predicate = store.predicateForEvents(withStart: today, end: tomorrow, calendars: nil)
                values = store.events(matching: predicate).compactMap { $0.location }
            case .reminders:
                guard try await store.requestFullAccessToReminders() else {
                    message = "Reminders access is off. Allow it in Settings or type a place."
                    return
                }
                let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
                values = await withCheckedContinuation { continuation in
                    store.fetchReminders(matching: predicate) { reminders in
                        continuation.resume(returning: (reminders ?? []).compactMap { $0.location })
                    }
                }
            }
            locations = Array(Set(values.filter { !$0.isEmpty && !$0.contains("://") })).sorted()
            message = locations.isEmpty ? "No locations found. Type a place instead." : ""
        } catch {
            message = "Access unavailable. Type a place instead."
        }
    }
}
