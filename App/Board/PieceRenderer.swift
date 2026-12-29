import CoreGraphics
import JigsawCore

/// Draws single pieces with a bevelled edge. Pure Core Graphics, so it can run off the main thread.
nonisolated struct PieceRenderer: Sendable {
    let cut: Cut
    /// The puzzle picture, exactly covering board space.
    let picture: CGImage
    /// Texture pixels per board unit.
    let scale: Double

    /// Space around the cell that holds knobs, as a fraction of the longer cell side.
    static let marginFraction = 0.36

    var margin: Double { max(cut.grid.cellWidth, cut.grid.cellHeight) * Self.marginFraction }

    /// Size of every rendered piece in board units; the cell centre is at the middle.
    var spriteSize: CGSize {
        CGSize(width: cut.grid.cellWidth + 2 * margin, height: cut.grid.cellHeight + 2 * margin)
    }

    func image(for piece: Int) -> CGImage? {
        draw { context, unit in
            let path = cut.path(for: piece)
            let home = cut.grid.home(of: piece)

            context.saveGState()
            context.addPath(path)
            context.clip()
            context.saveGState()
            // The context is y-down here, and CGImage drawing expects y-up.
            context.translateBy(x: -home.x, y: cut.grid.height - home.y)
            context.scaleBy(x: 1, y: -1)
            context.draw(picture, in: CGRect(x: 0, y: 0, width: cut.grid.width, height: cut.grid.height))
            context.restoreGState()

            // Bevel: strokes shifted along the light direction, clipped to the piece.
            for (offset, white, alpha) in [(unit * 1.1, 1.0, 0.42), (-unit * 1.1, 0.0, 0.38)] {
                context.saveGState()
                context.translateBy(x: offset, y: offset)
                context.addPath(path)
                context.setStrokeColor(CGColor(gray: white, alpha: alpha))
                context.setLineWidth(unit * 1.6)
                context.strokePath()
                context.restoreGState()
            }
            context.restoreGState()

            context.addPath(path)
            context.setStrokeColor(CGColor(gray: 0, alpha: 0.35))
            context.setLineWidth(unit * 0.5)
            context.strokePath()
        }
    }

    /// Soft dark silhouette shown under a loose piece.
    func shadow(for piece: Int) -> CGImage? {
        draw(scale: scale / 2) { context, unit in
            context.setShadow(offset: .zero, blur: 5, color: CGColor(gray: 0, alpha: 0.9))
            context.addPath(cut.path(for: piece))
            context.setFillColor(CGColor(gray: 0, alpha: 0.8))
            context.fillPath()
        }
    }

    /// `unit` is a line width that looks the same whatever the number of pieces.
    private func draw(scale: Double? = nil, _ body: (CGContext, _ unit: Double) -> Void) -> CGImage? {
        let scale = scale ?? self.scale
        let size = spriteSize
        let width = Int((size.width * scale).rounded(.up)), height = Int((size.height * scale).rounded(.up))
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.translateBy(x: Double(width) / 2, y: Double(height) / 2)
        context.scaleBy(x: scale, y: -scale)
        body(context, min(cut.grid.cellWidth, cut.grid.cellHeight) * 0.018)
        return context.makeImage()
    }
}

nonisolated extension Cut {
    /// A piece's path in board units relative to its cell centre, y down.
    func path(for piece: Int) -> CGPath {
        let home = grid.home(of: piece)
        let outline = outlines[piece]
        func at(_ p: Point) -> CGPoint { CGPoint(x: p.x - home.x, y: p.y - home.y) }
        let path = CGMutablePath()
        path.move(to: at(outline.start))
        for curve in outline.curves {
            path.addCurve(to: at(curve.end), control1: at(curve.control1), control2: at(curve.control2))
        }
        path.closeSubpath()
        return path
    }
}
