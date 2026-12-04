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
    /// Von Hand gesetzte Ecken (normiert im Foto); haben Vorrang vor der Erkennung
    @State private var manualCorners: [CGPoint]?
    @State private var editCorners = false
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
                        ZStack {
                            Theme.stage
                            PosterGridView(image: UIImage(cgImage: poster.preview), grid: grid)
                        }
                        .frame(maxHeight: 360)
                        .listRowInsets(Theme.imageRowInsets)
                        BoxChoice(options: [(true, "Querformat"), (false, "Hochformat")], selection: landscape)
                            .disabled(busy)
                            .accessibilityLabel(Text("Format"))
                        Button {
                            rotate(by: 2)
                        } label: {
                            Label("Auf den Kopf drehen", systemImage: "arrow.up.arrow.down")
                        }
                        .disabled(busy)
                        Toggle("Rand automatisch erkennen", isOn: $automatic)
                        Button {
                            editCorners = true
                        } label: {
                            Label("Ecken anpassen", systemImage: "crop")
                        }
                        .disabled(busy || photo == nil)
                        if manualCorners != nil {
                            Text("Ecken von Hand gesetzt.")
                                .font(.footnote).foregroundStyle(Theme.secondary)
                        } else if automatic && !poster.found {
                            Text("Kein Rand erkannt, es wird das ganze Foto verwendet. Mit „Ecken anpassen“ lässt sich das Bild von Hand zuschneiden.")
                                .font(.footnote).foregroundStyle(Theme.secondary)
                        }
                    } else if busy {
                        HStack { Spacer(); ProgressView(); Spacer() }
                    } else {
                        Text("Das ganze Motiv möglichst gerade von oben fotografieren, ohne Spiegelungen. Ein Poster ist besser als die Schachtel, weil es größer gedruckt ist.")
                            .font(.footnote).foregroundStyle(Theme.secondary)
                    }
                    PhotoSourceButtons(cameraTitle: poster == nil ? "Motiv fotografieren" : "Neu fotografieren", cameraMode: .poster) { data in
                        photo = data
                        manualCorners = nil
                        rectify()
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } header: {
                    Text("Motiv").pkLabel()
                } footer: {
                    if poster != nil {
                        Text("Format so wählen, wie dein Puzzle liegt. Ist Tisch mit im Bild, neu fotografieren, mit etwas Abstand zum Rand.")
                    }
                }
                .pkSection()

                Section {
                    TextField("Name", text: $name)
                    LabeledContent("Teile") {
                        TextField("Teile", value: $pieceCount, format: .number)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                } header: {
                    Text("Puzzle").pkLabel()
                }
                .pkSection()

                Section {
                    if poster != nil {
                        GridChooser(options: gridOptions, pieceCount: pieceCount, rows: $rows, cols: $cols)
                    } else {
                        Text("Nach dem Foto schlägt die App Spalten und Reihen vor, passend zu Teilezahl und Format.")
                            .foregroundStyle(Theme.secondary)
                    }
                } header: {
                    Text("Raster").pkLabel()
                } footer: {
                    Text("Die Teilezahl allein legt das Raster nicht fest, und manchmal ist sie gar nicht bekannt. Am sichersten: die Randteile einer langen und einer kurzen Seite zählen, Ecken mitgezählt, und als Spalten und Reihen einstellen.")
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
            .navigationTitle("Neues Puzzle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Sichern") { save() }.disabled(poster == nil) }
            }
            .onChange(of: pieceCount) { _, _ in guessGrid() }
            .onChange(of: automatic) { _, _ in
                manualCorners = nil
                rectify()
            }
            .fullScreenCover(isPresented: $editCorners) {
                if let photo {
                    CornerEditorView(photo: photo, initial: manualCorners ?? poster?.corners) { corners in
                        manualCorners = corners
                        rectify()
                    }
                }
            }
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
                var p = try await MatchingEngine.shared.rectify(photo: photo, automatic: automatic,
                                                                corners: manualCorners)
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
