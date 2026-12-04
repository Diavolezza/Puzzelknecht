import CoreGraphics
import Foundation
import ImageIO
import PuzzleknechtCore
import UniformTypeIdentifiers

/// Ergebnis der Suche für ein fotografiertes Teil.
struct PieceMatch: Identifiable, @unchecked Sendable {
    let id = UUID()
    let result: MatchResult
    /// Das freigestellte Teil in seinen vier Lagen (Index = Candidate.orientation)
    let orientationImages: [CGImage]
    /// Winkel, um den das Foto ausgerichtet wurde (Grad, gegen den Uhrzeigersinn)
    let alignmentAngle: Double
    /// Das Foto des Teils, wie aufgenommen (für die Diagnose)
    let pieceData: Data

    /// Wie das Teil gegenüber dem Foto gedreht werden muss, damit es wie im Puzzle liegt:
    /// Vielfaches von 90° gegen den Uhrzeigersinn (-90, 0, 90, 180).
    func turn(for c: Candidate) -> Int {
        var t = (alignmentAngle + 90 * Double(c.orientation)).truncatingRemainder(dividingBy: 360)
        if t > 180 { t -= 360 }
        if t <= -180 { t += 360 }
        let q = Int((t / 90).rounded()) * 90
        return q == -180 ? 180 : q
    }
}

/// Das entzerrte Motiv eines neuen Puzzles.
struct RectifiedPoster: @unchecked Sendable {
    let image: CGImage
    let jpeg: Data
    /// Wurde ein Rand erkannt und entzerrt?
    let found: Bool
    /// Verkleinerte Fassung für die Anzeige im Formular. Das volle Motiv (bis 3600 Pixel) bei jedem
    /// Neuzeichnen zu skalieren, etwa wenn die Tastatur das Formular verschiebt, kostet spürbar Zeit.
    let preview: CGImage
    /// Ecken im Foto (normiert, Ursprung oben links), aus denen das Motiv entzerrt wurde, sonst nil
    var corners: [CGPoint]? = nil
    var aspect: Double { Double(image.width) / Double(image.height) }
}

enum EngineError: LocalizedError {
    case unreadable
    case noPiece
    case posterTooSmall

    var errorDescription: String? {
        switch self {
        case .unreadable: return String(localized: "Das Foto konnte nicht gelesen werden.")
        case .posterTooSmall: return String(localized: "Das Foto des Motivs ist zu klein. Bitte das Motiv mit der Kamera fotografieren oder ein Foto in voller Größe wählen.")
        case .noPiece: return String(localized: "Auf dem Foto wurde kein Puzzleteil erkannt. Am besten das Teil einzeln auf einen einfarbigen Untergrund legen und von oben fotografieren.")
        }
    }
}

/// Rechnet abseits der Oberfläche und hält das vorbereitete Motiv des zuletzt benutzten Puzzles vor.
actor MatchingEngine {
    static let shared = MatchingEngine()

    /// Längste Seite, mit der Motive gespeichert und verarbeitet werden
    /// (höher aufgelöst findet SIFT mehr Teile: im Test 17 statt 15 von 26 bei 3200 statt 2333 Pixeln Breite)
    static let posterPixels = 3600
    static let piecePixels = 2400
    /// Kürzeste Seite, die ein Motivfoto mindestens haben muss
    static let minPosterSide = 600

    private var cached: (id: UUID, grid: PuzzleGrid, bytes: Int, poster: PreparedPoster)?

    /// Nach Änderungen am Motiv oder Raster neu vorbereiten.
    func invalidate() { cached = nil }

    /// Bereitet das Motiv im Voraus vor, damit die erste Suche schneller ist.
    func prepare(id: UUID, posterData: Data, grid: PuzzleGrid) {
        _ = try? preparedPoster(id: id, posterData: posterData, grid: grid)
    }

    /// Bereitet das Motiv vor (dauert ein bis zwei Sekunden); danach aus dem Zwischenspeicher.
    private func preparedPoster(id: UUID, posterData: Data, grid: PuzzleGrid) throws -> PreparedPoster {
        if let c = cached, c.id == id, c.grid == grid, c.bytes == posterData.count { return c.poster }
        // Das alte Motiv zuerst freigeben, sonst liegen beim Wechsel zwei vorbereitete Motive im Speicher
        cached = nil
        guard let cg = Imaging.loadCGImage(data: posterData, maxPixelSize: Self.posterPixels) else {
            throw EngineError.unreadable
        }
        let p = PreparedPoster(poster: Imaging.rgbImage(from: cg), grid: grid)
        cached = (id: id, grid: grid, bytes: posterData.count, poster: p)
        return p
    }

    /// Was die Suche gerade tut, für die Anzeige.
    enum Progress: Sendable {
        case poster, segment, search, edges, keypoints, thorough, local

        var text: LocalizedStringResource {
            switch self {
            case .poster: "Motiv vorbereiten"
            case .segment: "Teil freistellen und ausrichten"
            case .search: "Im ganzen Motiv suchen"
            case .edges: "Gerade Kante: am Rand suchen"
            case .keypoints: "Markante Bildpunkte vergleichen"
            case .thorough: "Noch unsicher: gründlicher suchen"
            case .local: "Noch unsicher: Ausschnitte im Detail vergleichen"
            }
        }
    }

    func locate(pieceData: Data, puzzleID: UUID, posterData: Data, grid: PuzzleGrid,
                placed: Set<Int>, calibration: GridCalibration, thorough: Bool = true,
                progress: @escaping @Sendable (Progress) -> Void = { _ in }) throws -> PieceMatch {
        if !(cached.map { $0.id == puzzleID && $0.grid == grid && $0.bytes == posterData.count } ?? false) {
            progress(.poster)
        }
        let poster = try preparedPoster(id: puzzleID, posterData: posterData, grid: grid)
        progress(.segment)
        guard let cg = Imaging.loadCGImage(data: pieceData, maxPixelSize: Self.piecePixels) else {
            throw EngineError.unreadable
        }
        guard let seg = try? PieceSegmentation.extract(from: cg),
              let piece = PreparedPiece(image: seg.image, mask: seg.mask) else {
            throw EngineError.noPiece
        }
        let result = Matcher.locate(piece, in: poster, excluded: placed, calibration: calibration,
                                    thorough: thorough) { step in
            switch step {
            case .search: progress(.search)
            case .edges: progress(.edges)
            case .keypoints: progress(.keypoints)
            case .thorough: progress(.thorough)
            case .local: progress(.local)
            }
        }
        let images = piece.orientations.compactMap { Imaging.cgImage(from: $0.image, mask: $0.mask) }
        return PieceMatch(result: result, orientationImages: images, alignmentAngle: piece.alignmentAngle,
                          pieceData: pieceData)
    }

    /// Entzerrt ein Foto des Motivs (oder nimmt es unverändert) und erzeugt das JPEG zum Speichern.
    /// Mit `corners` (von Hand gesetzt, normiert) wird genau dieses Viereck entzerrt.
    func rectify(photo: Data, automatic: Bool, corners manual: [CGPoint]? = nil) throws -> RectifiedPoster {
        guard let cg = Imaging.loadCGImage(data: photo, maxPixelSize: Self.posterPixels) else {
            throw EngineError.unreadable
        }
        // Unter etwa 1000 Pixeln Breite sind die Teile im Motiv nur noch 25 Pixel groß
        guard min(cg.width, cg.height) >= Self.minPosterSide else { throw EngineError.posterTooSmall }
        var image = cg
        var corners: [CGPoint]?
        if let manual, let out = PosterRectification.warp(cg, corners: manual, inset: 0.002) {
            image = out
            corners = manual
        } else if automatic, let d = PosterRectification.detect(cg),
                  let out = PosterRectification.warp(cg, corners: d.corners, inset: d.innerFrame ? 0.007 : 0.004) {
            image = out
            corners = d.corners
        }
        guard let jpeg = Self.jpeg(image) else { throw EngineError.unreadable }
        return RectifiedPoster(image: image, jpeg: jpeg, found: corners != nil, preview: Self.preview(of: image),
                               corners: corners)
    }

    /// Das Foto selbst (richtig herum, bis 4096 px), zum Setzen der Ecken von Hand: so scharf,
    /// dass es sich beim Vergrößern bis zu den einzelnen Bildpunkten des Fotos lohnt
    func photoPreview(_ photo: Data) -> CGImage? {
        Imaging.loadCGImage(data: photo, maxPixelSize: 4096)
    }

    /// Motiv um 90° im Uhrzeigersinn drehen.
    func rotate(_ poster: RectifiedPoster) throws -> RectifiedPoster {
        guard let r = Imaging.rotatedClockwise(poster.image), let jpeg = Self.jpeg(r) else { throw EngineError.unreadable }
        return RectifiedPoster(image: r, jpeg: jpeg, found: poster.found, preview: Self.preview(of: r),
                               corners: poster.corners)
    }

    /// Gespeichertes Motiv (JPEG) um 90° im Uhrzeigersinn drehen.
    func rotate(posterData: Data) throws -> Data {
        guard let cg = Imaging.loadCGImage(data: posterData, maxPixelSize: Self.posterPixels),
              let r = Imaging.rotatedClockwise(cg), let jpeg = Self.jpeg(r) else { throw EngineError.unreadable }
        cached = nil
        return jpeg
    }

    /// Längste Seite der Vorschau: reicht für die Breite des iPhones in dreifacher Auflösung
    static let previewPixels = 1200

    static func preview(of cg: CGImage) -> CGImage {
        let s = Double(previewPixels) / Double(max(cg.width, cg.height))
        guard s < 1 else { return cg }
        let w = max(1, Int(Double(cg.width) * s)), h = max(1, Int(Double(cg.height) * s))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return cg }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage() ?? cg
    }

    static func jpeg(_ cg: CGImage, quality: Double = 0.9) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }
}
