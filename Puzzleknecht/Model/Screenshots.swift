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
        sample.name = String(localized: "Sternennacht")
        sample.lastUsed = now
        // Rand und zwei Flächen gelegt, die drei Beispielteile noch frei (etwa 45 %)
        let g = sample.grid
        let free: Set<Int> = [g.index(row: 4, col: 10), g.index(row: 2, col: 17), g.index(row: 14, col: 5)]
        sample.placedCells = (0..<g.count).filter { i in
            let r = i / g.cols, c = i % g.cols
            let border = r == 0 || r == g.rows - 1 || c == 0 || c == g.cols - 1
            let sky = r <= 5 && c <= 8
            let town = r >= 9 && c >= 13
            return (border || sky || town) && !free.contains(i)
        }
        // Versatz schon gelernt, wie nach ein paar bestätigten Teilen (sonst erscheint der Hinweis dazu)
        sample.observations = [(2, 3), (4, 7), (11, 15), (13, 18)].map {
            GridCalibration.Observation(foundRow: Double($0.0), foundCol: Double($0.1), row: $0.0, col: $0.1, weight: 2)
        }
        return sample
    }
}
#endif
