import PhotosUI
import PuzzleknechtCore
import SwiftUI
import UIKit

/// Zwei Wege zu einem Foto: Kamera mit Sucherhilfen oder Fotomediathek.
struct PhotoSourceButtons: View {
    let cameraTitle: LocalizedStringKey
    var cameraMode: CameraScreen.Mode = .piece
    var onImage: (Data) -> Void
    @State private var showCamera = false
    @State private var item: PhotosPickerItem?

    var body: some View {
        HStack {
            Button {
                showCamera = true
            } label: {
                Label(cameraTitle, systemImage: "camera")
            }
            .buttonStyle(.pkPrimary)

            // Nur das Symbol: der Hauptknopf bekommt die Breite für seinen Text
            PhotosPicker(selection: $item, matching: .images) {
                Label("Fotos", systemImage: "photo.on.rectangle")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.pkOutline)
            .frame(width: 64)
            .accessibilityLabel(Text("Foto aus der Mediathek"))
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraScreen(mode: cameraMode, onImage: onImage)
        }
        .onChange(of: item) { _, newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self) { onImage(data) }
                item = nil
            }
        }
    }
}

/// Hervorgehobener Bereich auf dem Motiv (in Zellen, Grenzen einschließlich).
struct CellHighlight: Equatable {
    var rows: ClosedRange<Int>
    var cols: ClosedRange<Int>
    /// Umgebung abdunkeln
    var dimOutside = true
}

/// Motiv mit Raster, gelegten Teilen und optionaler Hervorhebung.
struct PosterGridView: View {
    let image: UIImage
    let grid: PuzzleGrid
    var placed: Set<Int> = []
    var highlight: CellHighlight?
    var showGrid = true
    /// Plausibler Bereich (Zelle → Gewicht 0…1), orange eingefärbt
    var region: [Int: Double] = [:]
    /// Rahmen ganz ausfüllen (Ränder werden abgeschnitten) statt einpassen
    var fill = false
    /// Antippen einer Zelle (Reihe, Spalte)
    var onTapCell: ((Int, Int) -> Void)?

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .aspectRatio(contentMode: fill ? .fill : .fit)
            .overlay {
                Canvas { ctx, size in
                    let cw = size.width / CGFloat(grid.cols), ch = size.height / CGFloat(grid.rows)
                    for cell in placed {
                        let (r, c) = grid.cell(at: cell)
                        ctx.fill(Path(CGRect(x: CGFloat(c) * cw, y: CGFloat(r) * ch, width: cw, height: ch)),
                                 with: .color(.black.opacity(0.55)))
                    }
                    for (cell, w) in region {
                        let (r, c) = grid.cell(at: cell)
                        ctx.fill(Path(CGRect(x: CGFloat(c) * cw, y: CGFloat(r) * ch, width: cw, height: ch)),
                                 with: .color(Theme.accent.opacity(0.2 + 0.5 * w)))
                    }
                    if showGrid && cw >= 4 {
                        var lines = Path()
                        for i in 1..<grid.cols { lines.move(to: CGPoint(x: CGFloat(i) * cw, y: 0)); lines.addLine(to: CGPoint(x: CGFloat(i) * cw, y: size.height)) }
                        for i in 1..<grid.rows { lines.move(to: CGPoint(x: 0, y: CGFloat(i) * ch)); lines.addLine(to: CGPoint(x: size.width, y: CGFloat(i) * ch)) }
                        ctx.stroke(lines, with: .color(.white.opacity(0.18)), lineWidth: 0.5)
                    }
                    if let h = highlight {
                        let rect = CGRect(x: CGFloat(h.cols.lowerBound) * cw, y: CGFloat(h.rows.lowerBound) * ch,
                                          width: CGFloat(h.cols.count) * cw, height: CGFloat(h.rows.count) * ch)
                        if h.dimOutside {
                            var outside = Path(CGRect(origin: .zero, size: size))
                            outside.addRect(rect)
                            ctx.fill(outside, with: .color(.black.opacity(0.5)), style: FillStyle(eoFill: true))
                        }
                        ctx.stroke(Path(rect.insetBy(dx: -1, dy: -1)), with: .color(Theme.accent), lineWidth: 3)
                    }
                }
                .allowsHitTesting(false)
            }
            .overlay {
                if let onTapCell {
                    GeometryReader { geo in
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { p in
                                guard geo.size.width > 0, geo.size.height > 0 else { return }
                                let c = Int(p.x / geo.size.width * CGFloat(grid.cols))
                                let r = Int(p.y / geo.size.height * CGFloat(grid.rows))
                                onTapCell(min(max(r, 0), grid.rows - 1), min(max(c, 0), grid.cols - 1))
                            }
                    }
                }
            }
    }
}

/// Vergrößerter Ausschnitt um eine Zelle, die Zelle hervorgehoben.
struct ZoomedCellView: View {
    let image: UIImage
    let grid: PuzzleGrid
    let row: Int
    let col: Int
    var radius = 2
    /// Rahmen ganz ausfüllen; die Zelle liegt in der Mitte und bleibt sichtbar
    var fill = false

    var body: some View {
        if let z = cropped() {
            PosterGridView(image: z.image, grid: PuzzleGrid(rows: z.rows, cols: z.cols),
                           highlight: CellHighlight(rows: z.row...z.row, cols: z.col...z.col, dimOutside: false),
                           fill: fill)
                .clipped()
        }
    }

    /// Ausschnitt von (2·radius+1)² Zellen, am Rand verschoben; dazu die Lage der Zelle darin.
    private func cropped() -> (image: UIImage, rows: Int, cols: Int, row: Int, col: Int)? {
        guard let cg = image.cgImage else { return nil }
        let n = 2 * radius + 1
        let rows = min(n, grid.rows), cols = min(n, grid.cols)
        let r0 = min(max(0, row - radius), grid.rows - rows)
        let c0 = min(max(0, col - radius), grid.cols - cols)
        let cw = Double(cg.width) / Double(grid.cols), ch = Double(cg.height) / Double(grid.rows)
        let rect = CGRect(x: Double(c0) * cw, y: Double(r0) * ch, width: Double(cols) * cw, height: Double(rows) * ch).integral
        guard let part = cg.cropping(to: rect) else { return nil }
        return (image: UIImage(cgImage: part), rows: rows, cols: cols, row: row - r0, col: col - c0)
    }
}

/// Rasterwahl: Vorschläge zur Teilezahl als Knöpfe, dazu Spalten und Reihen zum Einstellen.
struct GridChooser: View {
    let options: [PuzzleGrid]
    /// Teilezahl laut Schachtel; weicht das Raster davon ab, erscheint eine Warnung
    var pieceCount: Int?
    @Binding var rows: Int
    @Binding var cols: Int

    var body: some View {
        if !options.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Text("Vorschlag").pkLabel()
                    ForEach(options, id: \.self) { g in
                        Button {
                            cols = g.cols
                            rows = g.rows
                        } label: {
                            Text(verbatim: "\(g.cols) × \(g.rows)")
                        }
                        .buttonStyle(ChipButtonStyle(selected: g.rows == rows && g.cols == cols))
                    }
                }
                .padding(.vertical, 2)
            }
        }
        Stepper(value: $cols, in: 2...200) { LabeledContent("Spalten", value: "\(cols)") }
        Stepper(value: $rows, in: 2...200) { LabeledContent("Reihen", value: "\(rows)") }
        LabeledContent("Teile im Raster", value: "\(rows * cols)")
        if let n = pieceCount, n > 0, rows * cols != n {
            Label("Das Raster ergibt \(rows * cols) Teile, das Puzzle hat \(n). Bitte einen Vorschlag antippen oder Spalten und Reihen anpassen.",
                  systemImage: "exclamationmark.triangle")
                .font(.footnote)
                .foregroundStyle(Theme.ink)
        }
    }
}
