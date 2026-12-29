import CoreGraphics
import Foundation
import JigsawCore
import SwiftData

/// A puzzle in progress. There is at most one per picture.
@Model
final class SavedGame {
    @Attribute(.unique) var pictureID: String
    @Attribute(.externalStorage) var data: Data
    var pieceCount: Int
    var progress: Double
    var updatedAt: Date

    init(pictureID: String, data: Data, pieceCount: Int, progress: Double, updatedAt: Date = .now) {
        self.pictureID = pictureID
        self.data = data
        self.pieceCount = pieceCount
        self.progress = progress
        self.updatedAt = updatedAt
    }

    var game: Game? { try? JSONDecoder().decode(Game.self, from: data) }
}

@Model
final class FinishedPuzzle {
    var pictureID: String
    var pieceCount: Int
    var style: String
    var rotates: Bool
    var seconds: Double
    var hints: Int
    var moves: Int
    var finishedAt: Date

    init(game: Game, finishedAt: Date = .now) {
        pictureID = game.picture
        pieceCount = game.grid.pieceCount
        style = game.style.rawValue
        rotates = game.rotates
        seconds = game.elapsedSeconds
        hints = game.hintsUsed
        moves = game.moves
        self.finishedAt = finishedAt
    }
}

@Model
final class ImportedPicture {
    @Attribute(.unique) var id: String
    var addedAt: Date

    init(id: String, addedAt: Date = .now) {
        self.id = id
        self.addedAt = addedAt
    }
}

/// All reading and writing of the local database.
@MainActor
struct Store {
    let context: ModelContext

    static func makeContainer(inMemory: Bool) throws -> ModelContainer {
        let schema = Schema([SavedGame.self, FinishedPuzzle.self, ImportedPicture.self])
        return try ModelContainer(
            for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory, cloudKitDatabase: .none))
    }

    func savedGame(for pictureID: String) -> SavedGame? {
        var request = FetchDescriptor<SavedGame>(predicate: #Predicate { $0.pictureID == pictureID })
        request.fetchLimit = 1
        return try? context.fetch(request).first
    }

    func save(_ game: Game) throws {
        let data = try JSONEncoder().encode(game)
        if let saved = savedGame(for: game.picture) {
            saved.data = data
            saved.pieceCount = game.grid.pieceCount
            saved.progress = game.progress
            saved.updatedAt = .now
        } else {
            context.insert(SavedGame(
                pictureID: game.picture, data: data, pieceCount: game.grid.pieceCount, progress: game.progress))
        }
        try context.save()
    }

    /// Records the result and removes the puzzle in progress. Returns whether this is a new best time.
    @discardableResult
    func finish(_ game: Game) throws -> Bool {
        let earlier = results(for: game.picture).filter {
            $0.pieceCount == game.grid.pieceCount && $0.rotates == game.rotates
        }
        let isBest = !earlier.isEmpty && earlier.allSatisfy { $0.seconds > game.elapsedSeconds }
        context.insert(FinishedPuzzle(game: game))
        if let saved = savedGame(for: game.picture) { context.delete(saved) }
        try context.save()
        return isBest
    }

    func results(for pictureID: String) -> [FinishedPuzzle] {
        (try? context.fetch(FetchDescriptor<FinishedPuzzle>(predicate: #Predicate { $0.pictureID == pictureID }))) ?? []
    }

    func addPicture(_ image: CGImage) throws -> String {
        let id = "my-\(UUID().uuidString.lowercased())"
        try PictureFiles.saveImported(image, id: id)
        context.insert(ImportedPicture(id: id))
        try context.save()
        return id
    }

    /// Also removes everything that needs the picture to be shown.
    func deletePicture(_ picture: ImportedPicture) throws {
        let id = picture.id
        if let saved = savedGame(for: id) { context.delete(saved) }
        results(for: id).forEach(context.delete)
        context.delete(picture)
        try context.save()
        PictureFiles.deleteImported(id)
        Thumbnails.shared.forget(id)
    }
}
