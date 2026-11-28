import SwiftData
import SwiftUI

@main
struct PuzzleknechtApp: App {
    var body: some Scene {
        WindowGroup {
            PuzzleListView()
        }
        .modelContainer(for: Puzzle.self)
    }
}
