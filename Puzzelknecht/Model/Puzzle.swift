import Foundation
import PuzzelknechtCore
import SwiftData

/// Ein Puzzle: Motiv (entzerrt), Raster und die schon gelegten Teile.
@Model
final class Puzzle {
    var id: UUID = UUID()
    var name: String = ""
    var createdAt: Date = Date()
    var lastUsed: Date = Date()
    var pieceCount: Int = 1000
    var rows: Int = 27
    var cols: Int = 38
    /// Entzerrtes Motiv als JPEG
    @Attribute(.externalStorage) var posterData: Data = Data()
    /// Gelegte Zellen (PuzzleGrid.index)
    var placedCells: [Int] = []

    init(name: String, pieceCount: Int, grid: PuzzleGrid, posterData: Data) {
        self.name = name
        self.pieceCount = pieceCount
        self.rows = grid.rows
        self.cols = grid.cols
        self.posterData = posterData
    }

    var grid: PuzzleGrid { PuzzleGrid(rows: rows, cols: cols) }
    var placed: Set<Int> { Set(placedCells) }

    func isPlaced(row: Int, col: Int) -> Bool { placedCells.contains(grid.index(row: row, col: col)) }

    func markPlaced(row: Int, col: Int) {
        let i = grid.index(row: row, col: col)
        if !placedCells.contains(i) { placedCells.append(i) }
        lastUsed = Date()
    }

    func unmarkPlaced(row: Int, col: Int) {
        placedCells.removeAll { $0 == grid.index(row: row, col: col) }
    }
}

/// Wie viel die App nach dem Fotografieren eines Teils zuerst verrät.
enum HintMode: String, CaseIterable, Identifiable {
    /// erst den groben Bereich (ein Neuntel des Motivs), auf Tippen die genaue Stelle
    case stepwise
    /// sofort die genaue Stelle
    case exact
    var id: String { rawValue }
}
