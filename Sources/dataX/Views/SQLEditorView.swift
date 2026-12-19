import SwiftUI
import AppKit

/// Native AppKit NSTextView with Obsidian Dark + Neon Emerald / Gold SQL syntax highlighting.
public struct SQLCodeEditor: NSViewRepresentable {
    @Binding public var text: String
    public var onRun: () -> Void

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = DataXTheme.nsBgSurface

        let textView = CustomSQLTextView()
        textView.onRunShortcut = {
            context.coordinator.parent.onRun()
        }
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.font = NSFont.monospacedSystemFont(ofSize: 13.5, weight: .regular)
        textView.textColor = DataXTheme.nsTextPrimary
        textView.backgroundColor = DataXTheme.nsBgSurface
        textView.insertionPointColor = DataXTheme.nsEmerald
        textView.selectedTextAttributes = [
            .backgroundColor: DataXTheme.nsEmerald.withAlphaComponent(0.24),
            .foregroundColor: DataXTheme.nsTextPrimary
        ]
        textView.textContainerInset = NSSize(width: 14, height: 12)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true

        textView.string = text
        context.coordinator.textView = textView
        context.coordinator.applyHighlighting()

        scrollView.documentView = textView
        return scrollView
    }

    public func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }
        if textView.string != text {
            let selectedRanges = textView.selectedRanges
            textView.string = text
            context.coordinator.applyHighlighting()
            textView.selectedRanges = selectedRanges
        }
    }

    public final class CustomSQLTextView: NSTextView {
        var onRunShortcut: (() -> Void)?

        public override func keyDown(with event: NSEvent) {
            if event.modifierFlags.contains(.command) && (event.keyCode == 36 || event.keyCode == 76) {
                onRunShortcut?()
                return
            }
            super.keyDown(with: event)
        }
    }

    public final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: SQLCodeEditor
        weak var textView: NSTextView?
        private var isHighlighting = false

        // Warm gold keywords (like "Table", "Ref:" in reference UI)
        private static let keywordRegex = try! NSRegularExpression(
            pattern: "\\b(SELECT|FROM|WHERE|INSERT|INTO|VALUES|UPDATE|SET|DELETE|CREATE|TABLE|VIEW|INDEX|DROP|ALTER|ADD|JOIN|INNER|LEFT|RIGHT|OUTER|CROSS|ON|AS|ORDER|BY|GROUP|HAVING|LIMIT|OFFSET|DISTINCT|UNION|ALL|AND|OR|NOT|NULL|IS|IN|BETWEEN|LIKE|CASE|WHEN|THEN|ELSE|END|PRIMARY|KEY|FOREIGN|REFERENCES|AUTOINCREMENT|DEFAULT|UNIQUE|CHECK|CONSTRAINT|PRAGMA|EXPLAIN|QUERY|PLAN|BEGIN|COMMIT|ROLLBACK|TRANSACTION|CASCADE|RESTRICT|ASC|DESC)\\b",
            options: [.caseInsensitive]
        )
        // Neon emerald types & functions (like "int", "key" in reference UI)
        private static let typeAndFuncRegex = try! NSRegularExpression(
            pattern: "\\b(INTEGER|TEXT|REAL|BLOB|NUMERIC|VARCHAR|BOOLEAN|INT|COUNT|SUM|AVG|MIN|MAX|COALESCE|IFNULL|CAST|SUBSTR|LENGTH|UPPER|LOWER|TRIM|ROUND|ABS|DATE|DATETIME|STRFTIME|GROUP_CONCAT)\\b",
            options: [.caseInsensitive]
        )
        private static let stringRegex = try! NSRegularExpression(pattern: "'([^']|'')*'", options: [])
        private static let numberRegex = try! NSRegularExpression(pattern: "\\b\\d+(\\.\\d+)?\\b", options: [])
        private static let commentRegex = try! NSRegularExpression(pattern: "--[^\\n]*|/\\*[\\s\\S]*?\\*/", options: [])

        init(parent: SQLCodeEditor) {
            self.parent = parent
        }

        public func textDidChange(_ notification: Notification) {
            guard !isHighlighting, let textView else { return }
            let newText = textView.string
            if parent.text != newText {
                parent.text = newText
            }
            applyHighlighting()
        }

        func applyHighlighting() {
            guard let textView, let storage = textView.textStorage else { return }
            isHighlighting = true
            defer { isHighlighting = false }

            let str = storage.string
            let fullRange = NSRange(location: 0, length: (str as NSString).length)
            let baseFont = NSFont.monospacedSystemFont(ofSize: 13.5, weight: .regular)
            let boldFont = NSFont.monospacedSystemFont(ofSize: 13.5, weight: .semibold)

            storage.beginEditing()
            storage.setAttributes([
                .font: baseFont,
                .foregroundColor: DataXTheme.nsTextPrimary
            ], range: fullRange)

            for match in Self.keywordRegex.matches(in: str, range: fullRange) {
                storage.addAttributes([
                    .foregroundColor: DataXTheme.nsAmber,
                    .font: boldFont
                ], range: match.range)
            }

            for match in Self.typeAndFuncRegex.matches(in: str, range: fullRange) {
                storage.addAttributes([
                    .foregroundColor: DataXTheme.nsEmerald,
                    .font: boldFont
                ], range: match.range)
            }

            for match in Self.numberRegex.matches(in: str, range: fullRange) {
                storage.addAttribute(.foregroundColor, value: DataXTheme.nsEmerald, range: match.range)
            }

            for match in Self.stringRegex.matches(in: str, range: fullRange) {
                storage.addAttribute(.foregroundColor, value: NSColor(red: 0.45, green: 0.92, blue: 0.72, alpha: 1), range: match.range)
            }

            for match in Self.commentRegex.matches(in: str, range: fullRange) {
                storage.addAttributes([
                    .foregroundColor: DataXTheme.nsTextMuted,
                    .font: baseFont
                ], range: match.range)
            }

            storage.endEditing()
        }
    }
}

public struct SQLEditorView: View {
    @EnvironmentObject var appState: AppState
    @State private var showHistoryPopover = false

    public var body: some View {
        VStack(spacing: 0) {
            tabBar
            Rectangle().fill(DataXTheme.border).frame(height: 1)

            if let idx = appState.activeSQLTabIndex {
                VSplitView {
                    VStack(spacing: 10) {
                        // Top Command Bar (inspired by `cmd + K ... Run` card)
                        editorCommandBar(tabIndex: idx)

                        // Rounded Code Editor Card
                        VStack(spacing: 0) {
                            HStack(spacing: 8) {
                                Image(systemName: "doc.text.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(DataXTheme.emerald)
                                Text("\(appState.sqlTabs[idx].title.lowercased().replacingOccurrences(of: " ", with: "_")).sql")
                                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                                    .foregroundStyle(DataXTheme.textSecondary)
                                Spacer()
                                HStack(spacing: 4) {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 10, weight: .bold))
                                    Text("Hazır")
                                        .font(.system(size: 11, weight: .medium))
                                }
                                .foregroundStyle(DataXTheme.emerald)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(DataXTheme.bgElevated)

                            Rectangle().fill(DataXTheme.border).frame(height: 1)

                            SQLCodeEditor(
                                text: $appState.sqlTabs[idx].sql,
                                onRun: {
                                    Task { await appState.runActiveSQL() }
                                }
                            )
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(DataXTheme.border, lineWidth: 1))
                    }
                    .padding(14)
                    .background(DataXTheme.bgDeep)
                    .frame(minHeight: 220, idealHeight: 300)

                    resultPane(tab: appState.sqlTabs[idx])
                        .frame(minHeight: 190)
                }
            }
        }
        .background(DataXTheme.bgDeep)
    }

    private var tabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(appState.sqlTabs) { tab in
                    let isSelected = tab.id == appState.activeSQLTabID
                    HStack(spacing: 6) {
                        Circle()
                            .fill(isSelected ? DataXTheme.emerald : DataXTheme.textMuted)
                            .frame(width: 6, height: 6)
                        Text(tab.title)
                            .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? DataXTheme.textPrimary : DataXTheme.textSecondary)
                        if appState.sqlTabs.count > 1 {
                            Button {
                                appState.closeSQLTab(tab.id)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(DataXTheme.textMuted)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 7)
                            .fill(isSelected ? DataXTheme.bgElevated : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7)
                            .stroke(isSelected ? DataXTheme.emerald.opacity(0.35) : Color.clear, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        appState.activeSQLTabID = tab.id
                    }
                }

                Button {
                    appState.addSQLTab()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(DataXTheme.emerald)
                        .padding(6)
                        .background(DataXTheme.emeraldSoft, in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .help("Yeni SQL Sekmesi")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
        }
        .background(DataXTheme.bgSurface)
    }

    @ViewBuilder
    private func editorCommandBar(tabIndex: Int) -> some View {
        HStack(spacing: 10) {
            // Keycap shortcut badge (`cmd` + `⏎`) matching reference UI
            HStack(spacing: 5) {
                KeycapBadge(label: "cmd")
                Text("+")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(DataXTheme.textMuted)
                KeycapBadge(label: "⏎")
            }

            Button {
                let raw = appState.sqlTabs[tabIndex].sql.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !raw.isEmpty else { return }
                Task { await appState.runActiveSQL(overrideSQL: "EXPLAIN QUERY PLAN\n\(raw)") }
            } label: {
                Label("Explain Plan", systemImage: "gauge.with.dots.needle.67percent")
            }
            .buttonStyle(ObsidianGhostButtonStyle())

            Menu {
                Button("Tüm Tabloları Listele") {
                    appState.sqlTabs[tabIndex].sql = "SELECT name, type FROM sqlite_master WHERE type IN ('table', 'view') ORDER BY name;"
                }
                if let t = appState.selectedTable {
                    Button("\(t.name) — İlk 100 Satır") {
                        appState.sqlTabs[tabIndex].sql = "SELECT * FROM \(SQLiteEngine.quoteIdent(t.name)) LIMIT 100;"
                    }
                    Button("\(t.name) — Satır Sayısı") {
                        appState.sqlTabs[tabIndex].sql = "SELECT COUNT(*) AS toplam_satir FROM \(SQLiteEngine.quoteIdent(t.name));"
                    }
                }
                Divider()
                Button("Yeni İlişkili Tablo Şablonu") {
                    appState.sqlTabs[tabIndex].sql = """
                    CREATE TABLE yeni_tablo (
                        id INTEGER PRIMARY KEY AUTOINCREMENT,
                        ad TEXT NOT NULL,
                        olusturma_tarihi TEXT DEFAULT CURRENT_TIMESTAMP
                    );
                    """
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "wand.and.stars")
                    Text("Şablonlar")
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

            Spacer()

            Button {
                showHistoryPopover.toggle()
            } label: {
                Label("Geçmiş (\(appState.queryHistory.count))", systemImage: "clock.arrow.circlepath")
            }
            .buttonStyle(ObsidianGhostButtonStyle())
            .popover(isPresented: $showHistoryPopover, arrowEdge: .bottom) {
                historyPopover(tabIndex: tabIndex)
            }

            Button {
                Task { await appState.runActiveSQL() }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 10))
                    Text("Run")
                }
            }
            .buttonStyle(EmeraldPrimaryButtonStyle())
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .obsidianCard(cornerRadius: 10)
    }

    @ViewBuilder
    private func historyPopover(tabIndex: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Sorgu Geçmişi")
                .font(.headline)
                .foregroundStyle(DataXTheme.textPrimary)
            if appState.queryHistory.isEmpty {
                Text("Henüz çalıştırılmış sorgu yok.")
                    .font(.caption)
                    .foregroundStyle(DataXTheme.textMuted)
                    .padding(.vertical, 20)
            } else {
                List(appState.queryHistory) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.sql)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(DataXTheme.textPrimary)
                            .lineLimit(2)
                        HStack {
                            if let err = item.error {
                                Text(err)
                                    .font(.caption2)
                                    .foregroundStyle(DataXTheme.danger)
                                    .lineLimit(1)
                            } else {
                                Text("\(item.rowCount) satır · \(String(format: "%.2f", item.executionTimeMs)) ms")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(DataXTheme.emerald)
                            }
                            Spacer()
                            Text(item.timestamp, style: .time)
                                .font(.caption2)
                                .foregroundStyle(DataXTheme.textMuted)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        appState.sqlTabs[tabIndex].sql = item.sql
                        showHistoryPopover = false
                    }
                }
                .listStyle(.plain)
            }
        }
        .padding(12)
        .frame(width: 440, height: 340)
        .background(DataXTheme.bgSurface)
    }

    @ViewBuilder
    private func resultPane(tab: SQLTab) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("Sonuçlar")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(DataXTheme.textSecondary)

                if let err = tab.lastError {
                    EmeraldStatusPill(text: err, isError: true)
                } else if let res = tab.lastResult {
                    if let msg = res.message {
                        EmeraldStatusPill(text: msg)
                    }
                    Spacer()
                    Text("\(res.rows.count) satır · \(String(format: "%.2f", res.executionTimeMs)) ms")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(DataXTheme.emerald)

                    if !res.columns.isEmpty {
                        Menu {
                            Button("CSV Olarak Kaydet...") {
                                appState.exportResult(res, format: "csv", defaultName: "sorgu_sonucu")
                            }
                            Button("JSON Olarak Kaydet...") {
                                appState.exportResult(res, format: "json", defaultName: "sorgu_sonucu")
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "square.and.arrow.up")
                                Text("Dışa Aktar")
                            }
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(DataXTheme.textPrimary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(DataXTheme.bgElevated, in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(DataXTheme.border, lineWidth: 1))
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                } else {
                    Spacer()
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(DataXTheme.bgSurface)

            Rectangle().fill(DataXTheme.border).frame(height: 1)

            if let err = tab.lastError {
                ScrollView {
                    Text(err)
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(DataXTheme.danger)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                }
                .background(DataXTheme.bgDeep)
            } else if let res = tab.lastResult, !res.columns.isEmpty {
                DataGridView(columns: res.columns, rows: res.rows)
            } else {
                ContentUnavailableView(
                    "Sorgu Çalıştırın",
                    systemImage: "terminal",
                    description: Text("SQL sorgunuzu yazıp ⌘ + Enter tuşuna basın veya Run butonuna tıklayın.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(DataXTheme.bgDeep)
            }
        }
    }
}
