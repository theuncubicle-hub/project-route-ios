import EventKit
import SwiftUI

struct LocationImport: View {
    @Binding var query: String
    @State private var store = EKEventStore()
    @State private var locations: [String] = []
    @State private var message = "Read today’s event locations or incomplete reminder locations. Choose an address to review before searching."
    @State private var busy = false

    var body: some View {
        DisclosureGroup("Calendar and Reminders") {
            Text(message).font(.footnote)
            Button("Today’s calendar locations") { load(calendar: true) }.disabled(busy)
            Button("Reminder locations") { load(calendar: false) }.disabled(busy)
            ForEach(locations, id: \.self) { address in
                Button(address) { query = address; locations = [] }
            }
        }
    }

    private func load(calendar: Bool) {
        busy = true
        locations = []
        Task { @MainActor in
            defer { busy = false }
            message = "Allow access or enter a place manually."
            do {
                let values: [String]
                if calendar {
                    guard try await store.requestFullAccessToEvents() else { return }
                    let today = Calendar.current.startOfDay(for: Date())
                    guard let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today) else { return }
                    let predicate = store.predicateForEvents(withStart: today, end: tomorrow, calendars: nil)
                    values = store.events(matching: predicate).compactMap { $0.location }
                } else {
                    guard try await store.requestFullAccessToReminders() else { return }
                    let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
                    values = await withCheckedContinuation { continuation in
                        store.fetchReminders(matching: predicate) { reminders in
                            continuation.resume(returning: (reminders ?? []).compactMap { $0.location })
                        }
                    }
                }
                locations = Array(Set(values.filter { !$0.isEmpty && !$0.contains("://") })).sorted()
                message = locations.isEmpty ? "No locations found." : "Choose a location to review."
            } catch {
                message = "Access unavailable. Type a location instead."
            }
        }
    }
}
