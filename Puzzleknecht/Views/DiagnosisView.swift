import PuzzleknechtCore
import SwiftUI

/// Bericht an den Entwickler: wahlweise mit der richtigen Stelle, wenn der Tester sie kennt.
struct DiagnosisView: View {
    let puzzle: Puzzle
    let match: PieceMatch
    let poster: UIImage
    @Environment(\.dismiss) private var dismiss

    @State private var known = false
    @State private var row = 0
    @State private var col = 0
    @State private var file: URL?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    BoxChoice(options: [(false, "Weiß ich nicht"), (true, "Weiß ich")], selection: $known)
                } header: {
                    Text("Wo gehört das Teil hin?").pkLabel()
                } footer: {
                    Text("Auch ohne die richtige Stelle hilft der Bericht. Kennst du sie, wird daraus ein Testfall, an dem sich die App verbessern lässt.")
                }
                .pkSection()

                if known {
                    Section {
                        ZStack {
                            Theme.stage
                            PosterGridView(image: poster, grid: puzzle.grid, placed: puzzle.placed,
                                           highlight: CellHighlight(rows: row...row, cols: col...col, dimOutside: false),
                                           onTapCell: { r, c in row = r; col = c })
                        }
                        .frame(maxHeight: 360)
                        .listRowInsets(Theme.imageRowInsets)
                        Stepper(value: $row, in: 0...(puzzle.rows - 1)) {
                            Text("Reihe \(row + 1)")
                        }
                        Stepper(value: $col, in: 0...(puzzle.cols - 1)) {
                            Text("Spalte \(col + 1)")
                        }
                    } header: {
                        Text("Stelle antippen, dann genau einstellen").pkLabel()
                    }
                    .pkSection()
                }

                Section {
                } footer: {
                    Text("Der Bericht enthält das Motiv, das Foto des Teils und die Vorschläge der App, als ZIP-Datei. Er geht nur weg, wenn du ihn selbst sendest.")
                }
            }
            .pkForm()
            .safeAreaInset(edge: .bottom, spacing: 0) {
                SendToDeveloper(file: file, subject: String(localized: "Puzzleknecht: Diagnose"),
                                message: String(localized: "Hallo, anbei ein Teil, das Puzzleknecht nicht richtig gefunden hat."))
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(Theme.paper)
                    .overlay(alignment: .top) { Rule() }
            }
            .navigationTitle("Diagnose senden")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Schließen") { dismiss() } }
            }
            .onAppear {
                if let c = match.result.candidates.first { row = c.row; col = c.col }
            }
            .task(id: known ? row * 10_000 + col : -1) {
                file = nil
                file = DiagnosisExport.zip(puzzle: puzzle, match: match, truth: known ? (row, col) : nil)
            }
        }
    }
}
