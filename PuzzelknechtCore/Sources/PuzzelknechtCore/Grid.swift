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

    /// Plausible Raster für Teilezahl und Seitenverhältnis (Breite / Höhe) des Motivs, das wahrscheinlichste zuerst.
    ///
    /// Das Raster lässt sich nicht sicher erraten: Zu 1000 Teilen auf 68 × 48,5 cm passen z. B. 40 × 25
    /// (Teile 1,7 × 1,9 cm) und 37 × 27 (999 Teile, fast quadratisch). Die Liste enthält Raster, deren
    /// Teilezahl höchstens 4 % abweicht (falls die Angabe auf der Schachtel gerundet ist) und deren Teile
    /// höchstens ein Drittel von quadratisch abweichen. Raster mit genau der angegebenen Teilezahl
    /// kommen zuerst, sonst nach Abweichung der Teilezahl und schwach nach Abweichung von quadratisch.
    public static func candidates(pieceCount: Int, aspect: Double, limit: Int = 6) -> [PuzzleGrid] {
        guard pieceCount >= 4, aspect > 0 else { return [] }
        var found: [(score: Double, grid: PuzzleGrid)] = []
        let n = Double(pieceCount)
        for cols in 2...max(2, pieceCount / 2) {
            let base = n / Double(cols)
            let lo = max(2, Int((base * 0.95).rounded(.down))), hi = Int((base * 1.05).rounded(.up))
            guard lo <= hi else { continue }
            for rows in lo...hi {
                let d = abs(Double(rows * cols) - n) / n
                guard d <= 0.04 else { continue }
                let cellAspect = aspect / Double(cols) * Double(rows)   // Teilbreite / Teilhöhe
                guard cellAspect >= 0.75, cellAspect <= 1.33 else { continue }
                let exact = rows * cols == pieceCount ? 0.0 : 1.0
                found.append((score: exact + d + 0.1 * abs(log(cellAspect)), grid: PuzzleGrid(rows: rows, cols: cols)))
            }
        }
        return found.sorted { $0.score < $1.score }.prefix(limit).map { $0.grid }
    }

    /// Erstes Element von `candidates`; ohne Kandidaten ein Raster mit annähernd quadratischen Teilen.
    public static func guess(pieceCount: Int, aspect: Double) -> PuzzleGrid {
        if let g = candidates(pieceCount: pieceCount, aspect: aspect).first { return g }
        let rows = max(1, Int((Double(max(pieceCount, 1)) / aspect).squareRoot().rounded()))
        let cols = max(1, Int((Double(max(pieceCount, 1)) / Double(rows)).rounded()))
        return PuzzleGrid(rows: rows, cols: cols)
    }

    /// Grober Bereich für die erste Hinweisstufe: das Motiv in 3 × 3 Felder geteilt.
    public func region(row: Int, col: Int, divisions: Int = 3) -> (row: Int, col: Int) {
        (min(divisions - 1, row * divisions / rows), min(divisions - 1, col * divisions / cols))
    }
}
