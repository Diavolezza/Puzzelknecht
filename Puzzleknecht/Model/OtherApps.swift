import Foundation

/// Weitere Apps desselben Entwicklers, unaufdringlich in den Einstellungen.
struct OtherApp: Identifiable, Sendable {
    let id: String
    let name: String
    let subtitle: LocalizedStringResource
    /// Bildsatz im Asset-Katalog
    let icon: String
    /// App-Store-Kennung (Zahl hinter „id“); ohne Kennung erscheint die App nicht
    let appStoreID: String?

    var url: URL? { appStoreID.flatMap { URL(string: "https://apps.apple.com/app/id\($0)") } }

    static let all: [OtherApp] = [
        OtherApp(id: "wortuhr", name: "Wortuhr", subtitle: "Die Uhrzeit in Worten, für iPhone, iPad und Mac",
                 icon: "AppWortuhr", appStoreID: "6826591590"),
        // Kennung eintragen, sobald CreepSmash im App Store ist
        OtherApp(id: "creepsmash", name: "CreepSmash", subtitle: "Tower Defense für 2 bis 4 Spieler",
                 icon: "AppCreepSmash", appStoreID: nil),
    ]

    static var available: [OtherApp] { all.filter { $0.url != nil } }
}
