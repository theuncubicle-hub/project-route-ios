import Foundation
import MapKit

/// Roads Apple Maps should stay off when it can.
struct AvoidRoads: Codable, Hashable {
    var tolls = false
    var highways = false

    var isEmpty: Bool { !tolls && !highways }

    var label: String {
        switch (tolls, highways) {
        case (true, true): return "Tolls and highways"
        case (true, false): return "Tolls"
        case (false, true): return "Highways"
        default: return "None"
        }
    }

    /// For Apple Maps links: "tolls,highways".
    var query: String? {
        let parts = [tolls ? "tolls" : nil, highways ? "highways" : nil].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ",")
    }

    func apply(to request: MKDirections.Request) {
        request.tollPreference = tolls ? .avoid : .any
        request.highwayPreference = highways ? .avoid : .any
    }

    /// What new trips start with.
    static var usual: AvoidRoads {
        get {
            UserDefaults.standard.data(forKey: AppSettings.avoidKey)
                .flatMap { try? JSONDecoder().decode(AvoidRoads.self, from: $0) } ?? AvoidRoads()
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: AppSettings.avoidKey) }
    }
}
