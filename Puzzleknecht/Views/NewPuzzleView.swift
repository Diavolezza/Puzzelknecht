import PuzzleknechtCore
import SwiftData
import SwiftUI

/// Neues Puzzle: Motiv fotografieren, Teilezahl angeben, Raster prüfen.
struct NewPuzzleView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var pieceCount = 1000
    // Werden nach dem Foto aus Teilezahl und Seitenverhältnis vorgeschlagen
    @State private var rows = 25
    @State private var cols = 40
    @State private var photo: Data?
    @State private var poster: RectifiedPoster?
    @State private var automatic = true
    /// Vierteldrehungen im Uhrzeigersinn gegenüber dem Foto, damit das Motiv so liegt wie das Puzzle
    @State private var turns = 0
    @State private var busy = false
    @State private var errorText: String?

    private var grid: PuzzleGrid { PuzzleGrid(rows: rows, cols: cols) }
    private var gridOptions: [PuzzleGrid] {
        guard let poster else { return [] }
        return PuzzleGrid.candidates(pieceCount: pieceCount, aspect: poster.aspect)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let poster {
                        PosterGridView(image: UIImage(cgImage: poster.preview), grid: grid)
                            .listRowInsets(EdgeInsets())
                        Picker("Format", selection: landscape) {
                            Text("Querformat").tag(true)
                            Text("Hochformat").tag(false)
                        }
                        .pickerStyle(.segmented)
                        .disabled(busy)
                        Button {
                            rotate(by: 2)
                        } label: {
                            Label("Auf den Kopf drehen", systemImage: "arrow.up.arrow.down")
                        }
                        .disabled(busy)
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
                    PhotoSourceButtons(cameraTitle: poster == nil ? "Motiv fotografieren" : "Neu fotografieren", cameraMode: .poster) { data in
                        photo = data
                        rectify()
                    }
                    .listRowBackground(Color.clear)
                } header: {
                    Text("Motiv")
                } footer: {
                    if poster != nil {
                        Text("Format so wählen, wie dein Puzzle liegt. Ist Tisch mit im Bild, neu fotografieren, mit etwas Abstand zum Rand.")
                    }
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
                    if poster != nil {
                        GridChooser(options: gridOptions, pieceCount: pieceCount, rows: $rows, cols: $cols)
                    } else {
                        Text("Nach dem Foto schlägt die App Spalten und Reihen vor, passend zu Teilezahl und Format.")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Raster")
                } footer: {
                    Text("Die Teilezahl allein legt das Raster nicht fest, und manchmal ist sie gar nicht bekannt. Am sichersten: die Randteile einer langen und einer kurzen Seite zählen, Ecken mitgezählt, und als Spalten und Reihen einstellen.")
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

    /// Querformat oder Hochformat; ein Wechsel dreht das Motiv um 90°.
    private var landscape: Binding<Bool> {
        Binding(get: { (poster?.aspect ?? 1) >= 1 },
                set: { wanted in
                    guard let poster, (poster.aspect >= 1) != wanted else { return }
                    rotate(by: 1)
                })
    }

    /// Das schon entzerrte Motiv drehen (ohne erneutes Entzerren).
    private func rotate(by quarters: Int) {
        guard let current = poster else { return }
        busy = true
        Task {
            do {
                var p = current
                for _ in 0..<quarters { p = try await MatchingEngine.shared.rotate(p) }
                turns = (turns + quarters) % 4
                poster = p
                guessGrid()
            } catch {
                errorText = error.localizedDescription
            }
            busy = false
        }
    }

    private func rectify() {
        guard let photo else { return }
        busy = true
        errorText = nil
        Task {
            do {
                var p = try await MatchingEngine.shared.rectify(photo: photo, automatic: automatic)
                for _ in 0..<turns { p = try await MatchingEngine.shared.rotate(p) }
                poster = p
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
