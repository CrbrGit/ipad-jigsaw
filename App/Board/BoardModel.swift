import JigsawCore
import SwiftUI

/// Connects the rules, the SpriteKit scene and the SwiftUI controls around it.
@Observable
final class BoardModel {
    /// Not observed: it changes on every frame of a drag. The controls read the values below instead.
    @ObservationIgnored private(set) var game: Game
    private(set) var elapsedSeconds: Double
    private(set) var progress: Double
    private(set) var trayCounts: [Int]
    let assets: BoardAssets
    @ObservationIgnored private(set) lazy var scene = BoardScene(model: self)

    var selectedTray = 0 { didSet { if oldValue != selectedTray { scene.reloadTray(resetScroll: true) } } }
    var edgesOnly = false { didSet { if oldValue != edgesOnly { scene.reloadTray(resetScroll: true) } } }
    var showsGhost = false { didSet { scene.updateGhost() } }
    var table: TableStyle { didSet { scene.updateTable() } }
    var reduceMotion = false
    private(set) var isFinished = false
    @ObservationIgnored private(set) lazy var celebration = Celebration.next()
    /// Tray buttons, in view coordinates, so pieces can be dropped onto them.
    @ObservationIgnored var trayButtonFrames: [Int: CGRect] = [:]
    /// Set while a single piece that could go into a tray is being dragged.
    var isDraggingSinglePiece = false
    var highlightedTray: Int?

    @ObservationIgnored var onChange: (Game) -> Void = { _ in }
    @ObservationIgnored var onFinish: (Game) -> Void = { _ in }

    init(game: Game, assets: BoardAssets, table: TableStyle) {
        var game = game
        for group in game.groups { game.keepInReach(group: group.id) }
        self.game = game
        elapsedSeconds = game.elapsedSeconds
        progress = game.progress
        trayCounts = game.trays.map(\.count)
        self.assets = assets
        self.table = table
    }

    var grid: PuzzleGrid { game.grid }

    var visibleTray: [TrayPiece] {
        let pieces = game.trays[selectedTray]
        return edgesOnly ? pieces.filter { grid.isEdge($0.piece) } : pieces
    }

    func tick(_ seconds: Double) {
        guard !isFinished else { return }
        game.elapsedSeconds += seconds
        elapsedSeconds = game.elapsedSeconds
    }

    private func refreshControls() {
        let counts = game.trays.map(\.count)
        if trayCounts != counts { trayCounts = counts }
        if progress != game.progress { progress = game.progress }
    }

    private func changed() {
        refreshControls()
        onChange(game)
    }

    // MARK: Called by the scene

    func take(_ piece: Int, to position: Point) -> Int? {
        defer { refreshControls() }
        return game.takeFromTray(piece, to: position)
    }
    func lift(group id: Int) { game.bringToFront(group: id) }
    func move(group id: Int, by delta: Point) { game.move(group: id, by: delta) }

    func rotate(group id: Int, around pivot: Point) { game.rotate(group: id, around: pivot) }

    func rotateInTray(_ piece: Int) {
        game.rotateInTray(piece: piece)
        changed()
    }

    func drop(group id: Int) -> DropResult {
        let result = game.drop(group: id)
        if !result.snapped { game.keepInReach(group: id) }
        afterMove(snapped: result.snapped)
        return result
    }

    /// `beforeVisible` is an index among the pieces currently shown in the tray.
    func returnToTray(group id: Int, tray: Int, beforeVisible: Int?) -> Bool {
        var index: Int?
        if let beforeVisible, tray == selectedTray, visibleTray.indices.contains(beforeVisible) {
            let next = visibleTray[beforeVisible].piece
            index = game.trays[tray].firstIndex { $0.piece == next }
        }
        guard game.returnToTray(group: id, tray: tray, at: index) else { return false }
        changed()
        return true
    }

    private func afterMove(snapped: Bool) {
        changed()
        if snapped, !game.isComplete { Sounds.play(.snap) }
        finishIfComplete()
    }

    /// Also called on opening, in case the app was closed during the celebration.
    func finishIfComplete() {
        guard game.isComplete, !isFinished else { return }
        isFinished = true
        Sounds.play(.finish)
        scene.celebrate { [weak self] in
            guard let self else { return }
            onFinish(game)
        }
    }

    // MARK: Called by the controls

    func shuffleTray() {
        game.shuffleTray(selectedTray, seed: .random(in: .min ... .max))
        scene.reloadTray(resetScroll: true)
        changed()
    }

    func showHint() {
        guard !isFinished, let hint = game.nextHint() else { return }
        game.countHint()
        if let tray = game.trays.firstIndex(where: { $0.contains { $0.piece == hint.piece } }) {
            selectedTray = tray
            if edgesOnly, !grid.isEdge(hint.piece) { edgesOnly = false }
        }
        scene.show(hint)
        changed()
    }

    func placeOnePiece() {
        guard !isFinished, let hint = game.nextHint() else { return }
        game.countHint()
        scene.willPlace(hint.piece)
        let result = game.placeAtHome(hint.piece)
        scene.didPlace(result)
        afterMove(snapped: true)
    }

    /// Moves a picture that was assembled off its frame into place.
    func settleFinishedPicture() {
        if game.locked.count < grid.pieceCount { game.placeAtHome(0) }
    }
}
