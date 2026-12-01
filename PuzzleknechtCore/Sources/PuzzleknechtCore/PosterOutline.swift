import Foundation

/// Findet das Motiv (Poster oder Schachteldeckel) auf einem Foto über den Farbabstand zum Untergrund.
///
/// Vorgehen wie im Python-Prototyp: Farben des Untergrunds aus dem Bildrand (bis zu vier, z. B. helle und
/// dunkle Dielen), alles deutlich Abweichende ist Motiv, größte zusammenhängende Fläche, deren vier Ecken.
/// Ecken als Extrempunkte, nicht über gerade Kanten: Poster sind wellig und haben Falze. Funktioniert, solange das Motiv
/// sich farblich vom Tisch abhebt und nicht über den Bildrand hinausragt.
public enum PosterOutline {
    public struct Point: Equatable {
        public var x: Double
        public var y: Double
        public init(x: Double, y: Double) { self.x = x; self.y = y }
    }

    /// Ecken in Bildpixeln (Ursprung oben links): oben links, oben rechts, unten rechts, unten links.
    public static func corners(in image: RGBImage, workingSize: Int = 600) -> [Point]? {
        let s = min(1, Double(workingSize) / Double(max(image.width, image.height)))
        let w = max(8, Int(Double(image.width) * s)), h = max(8, Int(Double(image.height) * s))
        let small = image.resized(width: w, height: h).gaussianBlurred(sigma: 1)
        let (L, A, B) = lab(small)

        // Untergrund aus einem schmalen Randstreifen. Der Tisch kann mehrere Töne haben (Dielen,
        // Unterlage, Lichtverlauf): bis zu vier Farben per k-Means, jede mit mindestens 5 % des Rands.
        let b = max(4, Int(0.015 * Double(min(w, h))))
        var border: [Int] = []
        for y in 0..<h {
            for x in 0..<w where x < b || y < b || x >= w - b || y >= h - b { border.append(y * w + x) }
        }
        let centers = tableColors(border.map { (L[$0], A[$0], B[$0]) })
        func dist(_ i: Int) -> Float {
            var best = Float.infinity
            for c in centers {
                let dl = L[i] - c.0, da = A[i] - c.1, db = B[i] - c.2
                best = min(best, dl * dl + da * da + db * db)
            }
            return best.squareRoot()
        }
        func median(_ v: [Float]) -> Float { let s = v.sorted(); return s[s.count / 2] }
        // Streuung robust über den Median (das Motiv kann den Bildrand berühren)
        let spread = median(border.map(dist))
        let thr = max(15, 2.5 * spread)
        var mask = Plane(width: w, height: h)
        for i in 0..<(w * h) where dist(i) > thr { mask.data[i] = 1 }

        // Schließen und Öffnen
        let k = max(5, Int(0.02 * Double(min(w, h))) | 1)
        mask = eroded(dilated(mask, k), k)
        mask = dilated(eroded(mask, k), k)

        // größte zusammenhängende Fläche
        guard let comp = largestComponent(mask), comp.count > Int(0.2 * Double(w * h)) else { return nil }

        // Ecken als Extrempunkte von x+y und x−y (je Zeile genügen der linke und der rechte Rand)
        var left = [Int](repeating: Int.max, count: h), right = [Int](repeating: -1, count: h)
        for i in comp {
            let x = i % w, y = i / w
            if x < left[y] { left[y] = x }
            if x > right[y] { right[y] = x }
        }
        var tl = (v: Double.infinity, p: Point(x: 0, y: 0)), br = (v: -Double.infinity, p: Point(x: 0, y: 0))
        var tr = (v: -Double.infinity, p: Point(x: 0, y: 0)), bl = (v: Double.infinity, p: Point(x: 0, y: 0))
        for y in 0..<h where right[y] >= 0 {
            for x in [left[y], right[y]] {
                let px = Double(x) + 0.5, py = Double(y) + 0.5
                let p = Point(x: px / s, y: py / s)
                if px + py < tl.v { tl = (v: px + py, p: p) }
                if px + py > br.v { br = (v: px + py, p: p) }
                if px - py > tr.v { tr = (v: px - py, p: p) }
                if px - py < bl.v { bl = (v: px - py, p: p) }
            }
        }
        return [tl.p, tr.p, br.p, bl.p]
    }

    /// Maske eines einzelnen Teils über den Farbabstand zum Untergrund – Ersatz, wenn das gelernte
    /// Freistellen von Vision nicht verfügbar ist (Simulator) oder nichts findet. Liefert die Maske in der
    /// Größe von `image` oder nil, wenn keine passende Fläche (1 bis 60 % des Bilds, nicht am Rand) da ist.
    public static func pieceMask(in image: RGBImage, workingSize: Int = 500) -> Plane? {
        let s = min(1, Double(workingSize) / Double(max(image.width, image.height)))
        let w = max(8, Int(Double(image.width) * s)), h = max(8, Int(Double(image.height) * s))
        let small = image.resized(width: w, height: h).gaussianBlurred(sigma: 1)
        let (L, A, B) = lab(small)
        let b = max(3, Int(0.02 * Double(min(w, h))))
        var border: [Int] = []
        for y in 0..<h {
            for x in 0..<w where x < b || y < b || x >= w - b || y >= h - b { border.append(y * w + x) }
        }
        let centers = tableColors(border.map { (L[$0], A[$0], B[$0]) })
        func dist(_ i: Int) -> Float {
            var best = Float.infinity
            for c in centers {
                let dl = L[i] - c.0, da = A[i] - c.1, db = B[i] - c.2
                best = min(best, dl * dl + da * da + db * db)
            }
            return best.squareRoot()
        }
        let bd = border.map(dist).sorted()
        // 90. Perzentil des Rands: Schatten und Lichtverlauf des Untergrunds gelten noch als Untergrund
        let thr = max(12, 1.5 * bd[min(bd.count - 1, Int(0.9 * Double(bd.count)))])
        var mask = Plane(width: w, height: h)
        for i in 0..<(w * h) where dist(i) > thr { mask.data[i] = 1 }
        let k = max(3, Int(0.012 * Double(min(w, h))) | 1)
        mask = eroded(dilated(mask, k), k)
        mask = dilated(eroded(mask, k), k)
        guard let comp = largestComponent(mask) else { return nil }
        let share = Double(comp.count) / Double(w * h)
        guard share > 0.01, share < 0.6 else { return nil }
        var out = Plane(width: w, height: h)
        for i in comp { out.data[i] = 1 }
        // Löcher im Teil (helle Stellen im Motiv, die wie der Tisch aussehen) füllen: alles, was nicht vom
        // Rand aus über Untergrund erreichbar ist, gehört zum Teil.
        let inv = out.mapped { $0 > 0.5 ? 0 : 1 }
        var outside = [Bool](repeating: false, count: w * h)
        var stack = [Int]()
        for i in border where inv.data[i] > 0.5 && !outside[i] { outside[i] = true; stack.append(i) }
        while let i = stack.popLast() {
            let x = i % w, y = i / w
            for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)] where nx >= 0 && ny >= 0 && nx < w && ny < h {
                let j = ny * w + nx
                if inv.data[j] > 0.5 && !outside[j] { outside[j] = true; stack.append(j) }
            }
        }
        for i in 0..<(w * h) where !outside[i] { out.data[i] = 1 }
        guard let box = out.boundingBox, box.x0 > 0, box.y0 > 0, box.x1 < w, box.y1 < h else { return nil }
        return out.resized(width: image.width, height: image.height).thresholded()
    }

    /// Bis zu vier Tischfarben aus den Randpixeln (k-Means, Startwerte nach Helligkeit, deterministisch).
    static func tableColors(_ px: [(Float, Float, Float)], k: Int = 4, minShare: Float = 0.05) -> [(Float, Float, Float)] {
        guard !px.isEmpty else { return [] }
        let order = px.indices.sorted { px[$0].0 < px[$1].0 }
        var c = [0.10, 0.40, 0.70, 0.95].prefix(k).map { px[order[min(order.count - 1, Int($0 * Double(order.count)))]] }
        var label = [Int](repeating: 0, count: px.count)
        func nearest(_ p: (Float, Float, Float)) -> Int {
            var bi = 0, bd = Float.infinity
            for (i, q) in c.enumerated() {
                let d = (p.0 - q.0) * (p.0 - q.0) + (p.1 - q.1) * (p.1 - q.1) + (p.2 - q.2) * (p.2 - q.2)
                if d < bd { bd = d; bi = i }
            }
            return bi
        }
        for _ in 0..<15 {
            var sum = [(Float, Float, Float)](repeating: (0, 0, 0), count: c.count)
            var cnt = [Int](repeating: 0, count: c.count)
            for (j, p) in px.enumerated() {
                let i = nearest(p)
                label[j] = i
                sum[i].0 += p.0; sum[i].1 += p.1; sum[i].2 += p.2; cnt[i] += 1
            }
            for i in c.indices where cnt[i] > 0 {
                c[i] = (sum[i].0 / Float(cnt[i]), sum[i].1 / Float(cnt[i]), sum[i].2 / Float(cnt[i]))
            }
        }
        for (j, p) in px.enumerated() { label[j] = nearest(p) }
        var share = [Int](repeating: 0, count: c.count)
        for l in label { share[l] += 1 }
        let kept = c.indices.filter { Float(share[$0]) >= minShare * Float(px.count) }.map { c[$0] }
        return kept.isEmpty ? c : kept
    }

    /// sRGB → CIELAB, skaliert wie OpenCV bei 8 Bit (L · 2,55; a und b unverändert).
    static func lab(_ img: RGBImage) -> ([Float], [Float], [Float]) {
        let n = img.width * img.height
        var L = [Float](repeating: 0, count: n), A = L, B = L
        func lin(_ c: Float) -> Float {
            let v = c / 255
            return v <= 0.04045 ? v / 12.92 : powf((v + 0.055) / 1.055, 2.4)
        }
        func f(_ t: Float) -> Float { t > 0.008856 ? cbrtf(t) : 7.787 * t + 16.0 / 116.0 }
        for i in 0..<n {
            let r = lin(img.r.data[i]), g = lin(img.g.data[i]), b = lin(img.b.data[i])
            let x = (0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.95047
            let y = 0.2126 * r + 0.7152 * g + 0.0722 * b
            let z = (0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.08883
            let fx = f(x), fy = f(y), fz = f(z)
            L[i] = (116 * fy - 16) * 2.55
            A[i] = 500 * (fx - fy)
            B[i] = 200 * (fy - fz)
        }
        return (L, A, B)
    }

    static func eroded(_ m: Plane, _ k: Int) -> Plane { m.eroded(size: k) }

    static func dilated(_ m: Plane, _ k: Int) -> Plane {
        let inv = m.mapped { $0 > 0.5 ? 0 : 1 }.eroded(size: k)
        return inv.mapped { $0 > 0.5 ? 0 : 1 }
    }

    /// Indizes der größten 4-zusammenhängenden Fläche gesetzter Pixel.
    static func largestComponent(_ m: Plane) -> [Int]? {
        let w = m.width, h = m.height
        var label = [Int32](repeating: 0, count: w * h)
        var best: [Int] = []
        var current: Int32 = 0
        var stack: [Int] = []
        for start in 0..<(w * h) where m.data[start] > 0.5 && label[start] == 0 {
            current += 1
            var comp: [Int] = []
            stack.append(start)
            label[start] = current
            while let i = stack.popLast() {
                comp.append(i)
                let x = i % w, y = i / w
                for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)]
                where nx >= 0 && ny >= 0 && nx < w && ny < h {
                    let j = ny * w + nx
                    if m.data[j] > 0.5 && label[j] == 0 { label[j] = current; stack.append(j) }
                }
            }
            if comp.count > best.count { best = comp }
        }
        return best.isEmpty ? nil : best
    }
}
