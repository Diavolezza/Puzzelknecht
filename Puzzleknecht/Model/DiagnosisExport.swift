import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Motiv, Foto des Teils und Ergebnis als Dateien zum Teilen, um Fehlschläge nachzurechnen.
enum DiagnosisExport {
    static func files(puzzle: Puzzle, match: PieceMatch) -> [URL] {
        let stamp = Self.stamp.string(from: Date())
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Diagnose-\(stamp)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            var urls: [URL] = []
            let poster = puzzle.posterData
            if !poster.isEmpty {
                let u = dir.appendingPathComponent("motiv-\(puzzle.cols)x\(puzzle.rows).jpg")
                try poster.write(to: u)
                urls.append(u)
            }
            let piece = dir.appendingPathComponent("teil-\(stamp).\(fileExtension(match.pieceData))")
            try match.pieceData.write(to: piece)
            urls.append(piece)
            let text = dir.appendingPathComponent("teil-\(stamp).txt")
            try report(puzzle: puzzle, match: match).write(to: text, atomically: true, encoding: .utf8)
            urls.append(text)
            return urls
        } catch {
            return []
        }
    }

    private static func report(puzzle: Puzzle, match: PieceMatch) -> String {
        var lines = [
            "Puzzle: \(puzzle.name)",
            "Teile: \(puzzle.pieceCount), Raster: \(puzzle.cols) Spalten x \(puzzle.rows) Reihen",
            String(format: "Ausrichtungswinkel: %.2f Grad", match.alignmentAngle),
            "Vorschlaege (Reihe/Spalte ab 1, Lage = k x 90 Grad gegen den Uhrzeigersinn):",
        ]
        for (i, c) in match.result.candidates.enumerated() {
            lines.append(String(format: "%ld. Reihe %ld, Spalte %ld, Lage %ld, Wahrscheinlichkeit %.3f, Wert %.4f, Bildpunkte %ld",
                                i + 1, c.row + 1, c.col + 1, c.orientation, c.probability, Double(c.score),
                                c.keypointMatches))
        }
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
