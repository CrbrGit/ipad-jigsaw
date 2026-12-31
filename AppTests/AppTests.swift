import CoreGraphics
import Foundation
import JigsawCore
import SwiftData
import Synchronization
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

@MainActor @Suite struct CalendarTests {
    @Test func todayFollowsTheLocalCalendar() throws {
        let moment = try Date("2028-02-29T23:30:00Z", strategy: .iso8601)
        let london = Today(date: moment, timeZone: try #require(TimeZone(identifier: "Europe/London")))
        let paris = Today(date: moment, timeZone: try #require(TimeZone(identifier: "Europe/Paris")))
        #expect(paris.dayNumber == london.dayNumber + 1)
        #expect(london.dayNumber == Daily.dayNumber(year: 2028, month: 2, day: 29))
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
    /// An own photo, so that these tests do not depend on the library.
    private static let picture: String = {
        try! PictureFiles.saveImported(SampleLibrary.drawing(1, width: 1800, height: 1200), id: "my-board-tests")
        return "my-board-tests"
    }()

    private func makeModel(count: Int, rotates: Bool = false) async throws -> BoardModel {
        let game = makeGame(Self.picture, count: count, rotates: rotates)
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
        var game = makeGame(Self.picture)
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

/// Answers the app's requests inside the tests: path to status and content.
nonisolated final class StubServer: URLProtocol, @unchecked Sendable {
    static let answers = Mutex<[String: (Int, Data)]>([:])
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!, (status, data) = Self.answers.withLock { $0[url.path] } ?? (404, Data())
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

/// Pictures from the server. One after the other, since they change the catalog everything shares.
@MainActor @Suite(.serialized) final class LibraryTests {
    private let files = LibraryFiles(folder: URL.temporaryDirectory.appending(path: "library-\(UUID().uuidString)"))
    private let base = URL(string: "https://library.invalid/puzzle/library/")!

    init() { StubServer.answers.withLock { $0 = [:] } }
    isolated deinit {
        Catalog.offer([])
        try? FileManager.default.removeItem(at: files.folder)
    }

    /// As after a new start of the app.
    private func open() -> PictureLibrary {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubServer.self]
        return PictureLibrary(base: base, files: files, client: LibraryClient(base: base, configuration: configuration))
    }

    private func id(_ n: Int) -> String { "p-" + String(repeating: "0", count: 16 - String(n).count) + String(n) }

    private func path(_ kind: String, _ n: Int) -> String { "/puzzle/library/\(kind)/\(id(n).dropFirst(2).prefix(2))/\(id(n)).jpg" }

    private func serve(_ numbers: [Int], extra: String = "") throws {
        let jpeg = try #require(SampleLibrary.jpeg(testImage()))
        let entries = numbers.map { #"{"id":"\#(id($0))","version":"0123456789","category":"Family","title":{"en":"Picture \#($0)"}}"# }
        let list = Data(#"{"format":1,"pictures":[\#((entries + (extra.isEmpty ? [] : [extra])).joined(separator: ","))]}"#.utf8)
        StubServer.answers.withLock { answers in
            answers = ["/puzzle/library/catalog.json": (200, list)]
            for number in numbers {
                for kind in ["pictures", "thumbs"] { answers[path(kind, number)] = (200, jpeg) }
            }
        }
    }

    private func answerList(_ status: Int, _ text: String) {
        StubServer.answers.withLock { $0["/puzzle/library/catalog.json"] = (status, Data(text.utf8)) }
    }

    private var offered: Set<String> { Set(Catalog.shared.pictures.map(\.id)) }

    @Test func theChoiceIsStoredUntilTheNextDay() throws {
        let name = "today-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let day = Date(timeIntervalSince1970: 1_798_632_000), all = (1...20).map {
            CatalogPicture(id: id($0), version: "0123456789", category: .nature, title: [:])
        }
        #expect(Today(date: day, timeZone: .gmt).picture(finished: [], stored: [], defaults: defaults) == nil, "no pictures yet")
        Catalog.offer(all)
        let first = try #require(Today(date: day, timeZone: .gmt).picture(finished: [], stored: [], defaults: defaults))
        #expect(Today(date: day, timeZone: .gmt).picture(finished: [first.id], stored: [], defaults: defaults)?.id == first.id)
        var seen: Set = [first.id]
        for later in 1..<all.count {
            let next = try #require(Today(date: day + Double(later) * 86_400, timeZone: .gmt).picture(finished: [], stored: [], defaults: defaults))
            seen.insert(next.id)
        }
        #expect(seen.count == all.count)
        // An empty list for a while must not forget what was shown.
        let before = Today.upcoming(defaults: defaults)
        Catalog.offer([])
        #expect(Today(date: day, timeZone: .gmt).picture(finished: [], stored: [], defaults: defaults) == nil && Today.upcoming(defaults: defaults) == before)
    }

    @Test func newPicturesArriveAndRemovedOnesLeave() async throws {
        // Unusable entries are left out, the others still count.
        try serve([1, 2, 3], extra: #"{"id":"../evil","version":"0123456789","category":"x","title":{}},{"id":5}"#)
        let library = open()
        #expect(offered.isEmpty)
        await library.update(.init())
        #expect(offered == [id(1), id(2), id(3)] && library.stored == offered && library.revision == 1)
        let first = try #require(Catalog.shared.picture(id(1)))
        #expect(first.localizedTitle == "Picture 1" && first.category == PictureCategory(name: "Family"))
        #expect(files.has(.pictures, first) && files.has(.thumbs, first))

        // 1 is being played, 2 is not. Both leave the server, 4 comes.
        try serve([3, 4])
        let later = open()
        #expect(offered == [id(1), id(2), id(3)], "known at once, before the server is asked")
        await later.update(.init(games: [id(1)]))
        #expect(offered == [id(3), id(4)] && later.isStored(id(1)))
        #expect(files.has(.pictures, first) && files.has(.thumbs, first) && Catalog.shared.picture(id(1))?.localizedTitle == "Picture 1")
        #expect(Catalog.shared.picture(id(2)) == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: files.folder.appending(path: "pictures").path).count == 3)
    }

    @Test func ofManyOnlyTheNextOnesAreKeptLarge() async throws {
        let all = Array(1...(PictureLibrary.keepAll + 50))
        try serve(all)
        let library = open()
        await library.update(.init(games: [id(1)], upcoming: [id(2), id(3)], recent: [id(3), id(4)]))
        #expect(library.stored == [id(1), id(2), id(3), id(4)])
        #expect(all.filter { files.has(.thumbs, Catalog.shared.picture(id($0))!) } == [1, 2, 3, 4], "the other small ones wait until they are seen")
        #expect(await library.ensure(id(9), .thumbs))
        #expect(!library.isStored(id(9)))
        #expect(await library.ensure(id(9)))
        #expect(library.isStored(id(9)))
        await library.update(.init(upcoming: [id(2)], recent: [id(9)]))
        #expect(library.stored == [id(2), id(9)])
        #expect(files.has(.thumbs, Catalog.shared.picture(id(4))!), "small ones stay")
    }

    @Test func uselessAnswersChangeNothing() async throws {
        try serve([1, 2])
        await open().update(.init())
        let before = Catalog.shared.all
        for (status, text) in [(200, "<html>"), (200, #"{"format":2,"pictures":[]}"#), (404, ""), (503, "")] {
            answerList(status, text)
            let library = open()
            await library.update(.init())
            #expect(Catalog.shared.all == before && library.stored == [id(1), id(2)] && library.revision == 0)
        }
        // An error page instead of a picture is not stored.
        try serve([1, 2, 3])
        StubServer.answers.withLock { $0[path("pictures", 3)] = (200, Data("<html>".utf8)) }
        let library = open()
        await library.update(.init())
        #expect(offered.count == 3 && library.stored == [id(1), id(2)])
        #expect(await !library.ensure(id(3)))
        // Nor is a picture that is far too large.
        let jpeg = try #require(SampleLibrary.jpeg(testImage()))
        StubServer.answers.withLock { $0[path("pictures", 3)] = (200, jpeg + Data(count: 5_000_000)) }
        #expect(await !library.ensure(id(3)))
        StubServer.answers.withLock { $0[path("pictures", 3)] = (200, jpeg) }
        #expect(await library.ensure(id(3)))
    }

    /// A server that takes connections but never says anything, and one that does not run at all.
    @Test(arguments: [true, false]) func aServerThatIsDownIsGivenUpSoon(answersCalls: Bool) async throws {
        try serve([1])
        await open().update(.init())
        try files.write(Catalog.shared.all + [CatalogPicture(id: id(2), version: "0123456789", category: .nature, title: [:])])

        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let listener = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(listener) }
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let isOpen = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(listener, $0, size) == 0 && getsockname(listener, $0, &size) == 0 }
        }
        #expect(isOpen && (!answersCalls || listen(listener, 5) == 0))

        let down = try #require(URL(string: "https://127.0.0.1:\(UInt16(bigEndian: address.sin_port))/"))
        let library = PictureLibrary(base: down, files: files, client: LibraryClient(base: down, patience: 1))
        #expect(offered == [id(1), id(2)] && library.isStored(id(1)), "everything known is there without waiting")
        let begin = ContinuousClock.now
        await library.update(.init())
        #expect(await !library.ensure(id(2)))
        #expect(await library.ensure(id(1)), "what is stored needs no server")
        #expect(ContinuousClock.now - begin < .seconds(6))
        #expect(offered == [id(1), id(2)] && library.stored == [id(1)] && library.revision == 0)
    }

    @Test func aBuildWithoutAddressStaysOffline() async {
        let library = PictureLibrary(base: nil, files: files)
        await library.update(.init())
        #expect(!library.isUsed && !FileManager.default.fileExists(atPath: files.folder.path))
    }
    /// What the UI tests play with.
    @Test func samplePicturesAreUsable() {
        SampleLibrary.make(in: files)
        let library = PictureLibrary(base: nil, files: files)
        #expect(offered.count == 12 && library.stored == offered)
        #expect(Set(Catalog.shared.pictures.map(\.category)) == Set(PictureCategory.known))
    }
}
