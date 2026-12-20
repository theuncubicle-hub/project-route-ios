import Foundation

/// UserDefaults keys shared by the screens and the trip store. Everything stays on this device.
enum AppSettings {
    static let objectiveKey = "defaultObjective"
    static let modeKey = "replan"
    static let mpgKey = "mpg"
    static let priceKey = "price"
    static let learnKey = "learn"
    static let recentKey = "recentQueries"
    static let storeKey = "preferredStore"
    static let stopMinutesKey = "stopMinutes"
    static let tripsKey = "savedTrips"
    static let homeKey = "homePlace"
    static let workKey = "workPlace"
    static let recentPlacesKey = "recentPlaces"
    static let avoidKey = "avoidRoads"
    static let hiddenCalendarsKey = "hiddenCalendars"
    static let carKey = "car"
    static let mutedKey = "driveMuted"
    /// The date of the driving terms the user accepted.
    static let driveTermsKey = "driveTerms"
    static let driveTerms = "2026-12-20"

    enum ReplanMode: String, CaseIterable, Identifiable {
        case ask = "Ask first"
        case automatic = "Automatic"
        case off = "Off"

        var id: String { rawValue }

        var detail: String {
            switch self {
            case .ask: return "Suggest a new order when stops change, or when traffic makes another order faster while you drive."
            case .automatic: return "Switch to the faster order right away, also while you drive. Pinned stops and arrival times are kept."
            case .off: return "Keep the order until you ask for a new one."
            }
        }
    }

    /// Cancels leave alerts and deletes routines, saved places, recent places, the preferred store, saved trips and fuel settings.
    @MainActor static func deleteAll() {
        LeaveAlerts.cancelAll()
        for key in [objectiveKey, modeKey, mpgKey, priceKey, learnKey, recentKey, storeKey, tripsKey, homeKey, workKey, recentPlacesKey, stopMinutesKey, avoidKey, hiddenCalendarsKey, carKey, mutedKey, driveTermsKey] {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}

/// On-device routine learning: repeated confirmed stop searches.
enum Routines {
    static func recent(_ data: Data) -> [String] {
        (try? JSONDecoder().decode([String].self, from: data)) ?? []
    }

    /// Searches confirmed more than once, most recent first.
    static func repeated(_ data: Data) -> [String] {
        let all = recent(data)
        return all.reduce(into: [String]()) { list, name in
            if !list.contains(name) && all.filter({ $0 == name }).count > 1 { list.append(name) }
        }
    }

    static func record(_ query: String, in data: Data) -> Data {
        (try? JSONEncoder().encode(Array(([query] + recent(data)).prefix(20)))) ?? Data()
    }
}
