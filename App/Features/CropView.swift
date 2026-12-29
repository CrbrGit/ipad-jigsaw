import SwiftUI

enum CropShape: CaseIterable, Identifiable {
    case original, landscape, portrait, square
    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .original: "Original"
        case .landscape: "Landscape"
        case .portrait: "Portrait"
        case .square: "Square"
        }
    }

    /// Very long pictures are limited to 2:1 so pieces stay near square.
    func aspect(for image: CGImage) -> Double {
        switch self {
        case .original: min(max(Double(image.width) / Double(image.height), 0.5), 2)
        case .landscape: 4 / 3
        case .portrait: 3 / 4
        case .square: 1
        }
    }
}

/// Position of the crop frame over a picture. `zoom` 1 means the frame is as large as the picture allows.
nonisolated struct CropState: Equatable {
    var zoom = 1.0
    /// Centre of the visible part, from 0 to 1 in each direction.
    var centre = CGPoint(x: 0.5, y: 0.5)

    /// The visible part in picture pixels, always inside the picture.
    func rect(imageSize: CGSize, aspect: Double) -> CGRect {
        let imageAspect = imageSize.width / imageSize.height
        var size = imageAspect > aspect
            ? CGSize(width: imageSize.height * aspect, height: imageSize.height)
            : CGSize(width: imageSize.width, height: imageSize.width / aspect)
        size.width /= zoom
        size.height /= zoom
        let x = min(max(centre.x * imageSize.width - size.width / 2, 0), imageSize.width - size.width)
        let y = min(max(centre.y * imageSize.height - size.height / 2, 0), imageSize.height - size.height)
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }

    mutating func settle(imageSize: CGSize, aspect: Double) {
        zoom = min(max(zoom, 1), 5)
        let r = rect(imageSize: imageSize, aspect: aspect)
        centre = CGPoint(x: r.midX / imageSize.width, y: r.midY / imageSize.height)
    }
}

struct CropView: View {
    let image: CGImage
    let use: (CGImage) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var shape = CropShape.original
    @State private var crop = CropState()
    @State private var gestureStart: CropState?

    private var imageSize: CGSize { CGSize(width: image.width, height: image.height) }
    private var aspect: Double { shape.aspect(for: image) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                GeometryReader { proxy in
                    let frame = fit(aspect, in: proxy.size)
                    let part = crop.rect(imageSize: imageSize, aspect: aspect)
                    let scale = frame.width / part.width
                    Image(decorative: image, scale: 1).resizable()
                        .frame(width: imageSize.width * scale, height: imageSize.height * scale)
                        .offset(x: -part.minX * scale, y: -part.minY * scale)
                        .frame(width: frame.width, height: frame.height, alignment: .topLeading)
                        .clipShape(.rect(cornerRadius: 8))
                        .contentShape(.rect)
                        .gesture(drag(scale: scale).simultaneously(with: magnify))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityElement()
                        .accessibilityLabel(Text("Picture to crop"))
                        .accessibilityAdjustableAction { direction in
                            crop.zoom *= direction == .increment ? 1.25 : 0.8
                            crop.settle(imageSize: imageSize, aspect: aspect)
                        }
                }
                Picker("Shape", selection: $shape) {
                    ForEach(CropShape.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Text("Drag to move, pinch to zoom.").font(.footnote).foregroundStyle(.secondary)
            }
            .padding(24)
            .navigationTitle("Crop")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Use Picture") {
                        dismiss()
                        if let cropped = image.cropping(to: crop.rect(imageSize: imageSize, aspect: aspect).integral) { use(cropped) }
                    }
                }
            }
            .onChange(of: shape) { withAnimation { crop = CropState() } }
        }
        .interactiveDismissDisabled()
    }

    private func fit(_ aspect: Double, in size: CGSize) -> CGSize {
        size.width / max(size.height, 1) > aspect
            ? CGSize(width: size.height * aspect, height: size.height)
            : CGSize(width: size.width, height: size.width / aspect)
    }

    private func drag(scale: Double) -> some Gesture {
        DragGesture()
            .onChanged { value in
                let start = gestureStart ?? crop
                gestureStart = start
                crop.centre.x = start.centre.x - value.translation.width / (imageSize.width * scale)
                crop.centre.y = start.centre.y - value.translation.height / (imageSize.height * scale)
            }
            .onEnded { _ in endGesture() }
    }

    private var magnify: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let start = gestureStart ?? crop
                gestureStart = start
                crop.zoom = min(max(start.zoom * value.magnification, 1), 5)
            }
            .onEnded { _ in endGesture() }
    }

    private func endGesture() {
        gestureStart = nil
        crop.settle(imageSize: imageSize, aspect: aspect)
    }
}
