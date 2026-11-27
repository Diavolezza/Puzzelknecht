import SwiftData
import SwiftUI

@main
struct PuzzelknechtApp: App {
    var body: some Scene {
        WindowGroup {
            PuzzleListView()
        }
        .modelContainer(for: Puzzle.self)
    }
}
