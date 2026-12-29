import SpriteKit

enum Confetti {
    static func make(width: CGFloat, top: CGFloat) -> SKNode {
        let node = SKNode()
        node.zPosition = 20_000
        let colors: [UIColor] = [.systemRed, .systemYellow, .systemGreen, .systemBlue, .systemPink, .systemOrange]
        for color in colors {
            let emitter = SKEmitterNode()
            emitter.particleTexture = paper
            emitter.particleColor = color
            emitter.particleColorBlendFactor = 1
            emitter.position = CGPoint(x: 0, y: top + 20)
            emitter.particlePositionRange = CGVector(dx: width, dy: 0)
            emitter.particleBirthRate = 30
            emitter.numParticlesToEmit = 75
            emitter.particleLifetime = 6
            emitter.emissionAngle = -.pi / 2
            emitter.emissionAngleRange = .pi / 4
            emitter.particleSpeed = 190
            emitter.particleSpeedRange = 90
            emitter.yAcceleration = -60
            emitter.particleRotationRange = .pi * 2
            emitter.particleRotationSpeed = 3
            emitter.particleScale = 0.9
            emitter.particleScaleRange = 0.5
            node.addChild(emitter)
        }
        node.run(.sequence([.wait(forDuration: 9), .removeFromParent()]))
        return node
    }

    private static let paper = SKTexture(image: UIGraphicsImageRenderer(size: CGSize(width: 10, height: 6)).image { context in
        UIColor.white.setFill()
        context.fill(CGRect(x: 0, y: 0, width: 10, height: 6))
    })
}
