import JigsawCore
import SpriteKit

/// The table: the frame, loose pieces, and the tray strip along the bottom.
///
/// Scene coordinates are board space with y flipped, so board point (x, y) is at (x, -y).
/// The tray belongs to the camera and is laid out in view points.
final class BoardScene: SKScene {
    static let trayHeight: CGFloat = 112
    private static let trayPieceSize: CGFloat = 60
    private static let traySpacing: CGFloat = 98

    private enum Layer {
        static let frame: CGFloat = 0
        static let ghost: CGFloat = 1
        static let locked: CGFloat = 2
        static let hint: CGFloat = 4
        static let groups: CGFloat = 10
        static let tray: CGFloat = 5_000
        static let lifted: CGFloat = 10_000
    }

    private enum Drag {
        case none
        case table(last: CGPoint)
        case group(id: Int, piece: Int, start: CGPoint, last: CGPoint, moved: Bool)
        case tray(piece: Int?, start: CGPoint, last: CGPoint, scrolling: Bool)
    }

    private unowned let model: BoardModel
    private let cameraNode = SKCameraNode()
    private let frameNode = SKNode()
    private let lockedNode = SKNode()
    private let ghostNode: SKSpriteNode
    private let trayBackground = SKShapeNode()
    private let trayContent = SKNode()
    private var pieceNodes: [PieceNode] = []
    private var groupNodes: [Int: SKNode] = [:]
    private var hintNode: SKNode?
    private var paths: [Int: CGPath] = [:]

    private var drag = Drag.none
    private var dragTouch: UITouch?
    private var trayScroll: CGFloat = 0
    private var trayVelocity: CGFloat = 0
    private var lastScrollTime: TimeInterval = 0
    private var lastUpdate: TimeInterval = 0
    private var fittedZoom: CGFloat = 1
    /// What the last layout was made for.
    private var laidOut: (size: CGSize, insets: UIEdgeInsets)?
    private var pinchCentre = CGPoint.zero

    /// Space the SwiftUI controls cover, in points.
    var insets = UIEdgeInsets.zero { didSet { if oldValue != insets { layout() } } }

    init(model: BoardModel) {
        self.model = model
        ghostNode = SKSpriteNode(texture: SKTexture(cgImage: model.assets.picture))
        super.init(size: CGSize(width: 1024, height: 768))
        scaleMode = .resizeFill
        updateTable()
        build()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used") }

    // MARK: Building

    override func didMove(to view: SKView) {
        view.isMultipleTouchEnabled = true
        addGestures(to: view)
        layout()
    }

    private func build() {
        addChild(cameraNode)
        camera = cameraNode
        buildFrame()
        lockedNode.zPosition = Layer.locked
        addChild(lockedNode)

        trayBackground.zPosition = Layer.tray
        trayBackground.lineWidth = 0
        trayBackground.fillColor = UIColor(white: 0, alpha: 0.42)
        cameraNode.addChild(trayBackground)
        trayContent.zPosition = Layer.tray + 1
        cameraNode.addChild(trayContent)

        pieceNodes = model.assets.pieces.indices.map {
            PieceNode(index: $0, assets: model.assets, home: Self.scenePoint(model.grid.home(of: $0)))
        }
        for piece in model.game.locked { lock(pieceNodes[piece], animated: false) }
        for group in model.game.groups { makeGroupNode(group) }
        restack()
        reloadTray(resetScroll: true)
    }

    private func buildFrame() {
        let rect = CGRect(x: 0, y: -model.grid.height, width: model.grid.width, height: model.grid.height)
        let well = SKShapeNode(rect: rect.insetBy(dx: -6, dy: -6), cornerRadius: 6)
        well.fillColor = UIColor(white: 0, alpha: 0.22)
        well.strokeColor = UIColor(white: 1, alpha: 0.35)
        well.lineWidth = 2
        frameNode.addChild(well)
        frameNode.zPosition = Layer.frame
        addChild(frameNode)

        ghostNode.size = rect.size
        ghostNode.position = CGPoint(x: rect.midX, y: rect.midY)
        ghostNode.zPosition = Layer.ghost
        ghostNode.alpha = 0
        addChild(ghostNode)
        updateGhost()
    }

    func updateGhost() { ghostNode.run(.fadeAlpha(to: model.showsGhost ? 0.28 : 0, duration: 0.2)) }
    func updateTable() { backgroundColor = model.table.uiColor }

    private static func scenePoint(_ p: Point) -> CGPoint { CGPoint(x: p.x, y: -p.y) }
    private static func boardPoint(_ p: CGPoint) -> Point { Point(p.x, -p.y) }

    // MARK: Layout and camera

    override func didChangeSize(_ oldSize: CGSize) {
        super.didChangeSize(oldSize)
        layout()
    }

    private var trayStripHeight: CGFloat { Self.trayHeight + insets.bottom }
    private var zoom: CGFloat { 1 / cameraNode.xScale }

    /// Also fits the picture again, for example after the iPad was turned. Does nothing when the size is still the same.
    func layout() {
        // In the background the size may change for a moment, for the pictures in the app switcher. That must not move anything.
        guard view != nil, size.width > 0, size.height > 0, UIApplication.shared.applicationState != .background else { return }
        guard laidOut?.size != size || laidOut?.insets != insets else { return }
        laidOut = (size, insets)
        let strip = CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: trayStripHeight)
        trayBackground.path = CGPath(rect: strip, transform: nil)
        trayContent.position.y = strip.maxY - Self.trayHeight / 2
        layoutTray(animated: false)

        findFittedZoom()
        fitCamera(animated: false)
        arrangeTable()
    }

    /// The part of the table that the fitted view shows, clear of the tray and the buttons.
    var tableArea: TableArea {
        let free = self.free, zoom = max(0.05, min(free.width / model.grid.width, free.height / model.grid.height))
        let x = free.width / zoom / 2, y = free.height / zoom / 2, centre = Point(model.grid.width / 2, model.grid.height / 2)
        return TableArea(left: centre.x - x, top: centre.y - y, right: centre.x + x, bottom: centre.y + y)
    }

    /// The screen may have been turned: brings pieces back that are no longer in view.
    private func arrangeTable() {
        guard !model.isFinished else { return }
        var held: Int?
        if case .group(let id, _, _, _, _) = drag { held = id }
        model.arrangeTable(held: held)
        placeGroups()
        if let held { groupNodes[held]?.zPosition = Layer.lifted }
    }

    private func placeGroups() {
        for group in model.game.groups { groupNodes[group.id]?.position = Self.scenePoint(group.offset) }
        restack()
    }

    private func findFittedZoom() {
        fittedZoom = max(0.05, min(free.width / model.grid.width, free.height / model.grid.height))
    }

    private var messageHeight: CGFloat = 0
    private var showEnded: (() -> Void)?

    /// At the end: moves the whole picture into the space above the message.
    func makeRoom(forMessage height: CGFloat) {
        guard model.isFinished, height != messageHeight else { return }
        messageHeight = height
        findFittedZoom()
        fitCamera(animated: true)
    }

    /// Height of the row above the tray, with its distance to the tray.
    static let trayButtonsHeight: CGFloat = 58

    /// What the controls leave for the picture, in view points.
    private var free: CGRect {
        if model.isFinished {
            // At the end the picture has the whole screen, less what the message needs.
            let bottom = max(14, insets.bottom)
            return CGRect(x: 14, y: 26, width: max(1, size.width - 28), height: max(1, size.height - 26 - bottom - messageHeight))
        }
        return CGRect(x: insets.left, y: insets.top, width: max(1, size.width - insets.left - insets.right),
                      height: max(1, size.height - insets.top - trayStripHeight - Self.trayButtonsHeight))
    }

    /// Camera position that shows the picture's top left corner at a view point.
    private func cameraPosition(corner: CGPoint, zoom: CGFloat) -> CGPoint {
        CGPoint(x: (size.width / 2 - corner.x) / zoom, y: (corner.y - size.height / 2) / zoom)
    }

    func fitCamera(animated: Bool) {
        let corner = CGPoint(x: free.midX - model.grid.width * fittedZoom / 2, y: free.midY - model.grid.height * fittedZoom / 2)
        let centre = cameraPosition(corner: corner, zoom: fittedZoom)
        if animated, !model.reduceMotion {
            let move = SKAction.group([.move(to: centre, duration: 0.35), .scale(to: 1 / fittedZoom, duration: 0.35)])
            move.timingMode = .easeInEaseOut
            cameraNode.run(move)
        } else {
            cameraNode.position = centre
            cameraNode.setScale(1 / fittedZoom)
        }
    }

    private func setZoom(_ newZoom: CGFloat, keeping viewPoint: CGPoint) {
        let before = convertPoint(fromView: viewPoint)
        let closest = 170 / min(model.grid.cellWidth, model.grid.cellHeight)
        cameraNode.setScale(1 / min(max(newZoom, fittedZoom), max(closest, fittedZoom)))
        let after = convertPoint(fromView: viewPoint)
        cameraNode.position.x += before.x - after.x
        cameraNode.position.y += before.y - after.y
        clampCamera()
    }

    private func panCamera(byView delta: CGPoint) {
        cameraNode.position.x -= delta.x / zoom
        cameraNode.position.y += delta.y / zoom
        clampCamera()
    }

    /// The picture stays in view: entirely when it fits, otherwise it fills the space but for a little slack at its edges.
    private func clampCamera() {
        func limited(_ start: CGFloat, _ length: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
            let extra = length - (high - low)
            guard extra > 0 else { return min(max(start, low), high - length) }
            let slack = min((high - low) / 4, extra)
            return min(max(start, high - length - slack), low + slack)
        }
        let corner = CGPoint(x: size.width / 2 - cameraNode.position.x * zoom, y: size.height / 2 + cameraNode.position.y * zoom)
        cameraNode.position = cameraPosition(corner: CGPoint(
            x: limited(corner.x, model.grid.width * zoom, free.minX, free.maxX),
            y: limited(corner.y, model.grid.height * zoom, free.minY, free.maxY)), zoom: zoom)
    }

    // MARK: Groups

    @discardableResult
    private func makeGroupNode(_ group: PieceGroup) -> SKNode {
        let node = SKNode()
        node.position = Self.scenePoint(group.offset)
        node.zRotation = -CGFloat(group.quarterTurns) * .pi / 2
        addChild(node)
        groupNodes[group.id] = node
        for piece in group.pieces { attach(piece, to: node, turns: group.quarterTurns) }
        return node
    }

    private func attach(_ piece: Int, to node: SKNode, turns: Int) {
        let pieceNode = pieceNodes[piece]
        pieceNode.removeAllActions()
        pieceNode.removeFromParent()
        pieceNode.setScale(1)
        pieceNode.zRotation = 0
        pieceNode.zPosition = 0
        pieceNode.position = pieceNode.home
        pieceNode.isHidden = false
        pieceNode.showShadow(true, turns: turns)
        node.addChild(pieceNode)
    }

    private func restack() {
        for (i, group) in model.game.groups.enumerated() {
            groupNodes[group.id]?.zPosition = Layer.groups + CGFloat(i) * 2
        }
    }

    private func lock(_ node: PieceNode, animated: Bool) {
        node.removeAllActions()
        node.removeFromParent()
        node.setScale(1)
        node.zRotation = 0
        node.position = node.home
        node.zPosition = 0
        node.isHidden = false
        node.showShadow(false, turns: 0)
        lockedNode.addChild(node)
        if animated { node.flash() }
    }

    /// Finds the topmost group under a scene point, forgiving near misses on small pieces.
    private func hit(_ scenePoint: CGPoint) -> (group: Int, piece: Int)? {
        let p = Self.boardPoint(scenePoint)
        let grid = model.grid
        for group in model.game.groups.reversed() {
            let home = (p - group.offset).rotated(quarterTurns: -group.quarterTurns)
            for piece in group.pieces {
                let centre = grid.home(of: piece)
                let local = CGPoint(x: home.x - centre.x, y: home.y - centre.y)
                guard abs(local.x) < grid.cellWidth, abs(local.y) < grid.cellHeight else { continue }
                if path(for: piece).contains(local) { return (group.id, piece) }
            }
        }
        let reach = 22 / zoom
        var best: (group: Int, piece: Int, distance: Double)?
        for group in model.game.groups {
            for piece in group.pieces {
                let distance = (group.position(ofHome: grid.home(of: piece)) - p).length
                if distance < min(reach, best?.distance ?? .infinity) { best = (group.id, piece, distance) }
            }
        }
        return best.map { ($0.group, $0.piece) }
    }

    private func path(for piece: Int) -> CGPath {
        if let known = paths[piece] { return known }
        let path = model.assets.cut.path(for: piece)
        paths[piece] = path
        return path
    }

    private func apply(_ result: DropResult) {
        for id in result.removedGroups {
            guard let node = groupNodes.removeValue(forKey: id) else { continue }
            if let kept = result.group, let target = groupNodes[kept], let group = model.game.group(kept) {
                for case let piece as PieceNode in node.children { attach(piece.index, to: target, turns: group.quarterTurns) }
            }
            node.removeFromParent()
        }
        for piece in result.locked { lock(pieceNodes[piece], animated: true) }
        if let id = result.group, let node = groupNodes[id] {
            if result.joined { for case let piece as PieceNode in node.children { piece.flash() } }
        }
        placeGroups()
        clearHint(for: result)
    }

    private func rotate(group id: Int, piece: Int) {
        guard model.game.rotates, let before = model.game.group(id), let node = groupNodes[id] else { return }
        let pivot = before.position(ofHome: model.grid.home(of: piece))
        model.rotate(group: id, around: pivot)
        guard let after = model.game.group(id) else { return }

        let finish = { [weak self] in
            guard let self, let current = model.game.group(id), let node = groupNodes[id] else { return }
            node.zRotation = -CGFloat(current.quarterTurns) * .pi / 2
            node.position = Self.scenePoint(current.offset)
            for case let piece as PieceNode in node.children { piece.showShadow(true, turns: current.quarterTurns) }
        }
        finish()
        if !model.reduceMotion {
            // Start from the old angle and swing around the touched piece.
            let centre = Self.scenePoint(pivot)
            let end = Self.scenePoint(after.offset)
            let arm = CGPoint(x: end.x - centre.x, y: end.y - centre.y)
            let endAngle = node.zRotation
            node.run(.customAction(withDuration: 0.16) { node, elapsed in
                let rest = CGFloat.pi / 2 * (1 - min(1, elapsed / 0.16))
                node.zRotation = endAngle + rest
                node.position = CGPoint(
                    x: centre.x + arm.x * cos(rest) - arm.y * sin(rest),
                    y: centre.y + arm.x * sin(rest) + arm.y * cos(rest))
            }, withKey: "turn")
        }
        let result = model.drop(group: id)
        if result.snapped {
            node.removeAction(forKey: "turn")
            finish()
            apply(result)
        } else {
            // Turning may have brought it out of view, and then it was moved.
            if model.game.group(id)?.offset != after.offset {
                node.removeAction(forKey: "turn")
                finish()
            }
            restack()
        }
    }

    // MARK: Tray

    func reloadTray(resetScroll: Bool) {
        trayContent.removeAllChildren()
        if resetScroll { trayScroll = 0; trayVelocity = 0 }
        for entry in model.visibleTray {
            let node = pieceNodes[entry.piece]
            node.removeAllActions()
            node.removeFromParent()
            node.setScale(trayScale)
            node.zRotation = -CGFloat(entry.quarterTurns) * .pi / 2
            node.zPosition = 0
            node.showShadow(false, turns: 0)
            trayContent.addChild(node)
        }
        layoutTray(animated: false)
    }

    private var trayScale: CGFloat { Self.trayPieceSize / max(model.grid.cellWidth, model.grid.cellHeight) }
    private var trayMaxScroll: CGFloat {
        max(0, CGFloat(model.visibleTray.count) * Self.traySpacing + 24 - size.width)
    }

    private func trayX(_ index: Int) -> CGFloat {
        -size.width / 2 + 12 + (CGFloat(index) + 0.5) * Self.traySpacing - trayScroll
    }

    private func layoutTray(animated: Bool) {
        trayScroll = min(max(trayScroll, 0), trayMaxScroll)
        for (i, entry) in model.visibleTray.enumerated() {
            let node = pieceNodes[entry.piece]
            let target = CGPoint(x: trayX(i), y: 0)
            node.isHidden = abs(target.x) > size.width / 2 + Self.traySpacing
            if animated, !model.reduceMotion, !node.isHidden {
                node.run(.move(to: target, duration: 0.2), withKey: "tray")
            } else {
                node.removeAction(forKey: "tray")
                node.position = target
            }
        }
    }

    private func isInTray(_ viewPoint: CGPoint) -> Bool { viewPoint.y > size.height - trayStripHeight }

    private func trayIndex(at viewPoint: CGPoint) -> Int {
        Int(((viewPoint.x + trayScroll - 12) / Self.traySpacing).rounded(.down))
    }

    private func scrollTray(by dx: CGFloat) {
        trayScroll -= dx
        layoutTray(animated: false)
    }

    // MARK: Touches

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if model.isFinished { endShow() }
        guard dragTouch == nil, !model.isFinished, let touch = touches.first, let view else { return }
        dragTouch = touch
        trayVelocity = 0
        let point = touch.location(in: view)
        if isInTray(point) {
            let index = trayIndex(at: point)
            let tray = model.visibleTray
            drag = .tray(piece: tray.indices.contains(index) ? tray[index].piece : nil, start: point, last: point, scrolling: false)
        } else if let hit = hit(convertPoint(fromView: point)) {
            drag = .group(id: hit.group, piece: hit.piece, start: point, last: point, moved: false)
            lift(hit.group)
        } else {
            drag = .table(last: point)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = dragTouch, touches.contains(touch), let view else { return }
        let point = touch.location(in: view)
        switch drag {
        case .none:
            break
        case .table(let last):
            panCamera(byView: CGPoint(x: point.x - last.x, y: point.y - last.y))
            drag = .table(last: point)
        case .group(let id, let piece, let start, let last, var moved):
            if !moved, hypot(point.x - start.x, point.y - start.y) < 6 { return }
            moved = true
            move(group: id, byView: CGPoint(x: point.x - last.x, y: point.y - last.y))
            drag = .group(id: id, piece: piece, start: start, last: point, moved: moved)
        case .tray(let piece, let start, let last, var scrolling):
            let dx = point.x - start.x, dy = point.y - start.y
            if !scrolling {
                guard hypot(dx, dy) > 8 else { return }
                if let piece, -dy > abs(dx) * 0.7 {
                    pull(piece, to: point)
                    return
                }
                scrolling = abs(dx) > 8 || piece == nil
                if !scrolling { return }
            }
            // A finger that leaves the tray upwards takes the piece along, however far to the side it went.
            if let piece, point.y < size.height - trayStripHeight {
                trayVelocity = 0
                pull(piece, to: point)
                return
            }
            let step = point.x - last.x
            let elapsed = max(touch.timestamp - lastScrollTime, 1.0 / 240)
            trayVelocity = trayVelocity * 0.6 + CGFloat(Double(step) / elapsed) * 0.4
            lastScrollTime = touch.timestamp
            scrollTray(by: step)
            drag = .tray(piece: piece, start: start, last: point, scrolling: true)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = dragTouch, touches.contains(touch), let view else { return }
        let point = touch.location(in: view)
        let finished = drag
        endDrag()
        switch finished {
        case .none, .table:
            break
        case .group(let id, let piece, _, _, let moved):
            unlift(id)
            if !moved { rotate(group: id, piece: piece) } else { release(id, at: point) }
        case .tray(let piece, _, _, let scrolling):
            if scrolling {
                if touch.timestamp - lastScrollTime > 0.08 { trayVelocity = 0 }
            } else if let piece, model.game.rotates {
                model.rotateInTray(piece)
                let turn = SKAction.rotate(byAngle: -.pi / 2, duration: model.reduceMotion ? 0 : 0.16)
                pieceNodes[piece].run(turn)
            }
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = dragTouch, touches.contains(touch) else { return }
        let cancelled = drag
        endDrag()
        if case .group(let id, _, _, _, _) = cancelled {
            unlift(id)
            apply(model.drop(group: id))
        }
    }

    private func endDrag() {
        drag = .none
        dragTouch = nil
    }

    private func lift(_ id: Int) {
        model.lift(group: id)
        restack()
        guard let node = groupNodes[id] else { return }
        node.removeAllActions()
        node.zPosition = Layer.lifted
        for case let piece as PieceNode in node.children { piece.setLifted(true) }
    }

    private func unlift(_ id: Int) {
        guard let node = groupNodes[id] else { return }
        for case let piece as PieceNode in node.children { piece.setLifted(false) }
        restack()
    }

    private func move(group id: Int, byView delta: CGPoint) {
        model.move(group: id, by: Point(delta.x / zoom, delta.y / zoom))
        if let group = model.game.group(id) { groupNodes[id]?.position = Self.scenePoint(group.offset) }
    }

    /// Turns a tray piece into a loose one held by the finger.
    private func pull(_ piece: Int, to viewPoint: CGPoint) {
        let position = Self.boardPoint(convertPoint(fromView: viewPoint))
        guard let id = model.take(piece, to: position), let group = model.game.group(id) else { return }
        makeGroupNode(group)
        lift(id)
        layoutTray(animated: true)
        if !model.reduceMotion {
            let node = pieceNodes[piece]
            node.setScale(trayScale / zoom)
            node.run(.scale(to: 1, duration: 0.14))
        }
        drag = .group(id: id, piece: piece, start: viewPoint, last: viewPoint, moved: true)
    }

    private func release(_ id: Int, at viewPoint: CGPoint) {
        if isInTray(viewPoint) {
            if model.returnToTray(group: id, beforeVisible: max(0, trayIndex(at: viewPoint))) {
                let node = groupNodes.removeValue(forKey: id)
                node?.children.forEach { $0.removeFromParent() }
                node?.removeFromParent()
                reloadTray(resetScroll: false)
                restack()
                return
            }
        }
        apply(model.drop(group: id))
    }

    // MARK: Pinch and trackpad

    private func addGestures(to view: SKView) {
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched))
        pinch.cancelsTouchesInView = false
        view.addGestureRecognizer(pinch)

        let scroll = UIPanGestureRecognizer(target: self, action: #selector(scrolled))
        scroll.allowedScrollTypesMask = .all
        scroll.allowedTouchTypes = []
        view.addGestureRecognizer(scroll)
    }

    @objc private func pinched(_ pinch: UIPinchGestureRecognizer) {
        guard let view else { return }
        // A piece in hand wins over the second finger.
        if case .group(_, _, _, _, true) = drag { return }
        let centre = pinch.location(in: view)
        switch pinch.state {
        case .began:
            if case .group(let id, _, _, _, _) = drag { unlift(id) }
            drag = .none
            pinchCentre = centre
        case .changed:
            // Lifting one finger moves the centre; ignore that jump.
            if pinch.numberOfTouches >= 2 || pinch.numberOfTouches == 0 {
                panCamera(byView: CGPoint(x: centre.x - pinchCentre.x, y: centre.y - pinchCentre.y))
                setZoom(zoom * pinch.scale, keeping: centre)
            }
            pinchCentre = centre
            pinch.scale = 1
        default:
            break
        }
    }

    @objc private func scrolled(_ pan: UIPanGestureRecognizer) {
        guard let view else { return }
        let delta = pan.translation(in: view)
        pan.setTranslation(.zero, in: view)
        if isInTray(pan.location(in: view)) {
            scrollTray(by: abs(delta.x) > abs(delta.y) ? delta.x : delta.y)
        } else {
            panCamera(byView: delta)
        }
    }

    override func update(_ currentTime: TimeInterval) {
        let step = min(currentTime - lastUpdate, 1.0 / 20)
        lastUpdate = currentTime
        guard dragTouch == nil, abs(trayVelocity) > 8 else { return }
        scrollTray(by: trayVelocity * step)
        trayVelocity *= pow(0.04, step)
        if trayScroll <= 0 || trayScroll >= trayMaxScroll { trayVelocity = 0 }
    }

    // MARK: Hints

    func show(_ hint: Hint) {
        hintNode?.removeFromParent()
        var flip = CGAffineTransform(scaleX: 1, y: -1)
        guard let path = path(for: hint.piece).copy(using: &flip) else { return }
        let outline = SKShapeNode(path: path)
        outline.position = Self.scenePoint(hint.home)
        outline.zPosition = Layer.hint
        outline.fillColor = UIColor.systemYellow.withAlphaComponent(0.35)
        outline.strokeColor = .systemYellow
        outline.lineWidth = 3 / zoom
        outline.name = String(hint.piece)
        addChild(outline)
        hintNode = outline
        fitCamera(animated: true)

        let blink = SKAction.sequence([.fadeAlpha(to: 0.35, duration: 0.5), .fadeAlpha(to: 1, duration: 0.5)])
        outline.run(.sequence([model.reduceMotion ? .wait(forDuration: 10) : .repeat(blink, count: 10), .removeFromParent()]))

        if let index = model.visibleTray.firstIndex(where: { $0.piece == hint.piece }) {
            trayScroll = (CGFloat(index) + 0.5) * Self.traySpacing + 12 - size.width / 2
            layoutTray(animated: false)
        }
        pieceNodes[hint.piece].pulse()
    }

    private func clearHint(for result: DropResult) {
        guard let name = hintNode?.name, let piece = Int(name), result.locked.contains(piece) else { return }
        hintNode?.removeFromParent()
        hintNode = nil
    }

    private var placing: (piece: Int, from: CGPoint)?

    func willPlace(_ piece: Int) {
        let node = pieceNodes[piece]
        placing = node.parent.map { (piece, convert(node.position, from: $0)) }
    }

    func didPlace(_ result: DropResult) {
        apply(result)
        reloadTray(resetScroll: false)
        guard let placing, !model.reduceMotion else { return }
        let node = pieceNodes[placing.piece]
        node.position = placing.from
        node.zPosition = Layer.lifted
        let glide = SKAction.move(to: node.home, duration: 0.35)
        glide.timingMode = .easeOut
        node.run(.sequence([glide, .run { node.zPosition = 0 }]))
    }

    // MARK: Finish

    func celebrate(completion: @escaping () -> Void) {
        hintNode?.removeFromParent()
        let whole = model.game.locked.count == model.grid.pieceCount
        if !whole, let node = groupNodes.values.first {
            var delay = 0.0
            if !model.reduceMotion {
                delay = 0.5
                node.run(.group([.move(to: .zero, duration: delay), .rotate(toAngle: 0, duration: delay, shortestUnitArc: true)]))
            }
            run(.sequence([.wait(forDuration: delay), .run { [weak self] in
                guard let self else { return }
                model.settleFinishedPicture()
                node.children.compactMap { $0 as? PieceNode }.forEach { self.lock($0, animated: false) }
                node.removeFromParent()
                groupNodes.removeAll()
            }]))
        }
        findFittedZoom()
        fitCamera(animated: true)
        trayBackground.run(.fadeOut(withDuration: 0.4))
        trayContent.run(.fadeOut(withDuration: 0.4))
        ghostNode.removeAllActions()

        // The cut lines melt away and leave the plain picture.
        ghostNode.zPosition = Layer.hint
        ghostNode.run(.sequence([.wait(forDuration: 0.9), .fadeAlpha(to: 1, duration: 0.8)]))
        if !model.reduceMotion {
            for node in pieceNodes where node.parent != nil {
                let wave = Double(node.home.x - node.home.y) / (model.grid.width + model.grid.height)
                node.run(.sequence([.wait(forDuration: 0.2 + wave * 0.7), .run { node.flash() }]))
            }
            cameraNode.addChild(model.celebration.make(size: size))
        }
        // The finished puzzle and the show are alone on the screen for a while, unless a tap goes on.
        run(.sequence([.wait(forDuration: 0.8), .run { [weak self] in self?.showEnded = completion }]))
        run(.sequence([.wait(forDuration: model.reduceMotion ? 1.2 : 5.0), .run { [weak self] in self?.endShow() }]))
    }

    private func endShow() {
        let ended = showEnded
        showEnded = nil
        ended?()
    }
}
