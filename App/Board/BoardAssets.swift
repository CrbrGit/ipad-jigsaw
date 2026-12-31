import JigsawCore
import SpriteKit

/// Everything drawn once when a puzzle opens.
nonisolated struct BoardAssets: Sendable {
    struct Piece: Sendable {
        let face: CGImage
        let shadow: CGImage
    }

    let cut: Cut
    let picture: CGImage
    let pieces: [Piece]
    let spriteSize: CGSize

    static func make(for game: Game) async -> BoardAssets? {
        await Task.detached(priority: .userInitiated) {
            guard let picture = await PictureFiles.decoding({ PictureFiles.load(game.picture) }) else { return nil }
            let cut = game.cut
            let scale = min(Double(picture.width) / game.grid.width, 2.6)
            let renderer = PieceRenderer(cut: cut, picture: picture, scale: scale)
            let count = game.grid.pieceCount
            let batch = max(1, count / 24)

            var pieces = [Piece?](repeating: nil, count: count)
            await withTaskGroup(of: [(Int, Piece)].self) { group in
                for start in stride(from: 0, to: count, by: batch) {
                    group.addTask {
                        (start..<min(start + batch, count)).compactMap { i in
                            guard let face = renderer.image(for: i), let shadow = renderer.shadow(for: i) else { return nil }
                            return (i, Piece(face: face, shadow: shadow))
                        }
                    }
                }
                for await part in group { for (i, piece) in part { pieces[i] = piece } }
            }
            let complete = pieces.compactMap(\.self)
            guard complete.count == count else { return nil }
            return BoardAssets(cut: cut, picture: picture, pieces: complete, spriteSize: renderer.spriteSize)
        }.value
    }
}
