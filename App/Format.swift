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
        return title.contains(",") ? title : ""
    }
}
