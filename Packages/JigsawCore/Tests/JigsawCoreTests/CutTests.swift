import Testing
@testable import JigsawCore

private let sizes = [12, 24, 48, 100, 200, 300, 500, 1000]
private let aspects = [4.0 / 3, 3.0 / 4, 1.0, 1.5, 16.0 / 9, 0.5]

private func area(_ points: [Point]) -> Double {
    var sum = 0.0
    for i in points.indices {
        let a = points[i], b = points[(i + 1) % points.count]
        sum += a.x * b.y - b.x * a.y
    }
    return sum / 2
}

private func crosses(_ a: Point, _ b: Point, _ c: Point, _ d: Point) -> Bool {
    func side(_ p: Point, _ q: Point, _ r: Point) -> Double { (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x) }
    return side(a, b, c) * side(a, b, d) < 0 && side(c, d, a) * side(c, d, b) < 0
}

private func selfIntersects(_ p: [Point]) -> Bool {
    let n = p.count
    for i in 0..<n {
        for j in (i + 1)..<n where crosses(p[i], p[(i + 1) % n], p[j], p[(j + 1) % n]) { return true }
    }
    return false
}

@Suite struct CutTests {
    @Test(arguments: sizes, aspects)
    func gridIsCloseToTheRequest(count: Int, aspect: Double) {
        let grid = PuzzleGrid(pieceCount: count, aspect: aspect)
        #expect(abs(Double(grid.pieceCount - count)) / Double(count) <= 0.17)
        let cell = grid.cellWidth / grid.cellHeight
        // 12 pieces on a 1:2 picture cannot be squarer than 3:2.
        #expect(max(cell, 1 / cell) <= (count == 12 ? 1.5001 : 1.43))
    }

    @Test(arguments: CutStyle.allCases, [1, 2, 3, 99] as [UInt32])
    func neighboursShareExactlyTheSameEdge(style: CutStyle, seed: UInt32) {
        let grid = PuzzleGrid(pieceCount: 100, aspect: 1.5)
        let cut = Cut(grid: grid, style: style, seed: seed)
        func directed(_ o: Outline) -> [[Point]] {
            var from = o.start
            return o.curves.map { c in defer { from = c.end }; return [from, c.control1, c.control2, c.end] }
        }
        var seen: [[Point]: Int] = [:]
        for o in cut.outlines { for s in directed(o) { seen[s, default: 0] += 1 } }
        var unmatched = 0
        for (segment, count) in seen {
            #expect(count == 1)
            if seen[segment.reversed()] == nil { unmatched += 1 }
        }
        // Only the border has no counterpart: one curve per border side.
        #expect(unmatched == 2 * (grid.columns + grid.rows))
    }

    @Test(arguments: CutStyle.allCases, sizes)
    func piecesAreClosedAndCoverThePicture(style: CutStyle, count: Int) {
        let grid = PuzzleGrid(pieceCount: count, aspect: 4.0 / 3)
        let cut = Cut(grid: grid, style: style, seed: 7)
        var total = 0.0
        for o in cut.outlines {
            #expect(o.start == o.end)
            let a = area(o.sampled(stepsPerCurve: 12))
            #expect(a > 0)
            total += a
        }
        #expect(abs(total - grid.width * grid.height) < 0.01)
    }

    @Test(arguments: CutStyle.allCases, 0..<12)
    func outlinesNeverCrossThemselves(style: CutStyle, seed: Int) {
        for aspect in [4.0 / 3, 0.5, 1.0] {
            let cut = Cut(grid: PuzzleGrid(pieceCount: 100, aspect: aspect), style: style, seed: UInt32(seed))
            for (i, o) in cut.outlines.enumerated() {
                #expect(!selfIntersects(o.sampled(stepsPerCurve: 8)), "piece \(i)")
            }
        }
    }

    /// Knobs must stay inside the margin the app draws around a cell, and must not all look alike.
    @Test(arguments: CutStyle.allCases)
    func knobsVaryAndStayInTheMargin(style: CutStyle) {
        for seed in 0..<20 as Range<UInt32> {
            let grid = PuzzleGrid(pieceCount: 100, aspect: 1.5)
            let cut = Cut(grid: grid, style: style, seed: seed)
            let size = max(grid.cellWidth, grid.cellHeight)
            var heights: [Double] = []
            for (i, o) in cut.outlines.enumerated() {
                let home = grid.home(of: i)
                var reach = 0.0
                for p in o.sampled(stepsPerCurve: 8) {
                    reach = max(reach, abs(p.x - home.x) - grid.cellWidth / 2, abs(p.y - home.y) - grid.cellHeight / 2)
                }
                #expect(reach < 0.39 * size)
                heights.append(reach / size)
            }
            #expect(heights.max()! - heights.min()! > 0.08)
        }
    }

    @Test func sameSeedSameCut() {
        let grid = PuzzleGrid(pieceCount: 48, aspect: 1.5)
        for style in CutStyle.allCases {
            #expect(Cut(grid: grid, style: style, seed: 5).outlines == Cut(grid: grid, style: style, seed: 5).outlines)
            #expect(Cut(grid: grid, style: style, seed: 5).outlines != Cut(grid: grid, style: style, seed: 6).outlines)
        }
    }
}
