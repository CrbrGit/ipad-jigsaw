import SwiftUI

/// A picture decoded at list size.
struct Thumbnail: View {
    let id: String
    var pixels = 700
    @State private var image: CGImage?

    var body: some View {
        Color.secondary.opacity(0.15)
            .overlay {
                if let image = image ?? Thumbnails.shared.cachedSmall(id, pixels: pixels) {
                    Image(decorative: image, scale: 1).resizable().scaledToFill().transition(.opacity)
                }
            }
            .clipped()
            .task(id: id) {
                let loaded = await Thumbnails.shared.small(id, pixels: pixels)
                withAnimation(.easeOut(duration: 0.2)) { image = loaded }
            }
    }
}

struct PictureCard: View {
    let id: String
    let title: String
    var progress: Double?
    var isFinished = false
    /// Not on this iPad yet.
    var isAway = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Thumbnail(id: id)
                    .aspectRatio(4 / 3, contentMode: .fit)
                    .clipShape(.rect(cornerRadius: 16))
                    .overlay(alignment: .topTrailing) {
                        if isFinished {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title2)
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, .green)
                                .padding(10)
                        } else if isAway {
                            Image(systemName: "icloud.and.arrow.down")
                                .font(.subheadline.bold()).foregroundStyle(.white)
                                .padding(7).background(.black.opacity(0.5), in: .circle)
                                .padding(10)
                        }
                    }
                    .overlay(alignment: .bottom) {
                        if let progress {
                            ProgressView(value: progress)
                                .tint(.white)
                                .padding(12)
                                .background(.black.opacity(0.45))
                                .clipShape(.rect(bottomLeadingRadius: 16, bottomTrailingRadius: 16))
                        }
                    }
                Text(title).font(.subheadline.weight(.medium)).lineLimit(1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .hoverEffect(.lift)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(value)
        .accessibilityAddTraits(.isButton)
    }

    private var value: Text {
        if let progress { return Text("In progress, \(progress.formatted(.percent.precision(.fractionLength(0))))") }
        if isFinished { return Text("Finished") }
        return isAway ? Text("Loads when opened") : Text(verbatim: "")
    }
}

enum PictureTitle {
    static func of(_ id: String) -> String {
        if PictureFiles.isImported(id) { return String(localized: "My photo") }
        return Catalog.shared.picture(id)?.localizedTitle ?? String(localized: "Picture")
    }
}

/// Pictures opened lately, latest first. They stay on the device for a while.
enum RecentPictures {
    static var ids: [String] { UserDefaults.standard.stringArray(forKey: SettingKey.recent) ?? [] }
    static func add(_ id: String) {
        UserDefaults.standard.set(Array(([id] + ids.filter { $0 != id }).prefix(30)), forKey: SettingKey.recent)
    }
}

let pictureColumns = [GridItem(.adaptive(minimum: 210, maximum: 320), spacing: 20, alignment: .top)]
