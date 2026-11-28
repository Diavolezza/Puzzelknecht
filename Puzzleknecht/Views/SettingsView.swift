import SwiftUI

struct SettingsView: View {
    @AppStorage("hintMode") private var hintMode: HintMode = .stepwise
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Hinweise", selection: $hintMode) {
                        Text("Erst den Bereich, dann genau").tag(HintMode.stepwise)
                        Text("Sofort die genaue Stelle").tag(HintMode.exact)
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text("Hinweise")
                } footer: {
                    Text("Damit beim Puzzeln noch etwas zu tun bleibt, zeigt die App zuerst nur den ungefähren Bereich.")
                }

                Section {
                    Label("Teil einzeln auf einen einfarbigen Untergrund legen", systemImage: "square.dashed")
                    Label("Senkrecht von oben fotografieren", systemImage: "arrow.down.to.line")
                    Label("Hell und gleichmäßiges Licht, keine harten Schatten", systemImage: "sun.max")
                    Label("Das Teil soll etwa ein Drittel des Bilds füllen", systemImage: "viewfinder")
                    Label("Oben im Foto = oben im Puzzle, dann stimmt der Drehhinweis", systemImage: "arrow.up")
                } header: {
                    Text("Gute Fotos")
                }

                Section {
                    Label("Poster glatt hinlegen, Ecken beschweren", systemImage: "rectangle.portrait")
                    Label("Hell und gleichmäßig ausgeleuchtet, kein Blitz, kein eigener Schatten", systemImage: "sun.max")
                    Label("iPhone waagerecht über die Mitte halten", systemImage: "level")
                    Text("Das Foto des Motivs entscheidet mehr als alles andere darüber, wie gut die App die Teile findet.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Motiv fotografieren")
                }

                Section {
                    Text("Alle Fotos werden nur auf diesem iPhone verarbeitet und gespeichert.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Einstellungen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } }
            }
        }
    }
}
