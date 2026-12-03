import PuzzleknechtCore
import SwiftData
import SwiftUI

struct PuzzleDetailView: View {
    @Bindable var puzzle: Puzzle
    @State private var posterImage: UIImage?
    @State private var busy = false
    /// Bisherige Schritte der laufenden Suche, der letzte läuft gerade
    @State private var steps: [MatchingEngine.Progress] = []
    @State private var match: PieceMatch?
    @State private var errorText: String?
    @State private var confirmReset = false
    @State private var showPosterSettings = false
    @State private var confirmDelete = false
    /// Zuletzt als gelegt markiertes Teil, für „Rückgängig“; war die Zelle schon vorher belegt?
    @State private var lastConfirmed: (candidate: Candidate, wasPlaced: Bool)?
    /// Angetippte gelegte Zelle, die wieder freigegeben werden soll
    @State private var releaseCell: (row: Int, col: Int)?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Das Motiv auf dunklem Grund, bis an den Rand
                ZStack {
                    Theme.stage
                    if let posterImage {
                        PosterGridView(image: posterImage, grid: puzzle.grid, placed: puzzle.placed, showGrid: false,
                                       onTapCell: { r, c in tapped(row: r, col: c) })
                    } else {
                        ProgressView().tint(.white)
                    }
                }
                .frame(minHeight: 200)

                VStack(alignment: .leading, spacing: 20) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Gelegt").pkLabel()
                        Spacer()
                        Text("\(puzzle.placedCells.count) von \(puzzle.grid.count)")
                            .font(.headline)
                            .monospacedDigit()
                            .foregroundStyle(Theme.ink)
                    }
                    .padding(.bottom, -8)
                    Rule(strong: true)

                    PhotoSourceButtons(cameraTitle: "Teil fotografieren") { data in
                        find(data)
                    }
                    .disabled(busy)

                    if puzzle.isSample {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Oder ein Beispielteil antippen").pkLabel()
                            HStack(spacing: 12) {
                                ForEach(SamplePuzzle.pieces, id: \.self) { n in
                                    SamplePieceButton(number: n) { find($0) }
                                }
                            }
                        }
                        .disabled(busy)
                    }

                    if busy {
                        StepList(steps: steps.isEmpty ? [.segment] : steps)
                    }
                    if let errorText {
                        Label(errorText, systemImage: "exclamationmark.triangle")
                            .font(.callout)
                            .foregroundStyle(Theme.ink)
                    }

                    if !puzzle.placedCells.isEmpty {
                        Text("Gelegte Felder sind im Motiv abgedunkelt. Ein falsch eingetragenes Feld antippen, um es wieder freizugeben.")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondary)
                    }

                    Text("Tipp: Das Teil einzeln auf einen einfarbigen Untergrund legen und senkrecht von oben fotografieren, so dass es etwa ein Drittel des Bilds füllt. Das iPhone so halten, dass oben im Foto dieselbe Richtung ist wie oben im Puzzle, dann stimmt der Drehhinweis.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                }
                .padding(.horizontal)
            }
            .padding(.bottom)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let last = lastConfirmed {
                undoBar(last.candidate, wasPlaced: last.wasPlaced)
            }
        }
        .background(Theme.paper)
        .navigationTitle(puzzle.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { showPosterSettings = true } label: { Label("Motiv und Raster", systemImage: "rectangle.split.3x3") }
                    Button(role: .destructive) { confirmReset = true } label: {
                        Label("Gelegte Teile zurücksetzen", systemImage: "arrow.counterclockwise")
                    }
                    Button(role: .destructive) { confirmDelete = true } label: {
                        Label("Puzzle löschen", systemImage: "trash")
                    }
                } label: {
                    Label("Mehr", systemImage: "ellipsis.circle")
                }
            }
        }
        .alert(releaseTitle, isPresented: Binding(get: { releaseCell != nil },
                                                  set: { if !$0 { releaseCell = nil } })) {
            Button("Abbrechen", role: .cancel) { releaseCell = nil }
            Button("Freigeben", role: .destructive) {
                if let cell = releaseCell { puzzle.unmarkPlaced(row: cell.row, col: cell.col) }
                releaseCell = nil
            }
        } message: {
            Text("Das Feld wird wieder als frei geführt und kann vorgeschlagen werden.")
        }
        .alert("Alle Teile wieder als nicht gelegt markieren?", isPresented: $confirmReset) {
            Button("Abbrechen", role: .cancel) {}
            Button("Zurücksetzen", role: .destructive) { puzzle.resetPlaced() }
        }
        .alert("Puzzle löschen?", isPresented: $confirmDelete) {
            Button("Abbrechen", role: .cancel) {}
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
                ResultView(puzzle: puzzle, match: m, poster: posterImage) { c, wasPlaced in
                    withAnimation { lastConfirmed = (c, wasPlaced) }
                }
            }
        }
        .task(id: puzzle.id) {
            puzzle.lastUsed = Date()
            let data = puzzle.posterData
            posterImage = UIImage(data: data)
            // Motiv im Hintergrund vorbereiten, damit die erste Suche schneller ist
            let id = puzzle.id, grid = puzzle.grid
            await MatchingEngine.shared.prepare(id: id, posterData: data, grid: grid)
            #if DEBUG
            if Screenshots.active, Screenshots.scene == "result", puzzle.isSample, match == nil, !busy,
               let piece = SamplePuzzle.pieceData(Screenshots.piece) {
                find(piece)
            }
            #endif
        }
    }

    private var releaseTitle: Text {
        if let cell = releaseCell {
            return Text("Feld Reihe \(cell.row + 1), Spalte \(cell.col + 1) wieder freigeben?")
        }
        return Text(verbatim: "")
    }

    /// Antippen im Motiv: die gelegte Zelle an dieser Stelle oder in direkter Nachbarschaft
    /// (die Zellen sind klein) zum Freigeben anbieten.
    private func tapped(row: Int, col: Int) {
        let g = puzzle.grid
        var best: (Int, Int)?
        for dr in -1...1 {
            for dc in -1...1 {
                let r = row + dr, c = col + dc
                guard r >= 0, r < g.rows, c >= 0, c < g.cols, puzzle.isPlaced(row: r, col: c) else { continue }
                if best == nil || abs(dr) + abs(dc) < abs(best!.0 - row) + abs(best!.1 - col) { best = (r, c) }
            }
        }
        if let best { releaseCell = (best.0, best.1) }
    }

    /// Leiste unten nach „Passt“: zeigt, was eingetragen wurde, mit „Rückgängig“
    private func undoBar(_ c: Candidate, wasPlaced: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle")
            Text("Reihe \(c.row + 1), Spalte \(c.col + 1) als gelegt eingetragen")
                .font(.subheadline)
                .lineLimit(2)
            Spacer(minLength: 8)
            if !wasPlaced {
                Button("Rückgängig") {
                    puzzle.unmarkPlaced(row: c.row, col: c.col)
                    withAnimation { lastConfirmed = nil }
                }
                .font(.subheadline.weight(.semibold))
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal)
        .padding(.vertical, 12)
        .background(Theme.paper)
        .overlay(alignment: .top) { Rule() }
        .task(id: c.row * 10_000 + c.col) {
            // nach einer Weile von selbst ausblenden
            try? await Task.sleep(for: .seconds(12))
            withAnimation { lastConfirmed = nil }
        }
    }

    private func find(_ pieceData: Data) {
        busy = true
        errorText = nil
        let id = puzzle.id, data = puzzle.posterData, grid = puzzle.grid, placed = puzzle.placed
        let calibration = puzzle.calibration
        steps = []
        lastConfirmed = nil
        Task {
            do {
                match = try await MatchingEngine.shared.locate(pieceData: pieceData, puzzleID: id,
                                                                posterData: data, grid: grid, placed: placed,
                                                                calibration: calibration) { s in
                    Task { @MainActor in
                        if steps.last != s { steps.append(s) }
                    }
                }
                if let m = match { puzzle.record(m.result) }
            } catch {
                errorText = error.localizedDescription
            }
            busy = false
        }
    }
}

/// Eines der drei Beispielteile als Foto zum Antippen
private struct SamplePieceButton: View {
    let number: Int
    let onImage: (Data) -> Void
    @State private var data: Data?

    var body: some View {
        Button {
            if let data { onImage(data) }
        } label: {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    if let data, let image = UIImage(data: data) {
                        Image(uiImage: image).resizable().scaledToFill().scaleEffect(1.8)
                    }
                }
                .clipped()
                .overlay(Rectangle().stroke(Theme.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Beispielteil \(number)"))
        .task { data = SamplePuzzle.pieceData(number) }
    }
}
