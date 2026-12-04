import Foundation

/// Innerer Rahmen: Viele Poster und Schachteln haben um das eigentliche Puzzlebild einen Rand mit Titel,
/// Logo und oft einer feinen weißen Linie. Gesucht wird innerhalb des gefundenen Posters (oder des ganzen
/// Fotos) eine gerade, kräftige Kante nahe jeder der vier Seiten; nur wenn alle vier überzeugen, gilt der
/// innere Rahmen. Vorbild und Prüfung an echten Fotos: prototyp/rahmen.py, Testfälle in den Unit-Tests.
extension PosterOutline {
    /// Ecken des inneren Rahmens (oben links, oben rechts, unten rechts, unten links) in Bildpixeln von
    /// `image`, oder nil, wenn es keinen klaren inneren Rahmen gibt. `outer` sind die Ecken des Posters.
    public static func innerFrame(in image: RGBImage, outer: [Point], size: Int = 800,
                                  band: Double = 0.25, strips: Int = 24) -> [Point]? {
        guard outer.count == 4 else { return nil }
        func dist(_ a: Point, _ b: Point) -> Double { hypot(a.x - b.x, a.y - b.y) }
        let ar = (dist(outer[0], outer[1]) + dist(outer[3], outer[2]))
            / max(1, dist(outer[0], outer[3]) + dist(outer[1], outer[2]))
        let W = ar >= 1 ? size : max(16, Int(Double(size) * ar))
        let H = ar >= 1 ? max(16, Int(Double(size) / ar)) : size
        let rect = [Point(x: 0, y: 0), Point(x: Double(W), y: 0), Point(x: Double(W), y: Double(H)),
                    Point(x: 0, y: Double(H))]
        // Rechteck → Foto, zum Abtasten und um das Ergebnis zurückzurechnen
        guard let toPhoto = Homography(from: rect, to: outer) else { return nil }

        // Entzerrtes Bild in Lab (bilinear abgetastet), leicht geglättet
        let (L, A, B) = lab(image)
        let iw = image.width, ih = image.height
        var planes = [Plane(width: W, height: H), Plane(width: W, height: H), Plane(width: W, height: H)]
        for y in 0..<H {
            for x in 0..<W {
                let p = toPhoto.apply(Point(x: Double(x) + 0.5, y: Double(y) + 0.5))
                let fx = min(max(p.x - 0.5, 0), Double(iw - 1)), fy = min(max(p.y - 0.5, 0), Double(ih - 1))
                let x0 = Int(fx), y0 = Int(fy), x1 = min(x0 + 1, iw - 1), y1 = min(y0 + 1, ih - 1)
                let tx = Float(fx - Double(x0)), ty = Float(fy - Double(y0))
                let i00 = y0 * iw + x0, i10 = y0 * iw + x1, i01 = y1 * iw + x0, i11 = y1 * iw + x1
                for (k, src) in [L, A, B].enumerated() {
                    let top = src[i00] * (1 - tx) + src[i10] * tx
                    let bottom = src[i01] * (1 - tx) + src[i11] * tx
                    planes[k].data[y * W + x] = top * (1 - ty) + bottom * ty
                }
            }
        }
        planes = planes.map { $0.gaussianBlurred(sigma: 1.2) }

        // Farbgradient quer zur jeweiligen Seite (Sobel, Summe über L, a, b)
        var gx = [Float](repeating: 0, count: W * H), gy = gx
        for y in 1..<(H - 1) {
            for x in 1..<(W - 1) {
                var sx: Float = 0, sy: Float = 0
                for p in planes {
                    let d = p.data
                    let a = d[(y - 1) * W + x - 1], b = d[(y - 1) * W + x], c = d[(y - 1) * W + x + 1]
                    let e = d[y * W + x - 1], f = d[y * W + x + 1]
                    let g = d[(y + 1) * W + x - 1], h = d[(y + 1) * W + x], i = d[(y + 1) * W + x + 1]
                    let dx = (c + 2 * f + i) - (a + 2 * e + g)
                    let dy = (g + 2 * h + i) - (a + 2 * b + c)
                    sx += dx * dx; sy += dy * dy
                }
                gx[y * W + x] = sx.squareRoot(); gy[y * W + x] = sy.squareRoot()
            }
        }

        // Je Seite: in Streifen (ohne die Ecken, dort liegen oft Deko-Teile) bis zu drei kräftige Kanten im
        // Randband als Kandidaten. Gesucht ist eine Gerade, die in den meisten Streifen einen Kandidaten
        // trifft; unter solchen Geraden gilt die innerste (Papierrand außen, Bildrand innen).
        enum Side { case top, bottom, left, right }
        struct Candidate { let t: Double, v: Double, ratio: Double }
        var lines: [Side: (a: Double, b: Double)] = [:]
        for side in [Side.top, .bottom, .left, .right] {
            let horizontal = side == .top || side == .bottom
            let near = side == .top || side == .left
            let n = horizontal ? H : W, m = horizontal ? W : H
            // die äußersten 2 % auslassen: dort liegt die Kante des Posters selbst
            let edge = max(2, Int(0.02 * Double(n)))
            let lo = near ? edge : Int((1 - band) * Double(n))
            let hi = near ? Int(band * Double(n)) : n - edge
            guard hi - lo > 8 else { return nil }
            var perStrip: [[Candidate]] = []
            for k in 0..<strips {
                let a = Int(Double(m) * (0.1 + 0.8 * Double(k) / Double(strips)))
                let b = max(a + 1, Int(Double(m) * (0.1 + 0.8 * Double(k + 1) / Double(strips))))
                var profile = [Float](repeating: 0, count: hi - lo)
                for v in lo..<hi {
                    var s: Float = 0
                    for t in a..<b { s += horizontal ? gy[v * W + t] : gx[t * W + v] }
                    profile[v - lo] = s / Float(b - a)
                }
                let median = max(profile.sorted()[profile.count / 2], 1e-6)
                let top = profile.max() ?? 0
                var found: [Candidate] = []
                for v in profile.indices where profile[v] >= 0.4 * top {
                    let window = profile[max(0, v - 3)...min(profile.count - 1, v + 3)]
                    if profile[v] == window.max() {
                        found.append(Candidate(t: Double(a + b) / 2, v: Double(lo + v),
                                               ratio: Double(profile[v] / median)))
                    }
                }
                perStrip.append(Array(found.sorted { $0.ratio > $1.ratio }.prefix(3)))
            }
            let tolerance = 0.006 * Double(n)
            let all = perStrip.enumerated().flatMap { k, c in c.map { (k, $0) } }
            // Kandidatengeraden durch je zwei Punkte aus verschiedenen Streifen, fast parallel zur Seite
            var found: [(support: Int, pos: Double, slope: Double, match: [Candidate])] = []
            for i in all.indices {
                for j in (i + 1)..<all.count where all[i].0 != all[j].0 {
                    let p = all[i].1, q = all[j].1
                    let a = (q.v - p.v) / (q.t - p.t)
                    guard abs(a) <= 0.05 else { continue }
                    let b = p.v - a * p.t
                    var match: [Candidate] = []
                    for c in perStrip {
                        if let hit = c.min(by: { abs($0.v - (a * $0.t + b)) < abs($1.v - (a * $1.t + b)) }),
                           abs(hit.v - (a * hit.t + b)) < tolerance { match.append(hit) }
                    }
                    let mid = a * Double(m) / 2 + b
                    found.append((match.count, near ? mid : -mid, a, match))
                }
            }
            // gut gestützt (mindestens 60 % der Streifen und drei Viertel der besten), davon die innerste;
            // liegen mehrere fast gleich weit innen (zwei Kanten einer feinen Linie), die am besten gestützte
            let most = found.map(\.support).max() ?? 0
            let ok = found.filter { Double($0.support) >= max(0.6 * Double(strips), 0.75 * Double(most)) }
            guard let innermost = ok.map(\.pos).max() else { return nil }
            guard let chosen = ok.filter({ innermost - $0.pos < 2 * tolerance })
                .max(by: { ($0.support, -abs($0.slope)) < ($1.support, -abs($1.slope)) }) else { return nil }
            let ratios = chosen.match.map(\.ratio).sorted()
            guard ratios[ratios.count / 2] >= 3,
                  let fit = leastSquares(chosen.match.map { ($0.t, $0.v) }) else { return nil }
            lines[side] = fit
        }

        // Ecken: oben/unten sind y = a·x + b, links/rechts x = a·y + b
        func corner(_ h: Side, _ v: Side) -> Point? {
            guard let lh = lines[h], let lv = lines[v] else { return nil }
            let d = 1 - lh.a * lv.a
            guard abs(d) > 1e-6 else { return nil }
            let y = (lh.a * lv.b + lh.b) / d
            return Point(x: lv.a * y + lv.b, y: y)
        }
        guard let tl = corner(.top, .left), let tr = corner(.top, .right),
              let br = corner(.bottom, .right), let bl = corner(.bottom, .left) else { return nil }
        // Fläche (Schnürsenkelformel): ein innerer Rahmen nimmt den größten Teil des Posters ein
        let q = [tl, tr, br, bl]
        var area = 0.0
        for i in 0..<4 { let j = (i + 1) % 4; area += q[i].x * q[j].y - q[j].x * q[i].y }
        guard abs(area) / 2 >= 0.35 * Double(W * H) else { return nil }
        return q.map { toPhoto.apply($0) }
    }

    /// Ausgleichsgerade v = a·t + b
    static func leastSquares(_ pts: [(Double, Double)]) -> (a: Double, b: Double)? {
        guard pts.count >= 2 else { return nil }
        let n = Double(pts.count)
        let mt = pts.reduce(0) { $0 + $1.0 } / n, mv = pts.reduce(0) { $0 + $1.1 } / n
        var stt = 0.0, stv = 0.0
        for p in pts { stt += (p.0 - mt) * (p.0 - mt); stv += (p.0 - mt) * (p.1 - mv) }
        let a = stt > 0 ? stv / stt : 0
        return (a, mv - a * mt)
    }
}

/// Projektive Abbildung zwischen zwei Vierecken (aus vier Punktpaaren)
struct Homography {
    let h: [Double]   // 3×3, zeilenweise, h[8] = 1

    init?(from src: [PosterOutline.Point], to dst: [PosterOutline.Point]) {
        guard src.count == 4, dst.count == 4 else { return nil }
        // 8 Gleichungen für h0…h7
        var m = [[Double]](repeating: [Double](repeating: 0, count: 9), count: 8)
        for i in 0..<4 {
            let x = src[i].x, y = src[i].y, u = dst[i].x, v = dst[i].y
            m[2 * i] = [x, y, 1, 0, 0, 0, -u * x, -u * y, u]
            m[2 * i + 1] = [0, 0, 0, x, y, 1, -v * x, -v * y, v]
        }
        // Gauß-Elimination mit Pivotsuche
        for c in 0..<8 {
            guard let p = (c..<8).max(by: { abs(m[$0][c]) < abs(m[$1][c]) }), abs(m[p][c]) > 1e-12 else { return nil }
            m.swapAt(c, p)
            for r in 0..<8 where r != c {
                let f = m[r][c] / m[c][c]
                if f != 0 { for k in c..<9 { m[r][k] -= f * m[c][k] } }
            }
        }
        h = (0..<8).map { m[$0][8] / m[$0][$0] } + [1]
    }

    func apply(_ p: PosterOutline.Point) -> PosterOutline.Point {
        let w = h[6] * p.x + h[7] * p.y + h[8]
        return PosterOutline.Point(x: (h[0] * p.x + h[1] * p.y + h[2]) / w, y: (h[3] * p.x + h[4] * p.y + h[5]) / w)
    }
}
