import SwiftUI
import AppKit

@main
struct dataXApp: App {
    @StateObject private var appState = AppState()

    init() {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let iconImg = NSImage(contentsOf: iconURL) {
            NSApplication.shared.applicationIconImage = iconImg
        }
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    var body: some Scene {
        WindowGroup("dataX — SQL Studio") {
            ContentView()
                .environmentObject(appState)
                .preferredColorScheme(.dark)
                .tint(DataXTheme.emerald)
                .frame(minWidth: 1080, minHeight: 680)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1320, height: 840)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Yeni Veritabanı...") {
                    appState.createNewDatabaseFile()
                }
                .keyboardShortcut("n", modifiers: .command)

                Button("Veritabanı / Veri Dosyası Aç...") {
                    appState.presentOpenPanel()
                }
                .keyboardShortcut("o", modifiers: .command)

                Divider()

                Button("Yeni SQL Sekmesi") {
                    appState.addSQLTab()
                    appState.activeMode = .sql
                }
                .keyboardShortcut("t", modifiers: .command)
            }

            CommandMenu("Sorgu") {
                Button("Aktif SQL Sorgusunu Çalıştır") {
                    Task { await appState.runActiveSQL() }
                }
                .keyboardShortcut(.return, modifiers: .command)

                Divider()

                Button("Tablolar Görünümü") { appState.activeMode = .browser }
                    .keyboardShortcut("1", modifiers: .command)
                Button("CRUD Görünümü") { appState.activeMode = .crud }
                    .keyboardShortcut("2", modifiers: .command)
                Button("JOIN Stüdyosu") { appState.activeMode = .join }
                    .keyboardShortcut("3", modifiers: .command)
                Button("SQL Editör") { appState.activeMode = .sql }
                    .keyboardShortcut("4", modifiers: .command)
                Button("UML Diyagramı") { appState.activeMode = .uml }
                    .keyboardShortcut("5", modifiers: .command)
                Button("Ücretsiz Veritabanı Katalogu") { appState.activeMode = .catalog }
                    .keyboardShortcut("6", modifiers: .command)
            }
        }
    }
}
