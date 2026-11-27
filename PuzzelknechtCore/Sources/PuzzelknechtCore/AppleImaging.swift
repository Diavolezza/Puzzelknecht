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

    /// CGImage → RGBImage (sRGB, Werte 0…255).
    public static func rgbImage(from cg: CGImage) -> RGBImage {
        let w = cg.width, h = cg.height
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

    /// Liefert den Ausschnitt um das Teil und seine Maske (0…1).
    public static func extract(from cg: CGImage) throws -> (image: RGBImage, mask: Plane) {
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

/// Entzerren des Motivs (Poster oder Schachteldeckel) über die Rechteckerkennung von Vision.
public enum PosterRectification {
    /// Liefert das entzerrte Motiv; wird kein Rechteck gefunden, das unveränderte Bild.
    public static func rectify(_ cg: CGImage) -> (image: CGImage, found: Bool) {
        let req = VNDetectRectanglesRequest()
        req.minimumAspectRatio = 0.2
        req.maximumAspectRatio = 1.0
        req.minimumSize = 0.3
        req.maximumObservations = 1
        req.quadratureTolerance = 25
        req.minimumConfidence = 0.3
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        guard (try? handler.perform([req])) != nil, let r = req.results?.first else { return (cg, false) }

        // Vision: normiert, Ursprung unten links – wie Core Image
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        func pt(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * w, y: p.y * h) }
        let f = CIFilter.perspectiveCorrection()
        f.inputImage = CIImage(cgImage: cg)
        f.topLeft = pt(r.topLeft)
        f.topRight = pt(r.topRight)
        f.bottomLeft = pt(r.bottomLeft)
        f.bottomRight = pt(r.bottomRight)
        guard let out = f.outputImage else { return (cg, false) }
        let ctx = CIContext(options: [.useSoftwareRenderer: false])
        // schmalen Rand wegschneiden (Kante des Posters)
        let e = out.extent
        let m = 0.004 * max(e.width, e.height)
        guard let res = ctx.createCGImage(out, from: e.insetBy(dx: m, dy: m)) else { return (cg, false) }
        return (res, true)
    }
}
#endif
