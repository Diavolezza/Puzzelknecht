import PuzzleknechtCore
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
    @State private var zoomed = false
    @State private var diagnosis: [URL] = []

    private var candidates: [Candidate] { match.result.candidates }
    private var current: Candidate? { candidates.indices.contains(index) ? candidates[index] : nil }
    /// Unsicheres Ergebnis mit mehreren plausiblen Zellen: Bereich einfärben statt ein Neuntel zeigen
    private var showRegion: Bool { !match.result.isConfident && match.result.region.count >= 2 }
    private var region: [Int: Double] { showRegion ? match.result.region : [:] }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let c = current {
                    VStack(spacing: 16) {
                        header(c)
                        PosterGridView(image: poster, grid: puzzle.grid, placed: puzzle.placed,
                                       highlight: highlight(c), showGrid: revealed, region: region)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(alignment: .bottomTrailing) { zoomBadge }
                            .contentShape(Rectangle())
                            .onTapGesture { zoomed = true }
                            .accessibilityAddTraits(.isButton)
                            .accessibilityHint(Text("Zum Vergrößern antippen"))
                        if revealed {
                            ZoomedCellView(image: poster, grid: puzzle.grid, row: c.row, col: c.col)
                                .frame(maxHeight: 260)
                                .contentShape(Rectangle())
                                .onTapGesture { zoomed = true }
                        }
                        Text("Zum Vergrößern aufs Bild tippen")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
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
                if !diagnosis.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        ShareLink(items: diagnosis) {
                            Label("Diagnose teilen", systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }
            .task { diagnosis = DiagnosisExport.files(puzzle: puzzle, match: match) }
            .onAppear { revealed = hintMode == .exact }
            .fullScreenCover(isPresented: $zoomed) {
                if let c = current {
                    PosterZoomScreen(image: poster, grid: puzzle.grid, placed: puzzle.placed,
                                     highlight: highlight(c), showGrid: revealed, region: region,
                                     title: revealed ? Text("Reihe \(c.row + 1), Spalte \(c.col + 1)")
                                                     : Text("Irgendwo in diesem Bereich"))
                }
            }
        }
    }

    private var zoomBadge: some View {
        Image(systemName: "plus.magnifyingglass")
            .font(.body.weight(.semibold))
            .foregroundStyle(.white)
            .padding(8)
            .background(.black.opacity(0.55), in: Circle())
            .padding(8)
            .accessibilityHidden(true)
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
                if revealed && c.keypointMatches > 0 {
                    Label("\(c.keypointMatches) übereinstimmende Bildpunkte", systemImage: "checkmark.seal")
                        .font(.footnote)
                        .foregroundStyle(.green)
                }
                if match.result.offsetUnknown && match.result.positionConfidence >= 0.5 {
                    Label("Gefunden, aber die App kennt noch nicht genau, wie Motiv und Puzzle zueinander liegen. Das Teil gehört hierher oder direkt daneben (die anderen Vorschläge). Nach ein, zwei weiteren Teilen weiß sie es.",
                          systemImage: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else if showRegion {
                    Label("Unsicher. Das Teil liegt wahrscheinlich im orange markierten Bereich, je kräftiger, desto eher. Die Vorschläge sind die besten Stellen darin.",
                          systemImage: "questionmark.circle")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                } else if !match.result.isConfident {
                    Label("Unsicher, schau dir auch die anderen Vorschläge an", systemImage: "questionmark.circle")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
                if revealed {
                    turnHint(match.turn(for: c))
                        .font(.subheadline.weight(.semibold))
                }
            }
            Spacer(minLength: 0)
        }
    }

    /// Drehung gegenüber der Lage beim Fotografieren (oben im Foto = oben im Puzzle).
    @ViewBuilder
    private func turnHint(_ degrees: Int) -> some View {
        switch degrees {
        case 90: Label("Teil um 90° gegen den Uhrzeigersinn drehen", systemImage: "arrow.counterclockwise")
        case -90: Label("Teil um 90° im Uhrzeigersinn drehen", systemImage: "arrow.clockwise")
        case 180: Label("Teil auf den Kopf drehen (180°)", systemImage: "arrow.2.circlepath")
        default: Label("Teil liegt schon richtig herum", systemImage: "checkmark")
        }
    }

    @ViewBuilder
    private func actions(_ c: Candidate) -> some View {
        if revealed {
            Button {
                puzzle.confirm(c)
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
    private func highlight(_ c: Candidate) -> CellHighlight? {
        let g = puzzle.grid
        if revealed {
            return CellHighlight(rows: c.row...c.row, cols: c.col...c.col, dimOutside: !showRegion)
        }
        // Unsicher: der eingefärbte Bereich ist der Hinweis
        if showRegion { return nil }
        let reg = g.region(row: c.row, col: c.col)
        let r0 = reg.row * g.rows / 3, r1 = (reg.row + 1) * g.rows / 3 - 1
        let c0 = reg.col * g.cols / 3, c1 = (reg.col + 1) * g.cols / 3 - 1
        return CellHighlight(rows: r0...max(r0, r1), cols: c0...max(c0, c1))
    }
}
