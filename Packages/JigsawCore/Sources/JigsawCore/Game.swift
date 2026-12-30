/// Loose pieces joined together, moving as one rigid body.
/// A home-space point `p` sits on the table at `p.rotated(quarterTurns) + offset`.
public struct PieceGroup: Codable, Hashable, Sendable, Identifiable {
    public let id: Int
    public internal(set) var pieces: [Int]
    public internal(set) var offset: Point
    public internal(set) var quarterTurns: Int

    public func position(ofHome home: Point) -> Point { home.rotated(quarterTurns: quarterTurns) + offset }
}

/// Part of the table in board units, y pointing down.
public struct TableArea: Hashable, Sendable {
    public let left, top, right, bottom: Double

    public init(left: Double, top: Double, right: Double, bottom: Double) {
        self.left = left
        self.top = top
        self.right = right
        self.bottom = bottom
    }

    /// Rounding must not make a group at the very edge move again and again.
    func contains(_ p: Point) -> Bool { p.x >= left - 1e-6 && p.x <= right + 1e-6 && p.y >= top - 1e-6 && p.y <= bottom + 1e-6 }
}

public struct TrayPiece: Codable, Hashable, Sendable {
    public let piece: Int
    public internal(set) var quarterTurns: Int
}

public struct Hint: Hashable, Sendable {
    public let piece: Int
    public let home: Point
}

public struct DropResult: Hashable, Sendable {
    /// The group after the drop, or nil when it locked into the picture.
    public var group: Int?
    /// Pieces that were just locked into their final place.
    public var locked: [Int] = []
    /// True when the dropped group joined another loose group.
    public var joined = false
    /// Loose groups that no longer exist because they were absorbed or locked.
    public var removedGroups: [Int] = []

    public var snapped: Bool { joined || !locked.isEmpty }
}

/// All rules and state of one puzzle. Codable form is the save format; see shared/SPEC.md, "Save format".
public struct Game: Codable, Hashable, Sendable {
    /// 2: new piece shapes, so older saves would show different pieces.
    public static let formatVersion = 2
    /// Snap distance as a fraction of the shorter cell side.
    public static let snapFraction = 0.24

    public let version: Int
    public let picture: String
    public let grid: PuzzleGrid
    public let style: CutStyle
    public let seed: UInt32
    public let rotates: Bool

    public private(set) var locked: Set<Int> = []
    /// Drawn in order: the last one is on top.
    public private(set) var groups: [PieceGroup] = []
    public private(set) var tray: [TrayPiece] = []
    public private(set) var hintsUsed = 0
    public private(set) var moves = 0
    public var elapsedSeconds: Double = 0
    private var nextGroupID = 0

    public init(picture: String, grid: PuzzleGrid, style: CutStyle, seed: UInt32, rotates: Bool) {
        version = Self.formatVersion
        self.picture = picture
        self.grid = grid
        self.style = style
        self.seed = seed
        self.rotates = rotates
        // A different stream from the cut's, so the order says nothing about the shapes.
        var random = SeededRandom(seed: seed ^ 0x5A5A_5A5A)
        let order = random.shuffled(Array(0..<grid.pieceCount))
        for piece in order {
            tray.append(TrayPiece(piece: piece, quarterTurns: rotates ? random.index(below: 4) : 0))
        }
    }

    private enum CodingKeys: String, CodingKey {
        case version, picture, grid, style, seed, rotates, locked, groups, trays, hintsUsed, moves, elapsedSeconds, nextGroupID
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        guard version == Self.formatVersion else {
            throw DecodingError.dataCorruptedError(forKey: .version, in: c, debugDescription: "Unknown save version \(version)")
        }
        picture = try c.decode(String.self, forKey: .picture)
        grid = try c.decode(PuzzleGrid.self, forKey: .grid)
        style = try c.decode(CutStyle.self, forKey: .style)
        seed = try c.decode(UInt32.self, forKey: .seed)
        rotates = try c.decode(Bool.self, forKey: .rotates)
        locked = Set(try c.decode([Int].self, forKey: .locked))
        groups = try c.decode([PieceGroup].self, forKey: .groups)
        // A list of lists, because there once were several trays. Their pieces all come together.
        tray = try c.decode([[TrayPiece]].self, forKey: .trays).flatMap { $0 }
        hintsUsed = try c.decode(Int.self, forKey: .hintsUsed)
        moves = try c.decode(Int.self, forKey: .moves)
        elapsedSeconds = try c.decode(Double.self, forKey: .elapsedSeconds)
        nextGroupID = try c.decode(Int.self, forKey: .nextGroupID)

        let everything = Array(locked) + groups.flatMap(\.pieces) + tray.map(\.piece)
        guard grid.columns >= 1, grid.rows >= 1,  everything.sorted() == Array(0..<grid.pieceCount) else {
            throw DecodingError.dataCorruptedError(forKey: .locked, in: c, debugDescription: "Every piece must appear exactly once")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(version, forKey: .version)
        try c.encode(picture, forKey: .picture)
        try c.encode(grid, forKey: .grid)
        try c.encode(style, forKey: .style)
        try c.encode(seed, forKey: .seed)
        try c.encode(rotates, forKey: .rotates)
        try c.encode(locked.sorted(), forKey: .locked)
        try c.encode(groups, forKey: .groups)
        try c.encode([tray], forKey: .trays)
        try c.encode(hintsUsed, forKey: .hintsUsed)
        try c.encode(moves, forKey: .moves)
        try c.encode(elapsedSeconds, forKey: .elapsedSeconds)
        try c.encode(nextGroupID, forKey: .nextGroupID)
    }

    // MARK: Reading

    public var cut: Cut { Cut(grid: grid, style: style, seed: seed) }
    public var snapDistance: Double { min(grid.cellWidth, grid.cellHeight) * Self.snapFraction }

    /// Also true when the whole picture was assembled away from its frame, at any rotation.
    public var isComplete: Bool {
        locked.count == grid.pieceCount || groups.contains { $0.pieces.count == grid.pieceCount }
    }

    /// 0 for an untouched puzzle, 1 when finished. Counts joins, so assembling off the frame is progress too.
    public var progress: Double {
        if isComplete { return 1 }
        let joins = groups.reduce(0) { $0 + $1.pieces.count - 1 }
        return Double(locked.count + joins) / Double(grid.pieceCount)
    }

    public func group(_ id: Int) -> PieceGroup? { groups.first { $0.id == id } }
    public func group(containing piece: Int) -> PieceGroup? { groups.first { $0.pieces.contains(piece) } }

    // MARK: Moving

    /// Takes a piece out of the tray and centres it on `position`. Returns its new group.
    @discardableResult
    public mutating func takeFromTray(_ piece: Int, to position: Point) -> Int? {
        guard let i = tray.firstIndex(where: { $0.piece == piece }) else { return nil }
        let entry = tray.remove(at: i)
        let offset = position - grid.home(of: piece).rotated(quarterTurns: entry.quarterTurns)
        let id = nextGroupID
        nextGroupID += 1
        groups.append(PieceGroup(id: id, pieces: [piece], offset: offset, quarterTurns: entry.quarterTurns))
        return id
    }

    /// Only single pieces go back; joined ones would have to be broken apart.
    @discardableResult
    public mutating func returnToTray(group id: Int, at index: Int? = nil) -> Bool {
        guard let g = groups.firstIndex(where: { $0.id == id }), groups[g].pieces.count == 1 else { return false }
        let group = groups.remove(at: g)
        let entry = TrayPiece(piece: group.pieces[0], quarterTurns: group.quarterTurns)
        tray.insert(entry, at: min(max(index ?? tray.count, 0), tray.count))
        return true
    }

    public mutating func shuffleTray(seed: UInt32) {
        var random = SeededRandom(seed: seed)
        tray = random.shuffled(tray)
    }

    public mutating func rotateInTray(piece: Int) {
        guard rotates, let i = tray.firstIndex(where: { $0.piece == piece }) else { return }
        tray[i].quarterTurns = (tray[i].quarterTurns + 1) % 4
    }

    public mutating func bringToFront(group id: Int) {
        guard let i = groups.firstIndex(where: { $0.id == id }) else { return }
        groups.append(groups.remove(at: i))
    }

    public mutating func move(group id: Int, by delta: Point) {
        guard let i = groups.firstIndex(where: { $0.id == id }) else { return }
        groups[i].offset = groups[i].offset + delta
    }

    /// One quarter turn clockwise around a table point. Call `drop` afterwards to let it snap.
    public mutating func rotate(group id: Int, around pivot: Point) {
        guard rotates, let i = groups.firstIndex(where: { $0.id == id }) else { return }
        groups[i].offset = (groups[i].offset - pivot).rotated(quarterTurns: 1) + pivot
        groups[i].quarterTurns = (groups[i].quarterTurns + 1) % 4
    }

    /// Ends a move: joins matching neighbours in reach, and locks into the picture when in place and held there
    /// by a corner or a locked neighbour. A piece that is right but touches nothing gives no sign of it.
    @discardableResult
    public mutating func drop(group id: Int) -> DropResult { drop(group: id, anywhere: false) }

    /// Keeps every loose group findable: its middle inside `area`, larger groups below smaller ones. Groups that had to
    /// move do not end up exactly on others. The group `held` by a finger stays where it is.
    public mutating func arrange(in area: TableArea, held: Int? = nil) {
        let step = min(grid.cellWidth, grid.cellHeight) / 2
        var taken: [Point] = [], outside: [(index: Int, middle: Point)] = []
        for (i, group) in groups.enumerated() where group.id != held {
            let middle = self.middle(of: group)
            if area.contains(middle) { taken.append(middle) } else { outside.append((i, middle)) }
        }
        for (i, middle) in outside {
            let nearest = Point(min(max(middle.x, area.left), area.right), min(max(middle.y, area.top), area.bottom))
            let place = freePlace(around: nearest, step: step) { p in
                area.contains(p) && taken.allSatisfy { ($0 - p).length >= step * 0.9 }
            }
            groups[i].offset = groups[i].offset + (place - middle)
            taken.append(place)
        }
        // Sorting in Swift does not promise to keep the order of equals.
        groups = groups.enumerated().sorted { a, b in
            a.element.pieces.count == b.element.pieces.count ? a.offset < b.offset : a.element.pieces.count > b.element.pieces.count
        }.map(\.element)
    }

    private func middle(of group: PieceGroup) -> Point {
        let places = group.pieces.map { group.position(ofHome: grid.home(of: $0)) }
        return Point(places.reduce(0) { $0 + $1.x } / Double(places.count), places.reduce(0) { $0 + $1.y } / Double(places.count))
    }

    /// The first free place in growing squares around `start`, or `start` itself on a very full table.
    private func freePlace(around start: Point, step: Double, isFree: (Point) -> Bool) -> Point {
        for ring in 0...12 {
            for row in -ring...ring {
                for column in -ring...ring where max(abs(row), abs(column)) == ring {
                    let place = Point(start.x + Double(column) * step, start.y + Double(row) * step)
                    if isFree(place) { return place }
                }
            }
        }
        return start
    }

    /// Whether a group lies in its final place and, unless `anywhere`, has something to hold on to.
    private func locks(_ group: PieceGroup, anywhere: Bool = false) -> Bool {
        group.quarterTurns == 0 && group.offset.length <= snapDistance
            && (anywhere || group.pieces.contains { grid.isCorner($0) || grid.neighbours(of: $0).contains(where: locked.contains) })
    }

    private mutating func lock(at i: Int, into result: inout DropResult) {
        let group = groups.remove(at: i)
        result.locked += group.pieces
        locked.formUnion(group.pieces)
        result.removedGroups.append(group.id)
    }

    private mutating func drop(group id: Int, anywhere: Bool) -> DropResult {
        var result = DropResult(group: id)
        guard groups.contains(where: { $0.id == id }) else { return DropResult(group: nil) }
        moves += 1
        while true {
            guard let i = groups.firstIndex(where: { $0.id == id }) else { return result }
            if locks(groups[i], anywhere: anywhere) {
                lock(at: i, into: &result)
                result.group = nil
                // Pieces that were waiting next to it in the right place now hold as well.
                while let next = groups.firstIndex(where: { locks($0) }) { lock(at: next, into: &result) }
                return result
            }
            guard let other = nearestMatch(for: i) else { return result }
            // The resting group keeps its place; the dropped one adjusts.
            groups[i].offset = groups[other].offset
            groups[i].pieces += groups[other].pieces
            result.joined = true
            result.removedGroups.append(groups[other].id)
            groups.remove(at: other)
        }
    }

    private func nearestMatch(for i: Int) -> Int? {
        let mine = groups[i]
        let wanted = Set(mine.pieces.flatMap { grid.neighbours(of: $0) })
        var best: (index: Int, distance: Double)?
        for (j, other) in groups.enumerated() where j != i && other.quarterTurns == mine.quarterTurns {
            let distance = (other.offset - mine.offset).length
            guard distance <= snapDistance, distance < best?.distance ?? .infinity,
                  other.pieces.contains(where: wanted.contains) else { continue }
            best = (j, distance)
        }
        return best?.index
    }

    // MARK: Hints

    /// The most useful piece to place next: touching what is already placed, then corners, then edges.
    public func nextHint() -> Hint? {
        var best: (score: Int, piece: Int)?
        for piece in 0..<grid.pieceCount where !locked.contains(piece) {
            var score = 0
            if grid.neighbours(of: piece).contains(where: locked.contains) { score += 4 }
            if grid.isCorner(piece) { score += 2 }
            if grid.isEdge(piece) { score += 1 }
            if score > best?.score ?? -1 { best = (score, piece) }
        }
        return best.map { Hint(piece: $0.piece, home: grid.home(of: $0.piece)) }
    }

    public mutating func countHint() { hintsUsed += 1 }

    /// Puts a piece, with everything joined to it, straight into the picture.
    @discardableResult
    public mutating func placeAtHome(_ piece: Int) -> DropResult {
        guard !locked.contains(piece) else { return DropResult(group: nil) }
        guard let id = group(containing: piece)?.id ?? takeFromTray(piece, to: grid.home(of: piece)),
              let i = groups.firstIndex(where: { $0.id == id }) else { return DropResult(group: nil) }
        groups[i].quarterTurns = 0
        groups[i].offset = Point(0, 0)
        return drop(group: id, anywhere: true)
    }
}
