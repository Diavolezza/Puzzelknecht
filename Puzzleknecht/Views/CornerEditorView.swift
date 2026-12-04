import SwiftUI

/// Ecken des Puzzlebilds von Hand setzen, wenn die automatische Erkennung danebenliegt.
/// Ecken normiert (0…1, Ursprung oben links): oben links, oben rechts, unten rechts, unten links.
struct CornerEditorView: View {
    let photo: Data
    let initial: [CGPoint]?
    let onDone: ([CGPoint]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var corners: [CGPoint] = CornerEditorView.defaultCorners
    /// Ecke, die gerade gezogen wird, und der Fingerweg bis zum letzten Schritt
    @State private var dragging: Int?
    @State private var lastTranslation: CGSize = .zero
    /// Vergrößerung und Verschiebung der Ansicht (Aufziehen mit zwei Fingern, Schieben mit einem)
    @State private var zoom: CGFloat = 1
    @State private var zoomBase: CGFloat = 1
    @State private var pan: CGSize = .zero
    @State private var panBase: CGSize = .zero
    @State private var pinching = false
    @State private var lastPan: CGSize = .zero
    static let maxZoom: CGFloat = 8

    static let defaultCorners = [CGPoint(x: 0.08, y: 0.08), CGPoint(x: 0.92, y: 0.08),
                                 CGPoint(x: 0.92, y: 0.92), CGPoint(x: 0.08, y: 0.92)]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ZStack {
                    Theme.stage.ignoresSafeArea()
                    if let image {
                        GeometryReader { geo in
                            let frame = shown(fitted(image.size, in: geo.size), in: geo.size)
                            ZStack(alignment: .topLeading) {
                                Image(uiImage: image)
                                    .resizable()
                                    .frame(width: frame.width, height: frame.height)
                                    .offset(x: frame.minX, y: frame.minY)
                                shade(in: frame)
                                Color.clear
                                    .contentShape(Rectangle())
                                    .gesture(viewGesture(in: geo.size))
                                    .onTapGesture(count: 2) {
                                        withAnimation(.easeOut(duration: 0.2)) { resetView() }
                                    }
                                ForEach(0..<4, id: \.self) { i in
                                    handle(i, in: frame)
                                }
                                if let i = dragging {
                                    loupe(image, corner: corners[i], frame: frame)
                                        .position(x: point(corners[i], frame).x < geo.size.width / 2
                                                     ? geo.size.width - 86 : 86, y: 86)
                                }
                            }
                            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                        }
                        .clipped()
                        .padding(24)
                    } else {
                        ProgressView().tint(.white)
                    }
                }
                VStack(spacing: 12) {
                    Text("Die vier Punkte auf die Ecken des Puzzlebilds ziehen, ohne Rand und Titel. Mit zwei Fingern vergrößern, mit einem verschieben, Doppeltippen zeigt wieder alles.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        corners = initial ?? Self.defaultCorners
                        withAnimation(.easeOut(duration: 0.2)) { resetView() }
                    } label: {
                        Label("Zurücksetzen", systemImage: "arrow.counterclockwise")
                    }
                    .buttonStyle(.pkOutline)
                }
                .padding(20)
                .background(Theme.paper)
            }
            .navigationTitle("Ecken anpassen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Übernehmen") {
                        onDone(corners)
                        dismiss()
                    }
                }
            }
            .task {
                if let initial, initial.count == 4 { corners = initial }
                if let cg = await MatchingEngine.shared.photoPreview(photo) { image = UIImage(cgImage: cg) }
            }
        }
    }

    /// Bildfläche bei „einpassen“ in der verfügbaren Größe
    private func fitted(_ size: CGSize, in box: CGSize) -> CGRect {
        let s = min(box.width / size.width, box.height / size.height)
        let w = size.width * s, h = size.height * s
        return CGRect(x: (box.width - w) / 2, y: (box.height - h) / 2, width: w, height: h)
    }

    /// Die eingepasste Bildfläche mit Vergrößerung und Verschiebung
    private func shown(_ fit: CGRect, in box: CGSize) -> CGRect {
        let w = fit.width * zoom, h = fit.height * zoom
        return CGRect(x: box.width / 2 + pan.width - w / 2, y: box.height / 2 + pan.height - h / 2,
                      width: w, height: h)
    }

    /// Verschiebung so begrenzen, dass das Bild die Ansicht nicht verlässt
    private func clampedPan(_ p: CGSize, in box: CGSize, zoom z: CGFloat? = nil) -> CGSize {
        guard let image else { return .zero }
        let fit = fitted(image.size, in: box), z = z ?? zoom
        let mx = max(0, (fit.width * z - box.width) / 2), my = max(0, (fit.height * z - box.height) / 2)
        return CGSize(width: min(mx, max(-mx, p.width)), height: min(my, max(-my, p.height)))
    }

    private func resetView() {
        zoom = 1; zoomBase = 1; pan = .zero; panBase = .zero; pinching = false
    }

    /// Zwei Finger vergrößern um die Stelle zwischen den Fingern, ein Finger verschiebt
    private func viewGesture(in box: CGSize) -> some Gesture {
        let magnify = MagnifyGesture()
            .onChanged { v in
                if !pinching {
                    pinching = true
                    zoomBase = zoom
                    panBase = pan
                }
                let z = min(Self.maxZoom, max(1, zoomBase * v.magnification))
                // die Stelle unter den Fingern bleibt stehen
                let ax = v.startLocation.x - box.width / 2, ay = v.startLocation.y - box.height / 2
                let f = z / zoomBase
                zoom = z
                pan = clampedPan(CGSize(width: (panBase.width - ax) * f + ax,
                                        height: (panBase.height - ay) * f + ay), in: box, zoom: z)
            }
            .onEnded { _ in pinching = false }
        // schrittweise, damit nach dem Aufziehen nichts springt, wenn ein Finger liegen bleibt
        let drag = DragGesture()
            .onChanged { v in
                defer { lastPan = v.translation }
                guard !pinching else { return }
                pan = clampedPan(CGSize(width: pan.width + v.translation.width - lastPan.width,
                                        height: pan.height + v.translation.height - lastPan.height), in: box)
            }
            .onEnded { _ in lastPan = .zero }
        return magnify.simultaneously(with: drag)
    }

    private func point(_ c: CGPoint, _ frame: CGRect) -> CGPoint {
        CGPoint(x: frame.minX + c.x * frame.width, y: frame.minY + c.y * frame.height)
    }

    /// Außerhalb des Vierecks abdunkeln, das Viereck selbst mit einer hellen Linie
    private func shade(in frame: CGRect) -> some View {
        let quad = Path { p in
            p.move(to: point(corners[0], frame))
            for c in corners.dropFirst() { p.addLine(to: point(c, frame)) }
            p.closeSubpath()
        }
        return ZStack {
            Path { p in
                p.addRect(frame)
                p.addPath(quad)
            }
            .fill(Color.black.opacity(0.5), style: FillStyle(eoFill: true))
            quad.stroke(Color.white, lineWidth: 2)
        }
        .allowsHitTesting(false)
    }

    private func handle(_ i: Int, in frame: CGRect) -> some View {
        Circle()
            .fill(Color.white)
            .overlay(Circle().stroke(Theme.ink, lineWidth: 2))
            .frame(width: 26, height: 26)
            .frame(width: 48, height: 48)
            .contentShape(Rectangle())
            .position(point(corners[i], frame))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        if dragging != i {
                            dragging = i
                            lastTranslation = .zero
                        }
                        // Langsam gezogen bewegt sich der Punkt nur ein Viertel so weit wie der Finger,
                        // zum genauen Setzen; schnell gezogen folgt er ihm ganz.
                        let speed = hypot(v.velocity.width, v.velocity.height)
                        let gain = 0.25 + 0.75 * min(1, max(0, (speed - 60) / 340))
                        let dx = (v.translation.width - lastTranslation.width) * gain
                        let dy = (v.translation.height - lastTranslation.height) * gain
                        lastTranslation = v.translation
                        corners[i] = CGPoint(x: min(1, max(0, corners[i].x + dx / frame.width)),
                                             y: min(1, max(0, corners[i].y + dy / frame.height)))
                    }
                    .onEnded { _ in dragging = nil }
            )
            .accessibilityLabel(Text(LocalizedStringKey(["Ecke oben links", "Ecke oben rechts",
                                                         "Ecke unten rechts", "Ecke unten links"][i])))
    }

    /// Lupe um die gezogene Ecke, mit Fadenkreuz: sechsfach gegenüber dem ganzen Foto,
    /// bei vergrößerter Ansicht mindestens doppelt so groß wie diese
    private func loupe(_ image: UIImage, corner: CGPoint, frame: CGRect) -> some View {
        let d: CGFloat = 140, zoom: CGFloat = max(2, 6 / self.zoom)
        let w = frame.width * zoom, h = frame.height * zoom
        return Image(uiImage: image)
            .resizable()
            .frame(width: w, height: h)
            .offset(x: d / 2 - corner.x * w, y: d / 2 - corner.y * h)
            .frame(width: d, height: d, alignment: .topLeading)
            .clipped()
            .overlay {
                ZStack {
                    Rectangle().fill(Color.white).frame(width: 1, height: 22)
                    Rectangle().fill(Color.white).frame(width: 22, height: 1)
                }
            }
            .clipShape(Circle())
            .overlay(Circle().stroke(Color.white, lineWidth: 2))
            .shadow(radius: 6)
            .allowsHitTesting(false)
    }
}
