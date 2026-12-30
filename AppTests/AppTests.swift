import CoreGraphics
import Foundation
import JigsawCore
import SwiftData
import Testing
@testable import Jigsaw

@MainActor
private func makeStore() throws -> (Store, ModelContainer) {
    let container = try Store.makeContainer(inMemory: true)
    return (Store(context: container.mainContext), container)
}

private func makeGame(_ picture: String = "great-wave", count: Int = 12, rotates: Bool = false) -> Game {
    Game(picture: picture, grid: PuzzleGrid(pieceCount: count, aspect: 1.5), style: .classic, seed: 1, rotates: rotates)
}

private func testImage(width: Int = 900, height: Int = 600) -> CGImage {
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.setFillColor(CGColor(red: 0.2, green: 0.6, blue: 0.4, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage()!
}

@MainActor @Suite struct CatalogTests {
    @Test func everyPictureIsBundledCreditedAndTranslated() {
        let pictures = Catalog.shared.pictures
        #expect(pictures.count >= 60)
        #expect(Set(pictures.map(\.id)).count == pictures.count)
        for picture in pictures {
            #expect(PictureFiles.load(picture.id, maxPixels: 64) != nil, "\(picture.id)")
            #expect(!picture.author.isEmpty && picture.source.scheme == "https")
            #expect(picture.title["en"] != nil && picture.title["fr"] != nil)
        }
        for category in PictureCategory.allCases { #expect(pictures.contains { $0.category == category }) }
    }

    @Test func todayFollowsTheLocalCalendar() throws {
        let moment = try Date("2028-02-29T23:30:00Z", strategy: .iso8601)
        let london = Today(date: moment, timeZone: try #require(TimeZone(identifier: "Europe/London")))
        let paris = Today(date: moment, timeZone: try #require(TimeZone(identifier: "Europe/Paris")))
        #expect(paris.dayNumber == london.dayNumber + 1)
        #expect(london.picture != nil)
    }
}

@MainActor @Suite struct StoreTests {
    @Test func savingTwiceKeepsOneGame() throws {
        let (store, container) = try makeStore()
        var game = makeGame()
        try store.save(game)
        game.placeAtHome(0)
        try store.save(game)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<SavedGame>()) == 1)
        #expect(store.savedGame(for: "great-wave")?.game == game)
    }

    @Test func finishingRecordsResultAndBest() throws {
        let (store, container) = try makeStore()
        // The context does not keep its container alive.
        defer { withExtendedLifetime(container) {} }
        var game = makeGame()
        try store.save(game)
        game.elapsedSeconds = 100
        #expect(try !store.finish(game), "the first result is not called a record")
        #expect(store.savedGame(for: "great-wave") == nil)
        game.elapsedSeconds = 120
        #expect(try !store.finish(game))
        game.elapsedSeconds = 80
        #expect(try store.finish(game))
        #expect(store.results(for: "great-wave").count == 3)
    }

    @Test func importedPictureRoundTripAndDelete() throws {
        let (store, container) = try makeStore()
        let id = try store.addPicture(testImage())
        let loaded = try #require(PictureFiles.load(id))
        #expect(loaded.width == 900 && loaded.height == 600)
        try store.save(makeGame(id))
        try store.finish(makeGame(id))
        try store.save(makeGame(id))
        let picture = try #require(try container.mainContext.fetch(FetchDescriptor<ImportedPicture>()).first)
        try store.deletePicture(picture)
        #expect(PictureFiles.load(id) == nil)
        #expect(store.savedGame(for: id) == nil && store.results(for: id).isEmpty)
    }

    @Test func milestones() {
        var big = makeGame(count: 500)
        big.countHint()
        let statistics = Statistics([FinishedPuzzle(game: big), FinishedPuzzle(game: makeGame(count: 100, rotates: true))])
        let reached = Set(statistics.milestones.filter(\.isReached).map(\.id))
        #expect(reached == ["first", "large", "noHints", "rotated"])
    }
}

@Suite struct CropTests {
    @Test(arguments: [0.5, 0.75, 1.0, 4.0 / 3, 2.0], [1.0, 2.5, 5.0])
    func staysInsideThePicture(aspect: Double, zoom: Double) {
        let size = CGSize(width: 3000, height: 2000)
        for centre in [CGPoint(x: -1, y: -1), CGPoint(x: 0.5, y: 0.5), CGPoint(x: 3, y: 0.1)] {
            let r = CropState(zoom: zoom, centre: centre).rect(imageSize: size, aspect: aspect)
            #expect(r.minX >= 0 && r.minY >= 0 && r.maxX <= 3000.001 && r.maxY <= 2000.001)
            #expect(abs(r.width / r.height - aspect) < 1e-6)
        }
    }
}

@MainActor @Suite struct BoardTests {
    private func makeModel(count: Int, rotates: Bool = false) async throws -> BoardModel {
        let game = makeGame(count: count, rotates: rotates)
        let assets = try #require(await BoardAssets.make(for: game))
        return BoardModel(game: game, assets: assets, table: .slate)
    }

    @Test(arguments: [12, 500]) func everyPieceIsDrawn(count: Int) async throws {
        let model = try await makeModel(count: count)
        #expect(model.assets.pieces.count == model.grid.pieceCount)
    }

    @Test func edgeFilterShowsOnlyEdges() async throws {
        let model = try await makeModel(count: 48)
        model.edgesOnly = true
        #expect(model.visibleTray.allSatisfy { model.grid.isEdge($0.piece) })
        #expect(model.visibleTray.count == 2 * (model.grid.columns + model.grid.rows) - 4)
    }

    @Test func hintRevealsThePieceAndIsCounted() async throws {
        let model = try await makeModel(count: 48)
        model.showHint()
        #expect(model.game.hintsUsed == 1)
    }

    /// The app may be closed after the last piece lands but before the result is recorded.
    @Test func reopeningACompletedGameFinishesIt() async throws {
        var game = makeGame()
        while let hint = game.nextHint() { game.placeAtHome(hint.piece) }
        let assets = try #require(await BoardAssets.make(for: game))
        let model = BoardModel(game: game, assets: assets, table: .slate)
        #expect(!model.isFinished)
        model.finishIfComplete()
        #expect(model.isFinished)
    }

    @Test func placingEveryPieceFinishes() async throws {
        let model = try await makeModel(count: 12, rotates: true)
        var saves = 0
        model.onChange = { _ in saves += 1 }
        for _ in 0..<model.grid.pieceCount { model.placeOnePiece() }
        #expect(model.isFinished && saves == model.grid.pieceCount)
    }
}

@MainActor
struct TodayTests {
    @Test func theChoiceIsStoredUntilTheNextDay() throws {
        let name = "today-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let day = Date(timeIntervalSince1970: 1_798_632_000), all = Catalog.shared.pictures
        let first = try #require(Today(date: day, timeZone: .gmt).picture(finished: [], defaults: defaults))
        #expect(Today(date: day, timeZone: .gmt).picture(finished: [first.id], defaults: defaults)?.id == first.id)
        var seen: Set = [first.id]
        for later in 1..<all.count {
            let next = try #require(Today(date: day + Double(later) * 86_400, timeZone: .gmt).picture(finished: [], defaults: defaults))
            seen.insert(next.id)
        }
        #expect(seen.count == all.count)
    }
}
