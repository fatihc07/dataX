import SwiftUI

public struct TableBrowserView: View {
    @EnvironmentObject var appState: AppState
    @State private var searchDebounceTask: Task<Void, Never>?

    public var body: some View {
        VStack(spacing: 0) {
            if let table = appState.selectedTable {
                headerBar(for: table)
                Rectangle().fill(DataXTheme.border).frame(height: 1)

                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        DataGridView(
                            columns: appState.browserResult.columns,
                            rows: appState.browserResult.rows,
                            sortColumn: appState.browserSortColumn,
                            sortAscending: appState.browserSortAscending,
                            selectedRowIndex: $appState.selectedRowIndex,
                            onColumnHeaderClick: { col in
                                appState.toggleSort(column: col)
                            },
                            onRowDoubleClick: { rowIdx in
                                appState.selectedRowIndex = rowIdx
                                appState.activeMode = .crud
                            }
                        )

                        Rectangle().fill(DataXTheme.border).frame(height: 1)
                        paginationBar(for: table)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if appState.showSchemaInspector {
                        Rectangle().fill(DataXTheme.border).frame(width: 1)
                        schemaInspector(for: table)
                            .frame(width: 300)
                    }
                }
            } else {
                ContentUnavailableView(
                    "Tablo Seçilmedi",
                    systemImage: "tablecells",
                    description: Text("Sol kenar çubuğundan bir tablo seçin veya pencereye .sqlite / .db / .csv / .sql dosyası sürükleyip bırakın.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(DataXTheme.bgDeep)
            }
        }
        .background(DataXTheme.bgDeep)
    }

    @ViewBuilder
    private func headerBar(for table: TableInfo) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: table.type == "view" ? "eye" : "tablecells.fill")
                    .foregroundStyle(DataXTheme.emerald)
                Text(table.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(DataXTheme.textPrimary)
                Text("\(appState.browserTotalCount) satır")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(DataXTheme.emerald)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .background(DataXTheme.emeraldSoft, in: Capsule())
            }

            Spacer()

            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(DataXTheme.textMuted)
                    .font(.system(size: 11))
                TextField("Tabloda ara...", text: $appState.browserSearchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(DataXTheme.textPrimary)
                    .frame(width: 190)
                    .onChange(of: appState.browserSearchText) { _, _ in
                        searchDebounceTask?.cancel()
                        searchDebounceTask = Task {
                            try? await Task.sleep(nanoseconds: 200_000_000)
                            if !Task.isCancelled {
                                await appState.loadSelectedTablePage(resetPage: true)
                            }
                        }
                    }
                if !appState.browserSearchText.isEmpty {
                    Button {
                        appState.browserSearchText = ""
                        Task { await appState.loadSelectedTablePage(resetPage: true) }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(DataXTheme.textMuted)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(DataXTheme.bgElevated, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(DataXTheme.border, lineWidth: 1))

            Button {
                appState.activeMode = .crud
            } label: {
                Label("CRUD", systemImage: "slider.horizontal.3")
            }
            .buttonStyle(EmeraldPrimaryButtonStyle())

            Menu {
                Button("CSV olarak dışa aktar...") {
                    appState.exportResult(appState.browserResult, format: "csv", defaultName: table.name)
                }
                Button("JSON olarak dışa aktar...") {
                    appState.exportResult(appState.browserResult, format: "json", defaultName: table.name)
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "square.and.arrow.up")
                    Text("Dışa Aktar")
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(DataXTheme.textPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5.5)
                .background(DataXTheme.bgElevated, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(DataXTheme.border, lineWidth: 1))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Button {
                appState.showSchemaInspector.toggle()
            } label: {
                Image(systemName: "sidebar.right")
            }
            .buttonStyle(ObsidianGhostButtonStyle(isActive: appState.showSchemaInspector))
            .help("Şema ve İlişki Denetçisi")

            Button {
                Task { await appState.loadSelectedTablePage(resetPage: false) }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(ObsidianGhostButtonStyle())
            .help("Yenile")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(DataXTheme.bgSurface)
    }

    @ViewBuilder
    private func paginationBar(for table: TableInfo) -> some View {
        let totalPages = max(1, Int(ceil(Double(appState.browserTotalCount) / Double(appState.browserPageSize))))
        HStack(spacing: 12) {
            Text(String(format: "%.2f ms", appState.browserResult.executionTimeMs))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(DataXTheme.emerald)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(DataXTheme.emeraldSoft, in: Capsule())

            if let sel = appState.selectedRowIndex {
                Text("Seçili satır: #\(sel + 1) (Düzenlemek için çift tıklayın)")
                    .font(.system(size: 11))
                    .foregroundStyle(DataXTheme.textSecondary)
            }

            Spacer()

            HStack(spacing: 6) {
                Text("Sayfa boyutu:")
                    .font(.system(size: 11))
                    .foregroundStyle(DataXTheme.textMuted)
                Picker("", selection: $appState.browserPageSize) {
                    Text("100").tag(100)
                    Text("500").tag(500)
                    Text("1.000").tag(1000)
                    Text("5.000").tag(5000)
                }
                .labelsHidden()
                .frame(width: 82)
                .onChange(of: appState.browserPageSize) { _, _ in
                    Task { await appState.loadSelectedTablePage(resetPage: true) }
                }
            }

            HStack(spacing: 6) {
                Button {
                    appState.browserPage = max(0, appState.browserPage - 1)
                    Task { await appState.loadSelectedTablePage(resetPage: false) }
                } label: {
                    Image(systemName: "chevron.left")
                }
                .buttonStyle(ObsidianGhostButtonStyle())
                .disabled(appState.browserPage == 0)

                Text("Sayfa \(appState.browserPage + 1) / \(totalPages)")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(DataXTheme.textSecondary)
                    .frame(minWidth: 88)

                Button {
                    appState.browserPage = min(totalPages - 1, appState.browserPage + 1)
                    Task { await appState.loadSelectedTablePage(resetPage: false) }
                } label: {
                    Image(systemName: "chevron.right")
                }
                .buttonStyle(ObsidianGhostButtonStyle())
                .disabled(appState.browserPage + 1 >= totalPages)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(DataXTheme.bgSurface)
    }

    @ViewBuilder
    private func schemaInspector(for table: TableInfo) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Şema: \(table.name)")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(DataXTheme.textPrimary)
                    Spacer()
                    Text("\(table.columns.count) sütun")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(DataXTheme.emerald)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("SÜTUNLAR")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(DataXTheme.textMuted)

                    ForEach(table.columns) { col in
                        HStack(spacing: 6) {
                            if col.isPrimaryKey {
                                Image(systemName: "key.fill")
                                    .font(.system(size: 10))
                                    .foregroundStyle(DataXTheme.amber)
                            } else if table.isForeignKey(col.name) {
                                Image(systemName: "link")
                                    .font(.system(size: 10))
                                    .foregroundStyle(DataXTheme.emerald)
                            } else {
                                Circle()
                                    .fill(DataXTheme.textMuted)
                                    .frame(width: 5, height: 5)
                            }

                            Text(col.name)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(DataXTheme.textPrimary)
                            Spacer()
                            Text(col.type)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(DataXTheme.emerald)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(DataXTheme.emeraldSoft, in: RoundedRectangle(cornerRadius: 4))
                            if col.notNull {
                                Text("NN")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(DataXTheme.amber)
                            }
                        }
                        .padding(.vertical, 3)
                    }
                }
                .padding(12)
                .obsidianCard(cornerRadius: 10)

                if !table.foreignKeys.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("İLİŞKİLER (FOREIGN KEYS)")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(DataXTheme.textMuted)

                        ForEach(table.foreignKeys) { fk in
                            VStack(alignment: .leading, spacing: 3) {
                                Text("\(fk.fromColumn) → \(fk.toTable).\(fk.toColumn)")
                                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(DataXTheme.emerald)
                                Text("ON DELETE \(fk.onDelete) · ON UPDATE \(fk.onUpdate)")
                                    .font(.system(size: 10))
                                    .foregroundStyle(DataXTheme.textMuted)
                            }
                            .padding(9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(DataXTheme.emeraldSoft, in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(DataXTheme.emerald.opacity(0.25), lineWidth: 1))
                        }
                    }
                }

                if let sql = table.createSQL {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("DDL (CREATE SQL)")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(DataXTheme.textMuted)
                        Text(sql)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(DataXTheme.textSecondary)
                            .textSelection(.enabled)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .obsidianCard(cornerRadius: 8)
                    }
                }
            }
            .padding(14)
        }
        .background(DataXTheme.bgDeep)
    }
}
