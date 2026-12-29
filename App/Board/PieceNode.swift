import SpriteKit

/// One piece: its picture, and a shadow that is only shown while it lies loose on the table.
final class PieceNode: SKNode {
    let index: Int
    /// Final position in scene coordinates, also the position inside a group node.
    let home: CGPoint
    private let face: SKSpriteNode
    private let shadow: SKSpriteNode
    private let depth: CGFloat
    private var turns = 0

    init(index: Int, assets: BoardAssets, home: CGPoint) {
        self.index = index
        self.home = home
        let piece = assets.pieces[index]
        face = SKSpriteNode(texture: SKTexture(cgImage: piece.face), size: assets.spriteSize)
        shadow = SKSpriteNode(texture: SKTexture(cgImage: piece.shadow), size: assets.spriteSize)
        depth = min(assets.cut.grid.cellWidth, assets.cut.grid.cellHeight) * 0.035
        super.init()
        shadow.zPosition = 0
        shadow.alpha = 0.6
        shadow.isHidden = true
        face.zPosition = 0.5
        addChild(shadow)
        addChild(face)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used") }

    func showShadow(_ visible: Bool, turns: Int) {
        shadow.isHidden = !visible
        self.turns = turns
        setLifted(false)
    }

    func setLifted(_ lifted: Bool) {
        // Always falls to the lower right on screen, whichever way the piece is turned.
        let d = depth * (lifted ? 2.6 : 1)
        let angle = CGFloat(turns) * .pi / 2
        shadow.position = CGPoint(x: d * cos(angle) + d * sin(angle), y: d * sin(angle) - d * cos(angle))
    }

    func flash() {
        face.removeAction(forKey: "flash")
        face.color = .white
        face.run(.sequence([
            .colorize(withColorBlendFactor: 0.55, duration: 0.07),
            .colorize(withColorBlendFactor: 0, duration: 0.28),
        ]), withKey: "flash")
    }

    func pulse() {
        face.run(.repeat(.sequence([.scale(to: 1.18, duration: 0.35), .scale(to: 1, duration: 0.35)]), count: 5))
    }
}
