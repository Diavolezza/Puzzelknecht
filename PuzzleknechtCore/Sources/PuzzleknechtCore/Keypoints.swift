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

    static func makeSIFT() -> SIFT {
        SIFT.create(nfeatures: 0, nOctaveLayers: 3, contrastThreshold: 0.02)
    }

    /// - Parameter image: entzerrtes Motiv (Werte 0…255)
    public init?(image: RGBImage) {
        let points = NSMutableArray()
        let descriptors = Mat()
        Self.makeSIFT().detectAndCompute(image: Self.grayMat(image), mask: Mat(),
                                         keypoints: points, descriptors: descriptors)
        var xs: [Float] = [], ys: [Float] = []
        for case let kp as KeyPoint in points {
            xs.append(kp.pt.x)
            ys.append(kp.pt.y)
        }
        guard xs.count >= 10, Int(descriptors.rows()) == xs.count else { return nil }
        let m = FlannBasedMatcher.create()
        m.add(descriptors: [descriptors])
        m.train()
        self.xs = xs
        self.ys = ys
        self.count = xs.count
        self.width = image.width
        self.height = image.height
        self.matcher = m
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
