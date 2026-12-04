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
    /// Ecke, die gerade gezogen wird, und wo sie beim Anfassen lag
    @State private var dragging: Int?
    @State private var dragStart: CGPoint = .zero

    static let defaultCorners = [CGPoint(x: 0.08, y: 0.08), CGPoint(x: 0.92, y: 0.08),
                                 CGPoint(x: 0.92, y: 0.92), CGPoint(x: 0.08, y: 0.92)]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ZStack {
                    Theme.stage.ignoresSafeArea()
                    if let image {
                        GeometryReader { geo in
                            let frame = fitted(image.size, in: geo.size)
                            ZStack(alignment: .topLeading) {
                                Image(uiImage: image)
                                    .resizable()
                                    .frame(width: frame.width, height: frame.height)
                                    .offset(x: frame.minX, y: frame.minY)
                                shade(in: frame)
                                ForEach(0..<4, id: \.self) { i in
                                    handle(i, in: frame)
                                }
                                if let i = dragging {
                                    loupe(image, corner: corners[i], frame: frame)
                                        .position(x: corners[i].x < 0.5 ? geo.size.width - 76 : 76, y: 76)
                                }
                            }
                            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                        }
                        .padding(24)
                    } else {
                        ProgressView().tint(.white)
                    }
                }
                VStack(spacing: 12) {
                    Text("Die vier Punkte auf die Ecken des Puzzlebilds ziehen, ohne Rand und Titel.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        corners = initial ?? Self.defaultCorners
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
                            dragStart = corners[i]
                        }
                        corners[i] = CGPoint(x: min(1, max(0, dragStart.x + v.translation.width / frame.width)),
                                             y: min(1, max(0, dragStart.y + v.translation.height / frame.height)))
                    }
                    .onEnded { _ in dragging = nil }
            )
            .accessibilityLabel(Text(LocalizedStringKey(["Ecke oben links", "Ecke oben rechts",
                                                         "Ecke unten rechts", "Ecke unten links"][i])))
    }

    /// Lupe: dreifach vergrößert um die gezogene Ecke, mit Fadenkreuz
    private func loupe(_ image: UIImage, corner: CGPoint, frame: CGRect) -> some View {
        let d: CGFloat = 120, zoom: CGFloat = 3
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
