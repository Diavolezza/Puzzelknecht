import PuzzelknechtCore
import SwiftData
import SwiftUI

/// Neues Puzzle: Motiv fotografieren, Teilezahl angeben, Raster prüfen.
struct NewPuzzleView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var pieceCount = 1000
    @State private var rows = 27
    @State private var cols = 38
    @State private var photo: Data?
    @State private var poster: RectifiedPoster?
    @State private var automatic = true
    @State private var busy = false
    @State private var errorText: String?

    private var grid: PuzzleGrid { PuzzleGrid(rows: rows, cols: cols) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let poster {
                        PosterGridView(image: UIImage(cgImage: poster.image), grid: grid)
                            .listRowInsets(EdgeInsets())
                        Toggle("Rand automatisch erkennen", isOn: $automatic)
                        if automatic && !poster.found {
                            Text("Kein Rand erkannt, es wird das ganze Foto verwendet.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    } else if busy {
                        HStack { Spacer(); ProgressView(); Spacer() }
                    } else {
                        Text("Das ganze Motiv möglichst gerade von oben fotografieren, ohne Spiegelungen. Ein Poster ist besser als die Schachtel, weil es größer gedruckt ist.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    PhotoSourceButtons(cameraTitle: poster == nil ? "Motiv fotografieren" : "Neu fotografieren") { data in
                        photo = data
                        rectify()
                    }
                    .listRowBackground(Color.clear)
                } header: {
                    Text("Motiv")
                }

                Section {
                    TextField("Name", text: $name)
                    LabeledContent("Teile") {
                        TextField("Teile", value: $pieceCount, format: .number)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                } header: {
                    Text("Puzzle")
                }

                Section {
                    Stepper(value: $cols, in: 2...200) { LabeledContent("Spalten", value: "\(cols)") }
                    Stepper(value: $rows, in: 2...200) { LabeledContent("Reihen", value: "\(rows)") }
                } header: {
                    Text("Raster")
                } footer: {
                    Text("Aus Teilezahl und Seitenverhältnis geschätzt. Bitte prüfen: Die Linien sollten ungefähr auf den Teilen liegen. Ein Puzzle mit 1000 Teilen hat meist 38 × 27.")
                }

                if let errorText {
                    Section { Text(errorText).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Neues Puzzle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Sichern") { save() }.disabled(poster == nil) }
            }
            .onChange(of: pieceCount) { _, _ in guessGrid() }
            .onChange(of: automatic) { _, _ in rectify() }
        }
    }

    private func rectify() {
        guard let photo else { return }
        busy = true
        errorText = nil
        Task {
            do {
                poster = try await MatchingEngine.shared.rectify(photo: photo, automatic: automatic)
                guessGrid()
            } catch {
                errorText = error.localizedDescription
            }
            busy = false
        }
    }

    private func guessGrid() {
        guard let poster, pieceCount >= 4, pieceCount <= 20000 else { return }
        let g = PuzzleGrid.guess(pieceCount: pieceCount, aspect: poster.aspect)
        rows = g.rows
        cols = g.cols
    }

    private func save() {
        guard let poster else { return }
        let title = name.trimmingCharacters(in: .whitespaces).isEmpty
            ? String(localized: "Puzzle vom \(Date().formatted(date: .abbreviated, time: .omitted))")
            : name
        let puzzle = Puzzle(name: title, pieceCount: pieceCount, grid: grid, posterData: poster.jpeg)
        context.insert(puzzle)
        dismiss()
    }
}
