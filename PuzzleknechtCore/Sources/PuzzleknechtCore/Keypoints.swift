import Foundation
import opencv2

/// Markante Bildpunkte (SIFT) im Motiv. Ein Teil wird über übereinstimmende Bildpunkte gefunden:
/// unabhängig von der Drehung und robust gegen kleine Verschiebungen und Farbunterschiede
/// zwischen Poster und Puzzle. Findet das Verfahren keine stimmige Lage, gibt es keine Antwort.
/// In sich wiederholenden Mustern (dunkles Laub) kann es sich irren; Matcher.locate prüft deshalb
/// gegen den Bildvergleich gegen. Richtige Treffer lagen beim Maßstab zwischen 0,85 und 1,04
/// des erwarteten, ein falscher bei 1,33.
public final class PosterKeypoints: @unchecked Sendable {
    public struct Hit: Equatable {
        public let row: Int
        public let col: Int
        /// Lage k wie bei Candidate (k × 90° gegen den Uhrzeigersinn)
        public let orientation: Int
        /// Übereinstimmende Bildpunkte, die zur gefundenen Lage passen
        public let inliers: Int
        /// Gefundener Maßstab geteilt durch den erwarteten
        public let scaleRatio: Double
        /// Lage der Körpermitte in Zellen (0 = Mitte der ersten Zelle), vor der Kalibrierung
        public var foundRow: Double = 0
        public var foundCol: Double = 0
    }

    /// Mindestzahl stimmiger Bildpunkte für eine Antwort
    public static let minInliers = 4

    public let count: Int
    let width: Int
    let height: Int
    private let xs: [Float]
    private let ys: [Float]
    private let matcher: FlannBasedMatcher
    private let lock = NSLock()
    /// Das Motiv in Graustufen, für den Vergleich in Ausschnitten (8 MB bei 3600 Pixeln Breite)
    private let gray: Mat

    static func makeSIFT() -> SIFT {
        SIFT.create(nfeatures: 0, nOctaveLayers: 3, contrastThreshold: 0.02)
    }

    /// Längste Kachelseite für die Suche nach Bildpunkten. SIFT verdoppelt das Bild intern und legt
    /// eine Bildpyramide in Gleitkomma an; für ein Motiv mit 3600 Pixeln Breite am Stück wären das um
    /// 2 GB Speicher, mehr, als iOS einer App zugesteht. In Kacheln mit Überlappung sind es gut 200 MB,
    /// und 99 % der Bildpunkte sind dieselben wie am Stück (geprüft am Motiv in 2333 Pixeln Breite).
    static let tileSize = 1200
    static let tileOverlap = 64

    /// - Parameter image: entzerrtes Motiv (Werte 0…255)
    public init?(image: RGBImage) {
        let gray = Self.grayMat(image)
        let w = image.width, h = image.height
        let nx = max(1, Int((Double(w) / Double(Self.tileSize)).rounded(.up)))
        let ny = max(1, Int((Double(h) / Double(Self.tileSize)).rounded(.up)))
        let m = Self.tileOverlap
        var xs: [Float] = [], ys: [Float] = []
        var desc: [Float] = []
        var dim = 0
        for ty in 0..<ny {
            for tx in 0..<nx {
                // Kernbereich der Kachel; Bildpunkte zählen nur dort, die Überlappung gibt Umgebung
                let x0 = w * tx / nx, x1 = w * (tx + 1) / nx
                let y0 = h * ty / ny, y1 = h * (ty + 1) / ny
                let ax = max(0, x0 - m), bx = min(w, x1 + m)
                let ay = max(0, y0 - m), by = min(h, y1 + m)
                let tile = gray.submat(rowStart: Int32(ay), rowEnd: Int32(by),
                                       colStart: Int32(ax), colEnd: Int32(bx)).clone()
                let points = NSMutableArray()
                let d = Mat()
                Self.makeSIFT().detectAndCompute(image: tile, mask: Mat(), keypoints: points, descriptors: d)
                let rows = Int(d.rows()), cols = Int(d.cols())
                guard rows > 0, rows == points.count, cols > 0, dim == 0 || cols == dim else { continue }
                dim = cols
                var buf = [Float](repeating: 0, count: rows * cols)
                guard (try? d.get(row: 0, col: 0, data: &buf)) != nil else { continue }
                for (i, element) in points.enumerated() {
                    guard let kp = element as? KeyPoint else { continue }
                    let x = kp.pt.x + Float(ax), y = kp.pt.y + Float(ay)
                    guard x >= Float(x0), x < Float(x1), y >= Float(y0), y < Float(y1) else { continue }
                    xs.append(x)
                    ys.append(y)
                    desc.append(contentsOf: buf[(i * cols)..<((i + 1) * cols)])
                }
            }
        }
        guard xs.count >= 10, dim > 0 else { return nil }
        let data = desc.withUnsafeBufferPointer { Data(buffer: $0) }
        let descriptors = Mat(rows: Int32(xs.count), cols: Int32(dim), type: CvType.CV_32F, data: data)
        let matcher = FlannBasedMatcher.create()
        matcher.add(descriptors: [descriptors])
        matcher.train()
        self.xs = xs
        self.ys = ys
        self.count = xs.count
        self.width = image.width
        self.height = image.height
        self.matcher = matcher
        self.gray = gray
    }

    /// Mindestzahl stimmiger Bildpunkte, damit der Vergleich in Ausschnitten einen Platz nach vorn holt
    public static let localMinInliers = 8
    /// … und so viel mehr als der beste nicht überlappende Ausschnitt. Das dunkle Laub hatte 18 gegen 6
    /// und mit Versatz 17 gegen 8 (dieselbe Art Laub an anderer Stelle); im Testsatz hätte auch das
    /// Doppelte keinen falschen Platz nach vorn geholt, den Ausschlag gibt die Mindestzahl von 8.
    public static let localMargin = 2.0

    /// Vergleich in Ausschnitten für unsichere Teile: Teil und je ein Ausschnitt von 3 × 3 Zellen um
    /// die gefundenen Lagen werden auf dieselbe Größe gebracht und dreifach vergrößert; dann findet SIFT
    /// auch in Teilen mit wenig Zeichnung genug Bildpunkte. Im Test bestätigte das Verfahren dunkles Laub
    /// und Ocker (21 und 16 stimmige Punkte, die anderen Ausschnitte 0 und 4) und holte nie einen
    /// falschen Platz nach vorn, solange es mindestens 8 Punkte und das Doppelte des besten
    /// nicht überlappenden Ausschnitts verlangt. Bei gleichförmigen Teilen (Wasser, Himmel) findet es nichts.
    /// - Parameters:
    ///   - centers: Körpermitten im Motiv in Pixeln
    /// Ergebnis für einen Ausschnitt: stimmige Bildpunkte und, falls gefunden, die Lage der Körpermitte
    /// des Teils im Motiv in Zellen (wie `FreeSearchIndex.Hit.row/col`, vor der Kalibrierung).
    public struct LocalMatch {
        public var inliers = 0
        public var foundRow: Double?
        public var foundCol: Double?
        /// Lage des Teils wie `Hit.orientation`, aus der Drehung der Abbildung
        public var orientation: Int?
    }

    /// - Returns: je Ausschnitt die stimmigen Bildpunkte und die genaue Lage des Teils. Die Lage stammt
    ///   aus der Abbildung der Bildpunkte, nicht aus der Mitte des Ausschnitts: Ausschnitte benachbarter
    ///   Zellen überlappen, und ohne genaue Lage landete das Teil sonst in der Nachbarzelle.
    public func localInliers(_ o: PreparedPiece.Orientation, centers: [Point2], cellW: Double, cellH: Double,
                             upscale: Double = 3) -> [LocalMatch] {
        var result = [LocalMatch](repeating: LocalMatch(), count: centers.count)
        let bw = Double(max(1, o.body.width)), bh = Double(max(1, o.body.height))
        let f = upscale * ((cellW / bw) * (cellH / bh)).squareRoot()
        let pw = max(8, Int((Double(o.image.width) * f).rounded()))
        let ph = max(8, Int((Double(o.image.height) * f).rounded()))
        let piece = Mat()
        Imgproc.resize(src: Self.grayMat(o.image), dst: piece, dsize: Size2i(width: Int32(pw), height: Int32(ph)),
                       fx: 0, fy: 0, interpolation: 3)
        let mask = Self.maskMat(o.mask.resizedNearest(width: pw, height: ph).eroded(size: 7))
        let sift = SIFT.create(nfeatures: 0, nOctaveLayers: 3, contrastThreshold: 0.01)
        let pp = NSMutableArray(), pd = Mat()
        sift.detectAndCompute(image: piece, mask: mask, keypoints: pp, descriptors: pd)
        var px: [Point2] = []
        for case let kp as KeyPoint in pp { px.append(Point2(x: Double(kp.pt.x), y: Double(kp.pt.y))) }
        guard px.count >= Self.minInliers, Int(pd.rows()) == px.count else { return result }

        for (n, c) in centers.enumerated() {
            let x0 = min(max(0, Int(c.x - 1.5 * cellW)), max(0, width - Int(3 * cellW)))
            let y0 = min(max(0, Int(c.y - 1.5 * cellH)), max(0, height - Int(3 * cellH)))
            let x1 = min(width, x0 + Int(3 * cellW)), y1 = min(height, y0 + Int(3 * cellH))
            guard x1 - x0 >= 8, y1 - y0 >= 8 else { continue }
            let window = Mat()
            Imgproc.resize(src: gray.submat(rowStart: Int32(y0), rowEnd: Int32(y1),
                                            colStart: Int32(x0), colEnd: Int32(x1)).clone(),
                           dst: window, dsize: Size2i(width: 0, height: 0), fx: upscale, fy: upscale,
                           interpolation: 2)
            let wp = NSMutableArray(), wd = Mat()
            sift.detectAndCompute(image: window, mask: Mat(), keypoints: wp, descriptors: wd)
            var wx: [Point2] = []
            for case let kp as KeyPoint in wp { wx.append(Point2(x: Double(kp.pt.x), y: Double(kp.pt.y))) }
            guard wx.count >= Self.minInliers, Int(wd.rows()) == wx.count else { continue }
            let m = FlannBasedMatcher.create()
            m.add(descriptors: [wd])
            m.train()
            let matches = NSMutableArray()
            m.knnMatch(queryDescriptors: pd, matches: matches, k: 2)
            var src: [Point2] = [], dst: [Point2] = []
            for case let pair as NSArray in matches {
                guard pair.count == 2, let a = pair[0] as? DMatch, let b = pair[1] as? DMatch,
                      a.distance < 0.85 * b.distance else { continue }
                let q = Int(a.queryIdx), t = Int(a.trainIdx)
                guard q >= 0, q < px.count, t >= 0, t < wx.count else { continue }
                src.append(px[q])
                dst.append(wx[t])
            }
            guard src.count >= Self.minInliers,
                  let fit = Similarity.ransac(src: src, dst: dst, threshold: 8, scales: 0.75...1.33) else { continue }
            // Körpermitte des Teils (im vergrößerten Teilbild) in den Ausschnitt und zurück ins Motiv
            let pc = fit.model.apply(Point2(x: o.body.centerX * Double(pw) / Double(o.image.width),
                                            y: o.body.centerY * Double(ph) / Double(o.image.height)))
            let px = Double(x0) + pc.x / upscale, py = Double(y0) + pc.y / upscale
            let k = ((Int((-fit.model.angleDegrees / 90).rounded()) % 4) + 4) % 4
            result[n] = LocalMatch(inliers: fit.inliers, foundRow: py / cellH - 0.5, foundCol: px / cellW - 0.5,
                                   orientation: k)
        }
        return result
    }

    /// Wählt aus den Ergebnissen von `localInliers` den Ausschnitt, der klar vorn liegt.
    /// - Parameter cells: Zelle je Ausschnitt. Die Ausschnitte sind 3 × 3 Zellen groß; liegen zwei
    ///   Zellen weniger als 3 Zellen auseinander, überlappen ihre Ausschnitte und finden dieselben
    ///   Punkte. Als Zweitbester zählen nur Ausschnitte ohne Überlappung. (Mit 30 statt 10 Zellen
    ///   verlor das dunkle Laub sonst seine 17 Punkte gegen einen überlappenden Ausschnitt.)
    public static func localWinner(_ inliers: [Int], cells: [(row: Int, col: Int)]? = nil) -> Int? {
        guard let best = inliers.indices.max(by: { inliers[$0] < inliers[$1] }) else { return nil }
        let second = inliers.indices.filter { j in
            guard j != best else { return false }
            guard let cells, cells.count == inliers.count else { return true }
            return max(abs(cells[j].row - cells[best].row), abs(cells[j].col - cells[best].col)) >= 3
        }.map { inliers[$0] }.max() ?? 0
        guard inliers[best] >= localMinInliers,
              Double(inliers[best]) >= localMargin * Double(max(2, second)) else { return nil }
        return best
    }

    /// Sucht die Lage des Teils (ausgerichtete Lage 0) im Motiv.
    public func locate(_ o: PreparedPiece.Orientation, grid: PuzzleGrid) -> Hit? {
        let points = NSMutableArray()
        let descriptors = Mat()
        // Schnittkante und Schatten nicht verwenden
        let mask = o.mask.eroded(size: 9)
        Self.makeSIFT().detectAndCompute(image: Self.grayMat(o.image), mask: Self.maskMat(mask),
                                         keypoints: points, descriptors: descriptors)
        var px: [Float] = [], py: [Float] = []
        for case let kp as KeyPoint in points {
            px.append(kp.pt.x)
            py.append(kp.pt.y)
        }
        guard px.count >= Self.minInliers, Int(descriptors.rows()) == px.count else { return nil }

        let matches = NSMutableArray()
        lock.lock()
        matcher.knnMatch(queryDescriptors: descriptors, matches: matches, k: 2)
        lock.unlock()

        // Verhältnistest nach Lowe: der beste Partner muss deutlich besser sein als der zweitbeste
        var src: [Point2] = [], dst: [Point2] = []
        for case let pair as NSArray in matches {
            guard pair.count == 2, let a = pair[0] as? DMatch, let b = pair[1] as? DMatch,
                  a.distance < 0.8 * b.distance else { continue }
            let q = Int(a.queryIdx), t = Int(a.trainIdx)
            guard q >= 0, q < px.count, t >= 0, t < xs.count else { continue }
            src.append(Point2(x: Double(px[q]), y: Double(py[q])))
            dst.append(Point2(x: Double(xs[t]), y: Double(ys[t])))
        }
        guard src.count >= Self.minInliers else { return nil }

        let cw = Double(width) / Double(grid.cols), ch = Double(height) / Double(grid.rows)
        let expected = (cw * ch).squareRoot() / o.body.size
        guard let fit = Similarity.ransac(src: src, dst: dst, threshold: max(4, 0.08 * cw),
                                          scales: (0.8 * expected)...(1.25 * expected)),
              fit.inliers >= Self.minInliers else { return nil }
        let center = fit.model.apply(Point2(x: o.body.centerX, y: o.body.centerY))
        let row = Int((center.y / ch).rounded(.down)), col = Int((center.x / cw).rounded(.down))
        guard (0..<grid.rows).contains(row), (0..<grid.cols).contains(col) else { return nil }
        // Winkel im Bild (y nach unten): positiv = im Uhrzeigersinn; Lage k dreht gegen den Uhrzeigersinn
        let k = ((Int((-fit.model.angleDegrees / 90).rounded()) % 4) + 4) % 4
        return Hit(row: row, col: col, orientation: k, inliers: fit.inliers,
                   scaleRatio: fit.model.scale / expected,
                   foundRow: center.y / ch - 0.5, foundCol: center.x / cw - 0.5)
    }

    static func grayMat(_ img: RGBImage) -> Mat {
        let n = img.width * img.height
        var bytes = [UInt8](repeating: 0, count: n)
        let r = img.r.data, g = img.g.data, b = img.b.data
        for i in 0..<n {
            let v = 0.299 * r[i] + 0.587 * g[i] + 0.114 * b[i]
            bytes[i] = UInt8(max(0, min(255, v.rounded())))
        }
        return Mat(rows: Int32(img.height), cols: Int32(img.width), type: CvType.CV_8UC1, data: Data(bytes))
    }

    static func maskMat(_ m: Plane) -> Mat {
        let bytes = m.data.map { $0 > 0.5 ? UInt8(255) : UInt8(0) }
        return Mat(rows: Int32(m.height), cols: Int32(m.width), type: CvType.CV_8UC1, data: Data(bytes))
    }
}

public struct Point2: Equatable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
}

/// Ähnlichkeitsabbildung (Drehung, Maßstab, Verschiebung): x' = a·x − b·y + tx, y' = b·x + a·y + ty.
public struct Similarity: Equatable {
    public var a: Double, b: Double, tx: Double, ty: Double

    public var scale: Double { (a * a + b * b).squareRoot() }
    /// Drehwinkel im Bild (y nach unten), positiv = im Uhrzeigersinn
    public var angleDegrees: Double { atan2(b, a) * 180 / .pi }

    public func apply(_ p: Point2) -> Point2 {
        Point2(x: a * p.x - b * p.y + tx, y: b * p.x + a * p.y + ty)
    }

    /// Exakt aus zwei Punktpaaren.
    static func from(_ s1: Point2, _ s2: Point2, _ d1: Point2, _ d2: Point2) -> Similarity? {
        let sx = s2.x - s1.x, sy = s2.y - s1.y, dx = d2.x - d1.x, dy = d2.y - d1.y
        let den = sx * sx + sy * sy
        guard den > 1e-6 else { return nil }
        let a = (dx * sx + dy * sy) / den, b = (dy * sx - dx * sy) / den
        return Similarity(a: a, b: b, tx: d1.x - (a * s1.x - b * s1.y), ty: d1.y - (b * s1.x + a * s1.y))
    }

    /// Kleinste Quadrate über alle Paare.
    static func leastSquares(_ src: [Point2], _ dst: [Point2]) -> Similarity? {
        let n = Double(src.count)
        guard src.count >= 2 else { return nil }
        let msx = src.map(\.x).reduce(0, +) / n, msy = src.map(\.y).reduce(0, +) / n
        let mdx = dst.map(\.x).reduce(0, +) / n, mdy = dst.map(\.y).reduce(0, +) / n
        var num1 = 0.0, num2 = 0.0, den = 0.0
        for i in 0..<src.count {
            let sx = src[i].x - msx, sy = src[i].y - msy, dx = dst[i].x - mdx, dy = dst[i].y - mdy
            num1 += sx * dx + sy * dy
            num2 += sx * dy - sy * dx
            den += sx * sx + sy * sy
        }
        guard den > 1e-6 else { return nil }
        let a = num1 / den, b = num2 / den
        return Similarity(a: a, b: b, tx: mdx - (a * msx - b * msy), ty: mdy - (b * msx + a * msy))
    }

    /// RANSAC: die Abbildung mit den meisten passenden Paaren, deren Maßstab im erlaubten Bereich liegt.
    static func ransac(src: [Point2], dst: [Point2], threshold: Double, scales: ClosedRange<Double>,
                       iterations: Int = 3000) -> (model: Similarity, inliers: Int)? {
        let n = src.count
        guard n >= 2 else { return nil }
        let t2 = threshold * threshold
        func inlierMask(_ m: Similarity) -> [Bool] {
            (0..<n).map { i in
                let p = m.apply(src[i])
                let dx = p.x - dst[i].x, dy = p.y - dst[i].y
                return dx * dx + dy * dy <= t2
            }
        }
        // Paare: alle, wenn es wenige sind, sonst zufällig (fester Startwert, damit Ergebnisse gleich bleiben)
        var pairs: [(Int, Int)] = []
        if n * (n - 1) / 2 <= iterations {
            for i in 0..<n { for j in (i + 1)..<n { pairs.append((i, j)) } }
        } else {
            var rng = SplitMix64(seed: 0x5EED)
            while pairs.count < iterations {
                let i = Int(rng.next() % UInt64(n)), j = Int(rng.next() % UInt64(n))
                if i != j { pairs.append((i, j)) }
            }
        }
        var best: (model: Similarity, count: Int)?
        for (i, j) in pairs {
            guard let m = from(src[i], src[j], dst[i], dst[j]), scales.contains(m.scale) else { continue }
            let c = inlierMask(m).filter { $0 }.count
            if c > (best?.count ?? 1) { best = (m, c) }
        }
        guard var result = best else { return nil }
        // Nachbessern mit allen passenden Paaren
        for _ in 0..<2 {
            let mask = inlierMask(result.model)
            let s = (0..<n).filter { mask[$0] }
            guard let refined = leastSquares(s.map { src[$0] }, s.map { dst[$0] }),
                  scales.contains(refined.scale) else { break }
            let c = inlierMask(refined).filter { $0 }.count
            if c >= result.count { result = (refined, c) } else { break }
        }
        return (result.model, result.count)
    }
}

/// Kleiner, reproduzierbarer Zufallsgenerator.
struct SplitMix64 {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
