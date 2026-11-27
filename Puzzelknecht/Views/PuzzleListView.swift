import ImageIO
import PuzzelknechtCore
import SwiftData
import SwiftUI

struct PuzzleListView: View {
    @Query(sort: \Puzzle.lastUsed, order: .reverse) private var puzzles: [Puzzle]
    @Environment(\.modelContext) private var context
    @State private var showNew = false
    @State private var showSettings = false
    @State private var toDelete: Puzzle?

    var body: some View {
        NavigationStack {
            Group {
                if puzzles.isEmpty {
                    ContentUnavailableView {
                        Label("Noch kein Puzzle", systemImage: "puzzlepiece.extension")
                    } description: {
                        Text("Fotografiere das Motiv von der Schachtel oder vom Poster. Danach zeigt dir die App für jedes fotografierte Teil, wo es hingehört.")
                    } actions: {
                        Button("Neues Puzzle") { showNew = true }
                            .buttonStyle(.borderedProminent)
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
                    }
                }
            }
            .navigationTitle("Puzzelknecht")
            .navigationDestination(for: Puzzle.self) { PuzzleDetailView(puzzle: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showSettings = true } label: { Label("Einstellungen", systemImage: "gearshape") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showNew = true } label: { Label("Neues Puzzle", systemImage: "plus") }
                }
            }
            .confirmationDialog("Puzzle löschen?", isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
                                titleVisibility: .visible, presenting: toDelete) { p in
                Button("Löschen", role: .destructive) { context.delete(p); toDelete = nil }
            } message: { p in
                Text("„\(p.name)“ mit Motiv und gelegten Teilen wird gelöscht.")
            }
            .sheet(isPresented: $showNew) { NewPuzzleView() }
            .sheet(isPresented: $showSettings) { SettingsView() }
        }
    }
}

struct PuzzleRow: View {
    let puzzle: Puzzle
    @State private var thumbnail: UIImage?

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let thumbnail {
                    Image(uiImage: thumbnail).resizable().scaledToFill()
                } else {
                    Color.secondary.opacity(0.2)
                }
            }
            .frame(width: 64, height: 46)
            .clipShape(RoundedRectangle(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 4) {
                Text(puzzle.name).font(.headline)
                Text("\(puzzle.placedCells.count) von \(puzzle.grid.count) Teilen gelegt")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                ProgressView(value: Double(puzzle.placedCells.count), total: Double(max(1, puzzle.grid.count)))
            }
        }
        .task(id: puzzle.id) {
            let data = puzzle.posterData
            let cg = await Task.detached { Imaging.loadCGImage(data: data, maxPixelSize: 200) }.value
            thumbnail = cg.map { UIImage(cgImage: $0) }
        }
    }
}
