import PuzzleknechtCore
import SwiftData
import SwiftUI

/// Motiv neu fotografieren, drehen und Raster ändern für ein bestehendes Puzzle.
struct PosterSettingsView: View {
    @Bindable var puzzle: Puzzle
    @Environment(\.dismiss) private var dismiss

    @State private var data = Data()
    @State private var image: UIImage?
    @State private var rows = 2
    @State private var cols = 2
    @State private var busy = false
    @State private var errorText: String?
    /// Vierteldrehungen gegenüber dem gespeicherten Motiv
    @State private var turns = 0
    /// Das neue Foto und die Ecken, aus denen es entzerrt wurde (für „Ecken anpassen“)
    @State private var photo: Data?
    @State private var corners: [CGPoint]?
    @State private var editCorners = false

    private var aspect: Double {
        guard let image, image.size.height > 0 else { return 1 }
        return Double(image.size.width / image.size.height)
    }
    private var options: [PuzzleGrid] { PuzzleGrid.candidates(pieceCount: puzzle.pieceCount, aspect: aspect) }
    private var changed: Bool { rows != puzzle.rows || cols != puzzle.cols || data != puzzle.posterData }
    /// Gelegte Teile bleiben gültig, solange Raster und Lage gleich sind; nur das Foto ist neu
    private var keepsPlaced: Bool { rows == puzzle.rows && cols == puzzle.cols && turns % 4 == 0 }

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
                        .listRowInsets(Theme.imageRowInsets)
                    }
                    if busy {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("Motiv wird entzerrt …").foregroundStyle(Theme.secondary)
                        }
                    }
                    PhotoSourceButtons(cameraTitle: "Neu fotografieren", cameraMode: .poster) { photo in
                        replace(with: photo)
                    }
                    .disabled(busy)
                    .listRowBackground(Color.clear)
                    if photo != nil {
                        Button {
                            editCorners = true
                        } label: {
                            Label("Ecken anpassen", systemImage: "crop")
                        }
                        .disabled(busy)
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
                    Text("Ist das Foto unscharf, schief oder schlecht ausgeleuchtet, einfach neu fotografieren. Gelegte Teile bleiben erhalten, solange das Raster gleich bleibt.")
                }
                .pkSection()

                Section {
                    GridChooser(options: options, pieceCount: puzzle.pieceCount, rows: $rows, cols: $cols)
                } header: {
                    Text("Raster").pkLabel()
                } footer: {
                    Text("Ein anderes Raster oder Drehen setzt die gelegten Teile zurück.")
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
            .fullScreenCover(isPresented: $editCorners) {
                if let photo {
                    CornerEditorView(photo: photo, initial: corners) { c in
                        replace(with: photo, corners: c)
                    }
                }
            }
            .task {
                data = puzzle.posterData
                image = UIImage(data: data)
                rows = puzzle.rows
                cols = puzzle.cols
            }
        }
    }

    /// Neues Foto des Motivs: entzerren und so drehen, dass es zum Raster passt (Querformat bleibt Querformat).
    private func replace(with photo: Data, corners manual: [CGPoint]? = nil) {
        busy = true
        errorText = nil
        self.photo = photo
        Task {
            do {
                var p = try await MatchingEngine.shared.rectify(photo: photo, automatic: true, corners: manual)
                corners = p.corners
                if (p.aspect >= 1) != (cols >= rows) {
                    p = try await MatchingEngine.shared.rotate(p)
                }
                data = p.jpeg
                image = UIImage(cgImage: p.preview)
                turns = 0
            } catch {
                errorText = error.localizedDescription
            }
            busy = false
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
                turns = (turns + 1) % 4
            } catch {
                errorText = error.localizedDescription
            }
            busy = false
        }
    }

    private func save() {
        if changed {
            if keepsPlaced {
                puzzle.resetCalibration()
            } else {
                puzzle.resetPlaced()
            }
            puzzle.posterData = data
            puzzle.rows = rows
            puzzle.cols = cols
            Task { await MatchingEngine.shared.invalidate() }
        }
        dismiss()
    }
}
