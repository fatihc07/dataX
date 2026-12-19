import SwiftUI

public struct SidebarView: View {
    @EnvironmentObject var appState: AppState
    @State private var tableFilter = ""

    private var filteredTables: [TableInfo] {
        let q = tableFilter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return appState.tables }
        return appState.tables.filter { $0.name.lowercased().contains(q) }
    }

    private var maxRowCount: Int {
        max(1, appState.tables.map(\.rowCount).max() ?? 1)
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Project / Database Status Card (inspired by Real-Time Project Status card)
            if let meta = appState.metadata {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(meta.fileName.uppercased())
                            .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(DataXTheme.textPrimary)
                            .lineLimit(1)
                        Spacer()
                        EmeraldStatusPill(text: "Aktif")
                    }

                    HStack(spacing: 10) {
                        Label(ByteCountFormatter.string(fromByteCount: meta.fileSizeBytes, countStyle: .file), systemImage: "internaldrive")
                        Label("\(appState.tables.count) tablo", systemImage: "tablecells")
                    }
                    .font(.system(size: 10.5))
                    .foregroundStyle(DataXTheme.textSecondary)
                }
                .padding(12)
                .background(
                    ZStack(alignment: .top) {
                        DataXTheme.bgSurface
                        LinearGradient(
                            colors: [DataXTheme.emerald.opacity(0.18), .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 36)
                    }
                )
                .clipShape(RoundedRectangle(cornerRadius: 11))
                .overlay(
                    RoundedRectangle(cornerRadius: 11)
                        .stroke(DataXTheme.border, lineWidth: 1)
                )
                .padding(.horizontal, 12)
                .padding(.top, 12)
                .padding(.bottom, 8)
            }

            // Search box
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(DataXTheme.textMuted)
                TextField("Tablo ara...", text: $tableFilter)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(DataXTheme.textPrimary)
                if !tableFilter.isEmpty {
                    Button { tableFilter = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(DataXTheme.textMuted)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(DataXTheme.bgSurface, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(DataXTheme.border, lineWidth: 1))
            .padding(.horizontal, 12)
            .padding(.bottom, 10)

            // Tables & Indexes list
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    Text("TABLOLAR (\(filteredTables.count))")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(DataXTheme.textMuted)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 2)

                    ForEach(filteredTables) { table in
                        let isSelected = appState.selectedTableName == table.name
                        let ratio = min(1.0, max(0.06, Double(table.rowCount) / Double(maxRowCount)))

                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 7) {
                                Image(systemName: table.type == "view" ? "eye" : "tablecells")
                                    .font(.system(size: 11))
                                    .foregroundStyle(isSelected ? DataXTheme.emerald : DataXTheme.textSecondary)

                                Text(table.name)
                                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                                    .foregroundStyle(isSelected ? DataXTheme.textPrimary : DataXTheme.textSecondary)
                                    .lineLimit(1)

                                Spacer()

                                if !table.foreignKeys.isEmpty {
                                    Image(systemName: "link")
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(DataXTheme.emerald.opacity(0.75))
                                }

                                Text("\(table.rowCount)")
                                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(isSelected ? DataXTheme.emerald : DataXTheme.textMuted)
                            }

                            // Subtle emerald distribution bar (inspired by Performance & Usage Insights card)
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(DataXTheme.bgElevated)
                                    Capsule()
                                        .fill(isSelected ? DataXTheme.emerald : DataXTheme.emerald.opacity(0.35))
                                        .frame(width: g.size.width * ratio)
                                }
                            }
                            .frame(height: 3)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(isSelected ? DataXTheme.bgElevated : Color.clear)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(isSelected ? DataXTheme.emerald.opacity(0.35) : Color.clear, lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            appState.selectTable(table.name)
                        }
                        .contextMenu {
                            Button("Tabloyu Görüntüle") {
                                appState.selectTable(table.name)
                                appState.activeMode = .browser
                            }
                            Button("CRUD İşlemleri") {
                                appState.selectTable(table.name)
                                appState.activeMode = .crud
                            }
                            Button("SELECT Sorgusu Oluştur") {
                                appState.addSQLTab(
                                    initialSQL: "SELECT * FROM \(SQLiteEngine.quoteIdent(table.name)) LIMIT 100;",
                                    title: table.name
                                )
                                appState.activeMode = .sql
                            }
                            Divider()
                            Button("Tabloyu Sil (DROP)", role: .destructive) {
                                Task {
                                    await appState.dropTable(table)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 10)

                    if !appState.indexes.isEmpty {
                        Text("İNDEKSLER (\(appState.indexes.count))")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(DataXTheme.textMuted)
                            .padding(.horizontal, 14)
                            .padding(.top, 14)
                            .padding(.bottom, 2)

                        ForEach(appState.indexes) { idx in
                            HStack(spacing: 7) {
                                Image(systemName: "bolt.fill")
                                    .font(.system(size: 10))
                                    .foregroundStyle(DataXTheme.amber)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(idx.name)
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundStyle(DataXTheme.textSecondary)
                                        .lineLimit(1)
                                    Text(idx.tableName)
                                        .font(.system(size: 10))
                                        .foregroundStyle(DataXTheme.textMuted)
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 4)
                        }
                    }
                }
                .padding(.bottom, 14)
            }

            Rectangle().fill(DataXTheme.border).frame(height: 1)

            VStack(spacing: 8) {
                Button {
                    appState.activeMode = .catalog
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "globe.americas.fill")
                            .font(.system(size: 12))
                        Text("Ücretsiz Veritabanı Katalogu")
                            .font(.system(size: 12, weight: .semibold))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .foregroundStyle(appState.activeMode == .catalog ? DataXTheme.emeraldTextOnFill : DataXTheme.emerald)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(appState.activeMode == .catalog ? DataXTheme.emerald : DataXTheme.emeraldSoft)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(DataXTheme.emerald.opacity(0.4), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)

                HStack(spacing: 6) {
                    Image(systemName: "arrow.down.doc")
                        .font(.system(size: 10.5))
                        .foregroundStyle(DataXTheme.textMuted)
                    Text(".db / .sqlite / .csv / .sql sürükleyin")
                        .font(.system(size: 10.5))
                        .foregroundStyle(DataXTheme.textMuted)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(DataXTheme.bgSurface)
        }
        .background(DataXTheme.bgDeep)
    }
}
