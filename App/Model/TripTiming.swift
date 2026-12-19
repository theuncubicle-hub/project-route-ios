import Foundation

/// When the trip happens: right away, leaving at a set time, or arriving at the final stop by a set time.
enum TripTiming: Equatable {
    case now
    case leaveAt(Date)
    case arriveBy(Date)

    var date: Date? {
        switch self {
        case .now: return nil
        case .leaveAt(let date), .arriveBy(let date): return date
        }
    }

    var label: String {
        switch self {
        case .now: return "Leave now"
        case .leaveAt(let date): return "Leave " + Format.when(date)
        case .arriveBy(let date): return "Arrive by " + Format.when(date)
        }
    }

    /// "Arrive by 12:45 PM", without the day.
    var shortLabel: String {
        switch self {
        case .now: return "Leave now"
        case .leaveAt(let date): return "Leave at " + Format.time(date)
        case .arriveBy(let date): return "Arrive by " + Format.time(date)
        }
    }

    var kind: String {
        switch self {
        case .now: return "now"
        case .leaveAt: return "leave"
        case .arriveBy: return "arrive"
        }
    }

    init(kind: String?, date: Date?) {
        switch (kind, date) {
        case ("leave", let date?): self = .leaveAt(date)
        case ("arrive", let date?): self = .arriveBy(date)
        default: self = .now
        }
    }

    func moved(days: Int) -> TripTiming {
        guard let date, let later = Calendar.current.date(byAdding: .day, value: days, to: date) else { return self }
        return TripTiming(kind: kind, date: later)
    }
}

/// Choices for time spent at a stop.
enum StopMinutes {
    static let choices = [0, 1, 2, 3, 5, 10, 15, 20, 30, 45, 60, 90, 120, 180]
    static let standard = 5

    /// The usual time at a stop, from Settings.
    static var usual: Int {
        UserDefaults.standard.object(forKey: AppSettings.stopMinutesKey) as? Int ?? standard
    }

    static func choices(including minutes: Int) -> [Int] {
        choices.contains(minutes) ? choices : (choices + [minutes]).sorted()
    }

    static func label(_ minutes: Int) -> String {
        minutes == 0 ? "No stop time" : Format.duration(Double(minutes) * 60)
    }
}
