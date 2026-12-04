import SwiftUI
import UIKit

/// Gestaltung „Raster“: Schwarz auf Weiß (im Dunkelmodus umgekehrt), Haarlinien statt Karten,
/// große Zahlen. Orange nur dort, wo ein Teil hingehört. Das Motiv liegt auf dunklem Grund.
enum Theme {
    /// Schrift und Linien
    static let ink = Color(light: 0x111111, dark: 0xF2F0ED)
    /// Hintergrund
    static let paper = Color(light: 0xFFFFFF, dark: 0x141518)
    /// Nebensächliche Schrift (Kontrast mindestens 4,5 : 1 auf `paper`)
    static let secondary = Color(light: 0x5E5E5A, dark: 0xA7A39D)
    /// Erledigtes, Platzhalter
    static let muted = Color(light: 0x8C8C88, dark: 0x7D7A75)
    /// Feine Trennlinie
    static let hairline = Color(light: 0xD6D6D2, dark: 0x34373D)
    /// Die Stelle, an die das Teil gehört
    static let accent = Color(hex: 0xE8772E)
    static let accentUI = UIColor(hex: 0xE8772E)
    /// „Bereit“ in der Kamera (Wasserwaage, Rahmen, Auslöser). Grün, weil Orange als Warnung gelesen
    /// wird; Orange bleibt der Stelle vorbehalten, an die das Teil gehört.
    static let ready = Color(hex: 0x34C759)
    /// Grund unter dem Motiv, in beiden Modi dunkel
    static let stage = Color(hex: 0x141518)
    /// Abstand eines Bilds in einer Formularzeile: so weit eingerückt wie die übrigen Zeilen und
    /// frei von den runden Ecken des Abschnitts, damit das Bild rundum eckig bleibt. Ohne dunklen
    /// Grund daneben: Ein Hochformat steht mittig auf dem Papierton.
    static let imageRowInsets = EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20)
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension Color {
    init(hex: UInt32) { self.init(uiColor: UIColor(hex: hex)) }

    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}

// MARK: - Schrift

extension View {
    /// Kleine Überschrift in Versalien mit Sperrung („REIHE“, „1000 TEILE · 40 × 25“)
    func pkLabel() -> some View {
        font(.caption.weight(.semibold))
            .textCase(.uppercase)
            .tracking(1)
            .foregroundStyle(Theme.secondary)
    }
}

/// Große Zahl mit Beschriftung darüber
struct BigNumber: View {
    let label: LocalizedStringKey
    let value: Int
    var size: CGFloat = 56

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).pkLabel()
            Text(verbatim: "\(value)")
                .font(.system(size: size, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(Theme.ink)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Linien

/// Trennlinie: fein (grau) oder kräftig (Schriftfarbe, für Anfang und Ende eines Abschnitts)
struct Rule: View {
    var strong = false

    var body: some View {
        Rectangle()
            .fill(strong ? Theme.ink : Theme.hairline)
            .frame(height: strong ? 2 : 1)
            .accessibilityHidden(true)
    }
}

// MARK: - Knöpfe

/// Symbol und Text in einer Zeile, senkrecht mittig; zu langer Text wird etwas kleiner statt umzubrechen
struct PKLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .center, spacing: 8) {
            configuration.icon
            configuration.title
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

/// Hauptknopf: volle Breite, Schriftfarbe als Fläche, eckig
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(PKLabelStyle())
            .font(.body.weight(.semibold))
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(Theme.paper)
            .background(Theme.ink.opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.35))
            .contentShape(Rectangle())
    }
}

/// Zweitrangiger Knopf: Umriss in Schriftfarbe
struct OutlineButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(PKLabelStyle())
            .font(.body.weight(.semibold))
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(Theme.ink.opacity(isEnabled ? 1 : 0.35))
            .background(configuration.isPressed ? Theme.hairline : Color.clear)
            .overlay(Rectangle().strokeBorder(Theme.ink.opacity(isEnabled ? 1 : 0.35), lineWidth: 1.5))
            .contentShape(Rectangle())
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var pkPrimary: PrimaryButtonStyle { PrimaryButtonStyle() }
}

extension ButtonStyle where Self == OutlineButtonStyle {
    static var pkOutline: OutlineButtonStyle { OutlineButtonStyle() }
}

/// Auswahl in Kästchen (wie ein Segmentschalter, aber eckig mit Umriss)
struct BoxPicker: View {
    let count: Int
    @Binding var selection: Int

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { i in
                Button {
                    selection = i
                } label: {
                    Text(verbatim: "\(i + 1)")
                        .font(.subheadline.weight(selection == i ? .semibold : .regular))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(selection == i ? Theme.paper : Theme.ink)
                        .background(selection == i ? Theme.ink : Color.clear)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Vorschlag \(i + 1)"))
                .accessibilityAddTraits(selection == i ? .isSelected : [])
                if i < count - 1 {
                    Rectangle().fill(Theme.ink).frame(width: 1.5)
                }
            }
        }
        .overlay(Rectangle().strokeBorder(Theme.ink, lineWidth: 1.5))
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Auswahl aus wenigen Möglichkeiten in Kästchen, mit Text (z. B. Querformat / Hochformat)
struct BoxChoice<Value: Hashable>: View {
    let options: [(value: Value, label: LocalizedStringKey)]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.offset) { i, option in
                let selected = option.value == selection
                Button {
                    selection = option.value
                } label: {
                    Text(option.label)
                        .font(.subheadline.weight(selected ? .semibold : .regular))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(selected ? Theme.paper : Theme.ink)
                        .background(selected ? Theme.ink : Color.clear)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                if i < options.count - 1 {
                    Rectangle().fill(Theme.ink).frame(width: 1.5)
                }
            }
        }
        .overlay(Rectangle().strokeBorder(Theme.ink, lineWidth: 1.5))
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Kleiner eckiger Knopf zum Auswählen, gewählt gefüllt (z. B. Rastervorschläge)
struct ChipButtonStyle: ButtonStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(selected ? .semibold : .regular))
            .monospacedDigit()
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .foregroundStyle(selected ? Theme.paper : Theme.ink)
            .background(selected ? Theme.ink : (configuration.isPressed ? Theme.hairline : Color.clear))
            .overlay(Rectangle().strokeBorder(Theme.ink, lineWidth: 1.5))
            .contentShape(Rectangle())
    }
}

// MARK: - Formulare

extension View {
    /// Formular im Stil „Raster“: Grund wie die übrigen Seiten, keine Kartenflächen
    func pkForm() -> some View {
        scrollContentBackground(.hidden)
            .background(Theme.paper)
    }

    /// Abschnitt eines Formulars: Zeilen ohne eigene Fläche, feine Trennlinien
    func pkSection() -> some View {
        listRowBackground(Theme.paper)
            .listRowSeparatorTint(Theme.hairline)
    }
}

// MARK: - Fortschritt

/// Die Schritte der Suche als nummerierte Liste: erledigte grau, der laufende kräftig
/// zwischen zwei Linien.
struct StepList: View {
    let steps: [MatchingEngine.Progress]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                let current = i == steps.count - 1
                Rule(strong: current)
                // Nummer und Text an der Grundlinie, der Kringel mittig zur ganzen Meldung
                HStack(alignment: .center, spacing: 12) {
                    HStack(alignment: .firstTextBaseline, spacing: 16) {
                        Text(verbatim: "\(i + 1)")
                            .monospacedDigit()
                            .frame(width: 20, alignment: .leading)
                        Text(step.text)
                    }
                    Spacer(minLength: 0)
                    if current {
                        ProgressView().controlSize(.small).tint(Theme.ink)
                    }
                }
                .font(.subheadline.weight(current ? .semibold : .regular))
                .foregroundStyle(current ? Theme.ink : Theme.muted)
                .padding(.vertical, 12)
                if current { Rule(strong: true) }
            }
        }
    }
}
