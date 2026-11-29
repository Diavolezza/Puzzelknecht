import SwiftUI

/// Kurze Einführung beim ersten Start: drei Schritte, jederzeit über die Einstellungen wieder abrufbar.
struct OnboardingView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0

    private struct Page {
        let symbol: String
        let title: LocalizedStringKey
        let text: LocalizedStringKey
    }

    private let pages = [
        Page(symbol: "photo",
             title: "Motiv fotografieren",
             text: "Poster oder Schachtel flach hinlegen und das ganze Motiv senkrecht von oben fotografieren, hell und gleichmäßig ausgeleuchtet. Dann Teilezahl und Format wählen."),
        Page(symbol: "camera",
             title: "Teil fotografieren",
             text: "Ein einzelnes Teil auf einen einfarbigen Untergrund legen und von oben fotografieren. Das iPhone so halten, dass oben im Foto auch oben im Puzzle ist."),
        Page(symbol: "scope",
             title: "Stelle ablesen",
             text: "Die App zeigt Reihe und Spalte, die Stelle im Motiv und wie das Teil gedreht werden muss. Ist sie unsicher, auch Vorschlag 2 und 3 ansehen. Passt das Teil, „Passt“ tippen: Dann wird die Stelle nicht mehr vorgeschlagen."),
    ]

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                ForEach(pages.indices, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 20) {
                        Spacer()
                        Image(systemName: pages[i].symbol)
                            .font(.system(size: 56, weight: .regular))
                            .foregroundStyle(Theme.accent)
                            .accessibilityHidden(true)
                        Text(verbatim: "\(i + 1) / \(pages.count)").pkLabel()
                        Text(pages[i].title)
                            .font(.largeTitle.weight(.bold))
                            .foregroundStyle(Theme.ink)
                        Rule(strong: true)
                        Text(pages[i].text)
                            .font(.body)
                            .foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Spacer()
                    }
                    .padding(.horizontal, 24)
                    .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            Button {
                if page < pages.count - 1 {
                    withAnimation { page += 1 }
                } else {
                    dismiss()
                }
            } label: {
                Text(page < pages.count - 1 ? "Weiter" : "Los geht’s")
            }
            .buttonStyle(.pkPrimary)
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
        .background(Theme.paper)
        .overlay(alignment: .topTrailing) {
            if page < pages.count - 1 {
                Button("Überspringen") { dismiss() }
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                    .padding()
            }
        }
    }
}
