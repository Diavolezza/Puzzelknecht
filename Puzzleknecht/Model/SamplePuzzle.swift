import Foundation
import PuzzleknechtCore
import SwiftData

/// Beispielpuzzle zum Ausprobieren ohne eigenes Puzzle: Pieter Bruegel d. Ä., „Turmbau zu Babel“ (1563, gemeinfrei),
/// 300 Teile, dazu drei Teilfotos. Die Teilfotos sind aus dem Motiv gezeichnet (tools/sample/make_sample.py).
enum SamplePuzzle {
    static let pieceCount = 300
    static let grid = PuzzleGrid(rows: 15, cols: 20)
    static let pieces = [1, 2, 3]

    static var name: String { String(localized: "Turmbau zu Babel (Beispiel)") }

    static func posterData() -> Data? { resource("sample-poster") }

    static func pieceData(_ number: Int) -> Data? { resource("sample-piece-\(number)") }

    private static func resource(_ name: String) -> Data? {
        Bundle.main.url(forResource: name, withExtension: "jpg").flatMap { try? Data(contentsOf: $0) }
    }

    /// Bringt ein schon angelegtes Beispielpuzzle auf das Motiv dieser Version (früher „Sternennacht“),
    /// damit Motiv und Beispielteile zusammenpassen. Gelegte Teile und Versatz gehören dann zum neuen Motiv.
    @MainActor
    static func refreshExisting(in context: ModelContext) {
        guard let data = posterData(),
              let samples = try? context.fetch(FetchDescriptor<Puzzle>(predicate: #Predicate<Puzzle> { $0.isSample == true }))
        else { return }
        for p in samples where p.posterData != data {
            p.posterData = data
            p.name = name
            p.pieceCount = pieceCount
            p.rows = grid.rows
            p.cols = grid.cols
            p.placedCells = []
            p.observations = knownOffset
        }
    }

    /// Die Teilfotos stammen aus genau diesem Motiv: Es gibt keinen Versatz zwischen Motiv und Puzzle.
    /// So zeigt schon das erste Beispielteil keinen Hinweis auf einen noch unbekannten Versatz.
    static var knownOffset: [GridCalibration.Observation] {
        [(2, 3), (4, 7), (11, 15), (13, 18)].map {
            GridCalibration.Observation(foundRow: Double($0.0), foundCol: Double($0.1), row: $0.0, col: $0.1, weight: 2)
        }
    }

    /// Legt das Beispielpuzzle an (oder liefert das schon vorhandene).
    @MainActor
    @discardableResult
    static func create(in context: ModelContext) -> Puzzle? {
        let existing = (try? context.fetch(FetchDescriptor<Puzzle>(predicate: #Predicate<Puzzle> { $0.isSample == true }))) ?? []
        if let p = existing.first {
            p.lastUsed = Date()
            return p
        }
        guard let data = posterData() else { return nil }
        let p = Puzzle(name: name, pieceCount: pieceCount, grid: grid, posterData: data)
        p.isSample = true
        p.observations = knownOffset
        context.insert(p)
        return p
    }
}
