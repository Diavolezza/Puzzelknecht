import PuzzelknechtCore
import SwiftData
import SwiftUI

/// Ergebnis für ein fotografiertes Teil: stufenweise erst der Bereich, dann die genaue Stelle;
/// Umschalten zwischen bis zu drei Vorschlägen.
struct ResultView: View {
    @Bindable var puzzle: Puzzle
    let match: PieceMatch
    let poster: UIImage

    @AppStorage("hintMode") private var hintMode: HintMode = .stepwise
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0
    @State private var revealed = false

    private var candidates: [Candidate] { match.result.candidates }
    private var current: Candidate? { candidates.indices.contains(index) ? candidates[index] : nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let c = current {
                    VStack(spacing: 16) {
                        header(c)
                        PosterGridView(image: poster, grid: puzzle.grid, placed: puzzle.placed,
                                       highlight: highlight(c), showGrid: revealed)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        if revealed {
                            ZoomedCellView(image: poster, grid: puzzle.grid, row: c.row, col: c.col)
                                .frame(maxHeight: 260)
                        }
                        if candidates.count > 1 {
                            Picker("Vorschlag", selection: $index) {
                                ForEach(candidates.indices, id: \.self) { i in
                                    Text(verbatim: "\(i + 1)").tag(i)
                                }
                            }
                            .pickerStyle(.segmented)
                        }
                        actions(c)
                    }
                    .padding()
                } else {
                    ContentUnavailableView("Kein Platz gefunden", systemImage: "questionmark.square.dashed",
                                           description: Text("Sind vielleicht schon alle passenden Stellen als gelegt markiert?"))
                }
            }
            .navigationTitle("Vorschlag")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Schließen") { dismiss() } }
            }
            .onAppear { revealed = hintMode == .exact }
        }
    }

    @ViewBuilder
    private func header(_ c: Candidate) -> some View {
        HStack(alignment: .center, spacing: 16) {
            if match.orientationImages.indices.contains(c.orientation) {
                Image(decorative: match.orientationImages[c.orientation], scale: 1)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 90, height: 90)
                    .accessibilityLabel(Text("Das Teil, so gedreht, wie es ins Bild gehört"))
            }
            VStack(alignment: .leading, spacing: 6) {
                if revealed {
                    Text("Reihe \(c.row + 1), Spalte \(c.col + 1)").font(.title3.bold())
                } else {
                    Text("Irgendwo in diesem Bereich").font(.title3.bold())
                }
                HStack(spacing: 4) {
                    Text("Wahrscheinlichkeit")
                    Text(c.probability, format: .percent.precision(.fractionLength(0)))
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                if !match.result.isConfident {
                    Label("Unsicher, schau dir auch die anderen Vorschläge an", systemImage: "questionmark.circle")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
                if revealed {
                    Text("Links: so gedreht gehört das Teil ins Bild.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func actions(_ c: Candidate) -> some View {
        if revealed {
            Button {
                puzzle.markPlaced(row: c.row, col: c.col)
                dismiss()
            } label: {
                Label("Passt, als gelegt markieren", systemImage: "checkmark.circle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        } else {
            Button {
                withAnimation { revealed = true }
            } label: {
                Label("Genau zeigen", systemImage: "scope")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
    }

    /// Erste Stufe: ein Neuntel des Motivs; zweite Stufe: die Zelle selbst.
    private func highlight(_ c: Candidate) -> CellHighlight {
        let g = puzzle.grid
        if revealed {
            return CellHighlight(rows: c.row...c.row, cols: c.col...c.col)
        }
        let reg = g.region(row: c.row, col: c.col)
        let r0 = reg.row * g.rows / 3, r1 = (reg.row + 1) * g.rows / 3 - 1
        let c0 = reg.col * g.cols / 3, c1 = (reg.col + 1) * g.cols / 3 - 1
        return CellHighlight(rows: r0...max(r0, r1), cols: c0...max(c0, c1))
    }
}
