import PuzzleknechtCore
import SwiftUI
import UIKit

/// Motiv im Vollbild zum Zoomen: mit zwei Fingern vergrößern, verschieben, doppelt tippen.
/// Raster und Markierung werden in voller Auflösung ins Bild gezeichnet, damit sie beim Zoomen scharf bleiben.
struct PosterZoomScreen: View {
    let image: UIImage
    let grid: PuzzleGrid
    var placed: Set<Int> = []
    var highlight: CellHighlight?
    var showGrid = true
    var region: [Int: Double] = [:]
    let title: Text

    @Environment(\.dismiss) private var dismiss
    @State private var rendered: UIImage?

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let r = rendered {
                    ZoomableImageView(image: r, focus: focusRect(in: r.size))
                        .ignoresSafeArea(edges: .bottom)
                } else {
                    ProgressView().tint(.white)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } }
            }
        }
        .task {
            rendered = PosterRenderer.render(image, grid: grid, placed: placed, highlight: highlight,
                                             showGrid: showGrid, dim: 0.3, region: region)
        }
    }

    /// Hervorgehobener Bereich plus drei Zellen Umgebung, in Bildpunkten.
    private func focusRect(in size: CGSize) -> CGRect? {
        let rows: ClosedRange<Int>, cols: ClosedRange<Int>
        if let h = highlight {
            rows = h.rows
            cols = h.cols
        } else if !region.isEmpty {
            // ohne Markierung: der ganze plausible Bereich
            let cells = region.keys.map { grid.cell(at: $0) }
            rows = cells.map { $0.row }.min()!...cells.map { $0.row }.max()!
            cols = cells.map { $0.col }.min()!...cells.map { $0.col }.max()!
        } else {
            return nil
        }
        let cw = size.width / CGFloat(grid.cols), ch = size.height / CGFloat(grid.rows)
        let m = 3
        let c0 = max(0, cols.lowerBound - m), c1 = min(grid.cols - 1, cols.upperBound + m)
        let r0 = max(0, rows.lowerBound - m), r1 = min(grid.rows - 1, rows.upperBound + m)
        return CGRect(x: CGFloat(c0) * cw, y: CGFloat(r0) * ch,
                      width: CGFloat(c1 - c0 + 1) * cw, height: CGFloat(r1 - r0 + 1) * ch)
    }
}

/// Zeichnet gelegte Teile, Raster und Markierung in voller Auflösung ins Motiv.
enum PosterRenderer {
    static func render(_ image: UIImage, grid: PuzzleGrid, placed: Set<Int>, highlight: CellHighlight?,
                       showGrid: Bool, dim: CGFloat, region: [Int: Double] = [:]) -> UIImage {
        let size = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            image.draw(in: CGRect(origin: .zero, size: size))
            let cg = context.cgContext
            let cw = size.width / CGFloat(grid.cols), ch = size.height / CGFloat(grid.rows)
            let unit = max(1, min(cw, ch) / 40)

            cg.setFillColor(UIColor.black.withAlphaComponent(0.55).cgColor)
            for cell in placed {
                let (r, c) = grid.cell(at: cell)
                cg.fill(CGRect(x: CGFloat(c) * cw, y: CGFloat(r) * ch, width: cw, height: ch))
            }
            for (cell, w) in region {
                let (r, c) = grid.cell(at: cell)
                cg.setFillColor(UIColor.systemOrange.withAlphaComponent(0.2 + 0.5 * w).cgColor)
                cg.fill(CGRect(x: CGFloat(c) * cw, y: CGFloat(r) * ch, width: cw, height: ch))
            }
            if showGrid {
                cg.setStrokeColor(UIColor.white.withAlphaComponent(0.35).cgColor)
                cg.setLineWidth(unit)
                for i in 1..<grid.cols {
                    cg.move(to: CGPoint(x: CGFloat(i) * cw, y: 0))
                    cg.addLine(to: CGPoint(x: CGFloat(i) * cw, y: size.height))
                }
                for i in 1..<grid.rows {
                    cg.move(to: CGPoint(x: 0, y: CGFloat(i) * ch))
                    cg.addLine(to: CGPoint(x: size.width, y: CGFloat(i) * ch))
                }
                cg.strokePath()
            }
            if let h = highlight {
                let rect = CGRect(x: CGFloat(h.cols.lowerBound) * cw, y: CGFloat(h.rows.lowerBound) * ch,
                                  width: CGFloat(h.cols.count) * cw, height: CGFloat(h.rows.count) * ch)
                if h.dimOutside && dim > 0 {
                    cg.setFillColor(UIColor.black.withAlphaComponent(dim).cgColor)
                    cg.addRect(CGRect(origin: .zero, size: size))
                    cg.addRect(rect)
                    cg.fillPath(using: .evenOdd)
                }
                cg.setStrokeColor(UIColor.systemYellow.cgColor)
                cg.setLineWidth(unit * 4)
                cg.stroke(rect.insetBy(dx: -unit * 2, dy: -unit * 2))
            }
        }
    }
}

/// Bild in einer UIScrollView: Zoomen mit zwei Fingern, Verschieben, Doppeltippen.
struct ZoomableImageView: UIViewRepresentable {
    let image: UIImage
    /// Bereich (in Bildpunkten), auf den beim Öffnen gezoomt wird
    var focus: CGRect?

    func makeUIView(context: Context) -> ZoomScrollView {
        let v = ZoomScrollView()
        v.show(image, focus: focus)
        return v
    }

    func updateUIView(_ v: ZoomScrollView, context: Context) {
        if v.imageView.image !== image { v.show(image, focus: focus) }
    }
}

final class ZoomScrollView: UIScrollView, UIScrollViewDelegate {
    let imageView = UIImageView()
    private var focus: CGRect?
    private var needsInitialZoom = true
    private var lastSize: CGSize = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        bouncesZoom = true
        decelerationRate = .fast
        contentInsetAdjustmentBehavior = .never
        backgroundColor = .black
        addSubview(imageView)
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(doubleTapped(_:)))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show(_ image: UIImage, focus: CGRect?) {
        zoomScale = 1
        imageView.image = image
        imageView.frame = CGRect(origin: .zero, size: image.size)
        contentSize = image.size
        self.focus = focus
        needsInitialZoom = true
        lastSize = .zero
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0, let img = imageView.image else { return }
        if bounds.size != lastSize {
            lastSize = bounds.size
            let fit = min(bounds.width / img.size.width, bounds.height / img.size.height)
            minimumZoomScale = fit
            maximumZoomScale = max(fit * 12, fit)
            if needsInitialZoom {
                needsInitialZoom = false
                zoomScale = fit
                centerImage()
                if let f = focus { zoom(to: fitted(f), animated: false) }
            } else if zoomScale < fit {
                zoomScale = fit
            }
        }
        centerImage()
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

    func scrollViewDidZoom(_ scrollView: UIScrollView) { centerImage() }

    /// Bild mittig halten, solange es kleiner als der Bildschirm ist.
    private func centerImage() {
        let dx = max(0, (bounds.width - imageView.frame.width) / 2)
        let dy = max(0, (bounds.height - imageView.frame.height) / 2)
        let inset = UIEdgeInsets(top: dy, left: dx, bottom: dy, right: dx)
        if contentInset != inset { contentInset = inset }
    }

    /// Rechteck auf das Seitenverhältnis des Bildschirms erweitern, damit der Bereich ganz sichtbar ist.
    private func fitted(_ r: CGRect) -> CGRect {
        let aspect = bounds.width / bounds.height
        var w = r.width, h = r.height
        if w / h < aspect { w = h * aspect } else { h = w / aspect }
        return CGRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h)
    }

    @objc private func doubleTapped(_ g: UITapGestureRecognizer) {
        if zoomScale > minimumZoomScale * 1.05 {
            setZoomScale(minimumZoomScale, animated: true)
            return
        }
        let p = g.location(in: imageView)
        let scale = min(maximumZoomScale, minimumZoomScale * 5)
        let size = CGSize(width: bounds.width / scale, height: bounds.height / scale)
        zoom(to: CGRect(x: p.x - size.width / 2, y: p.y - size.height / 2,
                        width: size.width, height: size.height), animated: true)
    }
}
