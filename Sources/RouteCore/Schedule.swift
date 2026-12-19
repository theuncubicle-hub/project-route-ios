import Foundation

/// Clock math for a chosen order. All values are seconds on one shared clock.
/// `legs[k]` is the drive to place `k`; `stays[k]` is the time spent there before driving on.
public enum Schedule {
    /// The latest you can leave and still reach the last place by `deadline`, meeting every arrival window.
    /// Returns nil when the windows can't be met in this order.
    public static func latestDeparture(legs: [Double], stays: [Double], windows: [ClosedRange<Double>?],
                                       deadline: Double) -> Double? {
        guard !legs.isEmpty, legs.count == stays.count, legs.count == windows.count else { return nil }
        var arrival = deadline
        for k in legs.indices.reversed() {
            if k < legs.count - 1 { arrival -= legs[k + 1] + stays[k] }
            if let window = windows[k] {
                arrival = min(arrival, window.upperBound)
                guard arrival >= window.lowerBound else { return nil }
            }
        }
        let departure = arrival - legs[0]
        return departure.isFinite ? departure : nil
    }

    /// Arrival time at each place when leaving at `departure`, waiting for a window to open if early.
    public static func arrivals(departure: Double, legs: [Double], stays: [Double],
                                windows: [ClosedRange<Double>?]) -> [Double] {
        var clock = departure
        var result: [Double] = []
        for k in legs.indices {
            clock += legs[k]
            if let window = windows[k] { clock = max(clock, window.lowerBound) }
            result.append(clock)
            clock += stays[k]
        }
        return result
    }
}
