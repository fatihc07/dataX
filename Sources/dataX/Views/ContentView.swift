import SwiftUI
import UniformTypeIdentifiers

public struct ContentView: View {
    @EnvironmentObject var appState: AppState
    @State private var isDropTargeted = false
    @State private var showReleaseNotes = false

    public var body: some View {
        VStack(spacing: 0) {
            topNavigationBar
            Rectangle().fill(DataXTheme.border).frame(height: 1)

            HStack(spacing: 0) {
                SidebarView()
                    .frame(width: 268)

                Rectangle().fill(DataXTheme.border).frame(width: 1)

                VStack(spacing: 0) {
                    Group {
                        switch appState.activeMode {
                        case .browser:
                            TableBrowserView()
                        case .crud:
                            CRUDView()
                        case .join:
                            JoinStudioView()
                        case .sql:
                            SQLEditorView()
                        case .uml:
                            UMLDiagramView()
                        case .catalog:
                            CatalogView()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    Rectangle().fill(DataXTheme.border).frame(height: 1)
                    statusBar
                }
            }
        }
        .background(DataXTheme.bgDeep)
        .overlay {
            if isDropTargeted {
                ZStack {
                    DataXTheme.bgDeep.opacity(0.84)
                    VStack(spacing: 14) {
                        ZStack {
                            Circle()
                                .fill(DataXTheme.emerald.opacity(0.18))
                                .frame(width: 78, height: 78)
                            Image(systemName: "arrow.down.doc.fill")
                                .font(.system(size: 34))
                                .foregroundStyle(DataXTheme.emerald)
                        }
                        .shadow(color: DataXTheme.emerald.opacity(0.4), radius: 18)

                        Text("Dosyayı Bırakın")
                            .font(.title2.bold())
                            .foregroundStyle(DataXTheme.textPrimary)
                        Text(".sqlite · .db · .sql · .csv · .json")
                            .font(.callout.monospaced())
                            .foregroundStyle(DataXTheme.emerald)
                    }
                    .padding(36)
                    .background(DataXTheme.bgSurface, in: RoundedRectangle(cornerRadius: 16))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(DataXTheme.emerald, style: StrokeStyle(lineWidth: 1.5, dash: [6]))
                    )
                }
                .ignoresSafeArea()
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            guard let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in
                    await appState.openDatabaseFile(url: url)
                }
            }
            return true
        }
        .alert("Hata", isPresented: Binding(
            get: { appState.errorMessage != nil },
            set: { if !$0 { appState.errorMessage = nil } }
        )) {
            Button("Tamam", role: .cancel) { appState.errorMessage = nil }
        } message: {
            Text(appState.errorMessage ?? "")
        }
        .sheet(isPresented: $showReleaseNotes) {
            ReleaseNotesSheet()
                .preferredColorScheme(.dark)
        }
    }

    private var topNavigationBar: some View {
        HStack(spacing: 14) {
            // Space for macOS traffic light buttons
            Color.clear.frame(width: 68, height: 1)

            // Glowing brand mark
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(DataXTheme.emerald)
                        .frame(width: 22, height: 22)
                        .shadow(color: DataXTheme.emerald.opacity(0.55), radius: 8)
                    Image(systemName: "hexagon.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(DataXTheme.emeraldTextOnFill)
                }
                Text("dataX")
                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                    .foregroundStyle(DataXTheme.textPrimary)
                Button {
                    showReleaseNotes = true
                } label: {
                    Text("v\(AppRelease.currentVersion)")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(DataXTheme.emerald)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(DataXTheme.emeraldSoft, in: RoundedRectangle(cornerRadius: 4.5))
                        .overlay(RoundedRectangle(cornerRadius: 4.5).stroke(DataXTheme.emerald.opacity(0.35), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help("Sürüm Notlarını Görüntüle (v\(AppRelease.currentVersion))")
            }

            Spacer()

            // Custom Obsidian / Emerald Mode Switcher
            HStack(spacing: 3) {
                ForEach(AppMode.allCases) { mode in
                    let active = appState.activeMode == mode
                    Button {
                        appState.activeMode = mode
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: mode.systemImage)
                                .font(.system(size: 11, weight: .semibold))
                            Text(mode.rawValue)
                                .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                                .lineLimit(1)
                        }
                        .foregroundStyle(active ? DataXTheme.emeraldTextOnFill : DataXTheme.textSecondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 7)
                                .fill(active ? DataXTheme.emerald : Color.clear)
                        )
                        .shadow(color: active ? DataXTheme.emerald.opacity(0.35) : .clear, radius: 8)
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                }
            }
            .padding(3)
            .background(DataXTheme.bgSurface, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(DataXTheme.border, lineWidth: 1))

            Spacer()

            // File actions
            HStack(spacing: 8) {
                Button {
                    appState.presentOpenPanel()
                } label: {
                    Label("İçe Aktar", systemImage: "folder.badge.plus")
                }
                .buttonStyle(ObsidianGhostButtonStyle())

                Menu {
                    Button("Yeni Veritabanı Oluştur...") {
                        appState.createNewDatabaseFile()
                    }
                    Button("Dosya Aç / İçe Aktar (.db, .csv, .json, .sql)...") {
                        appState.presentOpenPanel()
                    }
                    Divider()
                    Button("Örnek E-Ticaret Veritabanını Sıfırla") {
                        Task { await appState.resetSampleDatabase() }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "cylinder.split.1x2")
                        Text("Veritabanı")
                        Image(systemName: "chevron.down").font(.system(size: 9))
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(DataXTheme.emerald)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5.5)
                    .background(DataXTheme.emeraldSoft, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(DataXTheme.emerald.opacity(0.35), lineWidth: 1))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(DataXTheme.bgDeep)
    }

    private var statusBar: some View {
        HStack(spacing: 10) {
            if appState.isLoading {
                ProgressView()
                    .controlSize(.small)
                    .scaleEffect(0.7)
                    .tint(DataXTheme.emerald)
                Text("İşleniyor...")
                    .font(.caption)
                    .foregroundStyle(DataXTheme.emerald)
            } else {
                EmeraldStatusPill(text: "Hazır")
            }

            Text(appState.statusMessage)
                .font(.system(size: 11.5))
                .foregroundStyle(DataXTheme.textSecondary)
                .lineLimit(1)

            Spacer()

            if let meta = appState.metadata {
                Text("SQLite \(meta.sqliteVersion)")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(DataXTheme.textMuted)
                Text("·")
                    .foregroundStyle(DataXTheme.textMuted)
                Text(meta.path)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(DataXTheme.textMuted)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(DataXTheme.bgSurface)
    }
}
