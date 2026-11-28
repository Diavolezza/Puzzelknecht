import Foundation

/// Gerade Außenkanten eines Teils (Randteil).
public struct Flats: Equatable {
    public var top = false, bottom = false, left = false, right = false
    public var any: Bool { top || bottom || left || right }
}

/// Körper eines Teils ohne Nasen, in Pixeln der jeweiligen Maske (x1, y1 exklusiv).
public struct BodyRect: Equatable {
    public var x0: Int, y0: Int, x1: Int, y1: Int
    public var width: Int { x1 - x0 }
    public var height: Int { y1 - y0 }
    public var centerX: Double { Double(x0 + x1) / 2 }
    public var centerY: Double { Double(y0 + y1) / 2 }
    /// Kantenlänge eines flächengleichen Quadrats (passt zu rechteckigen Zellen)
    public var size: Double { (Double(width) * Double(height)).squareRoot() }
}

public enum PieceShape {
    /// Schärfe der Kantenprofile: groß, wenn gerade Kanten genau achsparallel liegen.
    static func profileSharpness(_ m: Plane) -> Double {
        let (cols, rows) = m.profiles
        var s = 0.0
        for i in 1..<cols.count { let d = Double(cols[i] - cols[i - 1]); s += d * d }
        for i in 1..<rows.count { let d = Double(rows[i] - rows[i - 1]); s += d * d }
        return s
    }

    static func limitedMask(_ m: Plane, maxSide: Int) -> Plane {
        let s = Double(maxSide) / Double(max(m.width, m.height))
        if s >= 1 { return m }
        return m.resized(width: max(1, Int(Double(m.width) * s)), height: max(1, Int(Double(m.height) * s)))
    }

    /// Winkel (Grad, -45…45), um den die Maske gedreht werden muss, damit das Teil achsparallel liegt.
    /// Grob in 3°-Schritten, fein in 0,25°-Schritten.
    public static func alignmentAngle(mask: Plane) -> Double {
        let coarse = limitedMask(mask, maxSide: 120)
        var best = (score: -1.0, angle: 0.0)
        var a = -45.0
        while a < 45 {
            let s = profileSharpness(coarse.rotated(degrees: a))
            if s > best.score { best = (s, a) }
            a += 3
        }
        let fine = limitedMask(mask, maxSide: 300)
        let center = best.angle
        best = (-1, center)
        a = center - 3
        while a <= center + 3 + 1e-9 {
            let s = profileSharpness(fine.rotated(degrees: a))
            if s > best.score { best = (s, a) }
            a += 0.25
        }
        var r = best.angle
        if r > 45 { r -= 90 }
        if r <= -45 { r += 90 }
        return r
    }

    /// Körper ohne Nasen über Spalten- und Zeilenprofil der Maske; dazu gerade Außenkanten.
    public static func body(mask: Plane) -> (BodyRect, Flats) {
        let n = mask.setCount
        let sideEst = Float(max(n, 1)).squareRoot()
        let (col, row) = mask.profiles
        let thr = 0.5 * sideEst
        let cs = col.indices.filter { col[$0] > thr }
        let rs = row.indices.filter { row[$0] > thr }
        guard let cx0 = cs.first, let cx1 = cs.last, let ry0 = rs.first, let ry1 = rs.last,
              let bb = mask.boundingBox else {
            return (BodyRect(x0: 0, y0: 0, x1: mask.width, y1: mask.height), Flats())
        }
        _ = bb
        let x0 = cx0, x1 = cx1 + 1, y0 = ry0, y1 = ry1 + 1
        let f = Flats(top: straightEdge(mask, side: .top, x0: x0, y0: y0, x1: x1, y1: y1),
                      bottom: straightEdge(mask, side: .bottom, x0: x0, y0: y0, x1: x1, y1: y1),
                      left: straightEdge(mask, side: .left, x0: x0, y0: y0, x1: x1, y1: y1),
                      right: straightEdge(mask, side: .right, x0: x0, y0: y0, x1: x1, y1: y1))
        return (BodyRect(x0: x0, y0: y0, x1: x1, y1: y1), f)
    }

    enum Side { case top, bottom, left, right }

    /// Gerade Kante: Über die mittleren 70 % der Seite liegt der Umriss auf einer Geraden
    /// (Neigung bis etwa 7°, 90 % der Punkte näher als 3 % der Seitenlänge). Eine Nase oder ein
    /// Loch in der Mitte weicht davon weit ab. Die frühere Prüfung (Kante auf fast voller Länge
    /// exakt gerade) übersah leicht schräg fotografierte Randteile.
    static func straightEdge(_ m: Plane, side: Side, x0: Int, y0: Int, x1: Int, y1: Int) -> Bool {
        let vertical = side == .left || side == .right
        let lo = vertical ? y0 : x0, hi = vertical ? y1 : x1
        let length = Double(hi - lo)
        guard length > 10 else { return false }
        let a = lo + Int(0.15 * length), b = hi - Int(0.15 * length)
        guard b > a + 4 else { return false }
        var ts: [Double] = [], vs: [Double] = []
        for t in a..<b {
            // erster gesetzter Pixel von der jeweiligen Außenseite her
            var found: Int?
            switch side {
            case .left: for x in 0..<m.width where m[x, t] > 0.5 { found = x; break }
            case .right: for x in stride(from: m.width - 1, through: 0, by: -1) where m[x, t] > 0.5 { found = -x; break }
            case .top: for y in 0..<m.height where m[t, y] > 0.5 { found = y; break }
            case .bottom: for y in stride(from: m.height - 1, through: 0, by: -1) where m[t, y] > 0.5 { found = -y; break }
            }
            if let v = found { ts.append(Double(t)); vs.append(Double(v)) }
        }
        guard Double(ts.count) >= 0.8 * Double(b - a) else { return false }
        let n = Double(ts.count)
        let mt = ts.reduce(0, +) / n, mv = vs.reduce(0, +) / n
        var sxy = 0.0, sxx = 0.0
        for i in ts.indices { sxy += (ts[i] - mt) * (vs[i] - mv); sxx += (ts[i] - mt) * (ts[i] - mt) }
        guard sxx > 0 else { return false }
        let slope = sxy / sxx, icept = mv - slope * mt
        guard abs(slope) < 0.12 else { return false }
        let tol = 0.03 * length
        let close = ts.indices.filter { abs(vs[$0] - (slope * ts[$0] + icept)) < tol }.count
        return Double(close) >= 0.9 * n
    }
}

/// Ein freigestelltes, ausgerichtetes Teil in seinen vier möglichen Lagen.
public struct PreparedPiece {
    public struct Orientation {
        /// Teil (ausgerichtet, k × 90° gedreht), Werte 0…255
        public let image: RGBImage
        /// Maske 0/1, gleiche Größe
        public let mask: Plane
        public let body: BodyRect
        public let flats: Flats
    }

    /// Winkel, um den das Foto gedreht wurde, damit das Teil achsparallel liegt (Grad).
    public let alignmentAngle: Double
    /// Lage k = Drehung um k × 90° gegen den Uhrzeigersinn gegenüber der ausgerichteten Lage.
    public let orientations: [Orientation]

    /// - Parameters:
    ///   - image: Ausschnitt des Fotos mit dem Teil
    ///   - mask: Vordergrundmaske (0…1) in derselben Größe
    public init?(image: RGBImage, mask: Plane, maxSide: Int = 600) {
        precondition(image.width == mask.width && image.height == mask.height)
        guard mask.setCount > 100 else { return nil }
        // auf handliche Größe bringen
        var img = image, msk = mask
        let s = Double(maxSide) / Double(max(img.width, img.height))
        if s < 1 {
            let w = max(1, Int(Double(img.width) * s)), h = max(1, Int(Double(img.height) * s))
            img = img.resized(width: w, height: h)
            msk = msk.resized(width: w, height: h)
        }
        msk = msk.thresholded()
        let angle = PieceShape.alignmentAngle(mask: msk)
        alignmentAngle = angle
        let rImg = img.rotated(degrees: angle)
        let rMsk = msk.rotated(degrees: angle).thresholded()
        guard let bb = rMsk.boundingBox else { return nil }
        let pad = 4
        let x = max(0, bb.x0 - pad), y = max(0, bb.y0 - pad)
        let w = min(rMsk.width, bb.x1 + pad) - x, h = min(rMsk.height, bb.y1 + pad) - y
        let cImg = rImg.cropped(x: x, y: y, width: w, height: h)
        let cMsk = rMsk.cropped(x: x, y: y, width: w, height: h)
        var o: [Orientation] = []
        for k in 0..<4 {
            let m = cMsk.rotated90(k)
            let (body, flats) = PieceShape.body(mask: m)
            o.append(Orientation(image: cImg.rotated90(k), mask: m, body: body, flats: flats))
        }
        orientations = o
    }
}
