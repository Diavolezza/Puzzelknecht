// pk-eval: läuft die Erkennung der App (Vision-Freistellen, Entzerren, Template Matching)
// über einen Testsatz und gibt dieselbe Tabelle aus wie prototyp/puzzle_probe.py.
//
//   swift run -c release pk-eval --box poster.HEIC --pieces teile/ --grid 40x25
//   swift run -c release pk-eval --box poster.HEIC --pieces teile/ --count 1000
//
// Dateinamen wie r12c30.HEIC tragen die Wahrheit (Reihe 12, Spalte 30, ab 1 gezählt).

import CoreGraphics
import ImageIO
import Foundation
import PuzzleknechtCore

func fail(_ msg: String) -> Never {
    FileHandle.standardError.write((msg + "\n").data(using: .utf8)!)
    exit(1)
}

var args = Array(CommandLine.arguments.dropFirst())
func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    return args[i + 1]
}
guard let boxPath = option("--box"), let piecesPath = option("--pieces") else {
    fail("Aufruf: pk-eval --box POSTER --pieces ORDNER (--grid SPALTENxREIHEN | --count TEILEZAHL) [--no-rectify]")
}
let noRectify = args.contains("--no-rectify")

// Poster
let t0 = Date()
guard let posterCG = Imaging.loadCGImage(url: URL(fileURLWithPath: boxPath), maxPixelSize: 2600) else {
    fail("Kann \(boxPath) nicht lesen")
}
var rectCG = posterCG
var found = false
if !noRectify {
    let r = PosterRectification.rectify(posterCG)
    rectCG = r.image
    found = r.found
}
let posterImg = Imaging.rgbImage(from: rectCG)
let grid: PuzzleGrid
if let g = option("--grid") {
    let parts = g.lowercased().split(separator: "x").compactMap { Int($0) }
    guard parts.count == 2 else { fail("--grid erwartet SPALTENxREIHEN, z. B. 40x25") }
    grid = PuzzleGrid(rows: parts[1], cols: parts[0])
} else if let c = option("--count"), let n = Int(c) {
    let options = PuzzleGrid.candidates(pieceCount: n, aspect: Double(posterImg.width) / Double(posterImg.height))
    print("Rastervorschläge: " + options.map { "\($0.cols)x\($0.rows)" }.joined(separator: ", ")
          + "  (verwendet wird der erste; besser --grid angeben)")
    grid = PuzzleGrid.guess(pieceCount: n, aspect: Double(posterImg.width) / Double(posterImg.height))
} else {
    fail("--grid oder --count angeben")
}
let poster = PreparedPoster(poster: posterImg, grid: grid)
print(String(format: "Referenz: %ld Spalten x %ld Reihen = %ld Teile, entzerrt: %@ (%ldx%ld px), vorbereitet in %.1f s",
             grid.cols, grid.rows, grid.count, found ? "ja" : "nein", posterImg.width, posterImg.height,
             Date().timeIntervalSince(t0)))

// optional: entzerrtes Poster zur Kontrolle ablegen
if let out = option("--save-poster"), let dest = CGImageDestinationCreateWithURL(
    URL(fileURLWithPath: out) as CFURL, "public.jpeg" as CFString, 1, nil) {
    CGImageDestinationAddImage(dest, rectCG, nil)
    CGImageDestinationFinalize(dest)
}

// Teile
let exts: Set<String> = ["jpg", "jpeg", "heic", "png"]
let dir = URL(fileURLWithPath: piecesPath)
let files = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
    .filter { exts.contains($0.pathExtension.lowercased()) }
    .sorted { $0.lastPathComponent < $1.lastPathComponent }
guard !files.isEmpty else { fail("Keine Bilder in \(piecesPath)") }

func truth(_ name: String) -> (Int, Int)? {
    guard let re = try? NSRegularExpression(pattern: "r(\\d+)[_-]?c(\\d+)", options: .caseInsensitive),
          let m = re.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)),
          let r = Range(m.range(at: 1), in: name), let c = Range(m.range(at: 2), in: name),
          let rr = Int(name[r]), let cc = Int(name[c]) else { return nil }
    return (rr - 1, cc - 1)
}

var n = 0, top1 = 0, top3 = 0
var times: [Double] = []
/// Für den zweiten Durchgang: vorbereitete Teile mit Wahrheit und die gefundene Lage von Platz 1
var labelled: [(name: String, piece: PreparedPiece, row: Int, col: Int, foundRow: Double, foundCol: Double,
                confidence: Double)] = []
for f in files {
    let name = f.lastPathComponent
    let t = Date()
    guard let cg = Imaging.loadCGImage(url: f, maxPixelSize: 2400) else { print("\(name): nicht lesbar"); continue }
    guard let seg = try? PieceSegmentation.extract(from: cg),
          let piece = PreparedPiece(image: seg.image, mask: seg.mask) else {
        print("\(name): Teil nicht freigestellt"); continue
    }
    // Zeit je Schritt, um teure Runden zu erkennen
    var marks: [(step: Matcher.Step, at: Date)] = []
    // --exclude-truth: die richtige Zelle gilt als schon gelegt (prüft, ob ein falsch
    // eingetragenes Feld trotzdem vorgeschlagen wird)
    var excluded: Set<Int> = []
    if args.contains("--exclude-truth"), let tru = truth(name) {
        excluded.insert(poster.grid.index(row: tru.0, col: tru.1))
    }
    let result = Matcher.locate(piece, in: poster, excluded: excluded, thorough: args.contains("--thorough"),
                                exhaustive: args.contains("--exhaustive")) { step in
        marks.append((step, Date()))
    }
    let end = Date()
    let stepNames: [Matcher.Step: String] = [.search: "Suche", .edges: "Rand", .keypoints: "SIFT",
                                             .thorough: "gründlich", .local: "Ausschnitte"]
    let steps = marks.enumerated().map { i, m -> String in
        let next = i + 1 < marks.count ? marks[i + 1].at : end
        return String(format: "%@ %.1f", stepNames[m.step] ?? "?", next.timeIntervalSince(m.at))
    }.joined(separator: ", ")
    // optional: freigestelltes, ausgerichtetes Teil zur Kontrolle ablegen
    if let outDir = option("--save-pieces") {
        let d = URL(fileURLWithPath: outDir)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        let o = piece.orientations[0]
        if let cg = Imaging.cgImage(from: o.image, mask: o.mask),
           let dest = CGImageDestinationCreateWithURL(d.appendingPathComponent(name + "-teil.png") as CFURL,
                                                      "public.png" as CFString, 1, nil) {
            CGImageDestinationAddImage(dest, cg, nil)
            CGImageDestinationFinalize(dest)
        }
    }
    let dt = Date().timeIntervalSince(t)
    times.append(dt)
    let txt = result.candidates.enumerated().map { i, c in
        String(format: "%ld: R%ld S%ld (%.0f %%)%@%@", i + 1, c.row + 1, c.col + 1, c.probability * 100,
               c.keypointMatches > 0 ? " [SIFT \(c.keypointMatches)]" : "", c.isPlaced ? " [gelegt]" : "")
    }.joined(separator: "  ")
    var mark = ""
    if let tru = truth(name) {
        let tr = tru.0, tc = tru.1
        n += 1
        let h1 = result.candidates.first.map { $0.row == tr && $0.col == tc } ?? false
        let h3 = result.candidates.contains { $0.row == tr && $0.col == tc }
        if h1 { top1 += 1 }
        if h3 { top3 += 1 }
        mark = h1 ? "  ✓" : (h3 ? "  (Top 3)" : "  ✗")
        if !result.isConfident {
            let inRegion = result.region[poster.grid.index(row: tr, col: tc)] != nil
            mark += "  [Bereich \(result.region.count) Zellen, richtige Zelle \(inRegion ? "darin" : "nicht darin")]"
        }
        if let c = result.candidates.first {
            mark += String(format: "  [Lage R%.2f S%.2f]", c.foundRow + 1, c.foundCol + 1)
            labelled.append((name, piece, tr, tc, c.foundRow, c.foundCol, result.positionConfidence))
        }
    }
    let localTop = result.localScores.prefix(4).map { "R\($0.row + 1)S\($0.col + 1):\($0.inliers)" }
        .joined(separator: " ")
    let rounds = (result.thoroughDone ? " +gründlich" : "")
        + (result.localDone ? " +Ausschnitte (\(localTop))" : "")
    print(name.padding(toLength: 16, withPad: " ", startingAt: 0) + txt + mark + rounds
          + String(format: "   [%.1f s: ", dt) + steps + "]")
}
if n > 0 {
    print(String(format: "\n%ld Teile mit Wahrheit: Platz 1 richtig %ld/%ld (%.0f %%), unter den ersten 3: %ld/%ld (%.0f %%)",
                 n, top1, n, 100.0 * Double(top1) / Double(n), top3, n, 100.0 * Double(top3) / Double(n)))
}
if !times.isEmpty {
    print(String(format: "Rechenzeit pro Teil: im Mittel %.1f s, höchstens %.1f s",
                 times.reduce(0, +) / Double(times.count), times.max()!))
}

// Zweiter Durchgang: Versatz aus den sicher gefundenen Lagen (ab 50 %) der jeweils anderen Teile,
// ohne deren Wahrheit, so wie die App ihn nach ein paar Teilen selbst bestimmt.
if labelled.count >= 3 && !args.contains("--no-calibration") {
    print("\nMit Versatz aus den sicheren Treffern der jeweils anderen Teile (ohne Wahrheit):")
    var c1 = 0, c3 = 0
    for (i, l) in labelled.enumerated() {
        let obs = labelled.enumerated().filter { $0.offset != i && $0.element.confidence >= 0.5 }.map {
            GridCalibration.Observation(foundRow: $0.element.foundRow, foundCol: $0.element.foundCol,
                                        row: 0, col: 0, weight: $0.element.confidence)
        }
        let cal = GridCalibration(observations: obs)
        let r = Matcher.locate(l.piece, in: poster, calibration: cal, thorough: args.contains("--thorough"),
                               exhaustive: args.contains("--exhaustive"))
        let h1 = r.candidates.first.map { $0.row == l.row && $0.col == l.col } ?? false
        let h3 = r.candidates.contains { $0.row == l.row && $0.col == l.col }
        if h1 { c1 += 1 }
        if h3 { c3 += 1 }
        let txt = r.candidates.enumerated().map { j, c in
            String(format: "%ld: R%ld S%ld (%.0f %%)", j + 1, c.row + 1, c.col + 1, c.probability * 100)
        }.joined(separator: "  ")
        let localTop = r.localScores.prefix(4).map { "R\($0.row + 1)S\($0.col + 1):\($0.inliers)" }
            .joined(separator: " ")
        print(l.name.padding(toLength: 16, withPad: " ", startingAt: 0) + txt
              + (h1 ? "  ✓" : (h3 ? "  (Top 3)" : "  ✗"))
              + (r.localDone ? "  +Ausschnitte (\(localTop))" : "")
              + String(format: "   [Versatz %+.2f/%+.2f]", cal.rowOffset, cal.colOffset))
    }
    print(String(format: "Mit Versatz: Platz 1 richtig %ld/%ld, unter den ersten 3: %ld/%ld",
                 c1, labelled.count, c3, labelled.count))
}
