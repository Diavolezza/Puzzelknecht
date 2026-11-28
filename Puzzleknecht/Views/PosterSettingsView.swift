import PuzzleknechtCore
import SwiftData
import SwiftUI

/// Motiv drehen und Raster ändern für ein bestehendes Puzzle.
struct PosterSettingsView: View {
    @Bindable var puzzle: Puzzle
    @Environment(\.dismiss) private var dismiss

    @State private var data = Data()
    @State private var image: UIImage?
    @State private var rows = 2
    @State private var cols = 2
    @State private var busy = false
    @State private var errorText: String?

    private var aspect: Double {
        guard let image, image.size.height > 0 else { return 1 }
        return Double(image.size.width / image.size.height)
    }
    private var options: [PuzzleGrid] { PuzzleGrid.candidates(pieceCount: puzzle.pieceCount, aspect: aspect) }
    private var changed: Bool { rows != puzzle.rows || cols != puzzle.cols || data.count != puzzle.posterData.count }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let image {
                        ZStack {
                            Theme.stage
                            PosterGridView(image: image, grid: PuzzleGrid(rows: rows, cols: cols))
                        }
                        .frame(maxHeight: 360)
                        .listRowInsets(EdgeInsets())
                    }
                    Button {
                        rotate()
                    } label: {
                        Label("Drehen", systemImage: "rotate.right")
                    }
                    .disabled(busy)
                } header: {
                    Text("Motiv").pkLabel()
                } footer: {
                    Text("Das Motiv so drehen, wie dein Puzzle liegt.")
                }
                .pkSection()

                Section {
                    GridChooser(options: options, pieceCount: puzzle.pieceCount, rows: $rows, cols: $cols)
                } header: {
                    Text("Raster").pkLabel()
                } footer: {
                    Text("Ändern setzt die gelegten Teile zurück.")
                }
                .pkSection()

                if let errorText {
                    Section {
                        Label(errorText, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.ink)
                    }
                    .pkSection()
                }
            }
            .pkForm()
            .navigationTitle("Motiv und Raster")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Sichern") { save() }.disabled(busy) }
            }
            .task {
                data = puzzle.posterData
                image = UIImage(data: data)
                rows = puzzle.rows
                cols = puzzle.cols
            }
        }
    }

    private func rotate() {
        busy = true
        let current = data
        Task {
            do {
                data = try await MatchingEngine.shared.rotate(posterData: current)
                image = UIImage(data: data)
                (rows, cols) = (cols, rows)
            } catch {
                errorText = error.localizedDescription
            }
            busy = false
        }
    }

    private func save() {
        if changed {
            puzzle.posterData = data
            puzzle.rows = rows
            puzzle.cols = cols
            puzzle.resetPlaced()
            Task { await MatchingEngine.shared.invalidate() }
        }
        dismiss()
    }
}
