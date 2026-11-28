import PuzzleknechtCore
import SwiftData
import SwiftUI

struct PuzzleDetailView: View {
    @Bindable var puzzle: Puzzle
    @State private var posterImage: UIImage?
    @State private var busy = false
    @State private var step: MatchingEngine.Progress?
    @State private var match: PieceMatch?
    @State private var errorText: String?
    @State private var confirmReset = false
    @State private var showPosterSettings = false
    @State private var confirmDelete = false
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let posterImage {
                    PosterGridView(image: posterImage, grid: puzzle.grid, placed: puzzle.placed, showGrid: false)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                } else {
                    ProgressView().frame(height: 200)
                }

                Text("\(puzzle.placedCells.count) von \(puzzle.grid.count) Teilen gelegt")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                PhotoSourceButtons(cameraTitle: "Teil fotografieren") { data in
                    find(data)
                }
                .disabled(busy)

                if busy {
                    ProgressView {
                        if let step { Text(step.text) } else { Text("Suche den Platz …") }
                    }
                }
                if let errorText {
                    Text(errorText)
                        .font(.callout)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }

                Text("Tipp: Das Teil einzeln auf einen einfarbigen Untergrund legen und senkrecht von oben fotografieren, so dass es etwa ein Drittel des Bilds füllt. Das iPhone so halten, dass oben im Foto dieselbe Richtung ist wie oben im Puzzle, dann stimmt der Drehhinweis.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding()
        }
        .navigationTitle(puzzle.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { showPosterSettings = true } label: { Label("Motiv und Raster …", systemImage: "rectangle.split.3x3") }
                    Button("Gelegte Teile zurücksetzen", role: .destructive) { confirmReset = true }
                    Button(role: .destructive) { confirmDelete = true } label: {
                        Label("Puzzle löschen", systemImage: "trash")
                    }
                } label: {
                    Label("Mehr", systemImage: "ellipsis.circle")
                }
            }
        }
        .confirmationDialog("Alle Teile wieder als nicht gelegt markieren?", isPresented: $confirmReset,
                            titleVisibility: .visible) {
            Button("Zurücksetzen", role: .destructive) { puzzle.resetPlaced() }
        }
        .confirmationDialog("Puzzle löschen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) {
                let p = puzzle
                dismiss()
                context.delete(p)
            }
        } message: {
            Text("„\(puzzle.name)“ mit Motiv und gelegten Teilen wird gelöscht.")
        }
        .sheet(isPresented: $showPosterSettings) { PosterSettingsView(puzzle: puzzle) }
        .onChange(of: puzzle.posterData) { _, data in posterImage = UIImage(data: data) }
        .sheet(item: $match) { m in
            if let posterImage {
                ResultView(puzzle: puzzle, match: m, poster: posterImage)
            }
        }
        .task(id: puzzle.id) {
            puzzle.lastUsed = Date()
            let data = puzzle.posterData
            posterImage = UIImage(data: data)
            // Motiv im Hintergrund vorbereiten, damit die erste Suche schneller ist
            let id = puzzle.id, grid = puzzle.grid
            await MatchingEngine.shared.prepare(id: id, posterData: data, grid: grid)
        }
    }

    private func find(_ pieceData: Data) {
        busy = true
        errorText = nil
        let id = puzzle.id, data = puzzle.posterData, grid = puzzle.grid, placed = puzzle.placed
        let calibration = puzzle.calibration
        step = nil
        Task {
            do {
                match = try await MatchingEngine.shared.locate(pieceData: pieceData, puzzleID: id,
                                                                posterData: data, grid: grid, placed: placed,
                                                                calibration: calibration) { s in
                    Task { @MainActor in step = s }
                }
                if let m = match { puzzle.record(m.result) }
            } catch {
                errorText = error.localizedDescription
            }
            busy = false
        }
    }
}
