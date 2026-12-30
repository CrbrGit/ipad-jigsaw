// Prints the expected results other implementations of the engine are checked against.
// Regenerate with scripts/vectors.sh; a change here means old saves would show different pieces.
import Foundation
import JigsawCore

struct RandomCase: Encodable { let seed: UInt32; let values: [UInt32] }
struct GridCase: Encodable { let pieceCount: Int; let aspect: Double; let columns: Int; let rows: Int }
struct CutCase: Encodable { let grid: PuzzleGrid; let style: CutStyle; let seed: UInt32; let outlines: [Outline] }
struct NewGameCase: Encodable { let grid: PuzzleGrid; let seed: UInt32; let rotates: Bool; let tray: [TrayPiece] }
struct DailyCase: Encodable { let year: Int; let month: Int; let day: Int; let dayNumber: Int; let seed: UInt32 }
struct DailyChoiceCase: Encodable { let day: Int; let pictures: [String]; let finished: [String]; let seed: UInt32; let picture: String }
struct DailyQueueCase: Encodable { let day: Int; let pictures: [String]; let finished: [String]; let seed: UInt32; let picture: String; let queue: [String] }

/// Twenty days with twelve pictures, five planned ahead. Each day's picture gets finished every other day, three more arrive on the sixth.
func dailyQueues() -> [DailyQueueCase] {
    var last: DailyChoice?, finished = ["p2", "p7"]
    return (0..<20).map { step in
        let pictures = (0..<(step < 5 ? 12 : 15)).map { "p\($0)" }, seed = UInt32(500 + step)
        last = DailyChoice.plan(after: last, day: 9000 + step, pictures: pictures, finished: Set(finished), stored: [], length: 5, seed: seed)
        defer { if step % 2 == 0, !finished.contains(last!.picture) { finished.append(last!.picture) } }
        return DailyQueueCase(day: 9000 + step, pictures: pictures, finished: finished, seed: seed, picture: last!.picture, queue: last!.queue)
    }
}

/// Sixteen days with eight pictures, two of them finished. Two more pictures arrive on the fifth day.
func dailyChoices() -> [DailyChoiceCase] {
    var last: DailyChoice?
    return (0..<16).map { step in
        let pictures = (0..<(step < 4 ? 8 : 10)).map { "p\($0)" }, finished = ["p1", "p6"], seed = UInt32(1000 + step)
        last = DailyChoice.next(after: last, day: 9000 + step, pictures: pictures, finished: Set(finished), seed: seed)
        return DailyChoiceCase(day: 9000 + step, pictures: pictures, finished: finished, seed: seed, picture: last!.picture)
    }
}
struct Vectors: Encodable {
    let random: [RandomCase]
    let grids: [GridCase]
    let cuts: [CutCase]
    let newGames: [NewGameCase]
    let daily: [DailyCase]
    let dailyChoices: [DailyChoiceCase]
    let dailyQueues: [DailyQueueCase]
}

let seeds: [UInt32] = [0, 1, 42, 4_294_967_295]
let vectors = Vectors(
    random: seeds.map { seed in
        var random = SeededRandom(seed: seed)
        return RandomCase(seed: seed, values: (0..<8).map { _ in random.nextUInt32() })
    },
    grids: [12, 24, 48, 100, 200, 300, 500, 1000].flatMap { count in
        [4.0 / 3, 3.0 / 4, 1, 1.5, 16.0 / 9, 0.5].map { aspect in
            let grid = PuzzleGrid(pieceCount: count, aspect: aspect)
            return GridCase(pieceCount: count, aspect: aspect, columns: grid.columns, rows: grid.rows)
        }
    },
    cuts: CutStyle.allCases.map { style in
        let grid = PuzzleGrid(columns: 4, rows: 3, aspect: 1.5)
        return CutCase(grid: grid, style: style, seed: 42, outlines: Cut(grid: grid, style: style, seed: 42).outlines)
    },
    newGames: [false, true].map { rotates in
        let grid = PuzzleGrid(columns: 4, rows: 3, aspect: 1.5)
        let game = Game(picture: "sample", grid: grid, style: .classic, seed: 42, rotates: rotates)
        return NewGameCase(grid: grid, seed: 42, rotates: rotates, tray: game.tray)
    },
    daily: [(2001, 1, 1), (2026, 12, 29), (2028, 2, 29), (2028, 3, 1)].map { y, m, d in
        let number = Daily.dayNumber(year: y, month: m, day: d)
        return DailyCase(year: y, month: m, day: d, dayNumber: number, seed: Daily.seed(day: number))
    },
    dailyChoices: dailyChoices(),
    dailyQueues: dailyQueues()
)
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
print(String(decoding: try encoder.encode(vectors), as: UTF8.self))
