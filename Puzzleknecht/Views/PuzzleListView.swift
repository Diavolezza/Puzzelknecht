import ImageIO
import PuzzleknechtCore
import SwiftData
import SwiftUI

struct PuzzleListView: View {
    @Query(sort: \Puzzle.lastUsed, order: .reverse) private var puzzles: [Puzzle]
    @Environment(\.modelContext) private var context
    @State private var showNew = false
    @State private var showSettings = false
    @AppStorage("onboardingShown") private var onboardingShown = false
    @State private var showOnboarding = false
    @State private var toDelete: Puzzle?
    @State private var path: [Puzzle] = []

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if puzzles.isEmpty {
                    ContentUnavailableView {
                        Label("Noch kein Puzzle", systemImage: "puzzlepiece.extension")
                    } description: {
                        Text("Fotografiere das Motiv von der Schachtel oder vom Poster. Danach zeigt dir die App für jedes fotografierte Teil, wo es hingehört.")
                    } actions: {
                        VStack(spacing: 12) {
                            Button("Neues Puzzle") { showNew = true }
                                .buttonStyle(.pkPrimary)
                            Button("Beispiel ausprobieren") {
                                if let p = SamplePuzzle.create(in: context) { path = [p] }
                            }
                            .buttonStyle(.pkOutline)
                        }
                        .frame(width: 260)
                    }
                } else {
                    List {
                        ForEach(puzzles) { puzzle in
                            NavigationLink(value: puzzle) { PuzzleRow(puzzle: puzzle) }
                                .contextMenu {
                                    Button(role: .destructive) { toDelete = puzzle } label: {
                                        Label("Puzzle löschen", systemImage: "trash")
                                    }
                                }
                        }
                        .onDelete { offsets in
                            for i in offsets { context.delete(puzzles[i]) }
                        }
                        .listRowSeparatorTint(Theme.hairline)
                        .listRowBackground(Theme.paper)
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(Theme.paper)
            .navigationTitle("Puzzleknecht")
            .navigationDestination(for: Puzzle.self) { PuzzleDetailView(puzzle: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showSettings = true } label: { Label("Einstellungen", systemImage: "gearshape") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showNew = true } label: { Label("Neues Puzzle", systemImage: "plus") }
                }
            }
            .alert("Puzzle löschen?", isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
                   presenting: toDelete) { p in
                Button("Abbrechen", role: .cancel) { toDelete = nil }
                Button("Löschen", role: .destructive) { context.delete(p); toDelete = nil }
            } message: { p in
                Text("„\(p.name)“ mit Motiv und gelegten Teilen wird gelöscht.")
            }
            .sheet(isPresented: $showNew) { NewPuzzleView() }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .fullScreenCover(isPresented: $showOnboarding) { OnboardingView() }
            .onAppear {
                #if DEBUG
                if Screenshots.active {
                    if let sample = Screenshots.seed(context), Screenshots.scene != "list" { path = [sample] }
                    return
                }
                #endif
                SamplePuzzle.refreshExisting(in: context)
                if !onboardingShown {
                    onboardingShown = true
                    showOnboarding = true
                }
            }
        }
    }
}

struct PuzzleRow: View {
    let puzzle: Puzzle
    @State private var thumbnail: UIImage?

    private var progress: Double {
        Double(puzzle.placedCells.count) / Double(max(1, puzzle.grid.count))
    }

    var body: some View {
        HStack(spacing: 14) {
            Group {
                if let thumbnail {
                    Image(uiImage: thumbnail).resizable().scaledToFill()
                } else {
                    Theme.stage
                }
            }
            .frame(width: 72, height: 52)
            .clipped()
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(puzzle.name)
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                Text("\(puzzle.pieceCount) Teile")
                    .pkLabel()
                Text(verbatim: "\(puzzle.cols) × \(puzzle.rows)")
                    .pkLabel()
            }
            Spacer(minLength: 8)
            Text(progress, format: .percent.precision(.fractionLength(0)))
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.ink)
                .accessibilityLabel(Text("\(puzzle.placedCells.count) von \(puzzle.grid.count) Teilen gelegt"))
        }
        .padding(.vertical, 6)
        .task(id: puzzle.id) {
            let data = puzzle.posterData
            let cg = await Task.detached { Imaging.loadCGImage(data: data, maxPixelSize: 200) }.value
            thumbnail = cg.map { UIImage(cgImage: $0) }
        }
    }
}
