import SwiftUI

public struct CatalogView: View {
    @EnvironmentObject var appState: AppState

    @State private var selectedSourceID: String = "all"
    @State private var searchText: String = ""
    @State private var liveExtraItems: [CatalogDatabaseItem] = []
    @State private var isLoadingAPI: Bool = false
    @State private var downloadingID: String?
    @State private var customURLText: String = ""

    private let service = DatasetCatalogService.shared

    private var allItems: [CatalogDatabaseItem] {
        service.builtInVerifiedItems + liveExtraItems
    }

    private func count(for sourceID: String) -> Int {
        if sourceID == "all" { return allItems.count }
        return allItems.filter { $0.sourceID == sourceID }.count
    }

    private var filteredItems: [CatalogDatabaseItem] {
        allItems.filter { item in
            let sourceOK = selectedSourceID == "all" || item.sourceID == selectedSourceID
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let searchOK = q.isEmpty
                || item.name.lowercased().contains(q)
                || item.description.lowercased().contains(q)
                || item.sourceDomain.lowercased().contains(q)
                || item.badges.contains(where: { $0.lowercased().contains(q) })
            return sourceOK && searchOK
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBar
            Rectangle().fill(DataXTheme.border).frame(height: 1)

            HStack(spacing: 0) {
                // LEFT PANEL: Kaynak Siteler / API Listesi
                sourcesPanel
                    .frame(width: 260)

                Rectangle().fill(DataXTheme.border).frame(width: 1)

                // RIGHT PANEL: Seçili Sitenin Veri Setleri Listesi + Özel URL
                VStack(spacing: 0) {
                    customURLBar
                        .padding(14)

                    Rectangle().fill(DataXTheme.border).frame(height: 1)

                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ForEach(filteredItems) { item in
                                datasetRow(item)
                            }
                        }
                        .padding(14)
                    }
                }
                .background(DataXTheme.bgDeep)
            }
        }
        .background(DataXTheme.bgDeep)
        .task {
            if liveExtraItems.isEmpty {
                await refreshLiveAPI()
            }
        }
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "globe.americas.fill")
                    .foregroundStyle(DataXTheme.emerald)
                Text("Ücretsiz Veritabanı Katalogu")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(DataXTheme.textPrimary)
                EmeraldStatusPill(text: "\(allItems.count) veri seti · \(service.sourceSites.count) kaynak site")
            }

            Spacer()

            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(DataXTheme.textMuted)
                    .font(.system(size: 11))
                TextField("Katalogda ara (Chinook, Sakila, Titanic...)", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(DataXTheme.textPrimary)
                    .frame(width: 240)
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(DataXTheme.textMuted)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(DataXTheme.bgElevated, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(DataXTheme.border, lineWidth: 1))

            Button {
                Task { await refreshLiveAPI() }
            } label: {
                if isLoadingAPI {
                    HStack(spacing: 5) {
                        ProgressView().controlSize(.small).scaleEffect(0.7).tint(DataXTheme.emerald)
                        Text("Yükleniyor...")
                    }
                } else {
                    Label("API Yenile", systemImage: "arrow.clockwise")
                }
            }
            .buttonStyle(ObsidianGhostButtonStyle())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(DataXTheme.bgSurface)
    }

    private var sourcesPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("KAYNAK SİTELER & API'LER")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(DataXTheme.textMuted)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 8)

            ScrollView {
                VStack(spacing: 6) {
                    // "All" item
                    sourceSiteRow(
                        id: "all",
                        name: "Tüm Kaynak Siteler",
                        domain: "5 açık kaynak platform",
                        icon: "square.grid.2x2.fill",
                        isLiveAPI: true,
                        count: count(for: "all")
                    )

                    ForEach(service.sourceSites) { site in
                        sourceSiteRow(
                            id: site.id,
                            name: site.name,
                            domain: site.domain,
                            icon: site.icon,
                            isLiveAPI: site.isLiveAPI,
                            count: count(for: site.id)
                        )
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 14)
            }
        }
        .background(DataXTheme.bgSurface)
    }

    @ViewBuilder
    private func sourceSiteRow(id: String, name: String, domain: String, icon: String, isLiveAPI: Bool, count: Int) -> some View {
        let active = selectedSourceID == id
        Button {
            selectedSourceID = id
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(active ? DataXTheme.emeraldSoft : DataXTheme.bgElevated)
                        .frame(width: 30, height: 30)
                    Image(systemName: icon)
                        .font(.system(size: 13))
                        .foregroundStyle(active ? DataXTheme.emerald : DataXTheme.textSecondary)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(name)
                            .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                            .foregroundStyle(active ? DataXTheme.textPrimary : DataXTheme.textSecondary)
                            .lineLimit(1)
                        if isLiveAPI && id != "all" {
                            Circle()
                                .fill(DataXTheme.emerald)
                                .frame(width: 5, height: 5)
                        }
                    }
                    Text(domain)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(DataXTheme.textMuted)
                        .lineLimit(1)
                }

                Spacer()

                Text("\(count)")
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(active ? DataXTheme.emerald : DataXTheme.textMuted)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(active ? DataXTheme.emeraldSoft : DataXTheme.bgElevated, in: Capsule())
            }
            .padding(9)
            .background(active ? DataXTheme.bgElevated : Color.clear, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(active ? DataXTheme.emerald.opacity(0.4) : Color.clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var customURLBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "link.circle.fill")
                .font(.title3)
                .foregroundStyle(DataXTheme.emerald)

            TextField("Herhangi bir siteden .sqlite / .db / .csv / .json URL yapıştırın...", text: $customURLText)
                .textFieldStyle(.roundedBorder)

            Button {
                Task { await downloadCustomURL() }
            } label: {
                if downloadingID == "__custom__" {
                    ProgressView().controlSize(.small).scaleEffect(0.7)
                } else {
                    Label("URL'den Ekle", systemImage: "arrow.down.circle.fill")
                }
            }
            .buttonStyle(EmeraldPrimaryButtonStyle())
            .disabled(customURLText.trimmingCharacters(in: .whitespaces).isEmpty || downloadingID != nil)
        }
        .padding(10)
        .obsidianCard(cornerRadius: 10)
    }

    @ViewBuilder
    private func datasetRow(_ item: CatalogDatabaseItem) -> some View {
        let isSQLite = item.kind == .sqlite
        let isDownloading = downloadingID == item.id

        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9)
                    .fill(isSQLite ? DataXTheme.emeraldSoft : DataXTheme.bgElevated)
                    .frame(width: 40, height: 40)
                Image(systemName: isSQLite ? "cylinder.split.1x2.fill" : "tablecells.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(isSQLite ? DataXTheme.emerald : DataXTheme.amber)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(item.name)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(DataXTheme.textPrimary)

                    Text(item.kind.rawValue)
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(isSQLite ? DataXTheme.emerald : DataXTheme.amber)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background((isSQLite ? DataXTheme.emerald : DataXTheme.amber).opacity(0.14), in: Capsule())

                    ForEach(item.badges, id: \.self) { badge in
                        Text(badge)
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(DataXTheme.textSecondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(DataXTheme.bgElevated, in: RoundedRectangle(cornerRadius: 4))
                    }
                }

                Text(item.description)
                    .font(.system(size: 11.5))
                    .foregroundStyle(DataXTheme.textSecondary)
                    .lineLimit(1)

                HStack(spacing: 10) {
                    Label(item.sourceDomain, systemImage: "globe")
                    Text("·")
                    Text(item.sizeHint)
                }
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(DataXTheme.textMuted)
            }

            Spacer()

            Button {
                Task { await downloadAndOpen(item) }
            } label: {
                if isDownloading {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small).scaleEffect(0.7)
                        Text("İndiriliyor...")
                    }
                } else {
                    Label(isSQLite ? "İndir ve Aç" : "Tablo Olarak Ekle", systemImage: "plus.circle.fill")
                }
            }
            .buttonStyle(EmeraldPrimaryButtonStyle())
            .disabled(downloadingID != nil)
        }
        .padding(12)
        .obsidianCard(cornerRadius: 11, highlighted: isSQLite)
    }

    private func refreshLiveAPI() async {
        isLoadingAPI = true
        defer { isLoadingAPI = false }
        liveExtraItems = await service.fetchLiveOpenDataAPI()
    }

    private func downloadAndOpen(_ item: CatalogDatabaseItem) async {
        downloadingID = item.id
        defer { downloadingID = nil }
        do {
            let localURL = try await service.downloadFile(from: item.downloadURL)
            await appState.openDatabaseFile(url: localURL)
            appState.activeMode = (item.kind == .sqlite) ? .uml : .browser
        } catch {
            appState.errorMessage = "İndirme hatası: \(error.localizedDescription)"
        }
    }

    private func downloadCustomURL() async {
        let trimmed = customURLText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme == "http" || url.scheme == "https" else {
            appState.errorMessage = "Lütfen geçerli bir http:// veya https:// bağlantısı girin."
            return
        }
        downloadingID = "__custom__"
        defer { downloadingID = nil }
        do {
            let localURL = try await service.downloadFile(from: url)
            await appState.openDatabaseFile(url: localURL)
            customURLText = ""
            appState.activeMode = .browser
        } catch {
            appState.errorMessage = "URL indirme hatası: \(error.localizedDescription)"
        }
    }
}
