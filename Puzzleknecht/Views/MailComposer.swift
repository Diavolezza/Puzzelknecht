import MessageUI
import SwiftUI

/// Adresse für Diagnose und Statistik. Sie steht ohnehin im Impressum und auf der Support-Seite.
enum DeveloperMail {
    static let address = "info@wanner-it.de"

    /// Mail lässt sich direkt in der App schreiben (ein Mail-Konto ist eingerichtet)
    static var canCompose: Bool { MFMailComposeViewController.canSendMail() }
}

/// Mail an den Entwickler mit Empfänger, Betreff und Anhang schon ausgefüllt. Senden muss der Nutzer selbst.
struct MailComposer: UIViewControllerRepresentable {
    let subject: String
    let body: String
    let attachment: URL
    @Binding var isPresented: Bool

    func makeCoordinator() -> Coordinator { Coordinator(isPresented: $isPresented) }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let vc = MFMailComposeViewController()
        vc.mailComposeDelegate = context.coordinator
        vc.setToRecipients([DeveloperMail.address])
        vc.setSubject(subject)
        vc.setMessageBody(body, isHTML: false)
        if let data = try? Data(contentsOf: attachment) {
            let mime = attachment.pathExtension == "zip" ? "application/zip" : "text/plain"
            vc.addAttachmentData(data, mimeType: mime, fileName: attachment.lastPathComponent)
        }
        return vc
    }

    func updateUIViewController(_ vc: MFMailComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        var isPresented: Binding<Bool>
        init(isPresented: Binding<Bool>) { self.isPresented = isPresented }

        func mailComposeController(_ controller: MFMailComposeViewController,
                                   didFinishWith result: MFMailComposeResult, error: Error?) {
            isPresented.wrappedValue = false
        }
    }
}

/// Senden an den Entwickler: per Mail, wenn möglich, sonst über das Teilen-Menü mit der Adresse darunter.
struct SendToDeveloper: View {
    let file: URL?
    let subject: String
    let message: String
    @State private var showMail = false

    var body: some View {
        VStack(spacing: 10) {
            if let file {
                if DeveloperMail.canCompose {
                    Button { showMail = true } label: {
                        Label("Per Mail an den Entwickler", systemImage: "envelope")
                    }
                    .buttonStyle(.pkPrimary)
                    ShareLink(item: file) {
                        Label("Anders teilen", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.pkOutline)
                } else {
                    ShareLink(item: file) {
                        Label("Bericht senden", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.pkPrimary)
                }
            } else {
                ProgressView().frame(minHeight: 52)
            }
            // Mit Mail steht die Adresse schon im Entwurf; nur über das Teilen-Menü muss man sie wissen
            if !DeveloperMail.canCompose {
                Text("An \(DeveloperMail.address)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .sheet(isPresented: $showMail) {
            if let file {
                MailComposer(subject: subject, body: message, attachment: file, isPresented: $showMail)
                    .ignoresSafeArea()
            }
        }
    }
}
