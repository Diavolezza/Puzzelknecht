import Foundation
import opencv2

/// Freie Suche: Das Teil wird ohne Raster über das ganze Motiv geschoben (masked normalized
/// cross-correlation über OpenCV), erst auf halber Auflösung, dann fein an den besten Stellen.
/// Ergebnis ist die Lage der Teilmitte in Zelleinheiten; welche Zelle das ist, entscheidet
/// erst `GridCalibration`.
///
/// Hintergrund: Poster und Puzzle decken sich nicht genau. Beim King-Arthur-Puzzle liegt das
/// Motiv auf dem Poster bis zu einer halben Zelle versetzt (oben 0,47 Zellen, unten 0,09).
/// Die frühere Suche in einem Fenster von ±0,3 Zellen um jede Zellmitte fand die richtige
/// Stelle deshalb oft gar nicht (3 von 14 echten Teilen); die freie Suche fand 8 bis 10 von 14.
final class FreeSearchIndex: @unchecked Sendable {
    struct Hit {
        let score: Float
        /// Lage der Körpermitte in Zellen (0 = Mitte der ersten Zelle)
        let row: Double
        let col: Double
        let orientation: Int
    }

    let full: Mat      // logarithmiert, Gauß 1,5
    let half: Mat      // logarithmiert, Gauß 1,2, halbe Größe
    /// `full` mit wiederholtem Rand, für die Suche entlang der Motivkanten
    let padded: Mat
    let pad: Int
    let width: Int
    let height: Int

    init(image: RGBImage) {
        let logImg = Self.mat(image, logarithmic: true)
        let f = Mat()
        Imgproc.GaussianBlur(src: logImg, dst: f, ksize: Size2i(width: 0, height: 0), sigmaX: 1.5)
        let b = Mat()
        Imgproc.GaussianBlur(src: logImg, dst: b, ksize: Size2i(width: 0, height: 0), sigmaX: 1.2)
        let h = Mat()
        Imgproc.resize(src: b, dst: h, dsize: Size2i(width: 0, height: 0), fx: 0.5, fy: 0.5, interpolation: 3)
        full = f
        half = h
        width = image.width
        height = image.height
        let p = max(4, min(image.width, image.height) / 50)
        let fp = Mat()
        Core.copyMakeBorder(src: f, dst: fp, top: Int32(p), bottom: Int32(p), left: Int32(p), right: Int32(p),
                            borderType: BorderTypes(rawValue: 1)!)
        padded = fp
        pad = p
    }

    /// Randteile: In jeder Lage, in der eine gerade Kante außen liegt, wird das Teil nur im
    /// passenden Randstreifen des Motivs gesucht (1,7 Zellen breit; bei Ecken nur in der Ecke).
    /// Das sind wenige Dutzend Stellen statt des ganzen Motivs.
    func searchEdges(_ piece: PreparedPiece, cellW: Double, cellH: Double,
                     scales: [Double] = [0.92, 1.0, 1.08], perTemplate: Int = 6) -> [Hit] {
        var hits: [Hit] = []
        let band = 1.7
        for (k, o) in piece.orientations.enumerated() where o.flats.any {
            // Suchbereich im Motiv (ohne Rand), dann um den Rand erweitert
            var x0 = 0.0, x1 = Double(width), y0 = 0.0, y1 = Double(height)
            if o.flats.top { y1 = min(y1, band * cellH) }
            if o.flats.bottom { y0 = max(y0, Double(height) - band * cellH) }
            if o.flats.left { x1 = min(x1, band * cellW) }
            if o.flats.right { x0 = max(x0, Double(width) - band * cellW) }
            guard x1 > x0, y1 > y0 else { continue }
            let bw = Double(max(1, o.body.width)), bh = Double(max(1, o.body.height))
            for s in scales {
                let factor = s * ((cellW / bw) * (cellH / bh)).squareRoot()
                let (t, m) = Self.template(o, factor: factor)
                let tw = Int(t.cols()), th = Int(t.rows())
                // Bereich in `padded`: die Schablone muss ganz hineinpassen
                let rx0 = Int(x0), ry0 = Int(y0)
                let rx1 = min(width + 2 * pad, Int(x1) + 2 * pad + tw)
                let ry1 = min(height + 2 * pad, Int(y1) + 2 * pad + th)
                guard rx1 - rx0 > tw, ry1 - ry0 > th else { continue }
                let roi = padded.submat(rowStart: Int32(ry0), rowEnd: Int32(ry1),
                                        colStart: Int32(rx0), colEnd: Int32(rx1))
                let r = Mat()
                Imgproc.matchTemplate(image: roi, templ: t, result: r, method: TemplateMatchModes(rawValue: 5)!, mask: m)
                for p in Self.localMaxima(r, count: perTemplate) {
                    let cx = Double(rx0 + p.x - pad) + o.body.centerX * factor
                    let cy = Double(ry0 + p.y - pad) + o.body.centerY * factor
                    hits.append(Hit(score: p.v, row: cy / cellH - 0.5, col: cx / cellW - 0.5, orientation: k))
                }
            }
        }
        return hits
    }

    /// - Parameters:
    ///   - cellW, cellH: Zellgröße im Motiv (Pixel)
    ///   - scales: Maßstäbe relativ zur erwarteten Teilgröße
    ///   - perTemplate: lokale Maxima je Lage und Maßstab aus der groben Stufe
    ///   - refine: so viele Stellen werden fein nachgerechnet
    func search(_ piece: PreparedPiece, cellW: Double, cellH: Double,
                scales: [Double] = [0.85, 0.92, 1.0, 1.08, 1.16],
                perTemplate: Int = 15, refine: Int = 80, coarseScale: Double = 0.5) -> [Hit] {
        // grobe Stufe: halbe Auflösung (schnell) oder volle (gründlich)
        let coarseImage = coarseScale < 1 ? half : full
        struct Coarse { let score: Float; let k: Int; let factor: Double; let x: Int; let y: Int }
        var coarse: [Coarse] = []
        var templates: [String: (t: Mat, m: Mat)] = [:]
        func template(_ k: Int, _ factor: Double) -> (t: Mat, m: Mat) {
            let key = "\(k)-\(factor)"
            if let c = templates[key] { return c }
            let o = piece.orientations[k]
            let c = Self.template(o, factor: factor)
            templates[key] = c
            return c
        }

        for (k, o) in piece.orientations.enumerated() {
            let bw = Double(max(1, o.body.width)), bh = Double(max(1, o.body.height))
            for s in scales {
                let factor = s * ((cellW / bw) * (cellH / bh)).squareRoot()
                let (t, m) = coarseScale < 1 ? Self.template(o, factor: factor * coarseScale) : template(k, factor)
                guard t.rows() >= 4, t.cols() >= 4, t.rows() < coarseImage.rows(), t.cols() < coarseImage.cols() else { continue }
                let r = Mat()
                Imgproc.matchTemplate(image: coarseImage, templ: t, result: r,
                                      method: TemplateMatchModes(rawValue: 5)!, mask: m)
                for p in Self.localMaxima(r, count: perTemplate) {
                    coarse.append(Coarse(score: p.v, k: k, factor: factor,
                                         x: Int(Double(p.x) / coarseScale), y: Int(Double(p.y) / coarseScale)))
                }
            }
        }
        coarse.sort { $0.score > $1.score }

        var hits: [Hit] = []
        for c in coarse.prefix(refine) {
            let o = piece.orientations[c.k]
            let (t, m) = template(c.k, c.factor)
            let tw = Int(t.cols()), th = Int(t.rows())
            let pad = 8
            let x0 = max(0, c.x - pad), y0 = max(0, c.y - pad)
            let x1 = min(width, c.x + tw + pad), y1 = min(height, c.y + th + pad)
            guard x1 - x0 >= tw, y1 - y0 >= th else { continue }
            let roi = full.submat(rowStart: Int32(y0), rowEnd: Int32(y1), colStart: Int32(x0), colEnd: Int32(x1))
            let r = Mat()
            Imgproc.matchTemplate(image: roi, templ: t, result: r, method: TemplateMatchModes(rawValue: 5)!, mask: m)
            guard let best = Self.localMaxima(r, count: 1).first else { continue }
            let cx = Double(x0 + best.x) + o.body.centerX * c.factor
            let cy = Double(y0 + best.y) + o.body.centerY * c.factor
            hits.append(Hit(score: best.v, row: cy / cellH - 0.5, col: cx / cellW - 0.5, orientation: c.k))
        }
        return hits.sorted { $0.score > $1.score }
    }

    // MARK: - Hilfen

    /// RGB-Bild (0…255) als 3-kanalige Float-Matrix, wahlweise logarithmiert (Farbstich wird zur Konstante).
    static func mat(_ img: RGBImage, logarithmic: Bool) -> Mat {
        let n = img.width * img.height
        var buf = [Float](repeating: 0, count: n * 3)
        let r = img.r.data, g = img.g.data, b = img.b.data
        for i in 0..<n {
            buf[3 * i] = logarithmic ? log1p(max(0, r[i])) : r[i]
            buf[3 * i + 1] = logarithmic ? log1p(max(0, g[i])) : g[i]
            buf[3 * i + 2] = logarithmic ? log1p(max(0, b[i])) : b[i]
        }
        let data = buf.withUnsafeBufferPointer { Data(buffer: $0) }
        return Mat(rows: Int32(img.height), cols: Int32(img.width), type: CvType.CV_32FC3, data: data)
    }

    /// Schablone und Maske (3 Kanäle, Rand um ein Pixel abgetragen) im Maßstab `factor`.
    static func template(_ o: PreparedPiece.Orientation, factor: Double) -> (t: Mat, m: Mat) {
        let src = mat(o.image, logarithmic: true)
        let w = max(1, Int((Double(o.image.width) * factor).rounded()))
        let h = max(1, Int((Double(o.image.height) * factor).rounded()))
        let t = Mat()
        Imgproc.resize(src: src, dst: t, dsize: Size2i(width: Int32(w), height: Int32(h)), fx: 0, fy: 0,
                       interpolation: factor < 1 ? 3 : 1)
        // Maske: nächster Nachbar, dann ein Pixel abtragen, auf 3 Kanäle
        let small = o.mask.resizedNearest(width: w, height: h).eroded(size: 3)
        var mb = [Float](repeating: 0, count: w * h * 3)
        for i in 0..<(w * h) where small.data[i] > 0.5 {
            mb[3 * i] = 1; mb[3 * i + 1] = 1; mb[3 * i + 2] = 1
        }
        let data = mb.withUnsafeBufferPointer { Data(buffer: $0) }
        return (t, Mat(rows: Int32(h), cols: Int32(w), type: CvType.CV_32FC3, data: data))
    }

    /// Die `count` höchsten lokalen Maxima (Blöcke von 4 × 4, Nachbarblöcke unterdrückt).
    static func localMaxima(_ r: Mat, count: Int) -> [(x: Int, y: Int, v: Float)] {
        let w = Int(r.cols()), h = Int(r.rows())
        guard w > 0, h > 0 else { return [] }
        var v = [Float](repeating: 0, count: w * h)
        _ = try? r.get(row: 0, col: 0, data: &v)
        let bs = 4
        let bw = (w + bs - 1) / bs, bh = (h + bs - 1) / bs
        var bestV = [Float](repeating: -2, count: bw * bh)
        var bestI = [Int](repeating: -1, count: bw * bh)
        for y in 0..<h {
            for x in 0..<w {
                var s = v[y * w + x]
                if !s.isFinite { s = -2 }
                let b = (y / bs) * bw + x / bs
                if s > bestV[b] { bestV[b] = s; bestI[b] = y * w + x }
            }
        }
        var out: [(x: Int, y: Int, v: Float)] = []
        for by in 0..<bh {
            for bx in 0..<bw {
                let b = by * bw + bx
                let s = bestV[b]
                guard s > -1, bestI[b] >= 0 else { continue }
                var isMax = true
                for dy in -1...1 where isMax {
                    for dx in -1...1 where !(dx == 0 && dy == 0) {
                        let nx = bx + dx, ny = by + dy
                        if nx >= 0, ny >= 0, nx < bw, ny < bh, bestV[ny * bw + nx] > s { isMax = false; break }
                    }
                }
                if isMax { out.append((bestI[b] % w, bestI[b] / w, s)) }
            }
        }
        out.sort { $0.v > $1.v }
        return Array(out.prefix(count))
    }
}

/// Wie die gefundene Lage im Motiv auf die Zellen des Puzzles abgebildet wird.
///
/// Poster und Puzzle sind gegeneinander versetzt (beim King-Arthur-Puzzle um knapp 0,4 Zellen).
/// Jedes Teil sitzt im Puzzle genau in einer Zellmitte; wird ein Teil sicher gefunden, verrät der
/// Nachkommaanteil seiner gefundenen Lage den Versatz. Der Versatz ist deshalb der (gewichtete)
/// Kreismittelwert dieser Nachkommaanteile über alle sicher gefundenen Teile, ohne dass jemand
/// bestätigen oder zählen muss. Annahme: der Versatz ist kleiner als eine halbe Zelle.
public struct GridCalibration: Codable, Equatable, Sendable {
    /// Ein sicher gefundenes oder bestätigtes Teil.
    public struct Observation: Codable, Equatable, Sendable {
        /// Gefundene Lage der Teilmitte in Zellen (0 = Mitte der ersten Zelle)
        public var foundRow: Double
        public var foundCol: Double
        /// Zelle, der das Teil zugeordnet wurde (bei bestätigten Teilen die richtige)
        public var row: Int
        public var col: Int
        /// Gewicht: Wahrscheinlichkeit des Treffers, bestätigte Teile 2
        public var weight: Double?
        public init(foundRow: Double, foundCol: Double, row: Int, col: Int, weight: Double? = nil) {
            self.foundRow = foundRow; self.foundCol = foundCol; self.row = row; self.col = col; self.weight = weight
        }
    }

    /// Gefundene Lage minus Zelle, in Zellen (zwischen −0,5 und 0,5)
    public var rowOffset: Double
    public var colOffset: Double
    /// Ob der Versatz schon aus mindestens zwei Teilen bestimmt ist
    public var isKnown: Bool

    public init(rowOffset: Double = 0, colOffset: Double = 0, isKnown: Bool = false) {
        self.rowOffset = rowOffset
        self.colOffset = colOffset
        self.isKnown = isKnown
    }

    /// Kreismittelwert der Nachkommaanteile; ab zwei Teilen gilt der Versatz als bekannt.
    public init(observations: [Observation]) {
        guard observations.count >= 2 else { self.init(); return }
        func phase(_ v: [(Double, Double)]) -> Double {
            var s = 0.0, c = 0.0
            for (x, w) in v {
                s += w * sin(2 * .pi * x)
                c += w * cos(2 * .pi * x)
            }
            return atan2(s, c) / (2 * .pi)
        }
        let w = observations.map { $0.weight ?? 1 }
        self.init(rowOffset: phase(Array(zip(observations.map(\.foundRow), w))),
                  colOffset: phase(Array(zip(observations.map(\.foundCol), w))),
                  isKnown: true)
    }

    /// Zelle zu einer gefundenen Lage (nächste Zellmitte nach Abzug des Versatzes).
    public func cell(row: Double, col: Double) -> (row: Int, col: Int) {
        (Int((row - rowOffset).rounded()), Int((col - colOffset).rounded()))
    }
}
