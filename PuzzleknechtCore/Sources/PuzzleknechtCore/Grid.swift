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

    /// Raster mit genau der angegebenen Teilezahl (Hersteller runden nicht), das plausibelste zuerst.
    ///
    /// Plausibel heißt: Die Teile weichen höchstens ein Drittel von quadratisch ab. Zu 1000 Teilen auf
    /// 68 × 48,5 cm bleibt so nur 40 × 25 (Teile 1,7 × 1,9 cm); 50 × 20 ergäbe Teile von 1,4 × 2,4 cm.
    /// Gibt es kein plausibles Raster, kommen alle Teiler-Paare, nach Abweichung von quadratisch sortiert.
    public static func candidates(pieceCount: Int, aspect: Double, limit: Int = 6) -> [PuzzleGrid] {
        guard pieceCount >= 4, aspect > 0 else { return [] }
        var found: [(score: Double, grid: PuzzleGrid)] = []
        for cols in 2...max(2, pieceCount / 2) where pieceCount % cols == 0 {
            let rows = pieceCount / cols
            guard rows >= 2 else { continue }
            let cellAspect = aspect / Double(cols) * Double(rows)   // Teilbreite / Teilhöhe
            found.append((score: abs(log(cellAspect)), grid: PuzzleGrid(rows: rows, cols: cols)))
        }
        let plausible = found.filter { $0.score <= log(1.34) }
        let list = plausible.isEmpty ? found : plausible
        return list.sorted { $0.score < $1.score }.prefix(limit).map { $0.grid }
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
