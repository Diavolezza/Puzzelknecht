import PhotosUI
import PuzzelknechtCore
import SwiftUI
import UIKit

/// Kamera über UIImagePickerController; liefert das Foto als Daten (mit EXIF-Drehung).
/// Ohne Kamera (Simulator) öffnet sich die Fotomediathek.
struct CameraPicker: UIViewControllerRepresentable {
    var onImage: (Data) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage, let data = image.jpegData(compressionQuality: 0.95) {
                parent.onImage(data)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

/// Zwei Wege zu einem Foto: Kamera oder Fotomediathek.
struct PhotoSourceButtons: View {
    let cameraTitle: LocalizedStringKey
    var onImage: (Data) -> Void
    @State private var showCamera = false
    @State private var item: PhotosPickerItem?

    var body: some View {
        HStack {
            Button {
                showCamera = true
            } label: {
                Label(cameraTitle, systemImage: "camera")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)

            PhotosPicker(selection: $item, matching: .images) {
                Label("Fotos", systemImage: "photo.on.rectangle")
            }
            .buttonStyle(.bordered)
        }
        .controlSize(.large)
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker(onImage: onImage).ignoresSafeArea()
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

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFit()
            .overlay {
                Canvas { ctx, size in
                    let cw = size.width / CGFloat(grid.cols), ch = size.height / CGFloat(grid.rows)
                    for cell in placed {
                        let (r, c) = grid.cell(at: cell)
                        ctx.fill(Path(CGRect(x: CGFloat(c) * cw, y: CGFloat(r) * ch, width: cw, height: ch)),
                                 with: .color(.black.opacity(0.55)))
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
                        ctx.stroke(Path(rect.insetBy(dx: -1, dy: -1)), with: .color(.yellow), lineWidth: 3)
                    }
                }
                .allowsHitTesting(false)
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

    var body: some View {
        if let z = cropped() {
            PosterGridView(image: z.image, grid: PuzzleGrid(rows: z.rows, cols: z.cols),
                           highlight: CellHighlight(rows: z.row...z.row, cols: z.col...z.col, dimOutside: false))
                .clipShape(RoundedRectangle(cornerRadius: 8))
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
    @Binding var rows: Int
    @Binding var cols: Int

    var body: some View {
        if !options.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(options, id: \.self) { g in
                        Button {
                            cols = g.cols
                            rows = g.rows
                        } label: {
                            Text(verbatim: "\(g.cols) × \(g.rows)")
                        }
                        .buttonStyle(.bordered)
                        .tint(g.rows == rows && g.cols == cols ? Color.accentColor : Color.secondary)
                    }
                }
            }
        }
        Stepper(value: $cols, in: 2...200) { LabeledContent("Spalten", value: "\(cols)") }
        Stepper(value: $rows, in: 2...200) { LabeledContent("Reihen", value: "\(rows)") }
        LabeledContent("Teile im Raster", value: "\(rows * cols)")
    }
}
