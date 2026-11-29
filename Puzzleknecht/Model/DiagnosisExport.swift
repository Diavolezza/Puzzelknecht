import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Bericht an den Entwickler als ein ZIP: Motiv, Foto des Teils und ein Text mit den Vorschlägen.
/// Kennt der Tester die richtige Stelle, steht sie im Dateinamen des Teils (`…_teil_r6c15.jpg`,
/// Reihe und Spalte ab 1); so lässt sich der Bericht unverändert als Testfall für pk-eval verwenden.
enum DiagnosisExport {
    static func zip(puzzle: Puzzle, match: PieceMatch, truth: (row: Int, col: Int)?) -> URL? {
        let stamp = Self.stamp.string(from: Date())
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("Diagnose-\(stamp)", isDirectory: true)
        let dir = base.appendingPathComponent("Puzzleknecht-Diagnose-\(stamp)", isDirectory: true)
        do {
            try? fm.removeItem(at: base)
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            if !puzzle.posterData.isEmpty {
                try puzzle.posterData.write(to: dir.appendingPathComponent("motiv-\(puzzle.cols)x\(puzzle.rows).jpg"))
            }
            let where_ = truth.map { "r\($0.row + 1)c\($0.col + 1)" } ?? "unbekannt"
            let ext = fileExtension(match.pieceData)
            try match.pieceData.write(to: dir.appendingPathComponent("\(stamp)_teil_\(where_).\(ext)"))
            try report(puzzle: puzzle, match: match, truth: truth)
                .write(to: dir.appendingPathComponent("\(stamp)_bericht.txt"), atomically: true, encoding: .utf8)
            return zipped(dir, to: base.appendingPathComponent("Puzzleknecht-Diagnose-\(stamp).zip"))
        } catch {
            return nil
        }
    }

    /// Ordner als ZIP über den Dateikoordinator (macht iOS von sich aus, ohne Zusatzbibliothek)
    private static func zipped(_ dir: URL, to target: URL) -> URL? {
        var result: URL?
        var error: NSError?
        NSFileCoordinator().coordinate(readingItemAt: dir, options: .forUploading, error: &error) { tmp in
            try? FileManager.default.removeItem(at: target)
            if (try? FileManager.default.copyItem(at: tmp, to: target)) != nil { result = target }
        }
        return result
    }

    private static func report(puzzle: Puzzle, match: PieceMatch, truth: (row: Int, col: Int)?) -> String {
        let r = match.result
        var lines = [
            "Puzzleknecht \(AppInfo.version), \(AppInfo.model), \(AppInfo.system)",
            "Puzzle: \(puzzle.name)",
            "Teile: \(puzzle.pieceCount), Raster: \(puzzle.cols) Spalten x \(puzzle.rows) Reihen, gelegt: \(puzzle.placedCells.count)",
            "Richtige Stelle laut Tester: " + (truth.map { "Reihe \($0.row + 1), Spalte \($0.col + 1)" } ?? "unbekannt"),
            String(format: "Ausrichtungswinkel: %.2f Grad", match.alignmentAngle),
            "Versatz bekannt: \(puzzle.calibration.isKnown ? "ja" : "nein")"
                + String(format: " (%.2f / %.2f)", puzzle.calibration.rowOffset, puzzle.calibration.colOffset),
            "Ausschnittvergleich: \(r.localDone ? "ja" : "nein"), Bereich: \(r.region.count) Zellen",
            "Vorschlaege (Reihe/Spalte ab 1, Lage = k x 90 Grad gegen den Uhrzeigersinn):",
        ]
        for (i, c) in r.candidates.enumerated() {
            lines.append(String(format: "%ld. Reihe %ld, Spalte %ld, Lage %ld, Wahrscheinlichkeit %.3f, Wert %.4f, Bildpunkte %ld%@",
                                i + 1, c.row + 1, c.col + 1, c.orientation, c.probability, Double(c.score),
                                c.keypointMatches, c.isPlaced ? ", als gelegt eingetragen" : ""))
        }
        let local = r.localScores.prefix(6).map { "R\($0.row + 1)S\($0.col + 1):\($0.inliers)" }.joined(separator: " ")
        if !local.isEmpty { lines.append("Ausschnitte: \(local)") }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func fileExtension(_ data: Data) -> String {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(src) as String?,
              let ext = UTType(type)?.preferredFilenameExtension else { return "jpg" }
        return ext
    }

    private static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f
    }()
}
