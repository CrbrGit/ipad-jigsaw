import JigsawCore
import SwiftUI

/// Opens puzzles from anywhere in the app.
@Observable
final class Navigator {
    var setup: PictureRef?
    var playing: PlayRequest?
}

struct PictureRef: Identifiable, Hashable {
    let id: String
    var daily = false
}

struct PlayRequest: Identifiable {
    let id = UUID()
    let game: Game
}

struct RootView: View {
    @State private var navigator = Navigator()

    var body: some View {
        TabView {
            Tab("Puzzles", systemImage: "puzzlepiece") { PuzzlesView() }
            Tab("My Photos", systemImage: "photo.on.rectangle") { MyPhotosView() }
            Tab("Finished", systemImage: "trophy") { FinishedView() }
            Tab("Settings", systemImage: "gearshape") { SettingsView() }
        }
        .tabViewStyle(.sidebarAdaptable)
        .environment(navigator)
        .sheet(item: $navigator.setup) { SetupView(picture: $0).environment(navigator) }
        .fullScreenCover(item: $navigator.playing) { BoardLoader(game: $0.game) }
    }
}
