public enum CutStyle: String, Codable, CaseIterable, Sendable {
    case classic
    case irregular
}

/// The outlines of every piece, fully determined by grid, style and seed. See shared/SPEC.md, "Cut".
public struct Cut: Sendable {
    public let grid: PuzzleGrid
    public let style: CutStyle
    public let seed: UInt32
    /// Row-major outlines in board space, clockwise from the top-left corner.
    public let outlines: [Outline]

    public init(grid: PuzzleGrid, style: CutStyle, seed: UInt32) {
        self.grid = grid
        self.style = style
        self.seed = seed

        var random = SeededRandom(seed: seed)
        let columns = grid.columns, rows = grid.rows
        let unit = min(grid.cellWidth, grid.cellHeight)

        var corners: [[Point]] = []
        for r in 0...rows {
            var line: [Point] = []
            for c in 0...columns {
                var point = Point(Double(c) * grid.cellWidth, Double(r) * grid.cellHeight)
                if style == .irregular, r > 0, r < rows, c > 0, c < columns {
                    point.x += random.jitter(0.05) * grid.cellWidth
                    point.y += random.jitter(0.05) * grid.cellHeight
                }
                line.append(point)
            }
            corners.append(line)
        }

        func side(_ from: Point, _ to: Point, border: Bool) -> Outline {
            border ? Self.straight(from, to) : Self.tab(from, to, unit: unit, style: style, random: &random)
        }

        var horizontal: [[Outline]] = []
        for r in 0...rows {
            var line: [Outline] = []
            for c in 0..<columns {
                line.append(side(corners[r][c], corners[r][c + 1], border: r == 0 || r == rows))
            }
            horizontal.append(line)
        }
        var vertical: [[Outline]] = []
        for r in 0..<rows {
            var line: [Outline] = []
            for c in 0...columns {
                line.append(side(corners[r][c], corners[r + 1][c], border: c == 0 || c == columns))
            }
            vertical.append(line)
        }

        var outlines: [Outline] = []
        for r in 0..<rows {
            for c in 0..<columns {
                outlines.append(Outline(
                    start: corners[r][c],
                    curves: horizontal[r][c].curves + vertical[r][c + 1].curves
                        + horizontal[r + 1][c].reversed.curves + vertical[r][c].reversed.curves))
            }
        }
        self.outlines = outlines
    }

    private static func straight(_ from: Point, _ to: Point) -> Outline {
        let step = Point((to.x - from.x) / 3, (to.y - from.y) / 3)
        return Outline(start: from, curves: [
            Curve(control1: from + step, control2: to - step, end: to)
        ])
    }

    private struct Knob {
        /// Half width and height of the head, as fractions of the shorter cell side.
        let halfWidth: Double, height: Double
        /// Half width of the neck as a fraction of the head's.
        let neck: Double
        /// 0.55 is a circle; less is pointed, more is boxy.
        let roundness: Double
    }

    /// Round, wide, slim, pointed, large.
    private static let knobs = [
        Knob(halfWidth: 0.115, height: 0.235, neck: 0.52, roundness: 0.58),
        Knob(halfWidth: 0.150, height: 0.205, neck: 0.50, roundness: 0.72),
        Knob(halfWidth: 0.085, height: 0.250, neck: 0.62, roundness: 0.62),
        Knob(halfWidth: 0.120, height: 0.265, neck: 0.46, roundness: 0.34),
        Knob(halfWidth: 0.140, height: 0.270, neck: 0.58, roundness: 0.60),
    ]

    /// How much each property may vary.
    private struct Variation {
        let position, size, asymmetry, roundness, lean, bow: Double
        /// Free space between a knob and the ends of its side, so knobs around a corner never touch.
        let room: Double
    }

    private static let classic = Variation(
        position: 0.15, size: 0.12, asymmetry: 0.2, roundness: 0.08, lean: 0.035, bow: 0.05, room: 0.25)
    private static let irregular = Variation(
        position: 0.17, size: 0.18, asymmetry: 0.32, roundness: 0.12, lean: 0.05, bow: 0.08, room: 0.27)

    /// Shoulder, neck, head in two halves, neck, shoulder.
    private static func tab(
        _ from: Point, _ to: Point, unit: Double, style: CutStyle, random: inout SeededRandom
    ) -> Outline {
        let vary = style == .classic ? classic : irregular
        let side: Double = random.nextUInt32() & 1 == 0 ? 1 : -1
        let knob = knobs[random.index(below: knobs.count)]
        let length = (to - from).length
        var centre = (0.5 + random.jitter(vary.position)) * length
        let halfWidth = knob.halfWidth * (1 + random.jitter(vary.size)) * unit
        let asymmetry = random.jitter(vary.asymmetry)
        let left = halfWidth * (1 + asymmetry), right = halfWidth * (1 - asymmetry)
        let neck = halfWidth * knob.neck * (1 + random.jitter(vary.size))
        let height = knob.height * (1 + random.jitter(vary.size)) * unit
        let k = knob.roundness + random.jitter(vary.roundness)
        let lean = random.jitter(vary.lean) * unit
        let bow1 = random.jitter(vary.bow) * unit, bow2 = random.jitter(vary.bow) * unit
        let room = min(vary.room * unit + max(left, right) + abs(lean), length / 2)
        centre = min(max(centre, room), length - room)

        let along = Point((to.x - from.x) / length, (to.y - from.y) / length)
        let across = Point(-along.y * side, along.x * side)
        func place(_ l: Double, _ w: Double) -> Point {
            Point(from.x + along.x * l + across.x * w, from.y + along.y * l + across.y * w)
        }
        let neckAt = 0.3 * height, widest = 0.66 * height, rise = widest - neckAt
        let neckLeft = centre - neck + 0.3 * lean, neckRight = centre + neck + 0.3 * lean
        let top = centre + lean, headLeft = top - left, headRight = top + right
        let shoulder = widest + k * (height - widest)
        return Outline(start: from, curves: [
            Curve(control1: place(neckLeft * 0.5, bow1), control2: place(neckLeft, -0.12 * height), end: place(neckLeft, neckAt)),
            Curve(control1: place(neckLeft, neckAt + 0.35 * rise), control2: place(headLeft, widest - 0.55 * rise),
                  end: place(headLeft, widest)),
            Curve(control1: place(headLeft, shoulder), control2: place(top - k * left, height), end: place(top, height)),
            Curve(control1: place(top + k * right, height), control2: place(headRight, shoulder), end: place(headRight, widest)),
            Curve(control1: place(headRight, widest - 0.55 * rise), control2: place(neckRight, neckAt + 0.35 * rise),
                  end: place(neckRight, neckAt)),
            Curve(control1: place(neckRight, -0.12 * height), control2: place((neckRight + length) / 2, bow2), end: to),
        ])
    }
}
