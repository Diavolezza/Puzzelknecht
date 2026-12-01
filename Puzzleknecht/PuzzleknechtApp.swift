import SwiftData
import SwiftUI

@main
struct PuzzleknechtApp: App {
    let container: ModelContainer = {
        #if DEBUG
        // Bildschirmfotos für den App Store: eigene Daten im Simulator bleiben unberührt
        if Screenshots.active {
            return try! ModelContainer(for: Puzzle.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        }
        #endif
        return try! ModelContainer(for: Puzzle.self)
    }()

    var body: some Scene {
        WindowGroup {
            PuzzleListView()
        }
        .modelContainer(container)
    }
}
