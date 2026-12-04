#if canImport(CoreGraphics) && canImport(ImageIO) && canImport(Vision) && canImport(CoreImage)
import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreVideo
import Foundation
import ImageIO
import Vision

/// Umwandlung zwischen Apple-Bildtypen und den Bildtypen des Verfahrens.
public enum Imaging {
    /// Lädt ein Bild (JPEG, HEIC, PNG …) mit angewandter EXIF-Drehung; längste Seite höchstens `maxPixelSize`.
    public static func loadCGImage(data: Data, maxPixelSize: Int) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return thumbnail(src, maxPixelSize)
    }

    public static func loadCGImage(url: URL, maxPixelSize: Int) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return thumbnail(src, maxPixelSize)
    }

    private static func thumbnail(_ src: CGImageSource, _ maxPixelSize: Int) -> CGImage? {
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }

    /// CGImage → RGBImage (sRGB, Werte 0…255); mit `maxSide` gleich verkleinert.
    public static func rgbImage(from cg: CGImage, maxSide: Int? = nil) -> RGBImage {
        var w = cg.width, h = cg.height
        if let m = maxSide, max(w, h) > m {
            let s = Double(m) / Double(max(w, h))
            w = max(1, Int(Double(w) * s)); h = max(1, Int(Double(h) * s))
        }
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        bytes.withUnsafeMutableBytes { ptr in
            if let ctx = CGContext(data: ptr.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                   bytesPerRow: w * 4, space: cs,
                                   bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) {
                ctx.interpolationQuality = .high
                ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            }
        }
        var r = [Float](repeating: 0, count: w * h), g = r, b = r
        for i in 0..<(w * h) {
            r[i] = Float(bytes[4 * i]); g[i] = Float(bytes[4 * i + 1]); b[i] = Float(bytes[4 * i + 2])
        }
        return RGBImage(r: Plane(width: w, height: h, data: r),
                        g: Plane(width: w, height: h, data: g),
                        b: Plane(width: w, height: h, data: b))
    }

    /// RGBImage → CGImage; mit Maske wird alles außerhalb durchsichtig.
    public static func cgImage(from img: RGBImage, mask: Plane? = nil) -> CGImage? {
        let w = img.width, h = img.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        for i in 0..<(w * h) {
            let a = mask.map { min(1, max(0, $0.data[i])) } ?? 1
            // vormultipliziertes Alpha
            bytes[4 * i] = UInt8(min(255, max(0, img.r.data[i] * a)).rounded())
            bytes[4 * i + 1] = UInt8(min(255, max(0, img.g.data[i] * a)).rounded())
            bytes[4 * i + 2] = UInt8(min(255, max(0, img.b.data[i] * a)).rounded())
            bytes[4 * i + 3] = UInt8((a * 255).rounded())
        }
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: cs, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// Um 90° im Uhrzeigersinn gedreht.
    public static func rotatedClockwise(_ cg: CGImage) -> CGImage? {
        let img = CIImage(cgImage: cg).oriented(.right)
        return CIContext(options: [.useSoftwareRenderer: false]).createCGImage(img, from: img.extent)
    }

    /// Einkanaliger Float-Pixelpuffer (Vision-Maske) → Plane.
    static func plane(from pb: CVPixelBuffer) -> Plane {
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb)
        let bpr = CVPixelBufferGetBytesPerRow(pb)
        var out = Plane(width: w, height: h)
        guard let base = CVPixelBufferGetBaseAddress(pb) else { return out }
        let format = CVPixelBufferGetPixelFormatType(pb)
        for y in 0..<h {
            let row = base.advanced(by: y * bpr)
            for x in 0..<w {
                let v: Float
                if format == kCVPixelFormatType_OneComponent8 {
                    v = Float(row.assumingMemoryBound(to: UInt8.self)[x]) / 255
                } else {
                    v = row.assumingMemoryBound(to: Float32.self)[x]
                }
                out.data[y * w + x] = v
            }
        }
        return out
    }
}

/// Freistellen eines Puzzleteils mit Vision (gelerntes Verfahren, unabhängig von der Untergrundfarbe).
public enum PieceSegmentation {
    public enum Failure: Error { case noForeground }

    /// Liefert den Ausschnitt um das Teil und seine Maske (0…1). Zuerst mit Vision; schlägt das fehl
    /// (im Simulator gibt es das gelernte Freistellen nicht) oder findet es nichts, über den Farbabstand
    /// zum Untergrund.
    public static func extract(from cg: CGImage) throws -> (image: RGBImage, mask: Plane) {
        do {
            return try extractWithVision(from: cg)
        } catch {
            if let r = extractByColour(from: cg) { return r }
            throw error
        }
    }

    /// Ersatzweg ohne Vision: Maske auf einem verkleinerten Bild, dann Ausschnitt in voller Auflösung.
    static func extractByColour(from cg: CGImage) -> (image: RGBImage, mask: Plane)? {
        let small = Imaging.rgbImage(from: cg, maxSide: 1000)
        guard let m = PosterOutline.pieceMask(in: small), let box = m.boundingBox else { return nil }
        let f = Double(cg.width) / Double(small.width)
        let bw = box.x1 - box.x0, bh = box.y1 - box.y0
        let margin = Int(0.15 * Double(max(bw, bh)))
        let sx0 = max(0, box.x0 - margin), sy0 = max(0, box.y0 - margin)
        let sx1 = min(small.width, box.x1 + margin), sy1 = min(small.height, box.y1 + margin)
        let x0 = Int(Double(sx0) * f), y0 = Int(Double(sy0) * f)
        let x1 = min(cg.width, Int(Double(sx1) * f)), y1 = min(cg.height, Int(Double(sy1) * f))
        guard x1 > x0, y1 > y0,
              let crop = cg.cropping(to: CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)) else { return nil }
        let img = Imaging.rgbImage(from: crop)
        let mask = m.cropped(x: sx0, y: sy0, width: sx1 - sx0, height: sy1 - sy0)
            .resized(width: img.width, height: img.height).thresholded()
        return (img, mask)
    }

    static func extractWithVision(from cg: CGImage) throws -> (image: RGBImage, mask: Plane) {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        try handler.perform([request])
        guard let obs = request.results?.first, !obs.allInstances.isEmpty else { throw Failure.noForeground }

        // Instanz wählen: groß und möglichst nicht am Bildrand (Tischkanten, Gegenstände)
        var best: (score: Double, mask: Plane, box: (x0: Int, y0: Int, x1: Int, y1: Int))?
        for inst in obs.allInstances {
            let pb = try obs.generateScaledMaskForImage(forInstances: IndexSet(integer: inst), from: handler)
            let m = Imaging.plane(from: pb)
            guard let box = m.boundingBox else { continue }
            let e = 3
            let touches = box.x0 <= e || box.y0 <= e || box.x1 >= m.width - e || box.y1 >= m.height - e
            let score = Double(m.setCount) * (touches ? 0.2 : 1)
            if best == nil || score > best!.score { best = (score: score, mask: m, box: box) }
        }
        guard let b = best else { throw Failure.noForeground }

        // Ausschnitt mit Rand
        let bw = b.box.x1 - b.box.x0, bh = b.box.y1 - b.box.y0
        let margin = Int(0.15 * Double(max(bw, bh)))
        let x0 = max(0, b.box.x0 - margin), y0 = max(0, b.box.y0 - margin)
        let x1 = min(cg.width, b.box.x1 + margin), y1 = min(cg.height, b.box.y1 + margin)
        guard let crop = cg.cropping(to: CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)) else {
            throw Failure.noForeground
        }
        let img = Imaging.rgbImage(from: crop)
        let mask = b.mask.cropped(x: x0, y: y0, width: img.width, height: img.height)
        return (img, mask)
    }
}

/// Entzerren des Motivs (Poster oder Schachteldeckel).
public enum PosterRectification {
    /// Erkannte Ecken des Motivs (oben links, oben rechts, unten rechts, unten links), normiert auf 0…1
    /// mit Ursprung oben links, und ob es der Rahmen um das Puzzlebild ist (dann etwas mehr abschneiden).
    public struct Detection {
        public let corners: [CGPoint]
        public let innerFrame: Bool
    }

    /// Liefert das entzerrte Motiv; wird kein Rand gefunden, das unveränderte Bild.
    public static func rectify(_ cg: CGImage) -> (image: CGImage, found: Bool) {
        if let d = detect(cg), let out = warp(cg, corners: d.corners, inset: d.innerFrame ? 0.007 : 0.004) {
            return (out, true)
        }
        return (cg, false)
    }

    /// Sucht das Motiv: zuerst über den Farbabstand zum Untergrund (zuverlässig auf dem Tisch), sonst mit
    /// der Rechteckerkennung von Vision. Hat das Poster oder die Schachtel einen Rand um das Puzzlebild
    /// (Titel, weiße Linie), zählt nur das Bild innerhalb dieses Rahmens.
    public static func detect(_ cg: CGImage) -> Detection? {
        let small = Imaging.rgbImage(from: cg, maxSide: 800)
        let outer = PosterOutline.corners(in: small, workingSize: 600)
        // 1. Rahmen innerhalb des gefundenen Posters; 2. sonst im ganzen Foto (das Poster füllt das Bild
        // oder hebt sich kaum vom Tisch ab, z. B. dunkelblau auf dunklem Stein); 3. sonst das Poster selbst
        let whole = [PosterOutline.Point(x: 0, y: 0), PosterOutline.Point(x: Double(small.width), y: 0),
                     PosterOutline.Point(x: Double(small.width), y: Double(small.height)),
                     PosterOutline.Point(x: 0, y: Double(small.height))]
        let inner = outer.flatMap { PosterOutline.innerFrame(in: small, outer: $0) }
            ?? PosterOutline.innerFrame(in: small, outer: whole)
        if let c = inner ?? outer {
            let w = Double(small.width), h = Double(small.height)
            return Detection(corners: c.map { CGPoint(x: $0.x / w, y: $0.y / h) }, innerFrame: inner != nil)
        }
        return detectWithVision(cg)
    }

    /// Entzerrt das Viereck mit den normierten Ecken (Ursprung oben links) und schneidet `inset`
    /// (Anteil der längeren Seite) ringsum ab.
    public static func warp(_ cg: CGImage, corners c: [CGPoint], inset: Double) -> CGImage? {
        guard c.count == 4 else { return nil }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        // normiert, oben links → Core-Image-Koordinaten (Ursprung unten links)
        func pt(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * w, y: h - p.y * h) }
        return perspective(cg, topLeft: pt(c[0]), topRight: pt(c[1]), bottomRight: pt(c[2]),
                           bottomLeft: pt(c[3]), inset: inset)
    }

    /// Perspektivisch entzerren und einen schmalen Rand (Kante des Posters) abschneiden.
    static func perspective(_ cg: CGImage, topLeft: CGPoint, topRight: CGPoint,
                            bottomRight: CGPoint, bottomLeft: CGPoint, inset: Double = 0.004) -> CGImage? {
        let f = CIFilter.perspectiveCorrection()
        f.inputImage = CIImage(cgImage: cg)
        f.topLeft = topLeft
        f.topRight = topRight
        f.bottomLeft = bottomLeft
        f.bottomRight = bottomRight
        guard let out = f.outputImage else { return nil }
        let ctx = CIContext(options: [.useSoftwareRenderer: false])
        let e = out.extent
        let m = inset * max(e.width, e.height)
        return ctx.createCGImage(out, from: e.insetBy(dx: m, dy: m))
    }

    static func detectWithVision(_ cg: CGImage) -> Detection? {
        let req = VNDetectRectanglesRequest()
        req.minimumAspectRatio = 0.2
        req.maximumAspectRatio = 1.0
        req.minimumSize = 0.3
        req.maximumObservations = 1
        req.quadratureTolerance = 25
        req.minimumConfidence = 0.3
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        guard (try? handler.perform([req])) != nil, let r = req.results?.first else { return nil }
        // Vision: normiert, Ursprung unten links
        func pt(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: 1 - p.y) }
        return Detection(corners: [pt(r.topLeft), pt(r.topRight), pt(r.bottomRight), pt(r.bottomLeft)],
                         innerFrame: false)
    }
}
#endif
