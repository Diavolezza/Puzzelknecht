import PuzzleknechtCore
import SwiftData
import SwiftUI

/// Ergebnis für ein fotografiertes Teil: stufenweise erst der Bereich, dann die genaue Stelle;
/// Umschalten zwischen bis zu drei Vorschlägen.
struct ResultView: View {
    @Bindable var puzzle: Puzzle
    let match: PieceMatch
    let poster: UIImage
    /// Nach „Passt“: das eingetragene Teil und ob die Zelle schon vorher als gelegt galt
    var onConfirm: (Candidate, Bool) -> Void = { _, _ in }

    @AppStorage("hintMode") private var hintMode: HintMode = .stepwise
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0
    @State private var revealed = false
    @State private var zoomed = false
    @State private var showDiagnosis = false
    /// Wurde eine Antwort gegeben (Passt / Keiner passt)? Sonst zählt das Schließen als „ohne Antwort“.
    @State private var answered = false

    private var candidates: [Candidate] { match.result.candidates }
    private var current: Candidate? { candidates.indices.contains(index) ? candidates[index] : nil }
    /// Unsicheres Ergebnis mit mehreren plausiblen Zellen: Bereich einfärben statt ein Neuntel zeigen
    private var uncertain: Bool { !match.result.isConfident }
    /// Ab so vielen Zellen ist der Bereich kein Bereich mehr, sondern über das Motiv verstreut
    static let scatteredRegion = 30
    /// Teil fast ohne Zeichnung: plausible Stellen über das ganze Motiv verteilt; dann nichts einfärben
    private var scattered: Bool { uncertain && match.result.region.count > Self.scatteredRegion }
    private var showRegion: Bool { uncertain && !scattered && match.result.region.count >= 2 }
    private var region: [Int: Double] { showRegion ? match.result.region : [:] }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let c = current {
                    VStack(alignment: .leading, spacing: 12) {
                        header(c)
                        Rule(strong: true)
                        // Höhe begrenzt, damit auch Hochformat-Motive ohne Scrollen hineinpassen
                        ZStack {
                            Theme.stage
                            PosterGridView(image: poster, grid: puzzle.grid, placed: puzzle.placed,
                                           highlight: highlight(c), showGrid: revealed, region: region)
                        }
                        .frame(maxWidth: .infinity, maxHeight: 360)
                        .overlay(alignment: .bottomTrailing) { zoomBadge }
                        .contentShape(Rectangle())
                        .onTapGesture { zoomed = true }
                        .accessibilityAddTraits(.isButton)
                        .accessibilityHint(Text("Zum Vergrößern antippen"))
                        status
                    }
                    .padding()
                } else {
                    ContentUnavailableView("Kein Platz gefunden", systemImage: "questionmark.square.dashed",
                                           description: Text("Sind vielleicht schon alle passenden Stellen als gelegt markiert?"))
                }
            }
            // Vorschläge und Knopf bleiben unten stehen, nur der Inhalt darüber scrollt
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let c = current { bottomBar(c) }
            }
            .background(Theme.paper)
            .navigationTitle("Vorschlag")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Schließen") { dismiss() } }
            }
            .sheet(isPresented: $showDiagnosis) {
                DiagnosisView(puzzle: puzzle, match: match, poster: poster)
            }
            .onDisappear {
                if !answered { log(.closed) }
            }
            // Bei unsicherem Ergebnis gleich die Stellen zeigen: sonst sähen die drei Vorschläge gleich aus
            .onAppear { revealed = hintMode == .exact || uncertain }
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
            .background(.black.opacity(0.55), in: Rectangle())
            .padding(8)
            .accessibilityHidden(true)
    }

    /// Kopf: Reihe und Spalte als große Zahlen (oder der Bereich), daneben das Teil und die Wahrscheinlichkeit
    @ViewBuilder
    private func header(_ c: Candidate) -> some View {
        VStack(alignment: .leading, spacing: 0) {
        HStack(alignment: .center, spacing: 12) {
            // Das Teil und daneben die Stelle im Motiv, gleich groß zum Vergleichen
            if match.orientationImages.indices.contains(c.orientation) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Dein Teil").pkLabel()
                    Image(decorative: match.orientationImages[c.orientation], scale: 1)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 84, height: 84)
                        .accessibilityLabel(Text("Das Teil, so gedreht, wie es ins Bild gehört"))
                }
            }
            if revealed {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Stelle").pkLabel()
                    ZoomedCellView(image: poster, grid: puzzle.grid, row: c.row, col: c.col, radius: 1, fill: true)
                        .frame(width: 84, height: 84)
                        .clipped()
                        .background(Theme.stage)
                        .contentShape(Rectangle())
                        .onTapGesture { zoomed = true }
                        .accessibilityLabel(Text("Die Stelle im Motiv"))
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 4) {
                if revealed {
                    HStack(alignment: .bottom, spacing: 14) {
                        BigNumber(label: "Reihe", value: c.row + 1, size: 40)
                        BigNumber(label: "Spalte", value: c.col + 1, size: 40)
                    }
                } else {
                    Text("Bereich").pkLabel()
                    Text("Irgendwo im markierten Bereich")
                        .font(.headline)
                        .multilineTextAlignment(.trailing)
                        .foregroundStyle(Theme.ink)
                }
            }
        }
        .padding(.bottom, 10)
        // Drehen und Wahrscheinlichkeit als Zeilen direkt darunter, damit sie ohne Scrollen zu sehen sind
        if revealed {
            infoRow("Drehen") {
                turnHint(match.turn(for: c))
            }
        }
        infoRow("Wahrscheinlichkeit") {
            Text(c.probability, format: .percent.precision(.fractionLength(0)))
                .monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Wahrscheinlichkeit \(Int((c.probability * 100).rounded())) Prozent"))
        }
    }

    /// Zeile mit Kleinüberschrift links und Wert rechts, darüber eine feine Linie
    private func infoRow<Content: View>(_ label: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            Rule()
            HStack(alignment: .firstTextBaseline) {
                Text(label).pkLabel()
                Spacer(minLength: 12)
                content()
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.vertical, 8)
        }
    }

    /// Hinweise zur Sicherheit des Ergebnisses
    @ViewBuilder
    private var status: some View {
        let c = current
        if revealed, let c, c.keypointMatches > 0 {
            Label("\(c.keypointMatches) übereinstimmende Bildpunkte", systemImage: "checkmark.seal")
                .font(.footnote)
                .foregroundStyle(Theme.secondary)
        }
        if let c, c.isPlaced {
            Label("Diese Stelle ist schon als gelegt eingetragen, die Bildpunkte passen aber klar. Vermutlich wurde dort früher ein anderes Teil falsch eingetragen.",
                  systemImage: "exclamationmark.triangle")
                .font(.footnote)
                .foregroundStyle(Theme.ink)
        }
        if match.result.offsetUnknown && match.result.positionConfidence >= 0.5 {
            Label("Gefunden, aber die App kennt noch nicht genau, wie Motiv und Puzzle zueinander liegen. Das Teil gehört hierher oder direkt daneben (die anderen Vorschläge). Nach ein, zwei weiteren Teilen weiß sie es.",
                  systemImage: "info.circle")
                .font(.footnote)
                .foregroundStyle(Theme.secondary)
        } else if scattered {
            // Kaum Zeichnung: die Stellen verteilen sich übers ganze Motiv
            Label("Das Teil hat kaum Zeichnung, deshalb kommen viele Stellen infrage. Die drei Vorschläge sind die besten davon, aber unsicher. Solche Teile am besten später legen, wenn weniger Stellen frei sind.",
                  systemImage: "questionmark.circle")
                .font(.footnote)
                .foregroundStyle(Theme.ink)
        } else if showRegion {
            Label("Unsicher. Das Teil liegt wahrscheinlich im orange markierten Bereich, je kräftiger, desto eher. Die Vorschläge sind die besten Stellen darin.",
                  systemImage: "questionmark.circle")
                .font(.footnote)
                .foregroundStyle(Theme.ink)
        } else if !match.result.isConfident {
            Label("Unsicher, schau dir auch die anderen Vorschläge an", systemImage: "questionmark.circle")
                .font(.footnote)
                .foregroundStyle(Theme.ink)
        }
        Text("Zum Vergrößern aufs Bild tippen")
            .font(.footnote)
            .foregroundStyle(Theme.secondary)
        // Für Rückmeldungen an den Entwickler, bewusst unauffällig
        Button {
            showDiagnosis = true
        } label: {
            Label("Diagnose an den Entwickler senden", systemImage: "square.and.arrow.up")
        }
        .font(.footnote)
        .foregroundStyle(Theme.secondary)
        .padding(.top, 8)
    }

    /// Drehung gegenüber der Lage beim Fotografieren (oben im Foto = oben im Puzzle).
    @ViewBuilder
    private func turnHint(_ degrees: Int) -> some View {
        switch degrees {
        case 90: Label("90° gegen den Uhrzeigersinn", systemImage: "arrow.counterclockwise")
        case -90: Label("90° im Uhrzeigersinn", systemImage: "arrow.clockwise")
        case 180: Label("auf den Kopf (180°)", systemImage: "arrow.2.circlepath")
        default: Label("liegt schon richtig", systemImage: "checkmark")
        }
    }

    /// Ausgang der Suche fürs Protokoll auf dem Gerät (ohne Fotos)
    private func log(_ outcome: UsageLog.Outcome) {
        UsageLog.record(outcome, topProbability: candidates.first?.probability ?? 0,
                        pieceCount: puzzle.pieceCount, scattered: scattered)
    }

    /// Feste Leiste unten: Umschalter für die Vorschläge und der Hauptknopf
    private func bottomBar(_ c: Candidate) -> some View {
        VStack(spacing: 12) {
            if candidates.count > 1 {
                HStack(spacing: 12) {
                    Text("Vorschlag").pkLabel()
                    BoxPicker(count: candidates.count, selection: $index)
                }
            }
            actions(c)
        }
        .padding(.horizontal)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(Theme.paper)
        .overlay(alignment: .top) { Rule() }
    }

    @ViewBuilder
    private func actions(_ c: Candidate) -> some View {
        if revealed {
            Button {
                let wasPlaced = puzzle.isPlaced(row: c.row, col: c.col)
                puzzle.confirm(c)
                answered = true
                log([.suggestion1, .suggestion2, .suggestion3][min(index, 2)])
                onConfirm(c, wasPlaced)
                dismiss()
            } label: {
                Label("Passt, als gelegt markieren", systemImage: "checkmark.circle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.pkPrimary)
            Button("Keiner der Vorschläge passt") {
                answered = true
                log(.none)
                dismiss()
            }
            .font(.footnote)
            .foregroundStyle(Theme.secondary)
        } else {
            Button {
                withAnimation { revealed = true }
            } label: {
                Label("Genau zeigen", systemImage: "scope")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.pkPrimary)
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
