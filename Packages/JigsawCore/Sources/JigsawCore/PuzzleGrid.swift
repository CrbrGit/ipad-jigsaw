/// How a picture is divided. Board space has a fixed area of 1,000,000 with the picture's aspect ratio; y points down.
public struct PuzzleGrid: Codable, Hashable, Sendable {
    public let columns: Int
    public let rows: Int
    /// Picture width divided by height.
    public let aspect: Double

    public init(columns: Int, rows: Int, aspect: Double) {
        self.columns = columns
        self.rows = rows
        self.aspect = aspect
    }

    /// Picks the division closest to `pieceCount` that also keeps pieces near square.
    public init(pieceCount: Int, aspect: Double) {
        var best = (score: Double.infinity, columns: 2, rows: 2)
        for columns in 2...max(2, pieceCount / 2) {
            let exactRows = Double(pieceCount) / Double(columns)
            for rows in [Int(exactRows), Int(exactRows) + 1] where rows >= 2 {
                let cellAspect = aspect * Double(rows) / Double(columns)
                let stretch = max(cellAspect, 1 / cellAspect) - 1
                let miss = Double(abs(columns * rows - pieceCount)) / Double(pieceCount)
                let score = stretch + 2 * miss
                if score < best.score { best = (score, columns, rows) }
            }
        }
        self.init(columns: best.columns, rows: best.rows, aspect: aspect)
    }

    public var pieceCount: Int { columns * rows }
    public var width: Double { 1000 * aspect.squareRoot() }
    public var height: Double { 1000 / aspect.squareRoot() }
    public var cellWidth: Double { width / Double(columns) }
    public var cellHeight: Double { height / Double(rows) }

    public func piece(column: Int, row: Int) -> Int { row * columns + column }
    public func column(of piece: Int) -> Int { piece % columns }
    public func row(of piece: Int) -> Int { piece / columns }

    /// Centre of the piece's cell in the finished picture.
    public func home(of piece: Int) -> Point {
        Point((Double(column(of: piece)) + 0.5) * cellWidth, (Double(row(of: piece)) + 0.5) * cellHeight)
    }

    public func isEdge(_ piece: Int) -> Bool {
        let c = column(of: piece), r = row(of: piece)
        return c == 0 || r == 0 || c == columns - 1 || r == rows - 1
    }

    public func isCorner(_ piece: Int) -> Bool {
        let c = column(of: piece), r = row(of: piece)
        return (c == 0 || c == columns - 1) && (r == 0 || r == rows - 1)
    }

    /// Up, right, down, left; absent neighbours are skipped.
    public func neighbours(of piece: Int) -> [Int] {
        let c = column(of: piece), r = row(of: piece)
        var result: [Int] = []
        if r > 0 { result.append(piece - columns) }
        if c < columns - 1 { result.append(piece + 1) }
        if r < rows - 1 { result.append(piece + columns) }
        if c > 0 { result.append(piece - 1) }
        return result
    }
}
