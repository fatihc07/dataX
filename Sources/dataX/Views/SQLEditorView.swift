import SwiftUI
import AppKit

/// Native AppKit NSTextView with:
/// - Real-time Obsidian Dark + Neon Emerald / Gold SQL syntax highlighting
/// - Inline dimmed Ghost Text right at the cursor (like Copilot/IDE autocomplete)
/// - Tab to accept suggestion & automatically chain to the next SQL step (e.g. UPDATE -> table -> SET -> col = -> WHERE)
/// - Up/Down arrows to cycle suggestions, Escape to dismiss, ⌘+Enter to run
public struct SQLCodeEditor: NSViewRepresentable {
    @Binding public var text: String
    public let tables: [TableInfo]
    @Binding public var completionContext: SQLCompletionContext
    @Binding public var selectedSuggestionIndex: Int
    @Binding public var acceptTrigger: SQLSuggestion?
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
        textView.onRunShortcut = { context.coordinator.parent.onRun() }
        textView.onTabPressed = { context.coordinator.acceptSelectedSuggestion() }
        textView.onMoveSelection = { delta in context.coordinator.moveSelection(by: delta) }
        textView.onEscapePressed = { context.coordinator.dismissCompletions() }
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
        context.coordinator.recomputeCompletions()

        scrollView.documentView = textView
        return scrollView
    }

    public func updateNSView(_ nsView: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        guard let textView = coordinator.textView else { return }

        if textView.string != text {
            let selectedRanges = textView.selectedRanges
            textView.string = text
            coordinator.applyHighlighting()
            textView.selectedRanges = selectedRanges
            coordinator.recomputeCompletions()
        }

        // If user clicked a suggestion pill in SwiftUI, apply it directly!
        if let clicked = acceptTrigger {
            DispatchQueue.main.async {
                self.acceptTrigger = nil
                coordinator.applySuggestion(clicked)
            }
        }
    }

    public final class CustomSQLTextView: NSTextView {
        var onRunShortcut: (() -> Void)?
        var onTabPressed: (() -> Bool)?
        var onMoveSelection: ((Int) -> Bool)?
        var onEscapePressed: (() -> Bool)?
        var ghostText: String = "" {
            didSet { needsDisplay = true }
        }

        public override func keyDown(with event: NSEvent) {
            // ⌘ + Return or ⌘ + Enter runs the query
            if event.modifierFlags.contains(.command) && (event.keyCode == 36 || event.keyCode == 76) {
                onRunShortcut?()
                return
            }
            // Tab accepts current suggestion / ghost completion
            if event.keyCode == 48 && !event.modifierFlags.contains(.shift) {
                if onTabPressed?() == true {
                    return
                }
            }
            // Down Arrow (125) / Up Arrow (126) when Option or Control is not held
            if event.keyCode == 125 && event.modifierFlags.intersection([.command, .option, .control]).isEmpty {
                if onMoveSelection?(1) == true { return }
            }
            if event.keyCode == 126 && event.modifierFlags.intersection([.command, .option, .control]).isEmpty {
                if onMoveSelection?(-1) == true { return }
            }
            // Escape (53) dismisses ghost text & suggestions
            if event.keyCode == 53 {
                if onEscapePressed?() == true { return }
            }
            super.keyDown(with: event)
        }

        public override func draw(_ dirtyRect: NSRect) {
            super.draw(dirtyRect)
            guard !ghostText.isEmpty,
                  selectedRange().length == 0,
                  let layoutManager = layoutManager,
                  let textContainer = textContainer else { return }

            let cursorLoc = selectedRange().location
            let origin = textContainerOrigin
            let drawPoint: NSPoint

            if textStorage?.length == 0 {
                drawPoint = NSPoint(x: origin.x + textContainer.lineFragmentPadding, y: origin.y)
            } else if cursorLoc == textStorage?.length {
                let lastGlyph = layoutManager.glyphIndexForCharacter(at: max(0, cursorLoc - 1))
                let lineRect = layoutManager.lineFragmentRect(forGlyphAt: lastGlyph, effectiveRange: nil)
                let loc = layoutManager.location(forGlyphAt: lastGlyph)
                let glyphAdv = layoutManager.boundingRect(forGlyphRange: NSRange(location: lastGlyph, length: 1), in: textContainer)
                if (string as NSString).character(at: cursorLoc - 1) == 10 { // newline
                    let extraRect = layoutManager.extraLineFragmentRect
                    drawPoint = NSPoint(x: origin.x + extraRect.minX + textContainer.lineFragmentPadding, y: origin.y + extraRect.minY)
                } else {
                    drawPoint = NSPoint(x: origin.x + lineRect.minX + max(loc.x + glyphAdv.width, glyphAdv.maxX), y: origin.y + lineRect.minY)
                }
            } else {
                let glyphIdx = layoutManager.glyphIndexForCharacter(at: cursorLoc)
                let lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIdx, effectiveRange: nil)
                let loc = layoutManager.location(forGlyphAt: glyphIdx)
                drawPoint = NSPoint(x: origin.x + lineRect.minX + loc.x, y: origin.y + lineRect.minY)
            }

            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 13.5, weight: .regular),
                .foregroundColor: DataXTheme.nsEmerald.withAlphaComponent(0.42)
            ]
            // Draw only first line of ghost text cleanly inline
            let singleLineGhost = ghostText.components(separatedBy: .newlines).first ?? ghostText
            (singleLineGhost as NSString).draw(at: drawPoint, withAttributes: attrs)
        }
    }

    public final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: SQLCodeEditor
        weak var textView: CustomSQLTextView?
        private var isHighlighting = false
        private var currentContext: SQLCompletionContext = .empty
        private var currentIndex: Int = 0
        private var isDismissed: Bool = false

        private static let keywordRegex = try! NSRegularExpression(
            pattern: "\\b(SELECT|FROM|WHERE|INSERT|INTO|VALUES|UPDATE|SET|DELETE|CREATE|TABLE|VIEW|INDEX|DROP|ALTER|ADD|COLUMN|JOIN|INNER|LEFT|RIGHT|OUTER|CROSS|ON|AS|ORDER|BY|GROUP|HAVING|LIMIT|OFFSET|DISTINCT|UNION|ALL|AND|OR|NOT|NULL|IS|IN|BETWEEN|LIKE|CASE|WHEN|THEN|ELSE|END|PRIMARY|KEY|FOREIGN|REFERENCES|AUTOINCREMENT|DEFAULT|UNIQUE|CHECK|CONSTRAINT|PRAGMA|EXPLAIN|QUERY|PLAN|BEGIN|COMMIT|ROLLBACK|TRANSACTION|CASCADE|RESTRICT|ASC|DESC)\\b",
            options: [.caseInsensitive]
        )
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
            isDismissed = false
            let newText = textView.string
            if parent.text != newText {
                parent.text = newText
            }
            applyHighlighting()
            recomputeCompletions()
        }

        public func textViewDidChangeSelection(_ notification: Notification) {
            guard !isHighlighting else { return }
            recomputeCompletions()
        }

        func recomputeCompletions() {
            guard let textView else { return }
            if isDismissed {
                textView.ghostText = ""
                return
            }
            let sel = textView.selectedRange()
            guard sel.length == 0 else {
                updateContext(.empty)
                return
            }
            let ctx = SQLIntelliSenseEngine.analyze(
                text: textView.string,
                cursorUTF16Offset: sel.location,
                tables: parent.tables
            )
            updateContext(ctx)
        }

        private func updateContext(_ ctx: SQLCompletionContext) {
            currentContext = ctx
            currentIndex = 0
            textView?.ghostText = ctx.ghostText
            DispatchQueue.main.async {
                self.parent.completionContext = ctx
                self.parent.selectedSuggestionIndex = 0
            }
        }

        func moveSelection(by delta: Int) -> Bool {
            guard !isDismissed, !currentContext.suggestions.isEmpty else { return false }
            let count = currentContext.suggestions.count
            // Only intercept arrows if user is at end of line or suggestions are actively shown with multiple items
            guard count > 1 else { return false }
            currentIndex = (currentIndex + delta + count) % count
            let picked = currentContext.suggestions[currentIndex]

            // Update inline ghost text to match the highlighted suggestion!
            if let textView {
                let loc = textView.selectedRange().location
                let ns = textView.string as NSString
                let start = max(0, loc - picked.replaceLength)
                let typed = ns.substring(with: NSRange(location: start, length: loc - start))
                if picked.label.lowercased().hasPrefix(typed.lowercased()) {
                    textView.ghostText = String(picked.label.dropFirst(typed.count))
                } else {
                    textView.ghostText = picked.label
                }
            }
            DispatchQueue.main.async {
                self.parent.selectedSuggestionIndex = self.currentIndex
            }
            return true
        }

        func dismissCompletions() -> Bool {
            guard !currentContext.suggestions.isEmpty || !(textView?.ghostText.isEmpty ?? true) else { return false }
            isDismissed = true
            textView?.ghostText = ""
            DispatchQueue.main.async {
                self.parent.completionContext = .empty
            }
            return true
        }

        func acceptSelectedSuggestion() -> Bool {
            guard !isDismissed, !currentContext.suggestions.isEmpty else { return false }
            let idx = min(currentIndex, currentContext.suggestions.count - 1)
            let suggestion = currentContext.suggestions[idx]
            applySuggestion(suggestion)
            return true
        }

        func applySuggestion(_ suggestion: SQLSuggestion) {
            guard let textView else { return }
            let sel = textView.selectedRange()
            let replaceStart = max(0, sel.location - suggestion.replaceLength)
            let replaceRange = NSRange(location: replaceStart, length: sel.location - replaceStart)

            textView.insertText(suggestion.insertText, replacementRange: replaceRange)

            // If snippet ends with '' or (), place cursor neatly inside the quotes/parens!
            if suggestion.insertText.hasSuffix("''") || suggestion.insertText.hasSuffix("()") || suggestion.insertText.hasSuffix("'%%'") {
                let back = suggestion.insertText.hasSuffix("'%%'") ? 2 : 1
                let newLoc = max(0, textView.selectedRange().location - back)
                textView.setSelectedRange(NSRange(location: newLoc, length: 0))
            }

            isDismissed = false
            applyHighlighting()
            recomputeCompletions()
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
    @State private var completionContext: SQLCompletionContext = .empty
    @State private var selectedSuggestionIndex: Int = 0
    @State private var acceptTrigger: SQLSuggestion?

    public var body: some View {
        VStack(spacing: 0) {
            tabBar
            Rectangle().fill(DataXTheme.border).frame(height: 1)

            if let idx = appState.activeSQLTabIndex {
                VSplitView {
                    VStack(spacing: 10) {
                        editorCommandBar(tabIndex: idx)

                        // Rounded Code Editor Card with Live SQL Guide + Autocomplete Strip
                        VStack(spacing: 0) {
                            HStack(spacing: 8) {
                                Image(systemName: "doc.text.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(DataXTheme.emerald)
                                Text("\(appState.sqlTabs[idx].title.lowercased().replacingOccurrences(of: " ", with: "_")).sql")
                                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                                    .foregroundStyle(DataXTheme.textSecondary)

                                if !completionContext.guideTitle.isEmpty {
                                    Text("·")
                                        .foregroundStyle(DataXTheme.textMuted)
                                    Text(completionContext.guideTitle)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(DataXTheme.amber)
                                }

                                Spacer()

                                HStack(spacing: 5) {
                                    KeycapBadge(label: "Tab", accent: false)
                                    Text("Tamamla")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(DataXTheme.textMuted)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(DataXTheme.bgElevated)

                            Rectangle().fill(DataXTheme.border).frame(height: 1)

                            SQLCodeEditor(
                                text: $appState.sqlTabs[idx].sql,
                                tables: appState.tables,
                                completionContext: $completionContext,
                                selectedSuggestionIndex: $selectedSuggestionIndex,
                                acceptTrigger: $acceptTrigger,
                                onRun: {
                                    Task { await appState.runActiveSQL() }
                                }
                            )

                            // Guided Autocomplete Bar (Shows SQL Rule + Tab/Click Suggestions)
                            if !completionContext.suggestions.isEmpty || !completionContext.guideRule.isEmpty {
                                Rectangle().fill(DataXTheme.border).frame(height: 1)
                                intelliSenseBar
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(DataXTheme.border, lineWidth: 1))
                    }
                    .padding(14)
                    .background(DataXTheme.bgDeep)
                    .frame(minHeight: 240, idealHeight: 340)

                    resultPane(tab: appState.sqlTabs[idx])
                        .frame(minHeight: 190)
                }
            }
        }
        .background(DataXTheme.bgDeep)
    }

    private var intelliSenseBar: some View {
        VStack(alignment: .leading, spacing: 7) {
            // Live SQL Grammar Rule & Current Step Hint
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11))
                    .foregroundStyle(DataXTheme.emerald)
                Text(completionContext.currentStepHint)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(DataXTheme.textPrimary)
                Spacer()
                Text(completionContext.guideRule)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(DataXTheme.textMuted)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            // Interactive Suggestion Pills (Tab / Up-Down / Click)
            if !completionContext.suggestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(completionContext.suggestions.prefix(12).enumerated()), id: \.element.id) { idx, sug in
                            let isSelected = idx == selectedSuggestionIndex
                            Button {
                                acceptTrigger = sug
                            } label: {
                                HStack(spacing: 6) {
                                    Text(sug.kind.rawValue)
                                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(isSelected ? DataXTheme.emeraldTextOnFill : badgeColor(for: sug.kind))
                                        .padding(.horizontal, 4.5)
                                        .padding(.vertical, 1.5)
                                        .background(
                                            (isSelected ? Color.black.opacity(0.2) : badgeColor(for: sug.kind).opacity(0.16)),
                                            in: RoundedRectangle(cornerRadius: 3.5)
                                        )

                                    Text(sug.label)
                                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(isSelected ? DataXTheme.emeraldTextOnFill : DataXTheme.textPrimary)

                                    if !sug.detail.isEmpty {
                                        Text(sug.detail)
                                            .font(.system(size: 10))
                                            .foregroundStyle(isSelected ? DataXTheme.emeraldTextOnFill.opacity(0.8) : DataXTheme.textMuted)
                                            .lineLimit(1)
                                    }
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 7)
                                        .fill(isSelected ? DataXTheme.emerald : DataXTheme.bgSurface)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7)
                                        .stroke(isSelected ? DataXTheme.emerald : DataXTheme.border, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(DataXTheme.bgElevated)
    }

    private func badgeColor(for kind: SQLSuggestionKind) -> Color {
        switch kind {
        case .keyword: return DataXTheme.amber
        case .table: return DataXTheme.emerald
        case .column: return Color(red: 0.22, green: 0.74, blue: 0.97)
        case .function: return Color(red: 0.72, green: 0.45, blue: 0.98)
        case .op: return DataXTheme.textSecondary
        case .snippet: return DataXTheme.emerald
        }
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
