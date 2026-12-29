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

        var corners: [[Point]] = []
        for r in 0...rows {
            var line: [Point] = []
            for c in 0...columns {
                var point = Point(Double(c) * grid.cellWidth, Double(r) * grid.cellHeight)
                if style == .irregular, r > 0, r < rows, c > 0, c < columns {
                    point.x += random.jitter(0.09) * grid.cellWidth
                    point.y += random.jitter(0.09) * grid.cellHeight
                }
                line.append(point)
            }
            corners.append(line)
        }

        func side(_ from: Point, _ to: Point, border: Bool) -> Outline {
            border ? Self.straight(from, to) : Self.tab(from, to, style: style, random: &random)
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

    /// The usual three-curve knob: neck in, round head, neck out.
    private static func tab(_ from: Point, _ to: Point, style: CutStyle, random: inout SeededRandom) -> Outline {
        let side: Double = random.nextUInt32() & 1 == 0 ? 1 : -1
        let wobble = style == .classic ? 0.025 : 0.045
        let t = (style == .classic ? 0.1 : 0.095) + random.jitter(style == .classic ? 0.004 : 0.012)
        let a = random.jitter(wobble), b = random.jitter(wobble), c = random.jitter(wobble)
        let d = random.jitter(wobble), e = random.jitter(wobble)

        let along = to - from
        let across = Point(-along.y * side, along.x * side)
        func place(_ l: Double, _ w: Double) -> Point {
            Point(from.x + along.x * l + across.x * w, from.y + along.y * l + across.y * w)
        }
        return Outline(start: from, curves: [
            Curve(control1: place(0.2, a), control2: place(0.5 + b + d, -t + c), end: place(0.5 - t + b, t + c)),
            Curve(control1: place(0.5 - 2 * t + b - d, 3 * t + c), control2: place(0.5 + 2 * t + b - d, 3 * t + c),
                  end: place(0.5 + t + b, t + c)),
            Curve(control1: place(0.5 + b + d, -t + c), control2: place(0.8, e), end: to),
        ])
    }
}
