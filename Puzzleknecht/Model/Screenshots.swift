#if DEBUG
import Foundation
import PuzzleknechtCore
import SwiftData

/// Nur für die Bildschirmfotos im App Store (tools/appstore/screenshots.sh), nicht in der ausgelieferten App.
/// Startargumente:
///   -pkScreenshots YES        Daten nur im Speicher, Beispielpuzzles mit Fortschritt anlegen
///   -pkScene list|detail|result
///   -pkPiece 1|2|3            Beispielteil für die Szene „result“
/// Zwei weitere Motive (scream.jpg, shipwreck.jpg) legt das Skript in den Dokumente-Ordner der App.
enum Screenshots {
    private static let args = ProcessInfo.processInfo.arguments

    static var active: Bool { args.contains("-pkScreenshots") }
    static var scene: String { value("-pkScene") ?? "list" }
    static var piece: Int { Int(value("-pkPiece") ?? "") ?? 1 }

    private static func value(_ key: String) -> String? {
        guard let i = args.firstIndex(of: key), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    /// Legt die Puzzles an und liefert das Beispielpuzzle.
    @MainActor
    static func seed(_ context: ModelContext) -> Puzzle? {
        if let existing = try? context.fetch(FetchDescriptor<Puzzle>()), !existing.isEmpty {
            return existing.first { $0.isSample }
        }
        let now = Date()
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        func add(_ name: String, file: String, pieces: Int, grid: PuzzleGrid, age: Double,
                 placed: (Int, Int) -> Bool) {
            guard let data = try? Data(contentsOf: docs.appendingPathComponent(file)) else { return }
            let p = Puzzle(name: name, pieceCount: pieces, grid: grid, posterData: data)
            p.placedCells = (0..<grid.count).filter { placed($0 / grid.cols, $0 % grid.cols) }
            p.lastUsed = now.addingTimeInterval(-age)
            context.insert(p)
        }
        add(String(localized: "Der Schrei"), file: "scream.jpg", pieces: 500,
            grid: PuzzleGrid(rows: 25, cols: 20), age: 86_400) { r, c in
            r == 0 || r == 24 || c == 0 || c == 19 || (r < 6 && c < 12)
        }
        add(String(localized: "Das Wrack der Minotaurus"), file: "shipwreck.jpg", pieces: 1000,
            grid: PuzzleGrid(rows: 25, cols: 40), age: 7 * 86_400) { r, c in
            r == 0 || (c == 0 && r < 12)
        }

        guard let sample = SamplePuzzle.create(in: context) else { return nil }
        sample.name = String(localized: "Turmbau zu Babel")
        sample.lastUsed = now
        // Rand, die Stadt links und der Himmel rechts oben gelegt, die drei Beispielteile noch frei (etwa 40 %)
        let g = sample.grid
        let free: Set<Int> = [g.index(row: 3, col: 11), g.index(row: 12, col: 17), g.index(row: 11, col: 3)]
        sample.placedCells = (0..<g.count).filter { i in
            let r = i / g.cols, c = i % g.cols
            let border = r == 0 || r == g.rows - 1 || c == 0 || c == g.cols - 1
            let town = r >= 5 && r <= 10 && c <= 5
            let sky = r <= 4 && c >= 14
            return (border || town || sky) && !free.contains(i)
        }
        return sample
    }
}
#endif
