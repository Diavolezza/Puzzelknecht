import SwiftUI

struct SettingsView: View {
    @AppStorage("hintMode") private var hintMode: HintMode = .stepwise
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var showOnboarding = false
    @State private var statistics: URL?
    @State private var showStatisticsMail = false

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
                    Text("Hinweise").pkLabel()
                } footer: {
                    Text("Damit beim Puzzeln noch etwas zu tun bleibt, zeigt die App zuerst nur den ungefähren Bereich.")
                }
                .pkSection()

                Section {
                    Label("Teil einzeln auf einen einfarbigen Untergrund legen", systemImage: "square.dashed")
                    Label("Senkrecht von oben fotografieren", systemImage: "arrow.down.to.line")
                    Label("Hell und gleichmäßiges Licht, keine harten Schatten", systemImage: "sun.max")
                    Label("Das Teil soll etwa ein Drittel des Bilds füllen", systemImage: "viewfinder")
                    Label("Oben im Foto = oben im Puzzle, dann stimmt der Drehhinweis", systemImage: "arrow.up")
                } header: {
                    Text("Gute Fotos").pkLabel()
                }
                .pkSection()

                Section {
                    Label("Poster glatt hinlegen, Ecken beschweren", systemImage: "rectangle.portrait")
                    Label("Hell und gleichmäßig ausgeleuchtet, kein Blitz, kein eigener Schatten", systemImage: "sun.max")
                    Label("iPhone waagerecht über die Mitte halten", systemImage: "level")
                    Text("Das Foto des Motivs entscheidet mehr als alles andere darüber, wie gut die App die Teile findet.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                } header: {
                    Text("Motiv fotografieren").pkLabel()
                }
                .pkSection()

                if !OtherApp.available.isEmpty {
                    Section {
                        ForEach(OtherApp.available) { app in
                            if let url = app.url {
                                Link(destination: url) {
                                    HStack(spacing: 14) {
                                        Image(app.icon)
                                            .resizable()
                                            .frame(width: 44, height: 44)
                                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                            .accessibilityHidden(true)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(verbatim: app.name).font(.headline)
                                            Text(app.subtitle).font(.footnote).foregroundStyle(Theme.secondary)
                                        }
                                        Spacer(minLength: 0)
                                        Image(systemName: "arrow.up.right")
                                            .font(.footnote)
                                            .foregroundStyle(Theme.secondary)
                                            .accessibilityHidden(true)
                                    }
                                    .foregroundStyle(Theme.ink)
                                }
                                .accessibilityHint(Text("Öffnet den App Store"))
                            }
                        }
                    } header: {
                        Text("Weitere Apps vom selben Entwickler").pkLabel()
                    }
                    .pkSection()
                }

                Section {
                    Button {
                        showOnboarding = true
                    } label: {
                        Label("Einführung zeigen", systemImage: "questionmark.circle")
                    }
                    Button {
                        SamplePuzzle.create(in: context)
                        dismiss()
                    } label: {
                        Label("Beispielpuzzle anlegen", systemImage: "puzzlepiece")
                    }
                    ShareLink(item: AppInfo.appStoreURL,
                              message: Text("Puzzleknecht zeigt, wo ein Puzzleteil hingehört.")) {
                        Label("Puzzleknecht weiterempfehlen", systemImage: "square.and.arrow.up")
                    }
                    Link(destination: AppInfo.reviewURL) {
                        Label("Im App Store bewerten", systemImage: "star")
                    }
                    // Die Statistik hilft nur in der Testphase (TestFlight), im App Store bleibt sie unsichtbar
                    if let statistics, AppInfo.isTestBuild {
                        if DeveloperMail.canCompose {
                            Button { showStatisticsMail = true } label: {
                                Label("Statistik an den Entwickler senden", systemImage: "chart.bar")
                            }
                        } else {
                            ShareLink(item: statistics) {
                                Label("Statistik an den Entwickler senden", systemImage: "chart.bar")
                            }
                        }
                    }
                    Label("Läuft ganz auf dem iPhone: kein Server, kein Netz, keine KI-Rechenzentren.",
                          systemImage: "leaf")
                        .foregroundStyle(Theme.ink)
                    HStack {
                        Text("Version")
                        Spacer()
                        Text(verbatim: AppInfo.version)
                            .monospacedDigit()
                            .foregroundStyle(Theme.secondary)
                    }
                } header: {
                    Text("Über die App").pkLabel()
                } footer: {
                    if !AppInfo.isTestBuild {
                        EmptyView()
                    } else if DeveloperMail.canCompose {
                        Text("Die Statistik zählt nur, wie oft Vorschlag 1, 2 oder 3 gepasst hat. Sie enthält keine Fotos und bleibt auf dem iPhone, bis du sie selbst sendest.")
                    } else {
                        Text("Die Statistik zählt nur, wie oft Vorschlag 1, 2 oder 3 gepasst hat. Sie enthält keine Fotos und bleibt auf dem iPhone, bis du sie selbst sendest, an \(DeveloperMail.address).")
                    }
                }
                .pkSection()

                Section {
                    Text("Alle Fotos werden nur auf diesem iPhone verarbeitet und gespeichert.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                }
                .pkSection()
            }
            .pkForm()
            .fullScreenCover(isPresented: $showOnboarding) { OnboardingView() }
            .task { statistics = UsageLog.exportFile() }
            .sheet(isPresented: $showStatisticsMail) {
                if let statistics {
                    MailComposer(subject: String(localized: "Puzzleknecht: Statistik"),
                                 body: String(localized: "Hallo, anbei meine Statistik aus Puzzleknecht."),
                                 attachment: statistics, isPresented: $showStatisticsMail)
                        .ignoresSafeArea()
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
