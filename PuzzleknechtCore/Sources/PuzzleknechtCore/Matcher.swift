import Foundation

/// Ein möglicher Platz für ein Teil.
public struct Candidate: Equatable {
    public let row: Int
    public let col: Int
    /// Wahrscheinlichkeit 0…1 (Softmax über die feinen Vergleichswerte; noch nicht geeicht)
    public let probability: Double
    /// Lage des Teils: Drehung um k × 90° gegen den Uhrzeigersinn gegenüber der ausgerichteten Lage
    public let orientation: Int
    /// Vergleichswert (normierte Kreuzkorrelation, -1…1, mit Randabzug)
    public let score: Float
    /// Übereinstimmende markante Bildpunkte, wenn der Platz über SIFT gefunden wurde (sonst 0)
    public var keypointMatches: Int = 0
    /// Gefundene Lage im Motiv in Zellen, vor der Kalibrierung (zum Lernen des Versatzes)
    public var foundRow: Double = 0
    public var foundCol: Double = 0
    /// Die Zelle ist schon als gelegt markiert. Kommt nur bei einem klaren Treffer über markante
    /// Bildpunkte vor; vermutlich wurde dort früher ein anderes Teil falsch eingetragen.
    public var isPlaced = false
}

public struct MatchResult {
    /// Bis zu drei Kandidaten, der wahrscheinlichste zuerst; je mindestens 2 Zellen voneinander entfernt.
    public let candidates: [Candidate]
    /// Der Versatz zwischen Motiv und Puzzle war noch nicht bekannt; Vorschlag 2 kann dann die
    /// Nachbarzelle von Vorschlag 1 sein.
    public var offsetUnknown = false
    /// Wahrscheinlichkeit der besten gefundenen Lage (vor dem Aufteilen auf die Nachbarzelle);
    /// ab 0,5 dient die Lage zum Bestimmen des Versatzes.
    public var positionConfidence = 0.0
    /// Die gründlichere Runde lief (Platz 1 war zunächst unsicher)
    public var thoroughDone = false
    /// Der Vergleich in Ausschnitten lief (Platz 1 war auch danach unsicher)
    public var localDone = false
    /// Zur Fehlersuche: stimmige Punkte je geprüftem Ausschnitt, die meisten zuerst
    public var localScores: [(row: Int, col: Int, inliers: Int)] = []
    /// Plausibler Bereich: Zellen (PuzzleGrid.index) mit Gewicht 0…1 gegenüber der besten Zelle.
    /// Für gleichförmige Teile (Wasser, Himmel) aussagekräftiger als drei einzelne Vorschläge.
    public var region: [Int: Double] = [:]
    /// Zellen im Bereich: mindestens dieser Anteil der Wahrscheinlichkeit der besten Zelle, höchstens so viele
    public static let regionMinWeight = 0.05
    public static let regionMaxCells = 80
    /// Ab dieser Wahrscheinlichkeit gilt Platz 1 als sicher (im Test: Treffer ≥ 52 %, Fehlschläge ≤ 28 %).
    public static let confidenceThreshold = 0.5
    public var isConfident: Bool { (candidates.first?.probability ?? 0) >= MatchResult.confidenceThreshold }
}

/// Einstellungen des Verfahrens (Werte aus dem Python-Prototyp).
public struct MatcherSettings {
    public var coarseCell = 24
    public var fineCell = 56
    public var coarseBlur = 0.8
    public var fineBlur = 1.5
    public var scales: [Double] = [0.92, 1.0, 1.08]
    /// Suchfenster um die erwartete Lage, als Anteil einer Zelle (Kantenlänge). Poster und Puzzle decken
    /// sich nicht exakt (anderer Bildausschnitt, Entzerrung); mit 0,6 statt 0,3 traf der Prototyp 20/24 statt 18/24.
    public var window = 0.6
    /// Rand des Posters, als Anteil einer Zelle
    public var padding = 0.6
    /// Abzug, wenn die Randform nicht zur Position passt
    public var edgePenalty: Float = 0.15
    /// Wie viele Zellen aus der groben Stufe fein verglichen werden. 40 reichte für die Teile oben links;
    /// das Burgturm-Teil lag grob auf Rang 65, ein Felsteil auf Rang 50.
    public var shortlist = 100
    /// Temperatur der Softmax
    public var temperature = 0.03
    /// Zusätzlich über markante Bildpunkte (SIFT) suchen
    public var useKeypoints = true
    public init() {}
}

/// Das vorbereitete Motiv (Poster oder Schachtel), einmal pro Puzzle berechnet.
public final class PreparedPoster {
    struct Level {
        /// Kantenlänge einer flächengleichen quadratischen Zelle
        let cell: Int
        /// Zellbreite und -höhe; Teile sind oft nicht quadratisch (40 × 25 auf 68 × 48,5 cm: 1,70 × 1,94 cm)
        let cellW: Int
        let cellH: Int
        let pad: Int
        let blur: Double
        let width: Int      // inklusive Rand
        let height: Int
        let channels: [[Float]]   // logarithmiert, geglättet, mit Rand
    }

    public let grid: PuzzleGrid
    public let settings: MatcherSettings
    let coarse: Level
    let fine: Level
    /// Markante Bildpunkte des Motivs in voller Auflösung (nil, wenn abgeschaltet oder zu wenige)
    public let keypoints: PosterKeypoints?
    /// Für die freie Suche ohne Raster
    let free: FreeSearchIndex
    let cellW: Double
    let cellH: Double

    /// - Parameter poster: entzerrtes Motiv, genau der Bereich des Puzzles
    public init(poster: RGBImage, grid: PuzzleGrid, settings: MatcherSettings = MatcherSettings()) {
        self.grid = grid
        self.settings = settings
        // Seitenverhältnis einer Zelle (Breite / Höhe) aus Motiv und Raster
        let ratio = (Double(poster.width) / Double(grid.cols)) / (Double(poster.height) / Double(grid.rows))
        func level(cell: Int, blur: Double) -> Level {
            let cw = max(4, Int((Double(cell) * ratio.squareRoot()).rounded()))
            let ch = max(4, Int((Double(cell) / ratio.squareRoot()).rounded()))
            let img = poster.resized(width: grid.cols * cw, height: grid.rows * ch)
                .gaussianBlurred(sigma: blur)
                .logarithmic()
            let pad = Int(settings.padding * Double(cell))
            let p = img.paddedReplicate(pad)
            return Level(cell: cell, cellW: cw, cellH: ch, pad: pad, blur: blur, width: p.width, height: p.height,
                         channels: [p.r.data, p.g.data, p.b.data])
        }
        coarse = level(cell: settings.coarseCell, blur: settings.coarseBlur)
        fine = level(cell: settings.fineCell, blur: settings.fineBlur)
        keypoints = settings.useKeypoints ? PosterKeypoints(image: poster) : nil
        free = FreeSearchIndex(image: poster)
        cellW = Double(poster.width) / Double(grid.cols)
        cellH = Double(poster.height) / Double(grid.rows)
    }

    /// Passt die Randform (gerade Kanten) des Teils zur Zelle?
    func edgeOK(_ f: Flats, row: Int, col: Int) -> Bool {
        (f.top == (row == 0)) && (f.bottom == (row == grid.rows - 1))
            && (f.left == (col == 0)) && (f.right == (col == grid.cols - 1))
    }
}

/// Maskierte Schablone eines Teils für eine Stufe, als zusammenhängende Läufe je Zeile.
struct Template {
    let width: Int, height: Int
    /// Läufe gesetzter Maskenpixel: Versatz im Posterbild (dy * Breite + dx), Start in `t`, Länge
    let runs: [(offset: Int, start: Int, length: Int)]
    /// mittelwertfreie Schablone je Kanal, nur an gesetzten Pixeln (in Lauf-Reihenfolge)
    let t: [[Float]]
    let n: Int
    let norm: Float
    /// Körpermitte in Schablonenpixeln
    let bodyX: Double, bodyY: Double
    let flats: Flats
    let orientation: Int

    init?(orientation o: PreparedPiece.Orientation, k: Int, level: PreparedPoster.Level, scale: Double) {
        let f = scale * Double(level.cell) / o.body.size
        let tw = max(8, Int((Double(o.image.width) * f).rounded()))
        let th = max(8, Int((Double(o.image.height) * f).rounded()))
        guard tw < level.width, th < level.height else { return nil }
        let img = o.image.resized(width: tw, height: th).gaussianBlurred(sigma: level.blur).logarithmic()
        var m = o.mask.resizedNearest(width: tw, height: th)
        let er = max(level.cell >= 40 ? 3 : 1, Int(0.06 * scale * Double(level.cell)) | 1)
        m = m.eroded(size: er)
        let chans = img.planes
        var runs: [(offset: Int, start: Int, length: Int)] = []
        var vals: [[Float]] = [[], [], []]
        for y in 0..<th {
            var x = 0
            while x < tw {
                if m.data[y * tw + x] > 0.5 {
                    let s = x
                    while x < tw && m.data[y * tw + x] > 0.5 { x += 1 }
                    runs.append((offset: y * level.width + s, start: vals[0].count, length: x - s))
                    for c in 0..<3 { for xx in s..<x { vals[c].append(chans[c].data[y * tw + xx]) } }
                } else { x += 1 }
            }
        }
        let n = vals[0].count
        guard n >= 20 else { return nil }
        var norm2: Float = 0
        for c in 0..<3 {
            let mean = vals[c].reduce(0, +) / Float(n)
            for i in 0..<n { vals[c][i] -= mean; norm2 += vals[c][i] * vals[c][i] }
        }
        self.width = tw; self.height = th
        self.runs = runs; self.t = vals; self.n = n
        self.norm = norm2.squareRoot()
        self.bodyX = o.body.centerX * f; self.bodyY = o.body.centerY * f
        self.flats = o.flats; self.orientation = k
    }

    /// Normierte Kreuzkorrelation (wie cv2.TM_CCOEFF_NORMED mit Maske) bei oberer linker Ecke `base`.
    @inline(__always)
    func score(level: PreparedPoster.Level, base: Int) -> Float {
        var num: Float = 0, varI: Float = 0
        let fn = Float(n)
        for c in 0..<3 {
            var s1: Float = 0, s2: Float = 0, st: Float = 0
            level.channels[c].withUnsafeBufferPointer { img in
                t[c].withUnsafeBufferPointer { tv in
                    for r in runs {
                        let o = base + r.offset
                        for i in 0..<r.length {
                            let v = img[o + i]
                            s1 += v
                            s2 += v * v
                            st += tv[r.start + i] * v
                        }
                    }
                }
            }
            num += st
            varI += s2 - s1 * s1 / fn
        }
        let den = norm * max(varI, 0).squareRoot()
        return den > 1e-6 ? num / den : -1
    }

    /// Bester Wert im Suchfenster um die erwartete Lage der Zelle.
    func bestScore(level: PreparedPoster.Level, row: Int, col: Int, window: Double) -> Float {
        let cx = (Double(col) + 0.5) * Double(level.cellW) + Double(level.pad)
        let cy = (Double(row) + 0.5) * Double(level.cellH) + Double(level.pad)
        let maxX = level.width - width, maxY = level.height - height
        let tx = min(maxX, max(0, Int((cx - bodyX).rounded())))
        let ty = min(maxY, max(0, Int((cy - bodyY).rounded())))
        let halfX = max(3, Int(window * Double(level.cellW)) | 1) / 2
        let halfY = max(3, Int(window * Double(level.cellH)) | 1) / 2
        var best: Float = -2
        for y in max(0, ty - halfY)...min(maxY, ty + halfY) {
            for x in max(0, tx - halfX)...min(maxX, tx + halfX) {
                let s = score(level: level, base: y * level.width + x)
                if s > best { best = s }
            }
        }
        return best
    }
}

public enum Matcher {
    /// Schritte der Suche, für die Fortschrittsanzeige.
    public enum Step: Sendable {
        case search, edges, keypoints, thorough, local
    }

    /// Unter dieser Wahrscheinlichkeit für Platz 1 folgt eine gründlichere Runde.
    public static let thoroughBelow = 0.5

    /// Sucht die wahrscheinlichsten Plätze eines Teils.
    /// - Parameters:
    ///   - excluded: Zellen (PuzzleGrid.index), die schon gelegt sind
    ///   - calibration: Versatz zwischen Motiv und Puzzle
    ///   - thorough: bei unsicherem Ergebnis der Vergleich in Ausschnitten (etwa 0,3 s)
    ///   - exhaustive: bei unsicherem Ergebnis zusätzlich die freie Suche in voller Auflösung mit mehr
    ///     Maßstäben und Stellen. Kostete im Test 26 s je Teil und änderte bei 19 Teilen kein Ergebnis;
    ///     deshalb in der App aus, in pk-eval mit --exhaustive.
    ///   - progress: wird vor jedem Schritt aufgerufen
    public static func locate(_ piece: PreparedPiece, in poster: PreparedPoster,
                              excluded: Set<Int> = [],
                              calibration: GridCalibration = GridCalibration(),
                              thorough: Bool = false,
                              exhaustive: Bool = false,
                              progress: ((Step) -> Void)? = nil) -> MatchResult {
        progress?(.search)
        var hits = poster.free.search(piece, cellW: poster.cellW, cellH: poster.cellH)
        if piece.orientations.contains(where: { $0.flats.any }) {
            progress?(.edges)
            hits += poster.free.searchEdges(piece, cellW: poster.cellW, cellH: poster.cellH)
        }
        progress?(.keypoints)
        let keypointHit = poster.keypoints?.locate(piece.orientations[0], grid: poster.grid)
        var result = rank(piece, hits: hits, keypointHit: keypointHit, in: poster,
                          excluded: excluded, calibration: calibration)
        if exhaustive, (result.candidates.first?.probability ?? 0) < thoroughBelow {
            progress?(.thorough)
            hits += poster.free.search(piece, cellW: poster.cellW, cellH: poster.cellH,
                                       scales: [0.84, 0.88, 0.92, 0.96, 1.0, 1.04, 1.08, 1.12, 1.16],
                                       perTemplate: 40, refine: 400, coarseScale: 1.0)
            result = rank(piece, hits: hits, keypointHit: keypointHit, in: poster,
                          excluded: excluded, calibration: calibration)
            result.thoroughDone = true
        }
        if thorough, (result.candidates.first?.probability ?? 0) < thoroughBelow, let kp = poster.keypoints {
            progress?(.local)
            // Die 10 besten Zellen der freien Suche im Ausschnitt mit markanten Bildpunkten vergleichen
            let (order, perCell) = bestPerCell(piece, hits: hits, in: poster, excluded: excluded,
                                               calibration: calibration)
            let cells = Array(order.prefix(localCells))
            let centers = cells.map { i -> Point2 in
                let h = perCell[i]!
                return Point2(x: (h.col + 0.5) * poster.cellW, y: (h.row + 0.5) * poster.cellH)
            }
            let matches = kp.localInliers(piece.orientations[0], centers: centers,
                                          cellW: poster.cellW, cellH: poster.cellH)
            let inliers = matches.map(\.inliers)
            if let w = PosterKeypoints.localWinner(inliers, cells: cells.map { poster.grid.cell(at: $0) }) {
                let h = perCell[cells[w]]!
                let m = matches[w]
                // Genaue Lage aus den Bildpunkten; nur ohne sie die Lage der freien Suche
                let fr = m.foundRow ?? h.row, fc = m.foundCol ?? h.col
                let (r, c) = calibration.cell(row: fr, col: fc)
                let local = PosterKeypoints.Hit(row: r, col: c, orientation: m.orientation ?? h.orientation,
                                                inliers: inliers[w], scaleRatio: 1, foundRow: fr, foundCol: fc)
                let thoroughDone = result.thoroughDone
                result = rank(piece, hits: hits, keypointHit: local, in: poster,
                              excluded: excluded, calibration: calibration, keypointCrossChecked: true)
                result.thoroughDone = thoroughDone
            }
            result.localDone = true
            result.localScores = zip(cells, inliers)
                .map { (row: poster.grid.cell(at: $0.0).row, col: poster.grid.cell(at: $0.0).col, inliers: $0.1) }
                .sorted { $0.inliers > $1.inliers }
        }
        return result
    }

    /// Ab so vielen übereinstimmenden Bildpunkten darf eine schon gelegte Zelle vorgeschlagen werden
    public static let placedOverrideInliers = 8

    /// So viele Zellen prüft der Vergleich in Ausschnitten (je etwa 30 ms). Mehr Zellen machen die
    /// Regel strenger, weil der zweitbeste Ausschnitt eher mehr Punkte hat.
    static let localCells = 30

    /// Beste Lage je Zelle (mit Randabzug), Zellen nach Wert geordnet.
    static func bestPerCell(_ piece: PreparedPiece, hits: [FreeSearchIndex.Hit], in poster: PreparedPoster,
                            excluded: Set<Int>, calibration: GridCalibration)
        -> (order: [Int], perCell: [Int: FreeSearchIndex.Hit]) {
        let grid = poster.grid, st = poster.settings
        var scored: [(hit: FreeSearchIndex.Hit, cell: Int, score: Float)] = []
        for h in hits {
            let (r, c) = calibration.cell(row: h.row, col: h.col)
            guard r >= 0, r < grid.rows, c >= 0, c < grid.cols else { continue }
            let i = grid.index(row: r, col: c)
            guard !excluded.contains(i) else { continue }
            let flats = piece.orientations[h.orientation].flats
            let s = poster.edgeOK(flats, row: r, col: c) ? h.score : h.score - st.edgePenalty
            scored.append((h, i, s))
        }
        scored.sort { $0.score > $1.score }
        var perCell: [Int: FreeSearchIndex.Hit] = [:]
        var order: [Int] = []
        for e in scored where perCell[e.cell] == nil {
            perCell[e.cell] = FreeSearchIndex.Hit(score: e.score, row: e.hit.row, col: e.hit.col,
                                                  orientation: e.hit.orientation)
            order.append(e.cell)
        }
        return (order, perCell)
    }

    /// Ordnet die gefundenen Lagen den Zellen zu und bildet die Vorschläge.
    /// Randregel: Passt die gerade Kante des Teils (in der gefundenen Lage) nicht zur Zelle
    /// (Randteil mitten im Bild oder Innenteil am Rand), gibt es einen Abzug. Kein Ausschluss,
    /// weil die gerade Kante bei echten Teilen nicht immer sicher erkannt wird.
    /// - Parameter keypointCrossChecked: der Treffer stammt aus dem Vergleich in Ausschnitten und liegt
    ///   damit schon unter den besten Zellen der freien Suche (den 30 besten, nicht nur den 10 besten)
    static func rank(_ piece: PreparedPiece, hits: [FreeSearchIndex.Hit], keypointHit: PosterKeypoints.Hit?,
                     in poster: PreparedPoster, excluded: Set<Int>, calibration: GridCalibration,
                     keypointCrossChecked: Bool = false) -> MatchResult {
        let grid = poster.grid, st = poster.settings
        let (order, perCell) = bestPerCell(piece, hits: hits, in: poster, excluded: excluded,
                                           calibration: calibration)

        // Markante Bildpunkte. Gegenprobe: die Zelle oder ein Nachbar muss unter den 10 besten
        // Zellen der freien Suche liegen (sich wiederholende Muster wie dunkles Laub täuschen SIFT).
        // Gelegte Zellen sind nicht ganz gesperrt: Bei einem klaren Treffer (ab 8 Punkten) darf eine
        // gelegte Zelle vorn stehen, damit ein früher falsch eingetragenes Teil auffällt.
        var hit: PosterKeypoints.Hit?
        if let h = keypointHit {
            let (r, c) = calibration.cell(row: h.foundRow, col: h.foundCol)
            let placed = r >= 0 && r < grid.rows && c >= 0 && c < grid.cols
                && excluded.contains(grid.index(row: r, col: c))
            if r >= 0, r < grid.rows, c >= 0, c < grid.cols, !placed || h.inliers >= placedOverrideInliers {
                let crossOrder = placed
                    ? bestPerCell(piece, hits: hits, in: poster, excluded: [], calibration: calibration).order
                    : order
                let near = crossOrder.prefix(10).map { grid.cell(at: $0) }
                if keypointCrossChecked || near.contains(where: { max(abs($0.row - r), abs($0.col - c)) <= 1 }) {
                    hit = PosterKeypoints.Hit(row: r, col: c, orientation: h.orientation, inliers: h.inliers,
                                              scaleRatio: h.scaleRatio, foundRow: h.foundRow, foundCol: h.foundCol)
                }
            }
        }
        guard !order.isEmpty || hit != nil else { return MatchResult(candidates: []) }

        // Softmax über die Zellen
        let maxS = order.map { perCell[$0]!.score }.max() ?? 0
        var probs: [Int: Double] = [:]
        var sum = 0.0
        for i in order {
            let p = exp(Double(perCell[i]!.score - maxS) / st.temperature)
            probs[i] = p; sum += p
        }
        let maxP = probs.values.max() ?? 1
        var region: [Int: Double] = [:]
        for i in order.prefix(MatchResult.regionMaxCells) {
            let w = (probs[i] ?? 0) / maxP
            if w >= MatchResult.regionMinWeight { region[i] = w }
        }
        var picks: [Candidate] = []
        for i in order {
            let (r, c) = grid.cell(at: i)
            if picks.allSatisfy({ max(abs($0.row - r), abs($0.col - c)) >= 2 }) {
                let h = perCell[i]!
                picks.append(Candidate(row: r, col: c, probability: probs[i]! / sum, orientation: h.orientation,
                                       score: h.score, foundRow: h.row, foundCol: h.col))
                if picks.count == 3 { break }
            }
        }
        // Versatz noch unbekannt: Die richtige Zelle ist dann eine der vier Zellen um die gefundene Lage.
        // Liegt die Lage in einer Richtung nahe der Zellgrenze (mehr als 0,25 Zellen von der Mitte),
        // kommt die Nachbarzelle in dieser Richtung als weiterer Vorschlag dazu; die Wahrscheinlichkeit
        // wird gleichmäßig geteilt. (King Arthur: Komet, Kometkopf und Sterne lagen ohne Versatz eine
        // Spalte daneben, mit dieser Regel jeweils auf Vorschlag 2.)
        func withNeighbour(_ list: [Candidate]) -> MatchResult {
            guard let top = list.first else { return MatchResult(candidates: list) }
            var r = MatchResult(candidates: list)
            r.positionConfidence = top.probability
            // Nur bei einem sicheren Treffer; bei unsicheren bleiben die übrigen Vorschläge wichtiger.
            guard !calibration.isKnown, top.probability >= 0.3 else { return r }
            r.offsetUnknown = true
            let fr = top.foundRow - Double(top.row), fc = top.foundCol - Double(top.col)
            var cells: [(Int, Int)] = []
            if abs(fc) > 0.25 { cells.append((top.row, top.col + (fc > 0 ? 1 : -1))) }
            if abs(fr) > 0.25 { cells.append((top.row + (fr > 0 ? 1 : -1), top.col)) }
            cells = cells.filter { $0.0 >= 0 && $0.0 < grid.rows && $0.1 >= 0 && $0.1 < grid.cols
                && !excluded.contains(grid.index(row: $0.0, col: $0.1)) }
            guard !cells.isEmpty else { return r }
            let share = top.probability / Double(cells.count + 1)
            func copy(_ row: Int, _ col: Int) -> Candidate {
                var c = Candidate(row: row, col: col, probability: share, orientation: top.orientation,
                                  score: top.score, keypointMatches: top.keypointMatches,
                                  foundRow: top.foundRow, foundCol: top.foundCol)
                c.isPlaced = excluded.contains(grid.index(row: row, col: col))
                return c
            }
            var out = [copy(top.row, top.col)] + cells.map { copy($0.0, $0.1) }
            if out.count < 3, let next = list.dropFirst().first(where: { c in !out.contains { $0.row == c.row && $0.col == c.col } }) {
                out.append(next)
            }
            r = MatchResult(candidates: out)
            r.offsetUnknown = true
            r.positionConfidence = top.probability
            return r
        }

        if let h = hit {
            // Platz 1 aus den Bildpunkten, danach die übrigen Vorschläge mit entsprechend kleinerer Wahrscheinlichkeit
            let p = keypointProbability(h)
            let cell = grid.index(row: h.row, col: h.col)
            var first = Candidate(row: h.row, col: h.col, probability: p, orientation: h.orientation,
                                  score: perCell[cell]?.score ?? 0, keypointMatches: h.inliers,
                                  foundRow: h.foundRow, foundCol: h.foundCol)
            first.isPlaced = excluded.contains(cell)
            var merged = [first]
            for c in picks where max(abs(c.row - h.row), abs(c.col - h.col)) >= 2 {
                merged.append(Candidate(row: c.row, col: c.col, probability: c.probability * (1 - p),
                                        orientation: c.orientation, score: c.score,
                                        foundRow: c.foundRow, foundCol: c.foundCol))
                if merged.count == 3 { break }
            }
            var r = withNeighbour(merged)
            r.region = region
            return r
        }
        var r = withNeighbour(picks)
        r.region = region
        return r
    }

    /// Zur Fehlersuche: Rang der Zelle im groben Vergleich und Werte im feinen Vergleich.
    public static func diagnose(_ piece: PreparedPiece, in poster: PreparedPoster, row: Int, col: Int)
        -> (coarseRank: Int, fineScore: Float, bestFineScore: Float, keypoints: PosterKeypoints.Hit?) {
        let grid = poster.grid, st = poster.settings
        let cell = grid.index(row: row, col: col)
        let coarseT = templates(piece, level: poster.coarse, scales: st.scales)
        let coarse = evaluate(coarseT, poster: poster, level: poster.coarse, cells: Array(0..<grid.count))
        let mine = coarse[cell]?.score ?? -1
        let rank = coarse.values.filter { $0.score > mine }.count + 1
        let ranked = coarse.sorted { $0.value.score > $1.value.score }.prefix(st.shortlist).map { $0.key }
        let fineT = templates(piece, level: poster.fine, scales: st.scales)
        let fine = evaluate(fineT, poster: poster, level: poster.fine, cells: Array(Set(ranked + [cell])))
        let best = fine.values.map { $0.score }.max() ?? -1
        let hit = poster.keypoints?.locate(piece.orientations[0], grid: grid)
        return (rank, fine[cell]?.score ?? -1, best, hit)
    }

    /// Noch nicht geeicht: 4 stimmige Bildpunkte → 75 %, 6 → 94 %, 8 → 98 %.
    static func keypointProbability(_ h: PosterKeypoints.Hit) -> Double {
        min(0.99, 1 - pow(0.5, Double(h.inliers - 2)))
    }

    static func templates(_ piece: PreparedPiece, level: PreparedPoster.Level, scales: [Double]) -> [Template] {
        var out: [Template] = []
        for (k, o) in piece.orientations.enumerated() {
            for s in scales {
                if let t = Template(orientation: o, k: k, level: level, scale: s) { out.append(t) }
            }
        }
        return out
    }

    /// Bester Wert je Zelle über alle Schablonen (Lagen × Maßstäbe), mit Randabzug. Parallel über die Schablonen.
    static func evaluate(_ ts: [Template], poster: PreparedPoster, level: PreparedPoster.Level,
                         cells: [Int]) -> [Int: (score: Float, orientation: Int)] {
        guard !ts.isEmpty, !cells.isEmpty else { return [:] }
        let grid = poster.grid, st = poster.settings
        let nC = cells.count
        let buf = UnsafeMutableBufferPointer<Float>.allocate(capacity: ts.count * nC)
        defer { buf.deallocate() }
        DispatchQueue.concurrentPerform(iterations: ts.count) { ti in
            let t = ts[ti]
            for (j, cell) in cells.enumerated() {
                let (r, c) = grid.cell(at: cell)
                var s = t.bestScore(level: level, row: r, col: c, window: st.window)
                if !poster.edgeOK(t.flats, row: r, col: c) { s -= st.edgePenalty }
                buf[ti * nC + j] = s
            }
        }
        var out: [Int: (score: Float, orientation: Int)] = [:]
        for (j, cell) in cells.enumerated() {
            var bestScore = -Float.infinity, bestK = 0
            for ti in 0..<ts.count where buf[ti * nC + j] > bestScore {
                bestScore = buf[ti * nC + j]
                bestK = ts[ti].orientation
            }
            out[cell] = (score: bestScore, orientation: bestK)
        }
        return out
    }
}
