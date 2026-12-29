public struct Point: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double

    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }

    public static func + (l: Point, r: Point) -> Point { Point(l.x + r.x, l.y + r.y) }
    public static func - (l: Point, r: Point) -> Point { Point(l.x - r.x, l.y - r.y) }

    public var length: Double { (x * x + y * y).squareRoot() }

    /// Rotates by quarter turns, clockwise on screen (y points down). Exact: no trigonometry.
    public func rotated(quarterTurns: Int) -> Point {
        switch ((quarterTurns % 4) + 4) % 4 {
        case 1: Point(-y, x)
        case 2: Point(-x, -y)
        case 3: Point(y, -x)
        default: self
        }
    }
}

/// A cubic Bézier segment whose start is the end of the previous one.
public struct Curve: Codable, Hashable, Sendable {
    public var control1: Point
    public var control2: Point
    public var end: Point

    public init(control1: Point, control2: Point, end: Point) {
        self.control1 = control1
        self.control2 = control2
        self.end = end
    }
}

public struct Outline: Codable, Hashable, Sendable {
    public var start: Point
    public var curves: [Curve]

    public init(start: Point, curves: [Curve]) {
        self.start = start
        self.curves = curves
    }

    public var end: Point { curves.last?.end ?? start }

    public var reversed: Outline {
        var result: [Curve] = []
        for i in curves.indices.reversed() {
            let previousEnd = i == 0 ? start : curves[i - 1].end
            result.append(Curve(control1: curves[i].control2, control2: curves[i].control1, end: previousEnd))
        }
        return Outline(start: end, curves: result)
    }

    /// Straight-line approximation, without repeating the start point at the end of a closed outline.
    public func sampled(stepsPerCurve: Int) -> [Point] {
        var points = [start]
        var from = start
        for curve in curves {
            for step in 1...stepsPerCurve {
                let t = Double(step) / Double(stepsPerCurve)
                let u = 1 - t
                let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
                points.append(Point(
                    a * from.x + b * curve.control1.x + c * curve.control2.x + d * curve.end.x,
                    a * from.y + b * curve.control1.y + c * curve.control2.y + d * curve.end.y))
            }
            from = curve.end
        }
        if points.count > 1, points.last == start { points.removeLast() }
        return points
    }
}
