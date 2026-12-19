import Foundation
import MapKit
import RouteCore

enum Format {
    static func duration(_ seconds: Double) -> String {
        let minutes = Int((abs(seconds) / 60).rounded())
        if minutes < 60 { return "\(minutes) min" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60) hr" : "\(minutes / 60) hr \(rest) min"
    }

    static func miles(_ miles: Double) -> String {
        abs(miles).formatted(.number.precision(.fractionLength(1))) + " mi"
    }

    static func money(_ value: Double) -> String {
        abs(value).formatted(.currency(code: "USD"))
    }

    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    /// "12:45 PM", "tomorrow, 12:45 PM" or "Sat, Dec 26, 12:45 PM".
    static func when(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return time(date) }
        return day(date) + ", " + time(date)
    }

    static func day(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return "today" }
        if Calendar.current.isDateInTomorrow(date) { return "tomorrow" }
        return date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    /// "707 S Eighth St, Colorado Springs" from a full postal line.
    static func shortAddress(_ full: String) -> String {
        let parts = full.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return parts.count > 2 ? parts.prefix(2).joined(separator: ", ") : full
    }

    static func capitalized(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }

    static func stops(_ count: Int) -> String {
        count == 1 ? "1 stop" : "\(count) stops"
    }
}

/// Fuel settings, read where costs are shown.
struct FuelSettings {
    var mpg: Double
    var price: Double

    func cost(_ leg: Leg) -> Double? { leg.fuelCost(mpg: mpg, dollarsPerGallon: price) }
}

extension Place {
    func openInMaps() {
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
    }

    /// Street address, or empty when only a country is known (for example, a saved coordinate).
    var address: String {
        let title = item.placemark.title ?? ""
        return title.contains(",") ? Format.shortAddress(title) : ""
    }
}
