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
    /// Bestätigte Teile mit gefundener Lage (JSON von [GridCalibration.Observation]); daraus wird
    /// der Versatz zwischen Motiv und Puzzle gelernt.
    var calibrationData: Data = Data()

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
        observations = observations.filter { !($0.row == row && $0.col == col) }
    }

    var observations: [GridCalibration.Observation] {
        get { (try? JSONDecoder().decode([GridCalibration.Observation].self, from: calibrationData)) ?? [] }
        set { calibrationData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }

    var calibration: GridCalibration { GridCalibration(observations: observations) }

    /// Teil als gelegt markieren und seine gefundene Lage zum Lernen des Versatzes merken.
    func confirm(_ c: Candidate) {
        markPlaced(row: c.row, col: c.col)
        var o = observations.filter { !($0.row == c.row && $0.col == c.col) }
        o.append(GridCalibration.Observation(foundRow: c.foundRow, foundCol: c.foundCol, row: c.row, col: c.col))
        observations = o
    }

    /// Gelegte Teile und gelernten Versatz zurücksetzen (z. B. nach neuem Motiv oder Raster).
    func resetPlaced() {
        placedCells = []
        calibrationData = Data()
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
