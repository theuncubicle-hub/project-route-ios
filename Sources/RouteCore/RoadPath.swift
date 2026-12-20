import Foundation

public struct RoadPoint: Equatable {
    public let latitude: Double
    public let longitude: Double

    public init(_ latitude: Double, _ longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    /// Meters, on a flat plane around the first point. Good to well under 1% at city distances.
    public func meters(to other: RoadPoint) -> Double {
        let (x, y) = offset(to: other)
        return (x * x + y * y).squareRoot()
    }

    /// Meters east and north.
    func offset(to other: RoadPoint) -> (x: Double, y: Double) {
        let scale = 111_320.0
        let middle = (latitude + other.latitude) / 2 * .pi / 180
        return ((other.longitude - longitude) * scale * cos(middle), (other.latitude - latitude) * scale)
    }

    /// Degrees clockwise from north.
    func bearing(to other: RoadPoint) -> Double {
        let (x, y) = offset(to: other)
        let degrees = atan2(x, y) * 180 / .pi
        return degrees < 0 ? degrees + 360 : degrees
    }
}

/// A drawn route: where a car is along it, how far off it is, and which way the road runs.
public struct RoadPath {
    public struct Match: Equatable {
        /// Meters from the start of the path.
        public let along: Double
        /// Meters from the car to the road.
        public let offset: Double
        public let point: RoadPoint
        public let heading: Double
    }

    public let points: [RoadPoint]
    /// Meters from the start to each point.
    private let starts: [Double]
    public var length: Double { starts.last ?? 0 }

    public init(_ points: [RoadPoint]) {
        var kept: [RoadPoint] = []
        for point in points where kept.last != point { kept.append(point) }
        self.points = kept
        var total = 0.0
        var all = kept.isEmpty ? [] : [0.0]
        for (a, b) in zip(kept, kept.dropFirst()) {
            total += a.meters(to: b)
            all.append(total)
        }
        starts = all
    }

    /// The closest spot on the path. `last` is where the car was: a route can use the same road twice,
    /// so the stretch just ahead wins unless the car is clearly elsewhere.
    public func match(_ car: RoadPoint, last: Double? = nil, ahead: Double = 500) -> Match? {
        guard points.count > 1 else { return nil }
        if let last, let near = closest(car, from: last - 40, to: last + ahead), near.offset < 40 { return near }
        return closest(car, from: 0, to: length)
    }

    private func closest(_ car: RoadPoint, from: Double, to: Double) -> Match? {
        var best: Match?
        for index in 0..<(points.count - 1) where starts[index + 1] >= from && starts[index] <= to {
            let a = points[index], b = points[index + 1]
            let road = a.offset(to: b), mine = a.offset(to: car)
            let size = road.x * road.x + road.y * road.y
            let part = size > 0 ? min(max((mine.x * road.x + mine.y * road.y) / size, 0), 1) : 0
            let dx = mine.x - road.x * part, dy = mine.y - road.y * part
            let offset = (dx * dx + dy * dy).squareRoot()
            if offset < best?.offset ?? .infinity {
                let spot = RoadPoint(a.latitude + (b.latitude - a.latitude) * part, a.longitude + (b.longitude - a.longitude) * part)
                best = Match(along: starts[index] + (starts[index + 1] - starts[index]) * part, offset: offset,
                             point: spot, heading: a.bearing(to: b))
            }
        }
        return best
    }

    public func spot(at along: Double) -> Match? {
        guard points.count > 1 else { return nil }
        let wanted = min(max(along, 0), length)
        let index = min(max((starts.firstIndex { $0 > wanted } ?? points.count - 1) - 1, 0), points.count - 2)
        let a = points[index], b = points[index + 1]
        let part = (wanted - starts[index]) / max(starts[index + 1] - starts[index], 0.001)
        return Match(along: wanted, offset: 0,
                     point: RoadPoint(a.latitude + (b.latitude - a.latitude) * part, a.longitude + (b.longitude - a.longitude) * part),
                     heading: a.bearing(to: b))
    }

    /// What is still ahead, for drawing.
    public func rest(from along: Double) -> [RoadPoint] {
        guard let spot = spot(at: along) else { return points }
        return [spot.point] + zip(points, starts).filter { $0.1 > along }.map(\.0)
    }
}
