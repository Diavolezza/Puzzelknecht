import Foundation

/// Ein einkanaliges Float-Bild, zeilenweise gespeichert (Index = y * width + x).
public struct Plane: Equatable {
    public var width: Int
    public var height: Int
    public var data: [Float]

    public init(width: Int, height: Int, repeating value: Float = 0) {
        self.width = width
        self.height = height
        self.data = [Float](repeating: value, count: width * height)
    }

    public init(width: Int, height: Int, data: [Float]) {
        precondition(data.count == width * height)
        self.width = width
        self.height = height
        self.data = data
    }

    @inline(__always)
    public subscript(x: Int, y: Int) -> Float {
        get { data[y * width + x] }
        set { data[y * width + x] = newValue }
    }

    // MARK: Größe ändern

    /// Gewichte für eine eindimensionale Größenänderung: verkleinern = Flächenmittel, vergrößern = linear.
    static func resampleWeights(src: Int, dst: Int) -> [(start: Int, weights: [Float])] {
        let scale = Double(src) / Double(dst)
        var result: [(start: Int, weights: [Float])] = []
        result.reserveCapacity(dst)
        if scale > 1 {
            for i in 0..<dst {
                let a = Double(i) * scale, b = Double(i + 1) * scale
                let s = Int(a.rounded(.down)), e = min(src, Int(b.rounded(.up)))
                var w = [Float]()
                for j in s..<e {
                    let overlap = min(b, Double(j + 1)) - max(a, Double(j))
                    w.append(Float(max(0, overlap) / scale))
                }
                result.append((start: s, weights: w))
            }
        } else {
            for i in 0..<dst {
                let x = (Double(i) + 0.5) * scale - 0.5
                var x0 = Int(x.rounded(.down))
                var t = Float(x - Double(x0))
                if x0 < 0 { x0 = 0; t = 0 }
                if x0 >= src - 1 { x0 = max(0, src - 2); t = src > 1 ? 1 : 0 }
                if src == 1 { result.append((start: 0, weights: [1])) } else { result.append((start: x0, weights: [1 - t, t])) }
            }
        }
        return result
    }

    public func resized(width newW: Int, height newH: Int) -> Plane {
        precondition(newW > 0 && newH > 0)
        if newW == width && newH == height { return self }
        let wx = Plane.resampleWeights(src: width, dst: newW)
        let wy = Plane.resampleWeights(src: height, dst: newH)
        // horizontal
        var tmp = [Float](repeating: 0, count: newW * height)
        data.withUnsafeBufferPointer { src in
            tmp.withUnsafeMutableBufferPointer { dst in
                for y in 0..<height {
                    let row = y * width, orow = y * newW
                    for x in 0..<newW {
                        let (s, w) = wx[x]
                        var acc: Float = 0
                        for k in 0..<w.count { acc += src[row + s + k] * w[k] }
                        dst[orow + x] = acc
                    }
                }
            }
        }
        // vertikal
        var out = [Float](repeating: 0, count: newW * newH)
        tmp.withUnsafeBufferPointer { src in
            out.withUnsafeMutableBufferPointer { dst in
                for y in 0..<newH {
                    let (s, w) = wy[y]
                    let orow = y * newW
                    for k in 0..<w.count {
                        let wk = w[k], row = (s + k) * newW
                        for x in 0..<newW { dst[orow + x] += src[row + x] * wk }
                    }
                }
            }
        }
        return Plane(width: newW, height: newH, data: out)
    }

    /// Nächster Nachbar (für Masken).
    public func resizedNearest(width newW: Int, height newH: Int) -> Plane {
        var out = Plane(width: newW, height: newH)
        for y in 0..<newH {
            let sy = min(height - 1, Int((Double(y) + 0.5) * Double(height) / Double(newH)))
            for x in 0..<newW {
                let sx = min(width - 1, Int((Double(x) + 0.5) * Double(width) / Double(newW)))
                out.data[y * newW + x] = data[sy * width + sx]
            }
        }
        return out
    }

    // MARK: Drehen

    /// Dreht um `degrees` (positiv = gegen den Uhrzeigersinn) um die Bildmitte; das Ergebnis wird
    /// so groß, dass nichts abgeschnitten wird. Außerhalb wird `fill` eingesetzt. Bilinear.
    public func rotated(degrees: Double, fill: Float = 0) -> Plane {
        let a = degrees * .pi / 180
        let c = cos(a), s = sin(a)
        let nw = Int((Double(height) * abs(s) + Double(width) * abs(c)).rounded(.down))
        let nh = Int((Double(height) * abs(c) + Double(width) * abs(s)).rounded(.down))
        let cx = Double(width) / 2, cy = Double(height) / 2
        let ncx = Double(nw) / 2, ncy = Double(nh) / 2
        let ow = max(1, nw), oh = max(1, nh)
        var outData = [Float](repeating: fill, count: ow * oh)
        data.withUnsafeBufferPointer { src in
            outData.withUnsafeMutableBufferPointer { dst in
                for y in 0..<oh {
                    let dy = Double(y) - ncy
                    for x in 0..<ow {
                        let dx = Double(x) - ncx
                        let sx = c * dx - s * dy + cx
                        let sy = s * dx + c * dy + cy
                        let x0 = Int(sx.rounded(.down)), y0 = Int(sy.rounded(.down))
                        if x0 < 0 || y0 < 0 || x0 >= width - 1 || y0 >= height - 1 { continue }
                        let tx = Float(sx - Double(x0)), ty = Float(sy - Double(y0))
                        let i = y0 * width + x0
                        let v = (src[i] * (1 - tx) + src[i + 1] * tx) * (1 - ty)
                              + (src[i + width] * (1 - tx) + src[i + width + 1] * tx) * ty
                        dst[y * ow + x] = v
                    }
                }
            }
        }
        return Plane(width: ow, height: oh, data: outData)
    }

    /// Wie numpy.rot90(img, k): k-mal um 90° gegen den Uhrzeigersinn.
    public func rotated90(_ k: Int) -> Plane {
        var p = self
        for _ in 0..<((k % 4 + 4) % 4) {
            var out = Plane(width: p.height, height: p.width)
            for y in 0..<out.height {
                for x in 0..<out.width {
                    out.data[y * out.width + x] = p.data[x * p.width + (p.width - 1 - y)]
                }
            }
            p = out
        }
        return p
    }

    // MARK: Ausschnitte, Rand

    public func cropped(x: Int, y: Int, width w: Int, height h: Int, fill: Float = 0) -> Plane {
        var out = Plane(width: w, height: h, repeating: fill)
        for yy in 0..<h {
            let sy = y + yy
            if sy < 0 || sy >= height { continue }
            for xx in 0..<w {
                let sx = x + xx
                if sx < 0 || sx >= width { continue }
                out.data[yy * w + xx] = data[sy * width + sx]
            }
        }
        return out
    }

    /// Rand durch Wiederholen der Randpixel (wie cv2.BORDER_REPLICATE).
    public func paddedReplicate(_ pad: Int) -> Plane {
        let w = width + 2 * pad, h = height + 2 * pad
        var out = Plane(width: w, height: h)
        for y in 0..<h {
            let sy = min(height - 1, max(0, y - pad))
            for x in 0..<w {
                let sx = min(width - 1, max(0, x - pad))
                out.data[y * w + x] = data[sy * width + sx]
            }
        }
        return out
    }

    // MARK: Filter

    public func gaussianBlurred(sigma: Double) -> Plane {
        guard sigma > 0 else { return self }
        let r = max(1, Int((3 * sigma).rounded(.up)))
        var k = [Float](repeating: 0, count: 2 * r + 1)
        var sum: Float = 0
        for i in -r...r { let v = Float(exp(-Double(i * i) / (2 * sigma * sigma))); k[i + r] = v; sum += v }
        for i in 0..<k.count { k[i] /= sum }
        var tmp = [Float](repeating: 0, count: data.count)
        for y in 0..<height {
            let row = y * width
            for x in 0..<width {
                var acc: Float = 0
                for i in -r...r { acc += data[row + min(width - 1, max(0, x + i))] * k[i + r] }
                tmp[row + x] = acc
            }
        }
        var out = [Float](repeating: 0, count: data.count)
        for y in 0..<height {
            for i in -r...r {
                let sy = min(height - 1, max(0, y + i)), w = k[i + r]
                let srow = sy * width, orow = y * width
                for x in 0..<width { out[orow + x] += tmp[srow + x] * w }
            }
        }
        return Plane(width: width, height: height, data: out)
    }

    /// Binäre Erosion mit quadratischem Fenster der Kantenlänge `size` (Werte > 0.5 gelten als gesetzt).
    public func eroded(size: Int) -> Plane {
        let r = size / 2
        guard r > 0 else { return self }
        func minFilter(_ src: [Float], horizontal: Bool) -> [Float] {
            var out = [Float](repeating: 0, count: src.count)
            for y in 0..<height {
                for x in 0..<width {
                    var m: Float = 1
                    for i in -r...r {
                        let v: Float
                        if horizontal { v = src[y * width + min(width - 1, max(0, x + i))] }
                        else { v = src[min(height - 1, max(0, y + i)) * width + x] }
                        if v < m { m = v; if m == 0 { break } }
                    }
                    out[y * width + x] = m
                }
            }
            return out
        }
        let bin = data.map { $0 > 0.5 ? Float(1) : 0 }
        return Plane(width: width, height: height, data: minFilter(minFilter(bin, horizontal: true), horizontal: false))
    }

    public func thresholded(_ t: Float = 0.5) -> Plane {
        Plane(width: width, height: height, data: data.map { $0 > t ? 1 : 0 })
    }

    public func mapped(_ f: (Float) -> Float) -> Plane {
        Plane(width: width, height: height, data: data.map(f))
    }

    // MARK: Masken-Hilfen

    public var setCount: Int { data.reduce(0) { $0 + ($1 > 0.5 ? 1 : 0) } }

    /// Umschreibendes Rechteck der gesetzten Pixel (x0, y0, x1, y1 exklusiv) oder nil.
    public var boundingBox: (x0: Int, y0: Int, x1: Int, y1: Int)? {
        var x0 = width, y0 = height, x1 = -1, y1 = -1
        for y in 0..<height {
            let row = y * width
            for x in 0..<width where data[row + x] > 0.5 {
                if x < x0 { x0 = x }; if x > x1 { x1 = x }
                if y < y0 { y0 = y }; if y > y1 { y1 = y }
            }
        }
        return x1 < 0 ? nil : (x0, y0, x1 + 1, y1 + 1)
    }

    /// Spaltensummen und Zeilensummen der gesetzten Pixel.
    public var profiles: (cols: [Float], rows: [Float]) {
        var cols = [Float](repeating: 0, count: width), rows = [Float](repeating: 0, count: height)
        for y in 0..<height {
            let row = y * width
            for x in 0..<width {
                let v = data[row + x]
                cols[x] += v
                rows[y] += v
            }
        }
        return (cols, rows)
    }
}

/// Ein Farbbild aus drei Ebenen (Rot, Grün, Blau, Werte 0…255).
public struct RGBImage: Equatable {
    public var r: Plane, g: Plane, b: Plane
    public var width: Int { r.width }
    public var height: Int { r.height }

    public init(r: Plane, g: Plane, b: Plane) {
        precondition(r.width == g.width && g.width == b.width && r.height == g.height && g.height == b.height)
        self.r = r; self.g = g; self.b = b
    }

    public init(width: Int, height: Int, repeating v: Float = 0) {
        r = Plane(width: width, height: height, repeating: v); g = r; b = r
    }

    public var planes: [Plane] { [r, g, b] }

    public func map(_ f: (Plane) -> Plane) -> RGBImage { RGBImage(r: f(r), g: f(g), b: f(b)) }

    public func resized(width w: Int, height h: Int) -> RGBImage { map { $0.resized(width: w, height: h) } }
    public func rotated(degrees: Double, fill: Float = 0) -> RGBImage { map { $0.rotated(degrees: degrees, fill: fill) } }
    public func rotated90(_ k: Int) -> RGBImage { map { $0.rotated90(k) } }
    public func cropped(x: Int, y: Int, width w: Int, height h: Int) -> RGBImage { map { $0.cropped(x: x, y: y, width: w, height: h) } }
    public func gaussianBlurred(sigma: Double) -> RGBImage { map { $0.gaussianBlurred(sigma: sigma) } }
    public func paddedReplicate(_ pad: Int) -> RGBImage { map { $0.paddedReplicate(pad) } }
    /// Logarithmiertes Bild: ein Farbstich (Faktor je Kanal) wird zur Konstanten,
    /// die die normierte Kreuzkorrelation je Kanal herausrechnet.
    public func logarithmic() -> RGBImage { map { $0.mapped { log1p(max(0, $0)) } } }

    /// Größe so ändern, dass die längere Seite höchstens `maxSide` ist (nur verkleinern).
    public func limited(maxSide: Int) -> RGBImage {
        let s = Double(maxSide) / Double(max(width, height))
        if s >= 1 { return self }
        return resized(width: max(1, Int((Double(width) * s).rounded())), height: max(1, Int((Double(height) * s).rounded())))
    }
}
