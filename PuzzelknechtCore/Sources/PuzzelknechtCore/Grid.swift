import Foundation

/// Raster eines Puzzles: Reihen von oben, Spalten von links, beide ab 0 gezählt.
public struct PuzzleGrid: Equatable, Codable, Hashable {
    public var rows: Int
    public var cols: Int

    public init(rows: Int, cols: Int) {
        precondition(rows > 0 && cols > 0)
        self.rows = rows
        self.cols = cols
    }

    public var count: Int { rows * cols }

    /// Laufende Nummer einer Zelle (für Mengen gelegter Teile).
    public func index(row: Int, col: Int) -> Int { row * cols + col }
    public func cell(at index: Int) -> (row: Int, col: Int) { (index / cols, index % cols) }

    /// Schätzt das Raster aus Teilezahl und Seitenverhältnis (Breite / Höhe) des Motivs.
    /// Teile sind annähernd quadratisch; die Hersteller-Teilezahl ist meist nur ungefähr
    /// (1000 Teile = 38 × 27 = 1026), deshalb zählt das Seitenverhältnis doppelt.
    public static func guess(pieceCount: Int, aspect: Double) -> PuzzleGrid {
        precondition(pieceCount > 0 && aspect > 0)
        var best: (err: Double, rows: Int, cols: Int)?
        for cols in 1...pieceCount {
            let base = max(1, Int((Double(pieceCount) / Double(cols)).rounded()))
            for rows in [base - 1, base, base + 1] where rows >= 1 {
                let err = 2 * abs(log((Double(cols) / Double(rows)) / aspect))
                        + abs(Double(rows * cols - pieceCount)) / Double(pieceCount)
                if best == nil || err < best!.err { best = (err, rows, cols) }
            }
        }
        return PuzzleGrid(rows: best!.rows, cols: best!.cols)
    }

    /// Grober Bereich für die erste Hinweisstufe: das Motiv in 3 × 3 Felder geteilt.
    public func region(row: Int, col: Int, divisions: Int = 3) -> (row: Int, col: Int) {
        (min(divisions - 1, row * divisions / rows), min(divisions - 1, col * divisions / cols))
    }
}
