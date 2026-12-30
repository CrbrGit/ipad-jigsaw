import Foundation
import Testing
@testable import JigsawCore

private func makeGame(count: Int = 24, rotates: Bool = false, seed: UInt32 = 3) -> Game {
    Game(picture: "p", grid: PuzzleGrid(pieceCount: count, aspect: 1.5), style: .classic, seed: seed, rotates: rotates)
}

private func allPieces(_ g: Game) -> [Int] {
    (Array(g.locked) + g.groups.flatMap(\.pieces) + g.tray.map(\.piece)).sorted()
}

@Suite struct GameTests {
    @Test func newGameHoldsEveryPieceOnce() {
        let game = makeGame()
        #expect(allPieces(game) == Array(0..<game.grid.pieceCount))
        #expect(game.tray.map(\.piece) != Array(0..<game.grid.pieceCount))
        #expect(game.progress == 0)
    }

    @Test func locksOnlyWithinReach() throws {
        var game = makeGame()
        let reach = game.snapDistance
        let taken = game.takeFromTray(5, to: game.grid.home(of: 5) + Point(reach * 1.01, 0))
        let far = try #require(taken)
        #expect(!game.drop(group: far).snapped)
        game.move(group: far, by: Point(-reach * 0.02, 0))
        #expect(game.drop(group: far).locked == [5])
        #expect(game.locked == [5])
        #expect(game.groups.isEmpty)
    }

    private func table(_ grid: PuzzleGrid) -> TableArea {
        TableArea(left: -100, top: -10, right: grid.width + 100, bottom: grid.height + 10)
    }

    private func place(_ piece: Int, in game: Game) -> Point {
        game.group(containing: piece)!.position(ofHome: game.grid.home(of: piece))
    }

    @Test func piecesOutOfViewComeBackAndOthersStay() {
        var game = makeGame(count: 100)
        let area = table(game.grid)
        game.takeFromTray(50, to: Point(game.grid.width * 9, -game.grid.height * 9))
        game.takeFromTray(51, to: Point(10, 10))
        let held = game.takeFromTray(52, to: Point(-5000, 0))
        let near = game.group(containing: 51), finger = game.group(containing: 52)
        game.arrange(in: area, held: held)
        #expect((place(50, in: game) - Point(area.right, area.top)).length < 1e-6)
        #expect(game.group(containing: 51) == near && game.group(containing: 52) == finger)
    }

    @Test func piecesThatComeBackDoNotCoverEachOther() {
        var game = makeGame(count: 100)
        let grid = game.grid, area = table(grid)
        for i in 0..<30 { game.takeFromTray(i + 10, to: Point(grid.width / 2, grid.height * (1.2 + Double(i) / 100))) }
        game.arrange(in: area)
        let places = (10..<40).map { place($0, in: game) }
        for (i, p) in places.enumerated() {
            #expect(area.contains(p))
            for q in places[(i + 1)...] { #expect((p - q).length >= min(grid.cellWidth, grid.cellHeight) * 0.44) }
        }
        let before = game.groups
        game.arrange(in: area)
        #expect(game.groups == before, "nothing moves twice")
    }

    @Test func aLargerGroupGoesBelowSmallerOnes() {
        var game = makeGame(count: 100)
        let at = Point(300, 300)
        let small = game.takeFromTray(70, to: at)!
        game.takeFromTray(44, to: at)
        let large = game.takeFromTray(45, to: at + Point(game.grid.cellWidth, 0))!
        #expect(game.drop(group: large).joined)
        game.arrange(in: table(game.grid))
        #expect(game.groups.map(\.id) == [large, small])
    }

    @Test func onlyConnectedPiecesLock() {
        var game = makeGame(count: 100)
        let columns = game.grid.columns, centre = 5 * columns + 5, edge = 5
        func place(_ piece: Int) -> DropResult {
            let id = game.takeFromTray(piece, to: game.grid.home(of: piece) + Point(1, 1))!
            return game.drop(group: id)
        }
        #expect(!place(centre).snapped, "right place, but touching nothing")
        #expect(!place(edge).snapped, "border pieces give nothing away either")
        #expect(place(0).locked == [0], "a corner holds by itself")
        for piece in 1..<(edge - 1) { #expect(place(piece).locked == [piece]) }
        let last = place(edge - 1)
        #expect(last.locked == [edge - 1, edge], "the waiting border piece locks with its neighbour")
        #expect(last.removedGroups.count == 2 && last.group == nil)
        #expect(game.group(containing: centre) != nil)
        #expect(game.placeAtHome(centre).locked == [centre], "hints always place")
    }

    @Test(arguments: 0..<4)
    func neighboursJoinAtEveryRotation(turns: Int) throws {
        var game = makeGame(rotates: true)
        let table = Point(5000, 5000)
        func place(_ piece: Int, nudge: Point) throws -> Int {
            let home = game.grid.home(of: piece).rotated(quarterTurns: turns)
            let entry = try #require(game.tray.first { $0.piece == piece })
            for _ in 0..<((turns - entry.quarterTurns + 4) % 4) { game.rotateInTray(piece: piece) }
            let id = game.takeFromTray(piece, to: home + table + nudge)
            return try #require(id)
        }
        let a = try place(7, nudge: Point(0, 0))
        #expect(!game.drop(group: a).snapped)
        let b = try place(8, nudge: Point(game.snapDistance * 0.6, game.snapDistance * 0.6))
        let result = game.drop(group: b)
        #expect(result.joined && result.locked.isEmpty)
        #expect(result.removedGroups == [a])
        let joined = try #require(game.group(b))
        #expect(Set(joined.pieces) == [7, 8])
        #expect(joined.offset == table)
        #expect(joined.quarterTurns == turns)
    }

    @Test func differentRotationOrDistantPiecesDoNotJoin() throws {
        var game = makeGame(rotates: true)
        for piece in [7, 8, 20] { while game.tray.first(where: { $0.piece == piece })!.quarterTurns != 0 { game.rotateInTray(piece: piece) } }
        let table = Point(5000, 5000)
        let a = game.takeFromTray(7, to: game.grid.home(of: 7) + table)!
        let b = game.takeFromTray(8, to: game.grid.home(of: 8) + table)!
        game.rotate(group: b, around: game.grid.home(of: 8) + table)
        #expect(!game.drop(group: b).snapped)
        let c = game.takeFromTray(20, to: game.grid.home(of: 20) + table)!
        #expect(!game.drop(group: c).snapped, "right offset, but not a neighbour")
        #expect(game.group(a)?.pieces == [7])
    }

    @Test func onePieceBridgesSeveralGroups() {
        var game = makeGame()
        let table = Point(4000, 0)
        for piece in [6, 8] { game.drop(group: game.takeFromTray(piece, to: game.grid.home(of: piece) + table)!) }
        #expect(game.groups.count == 2)
        let id = game.takeFromTray(7, to: game.grid.home(of: 7) + table + Point(2, 2))!
        #expect(game.drop(group: id).removedGroups.count == 2)
        #expect(game.groups.count == 1)
        #expect(Set(game.groups[0].pieces) == [6, 7, 8])
    }

    @Test func fourTurnsComeBackExactly() {
        var game = makeGame(rotates: true)
        let id = game.takeFromTray(3, to: Point(123.25, 456.5))!
        let before = game.group(id)!
        for _ in 0..<4 { game.rotate(group: id, around: Point(100, 200)) }
        #expect(game.group(id)!.quarterTurns == before.quarterTurns)
        #expect((game.group(id)!.offset - before.offset).length < 1e-9)
    }

    @Test func rotationIsRefusedWhenOff() {
        var game = makeGame()
        let id = game.takeFromTray(3, to: Point(0, 0))!
        game.rotate(group: id, around: Point(0, 0))
        #expect(game.group(id)!.quarterTurns == 0)
        #expect(game.tray.allSatisfy { $0.quarterTurns == 0 })
    }

    @Test func trayAcceptsSinglePiecesOnly() {
        var game = makeGame()
        let id = game.takeFromTray(3, to: Point(5000, 0))!
        let returned = game.returnToTray(group: id, at: 2)
        #expect(returned)
        #expect(game.tray[2].piece == 3)
        game.shuffleTray(seed: 9)
        for piece in [7, 8] { game.drop(group: game.takeFromTray(piece, to: game.grid.home(of: piece) + Point(4000, 0))!) }
        let joinedReturned = game.returnToTray(group: game.groups[0].id)
        #expect(!joinedReturned)
        #expect(allPieces(game) == Array(0..<game.grid.pieceCount))
    }

    @Test func piecesFromFormerSortingTraysComeBack() throws {
        let game = makeGame()
        var save = try JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as! [String: Any]
        let all = (save["trays"] as! [[Any]])[0]
        save["trays"] = [Array(all[5...]), Array(all[..<2]), [], Array(all[2..<5])]
        let opened = try JSONDecoder().decode(Game.self, from: JSONSerialization.data(withJSONObject: save))
        #expect(opened.tray.count == game.tray.count && allPieces(opened) == allPieces(game))
    }

    @Test func saveRoundTripsMidGame() throws {
        var game = makeGame(rotates: true)
        for piece in [0, 5, 7, 8, 20] { game.drop(group: game.takeFromTray(piece, to: Point(Double(piece) * 91.37, 311.1))!) }
        game.placeAtHome(12)
        game.countHint()
        game.elapsedSeconds = 61.5
        var copy = try JSONDecoder().decode(Game.self, from: JSONEncoder().encode(game))
        #expect(copy == game)
        let (copied, original) = (copy.takeFromTray(1, to: Point(0, 0)), game.takeFromTray(1, to: Point(0, 0)))
        #expect(copied == original)
    }

    @Test func damagedSavesAreRejected() throws {
        let data = try JSONEncoder().encode(makeGame())
        var object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["locked"] = [0]
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(Game.self, from: JSONSerialization.data(withJSONObject: object))
        }
        object["locked"] = [Int]()
        object["version"] = 99
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(Game.self, from: JSONSerialization.data(withJSONObject: object))
        }
    }

    @Test(arguments: [12, 24, 48, 100, 200, 300, 500], [false, true])
    func followingHintsSolvesThePuzzle(count: Int, rotates: Bool) {
        var game = makeGame(count: count, rotates: rotates)
        var steps = 0
        while let hint = game.nextHint() {
            #expect(!game.isComplete)
            #expect(game.placeAtHome(hint.piece).locked.contains(hint.piece))
            steps += 1
            if steps > count * 2 { Issue.record("does not converge"); return }
        }
        #expect(game.isComplete && game.progress == 1)
        #expect(game.tray.isEmpty && game.groups.isEmpty)
    }

    /// Plays like a person: loose placement with a sloppy hand, turning pieces, away from the frame.
    @Test(arguments: [12, 48, 200], [1, 2, 3] as [UInt32])
    func sloppyPlayerAssemblesOffTheFrame(count: Int, seed: UInt32) {
        var game = makeGame(count: count, rotates: true, seed: seed)
        var random = SeededRandom(seed: seed)
        let table = Point(3000, 3000)
        var last = 0.0
        while let entry = game.tray.first {
            for _ in 0..<((4 - entry.quarterTurns) % 4) { game.rotateInTray(piece: entry.piece) }
            // Join next to where its neighbours already are, since joined groups may have shifted.
            let near = game.grid.neighbours(of: entry.piece).compactMap { game.group(containing: $0) }.first
            let slop = game.snapDistance * 0.3
            let at = game.grid.home(of: entry.piece) + (near?.offset ?? table) + Point(random.jitter(slop), random.jitter(slop))
            game.drop(group: game.takeFromTray(entry.piece, to: at)!)
            #expect(game.progress >= last)
            last = game.progress
        }
        #expect(allPieces(game) == Array(0..<game.grid.pieceCount))
        #expect(game.isComplete)
        #expect(game.groups.count == 1)
    }

    @Test func dayNumbers() {
        #expect(Daily.dayNumber(year: 2001, month: 1, day: 1) == 0)
        #expect(Daily.dayNumber(year: 2028, month: 3, day: 1) - Daily.dayNumber(year: 2028, month: 2, day: 28) == 2)
    }

    @Test func dailyPictureIsRememberedAndNewOnesComeFirst() throws {
        var pictures = (0..<10).map { "p\($0)" }
        let finished: Set = ["p2", "p5"]
        var last: DailyChoice?, picks: [String] = []
        func pick(_ day: Int) throws -> String {
            last = DailyChoice.next(after: last, day: day, pictures: pictures, finished: finished, seed: .random(in: .min ... .max))
            return try #require(last).picture
        }
        for day in 1...4 { picks.append(try pick(day)) }
        pictures.insert("new", at: 3)
        #expect(try pick(4) == picks[3], "an addition does not change today's picture")
        #expect(try pick(5) == "new")
        for day in 6...11 { picks.append(try pick(day)) }
        #expect(Set(picks).count == 10 && Set(picks.suffix(2)) == finished, "all once, finished ones last")
        #expect(try pick(12) == picks[0], "then the one shown longest ago")
        pictures.removeAll { $0 == picks[0] }
        #expect(try pick(12) != picks[0], "a removed picture is replaced")
        let none = DailyChoice.next(after: nil, day: 1, pictures: [], finished: [], seed: 1)
        #expect(none == nil)
    }

    @Test func comingDaysStayPlannedAndPreferWhatIsStored() throws {
        let ids = (0..<100).map { "p\($0)" }
        func plan(_ last: DailyChoice?, _ day: Int, _ pictures: [String], finished: Set<String> = [], stored: Set<String> = []) throws -> DailyChoice {
            try #require(DailyChoice.plan(after: last, day: day, pictures: pictures, finished: finished, stored: stored, length: 20, seed: .random(in: .min ... .max)))
        }
        let first = try plan(nil, 1, ids)
        #expect(Set(first.queue).count == 20 && !first.queue.contains(first.picture))
        #expect(try plan(first, 1, ids) == first, "looking again changes nothing")
        let second = try plan(first, 2, ids)
        #expect(second.picture == first.queue[0] && Array(second.queue.prefix(19)) == Array(first.queue.dropFirst()))
        #expect(try plan(first, 2, ids, stored: [first.queue[4]]).picture == first.queue[4])
        let more = try plan(second, 2, ids + ["new1", "new2"])
        #expect(more.picture == second.picture && Set(more.queue.prefix(2)) == ["new1", "new2"])
        #expect(Array(more.queue.dropFirst(2)) == Array(second.queue.prefix(18)))
        let played = try plan(more, 2, ids, finished: [more.queue[5]])
        #expect(!played.queue.contains(more.queue[5]) && !played.queue.contains("new1") && played.queue.count == 20)
        // What an earlier version stored can still be read.
        var old = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(first)) as? [String: Any])
        old["queue"] = nil
        let read = try JSONDecoder().decode(DailyChoice.self, from: JSONSerialization.data(withJSONObject: old))
        #expect(read.picture == first.picture && read.queue.isEmpty)
    }
}
