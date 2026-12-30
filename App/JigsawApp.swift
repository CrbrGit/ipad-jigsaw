import SwiftData
import SwiftUI

@main
struct JigsawApp: App {
    private let container: ModelContainer

    init() {
        let testing = LaunchOption.uiTesting.isSet
        do {
            container = try Store.makeContainer(inMemory: testing)
        } catch {
            fatalError("Cannot open the local database: \(error)")
        }
        Sounds.prepare()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(container)
    }
}

/// Switches used by the automated tests only.
nonisolated enum LaunchOption: String {
    /// Keeps the database in memory.
    case uiTesting = "-ui-testing"
    /// Opens puzzles with all but three pieces placed.
    case nearlyDone = "-nearly-done"

    var isSet: Bool { ProcessInfo.processInfo.arguments.contains(rawValue) }
}
