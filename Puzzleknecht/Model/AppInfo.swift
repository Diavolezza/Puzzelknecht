import Foundation

/// Version und Gerät, für die Einstellungen und für Berichte an den Entwickler.
enum AppInfo {
    /// Puzzleknecht im App Store
    static let appStoreURL = URL(string: "https://apps.apple.com/app/id6840569304")!
    static let reviewURL = URL(string: "https://apps.apple.com/app/id6840569304?action=write-review")!

    static var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(v) (\(b))"
    }

    /// Gerätemodell wie „iPhone16,1“
    static var model: String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
    }

    static var system: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "iOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }
}
