/// Loose pieces joined together, moving as one rigid body.
/// A home-space point `p` sits on the table at `p.rotated(quarterTurns) + offset`.
public struct PieceGroup: Codable, Hashable, Sendable, Identifiable {
    public let id: Int
    public internal(set) var pieces: [Int]
    public internal(set) var offset: Point
    public internal(set) var quarterTurns: Int

    public func position(ofHome home: Point) -> Point { home.rotated(quarterTurns: quarterTurns) + offset }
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
    public static let trayCount = 4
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
    /// Tray 0 is the main one; the others are for sorting.
    public private(set) var trays: [[TrayPiece]]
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
        var main: [TrayPiece] = []
        for piece in order {
            main.append(TrayPiece(piece: piece, quarterTurns: rotates ? random.index(below: 4) : 0))
        }
        trays = [main] + Array(repeating: [], count: Self.trayCount - 1)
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
        trays = try c.decode([[TrayPiece]].self, forKey: .trays)
        hintsUsed = try c.decode(Int.self, forKey: .hintsUsed)
        moves = try c.decode(Int.self, forKey: .moves)
        elapsedSeconds = try c.decode(Double.self, forKey: .elapsedSeconds)
        nextGroupID = try c.decode(Int.self, forKey: .nextGroupID)

        let everything = Array(locked) + groups.flatMap(\.pieces) + trays.flatMap { $0.map(\.piece) }
        guard grid.columns >= 1, grid.rows >= 1, trays.count == Self.trayCount,
              everything.sorted() == Array(0..<grid.pieceCount) else {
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
        try c.encode(trays, forKey: .trays)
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

    /// Takes a piece out of whichever tray holds it and centres it on `position`. Returns its new group.
    @discardableResult
    public mutating func takeFromTray(_ piece: Int, to position: Point) -> Int? {
        for t in trays.indices {
            guard let i = trays[t].firstIndex(where: { $0.piece == piece }) else { continue }
            let entry = trays[t].remove(at: i)
            let offset = position - grid.home(of: piece).rotated(quarterTurns: entry.quarterTurns)
            let id = nextGroupID
            nextGroupID += 1
            groups.append(PieceGroup(id: id, pieces: [piece], offset: offset, quarterTurns: entry.quarterTurns))
            return id
        }
        return nil
    }

    /// Only single pieces go back; joined ones would have to be broken apart.
    @discardableResult
    public mutating func returnToTray(group id: Int, tray: Int, at index: Int? = nil) -> Bool {
        guard trays.indices.contains(tray), let g = groups.firstIndex(where: { $0.id == id }),
              groups[g].pieces.count == 1 else { return false }
        let group = groups.remove(at: g)
        let entry = TrayPiece(piece: group.pieces[0], quarterTurns: group.quarterTurns)
        trays[tray].insert(entry, at: min(max(index ?? trays[tray].count, 0), trays[tray].count))
        return true
    }

    public mutating func moveBetweenTrays(piece: Int, to tray: Int) {
        guard trays.indices.contains(tray) else { return }
        for t in trays.indices {
            if let i = trays[t].firstIndex(where: { $0.piece == piece }) {
                trays[tray].append(trays[t].remove(at: i))
                return
            }
        }
    }

    public mutating func shuffleTray(_ tray: Int, seed: UInt32) {
        var random = SeededRandom(seed: seed)
        trays[tray] = random.shuffled(trays[tray])
    }

    public mutating func rotateInTray(piece: Int) {
        guard rotates else { return }
        for t in trays.indices {
            if let i = trays[t].firstIndex(where: { $0.piece == piece }) {
                trays[t][i].quarterTurns = (trays[t][i].quarterTurns + 1) % 4
            }
        }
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

    /// Pulls a group back when it lies further from the picture than the table shows zoomed out, so none gets lost.
    public mutating func keepInReach(group id: Int) {
        guard let i = groups.firstIndex(where: { $0.id == id }) else { return }
        let places = groups[i].pieces.map { groups[i].position(ofHome: grid.home(of: $0)) }
        let x = places.reduce(0) { $0 + $1.x } / Double(places.count), y = places.reduce(0) { $0 + $1.y } / Double(places.count)
        groups[i].offset.x += min(max(x, -0.45 * grid.width), 1.45 * grid.width) - x
        groups[i].offset.y += min(max(y, -0.45 * grid.height), 1.45 * grid.height) - y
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
