import Foundation

/// Kleines Protokoll auf dem Gerät: Wie ging jede Suche aus? Enthält keine Fotos und keine Namen.
/// Geht nirgends hin, außer jemand teilt es selbst über „Statistik senden“.
enum UsageLog {
    enum Outcome: String, Codable {
        case suggestion1, suggestion2, suggestion3
        /// „Keiner der Vorschläge passt“
        case none
        /// Ergebnis geschlossen, ohne etwas zu wählen
        case closed
    }

    struct Event: Codable {
        var date: Date
        var outcome: Outcome
        /// Wahrscheinlichkeit von Vorschlag 1
        var topProbability: Double
        var pieceCount: Int
        /// Teil ohne Zeichnung (Bereich über das Motiv verstreut)
        var scattered: Bool
    }

    static let maxEvents = 5000

    private static var url: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("usage-log.json")
    }

    static func load() -> [Event] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Event].self, from: data)) ?? []
    }

    static func record(_ outcome: Outcome, topProbability: Double, pieceCount: Int, scattered: Bool) {
        var events = load()
        events.append(Event(date: Date(), outcome: outcome, topProbability: topProbability,
                            pieceCount: pieceCount, scattered: scattered))
        if events.count > maxEvents { events.removeFirst(events.count - maxEvents) }
        if let data = try? JSONEncoder().encode(events) { try? data.write(to: url, options: .atomic) }
    }

    /// Auswertung als Text und die Einzelwerte als CSV, zum Teilen
    static func exportFile() -> URL? {
        let events = load()
        let n = events.count
        func count(_ o: Outcome) -> Int { events.filter { $0.outcome == o }.count }
        func pct(_ k: Int, _ of: Int) -> String { of == 0 ? "-" : String(format: "%.0f %%", 100 * Double(k) / Double(of)) }
        let answered = n - count(.closed)
        let s1 = count(.suggestion1), s2 = count(.suggestion2), s3 = count(.suggestion3), none = count(.none)
        let scattered = events.filter { $0.scattered }.count
        // Treffsicherheit nach angezeigter Wahrscheinlichkeit: Stimmt „sicher“ wirklich?
        var buckets: [String] = []
        for (lo, hi) in [(0.0, 0.2), (0.2, 0.5), (0.5, 0.8), (0.8, 1.01)] {
            let b = events.filter { $0.outcome != .closed && $0.topProbability >= lo && $0.topProbability < hi }
            let hit = b.filter { $0.outcome == .suggestion1 }.count
            buckets.append(String(format: "  Vorschlag 1 mit %.0f–%.0f %%: %ld Mal, davon richtig %@",
                                  lo * 100, min(hi, 1) * 100, b.count, pct(hit, b.count)))
        }
        var text = """
        Puzzleknecht \(AppInfo.version), \(AppInfo.model), \(AppInfo.system)
        Suchen: \(n), davon beantwortet: \(answered)
        Vorschlag 1 richtig: \(s1) (\(pct(s1, answered)))
        Vorschlag 2 richtig: \(s2) (\(pct(s2, answered)))
        Vorschlag 3 richtig: \(s3) (\(pct(s3, answered)))
        Keiner passt: \(none) (\(pct(none, answered)))
        Ohne Antwort geschlossen: \(count(.closed))
        Teile ohne Zeichnung: \(scattered)

        """
        text += buckets.joined(separator: "\n") + "\n\nDatum;Ergebnis;Wahrscheinlichkeit;Teile;ohneZeichnung\n"
        let f = ISO8601DateFormatter()
        for e in events {
            text += "\(f.string(from: e.date));\(e.outcome.rawValue);"
                + String(format: "%.3f", e.topProbability) + ";\(e.pieceCount);\(e.scattered ? 1 : 0)\n"
        }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("Puzzleknecht-Statistik.txt")
        do {
            try text.write(to: out, atomically: true, encoding: .utf8)
            return out
        } catch {
            return nil
        }
    }
}
