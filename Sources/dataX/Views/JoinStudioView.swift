import SwiftUI

public enum VisualJoinKind: String, CaseIterable, Identifiable {
    case inner = "INNER JOIN"
    case left = "LEFT JOIN"
    case right = "RIGHT JOIN"
    case fullOuter = "FULL OUTER JOIN"
    case leftAnti = "LEFT ANTI JOIN"
    case cross = "CROSS JOIN"

    public var id: String { rawValue }

    public var shortLabel: String {
        switch self {
        case .inner: return "INNER"
        case .left: return "LEFT"
        case .right: return "RIGHT"
        case .fullOuter: return "FULL OUTER"
        case .leftAnti: return "LEFT ANTI"
        case .cross: return "CROSS"
        }
    }

    public var explanation: String {
        switch self {
        case .inner: return "Yalnızca iki tabloda eşleşen satırlar"
        case .left: return "Sol tablonun tümü + sağdan eşleşenler"
        case .right: return "Sağ tablonun tümü + soldan eşleşenler"
        case .fullOuter: return "Her iki tablonun tüm satırları"
        case .leftAnti: return "Yalnızca sol tabloda olup sağda olmayanlar"
        case .cross: return "Tüm satırların kartezyen çarpımı"
        }
    }

    public var sqlKeyword: String {
        switch self {
        case .leftAnti: return "LEFT JOIN"
        default: return rawValue
        }
    }
}

public struct JoinChainStep: Identifiable, Hashable {
    public let id = UUID()
    public var kind: VisualJoinKind = .inner
    public var leftTable: String
    public var leftColumn: String
    public var rightTable: String
    public var rightColumn: String
}

public struct JoinStudioView: View {
    @EnvironmentObject var appState: AppState

    @State private var baseTableName: String = ""
    @State private var activeKind: VisualJoinKind = .inner
    @State private var chain: [JoinChainStep] = []
    @State private var selectedColumns: Set<String> = []
    @State private var orderByCol: String = ""
    @State private var orderAsc: Bool = true
    @State private var resultLimit: Int = 200

    @State private var joinResult: QueryResult = .empty
    @State private var statusText: String?
    @State private var errorText: String?

    private var participatingTables: [TableInfo] {
        var names: [String] = []
        if !baseTableName.isEmpty { names.append(baseTableName) }
        for step in chain where !names.contains(step.rightTable) {
            names.append(step.rightTable)
        }
        return names.compactMap { n in appState.tables.first(where: { $0.name == n }) }
    }

    private var allColumns: [String] {
        participatingTables.flatMap { tbl in
            tbl.columns.map { "\(tbl.name).\($0.name)" }
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBar
            Rectangle().fill(DataXTheme.border).frame(height: 1)

            if appState.tables.count < 2 {
                ContentUnavailableView(
                    "JOIN İçin En Az 2 Tablo Gerekli",
                    systemImage: "circle.lefthalf.filled.righthalf.striped.horizontal",
                    description: Text("İlişkili tablolar içeren bir veritabanı açın veya Katalog sekmesinden Chinook / Northwind / Sakila indirin.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(DataXTheme.bgDeep)
            } else {
                VSplitView {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            // 1. Visual Venn Diagram Join Type Selector
                            vennSelectorSection

                            // 2. Base Table + FK Quick Suggestions + Join Chain
                            joinChainSection

                            // 3. Column Picker + Order/Limit
                            columnsAndOptionsSection

                            // 4. Live SQL Preview
                            sqlPreviewSection
                        }
                        .padding(16)
                    }
                    .background(DataXTheme.bgDeep)
                    .frame(minHeight: 280, idealHeight: 420)

                    // 5. Results Grid
                    resultsSection
                        .frame(minHeight: 190)
                }
                .onAppear {
                    initializeIfNeeded()
                }
                .onChange(of: appState.tables.map(\.name)) { _, _ in
                    initializeIfNeeded(force: true)
                }
            }
        }
        .background(DataXTheme.bgDeep)
    }

    // MARK: - Header Bar
    private var headerBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "circle.lefthalf.filled.righthalf.striped.horizontal")
                    .foregroundStyle(DataXTheme.emerald)
                Text("JOIN Stüdyosu")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(DataXTheme.textPrimary)
                EmeraldStatusPill(text: "\(participatingTables.count) tablo bağlı")
            }

            Spacer()

            Button {
                chain = []
                selectedColumns = []
                orderByCol = ""
                joinResult = .empty
                statusText = nil
                errorText = nil
            } label: {
                Label("Temizle", systemImage: "arrow.counterclockwise")
            }
            .buttonStyle(ObsidianGhostButtonStyle())

            Button {
                let sql = generatedSQL()
                appState.addSQLTab(initialSQL: sql, title: "JOIN \(baseTableName)")
                appState.activeMode = .sql
            } label: {
                Label("Editörde Aç", systemImage: "terminal")
            }
            .buttonStyle(ObsidianGhostButtonStyle())

            Button {
                Task { await runJoinQuery() }
            } label: {
                Label("JOIN Çalıştır", systemImage: "play.fill")
            }
            .buttonStyle(EmeraldPrimaryButtonStyle())
            .disabled(baseTableName.isEmpty)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(DataXTheme.bgSurface)
    }

    // MARK: - 1. Visual Venn Diagram Cards
    private var vennSelectorSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("1. JOIN TÜRÜ SEÇİN (VENN DİYAGRAMI)")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(DataXTheme.emerald)
                Spacer()
                Text(activeKind.explanation)
                    .font(.system(size: 11))
                    .foregroundStyle(DataXTheme.textSecondary)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                ForEach(VisualJoinKind.allCases) { kind in
                    let isSelected = activeKind == kind
                    Button {
                        activeKind = kind
                        // Also apply to last step if user is tweaking a single join
                        if chain.count == 1 {
                            chain[0].kind = kind
                        }
                    } label: {
                        VStack(spacing: 6) {
                            VennIcon(kind: kind, isSelected: isSelected)
                                .frame(width: 68, height: 38)

                            Text(kind.shortLabel)
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(isSelected ? DataXTheme.emerald : DataXTheme.textPrimary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(isSelected ? DataXTheme.emeraldSoft : DataXTheme.bgElevated, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(isSelected ? DataXTheme.emerald : DataXTheme.border, lineWidth: isSelected ? 1.5 : 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .obsidianCard(cornerRadius: 12)
    }

    // MARK: - 2. Base Table & Multi-Table Join Chain
    private var joinChainSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text("2. ANA TABLO & JOIN ZİNCİRİ")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(DataXTheme.emerald)

                Spacer()

                Button {
                    addManualJoinStep()
                } label: {
                    Label("JOIN Adımı Ekle", systemImage: "plus")
                }
                .buttonStyle(ObsidianGhostButtonStyle(isActive: true))
            }

            // Base Table Row
            HStack(spacing: 10) {
                Text("FROM")
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(DataXTheme.amber)
                    .frame(width: 52, alignment: .leading)

                Picker("", selection: $baseTableName) {
                    ForEach(appState.tables) { t in
                        Text("\(t.name) (\(t.rowCount) satır)").tag(t.name)
                    }
                }
                .labelsHidden()
                .frame(width: 240)
                .onChange(of: baseTableName) { _, _ in
                    chain = []
                    selectedColumns = []
                    autoAddFirstFKJoinIfAvailable()
                }

                Spacer()
            }

            // One-Click FK Auto-Suggestions
            let suggestions = fkSuggestions()
            if !suggestions.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Tek Tıkla İlişkili Tablo Bağla (Otomatik Foreign Key):")
                        .font(.system(size: 10.5))
                        .foregroundStyle(DataXTheme.textMuted)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            ForEach(suggestions, id: \.rightTable) { sug in
                                Button {
                                    var step = sug
                                    step.kind = activeKind
                                    chain.append(step)
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: "link.badge.plus")
                                            .font(.system(size: 10.5))
                                        Text("\(sug.rightTable)")
                                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                        Text("(\(sug.leftTable).\(sug.leftColumn) = \(sug.rightColumn))")
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(DataXTheme.textSecondary)
                                    }
                                    .foregroundStyle(DataXTheme.emerald)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(DataXTheme.emeraldSoft, in: Capsule())
                                    .overlay(Capsule().stroke(DataXTheme.emerald.opacity(0.35), lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            // Active Join Chain Steps
            if chain.isEmpty {
                Text("Yukarıdan ilişkili bir tablo seçin veya 'JOIN Adımı Ekle' butonuna tıklayın.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(DataXTheme.textMuted)
                    .padding(.vertical, 4)
            } else {
                VStack(spacing: 8) {
                    ForEach(Array(chain.enumerated()), id: \.element.id) { idx, _ in
                        joinStepRow(index: idx)
                    }
                }
            }
        }
        .padding(14)
        .obsidianCard(cornerRadius: 12)
    }

    @ViewBuilder
    private func joinStepRow(index: Int) -> some View {
        let step = chain[index]
        let leftPoolTables = availableLeftTables(beforeIndex: index)
        let leftCols = appState.tables.first(where: { $0.name == step.leftTable })?.columns ?? []
        let rightCols = appState.tables.first(where: { $0.name == step.rightTable })?.columns ?? []

        HStack(spacing: 8) {
            Picker("", selection: $chain[index].kind) {
                ForEach(VisualJoinKind.allCases) { k in
                    Text(k.rawValue).tag(k)
                }
            }
            .labelsHidden()
            .frame(width: 138)

            Picker("", selection: $chain[index].rightTable) {
                ForEach(appState.tables) { t in
                    Text(t.name).tag(t.name)
                }
            }
            .labelsHidden()
            .frame(width: 130)
            .onChange(of: chain[index].rightTable) { _, newTable in
                if let t = appState.tables.first(where: { $0.name == newTable }) {
                    chain[index].rightColumn = t.primaryKeyColumns.first?.name ?? t.columns.first?.name ?? "id"
                }
            }

            if step.kind != .cross {
                Text("ON")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(DataXTheme.amber)

                Picker("", selection: $chain[index].leftTable) {
                    ForEach(leftPoolTables, id: \.self) { tName in
                        Text(tName).tag(tName)
                    }
                }
                .labelsHidden()
                .frame(width: 115)

                Text(".")
                    .foregroundStyle(DataXTheme.textMuted)

                Picker("", selection: $chain[index].leftColumn) {
                    ForEach(leftCols) { c in Text(c.name).tag(c.name) }
                }
                .labelsHidden()
                .frame(width: 125)

                Text("=")
                    .font(.headline)
                    .foregroundStyle(DataXTheme.emerald)

                Picker("", selection: $chain[index].rightColumn) {
                    ForEach(rightCols) { c in Text(c.name).tag(c.name) }
                }
                .labelsHidden()
                .frame(width: 125)
            }

            Spacer()

            Button {
                let id = chain[index].id
                chain.removeAll { $0.id == id }
            } label: {
                Image(systemName: "trash")
                    .foregroundStyle(DataXTheme.danger)
            }
            .buttonStyle(.plain)
        }
        .padding(9)
        .background(DataXTheme.bgElevated, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(DataXTheme.border, lineWidth: 1))
    }

    // MARK: - 3. Columns & Order/Limit
    private var columnsAndOptionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("3. GÖSTERİLECEK SÜTUNLAR & SIRALAMA")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(DataXTheme.emerald)
                Text(selectedColumns.isEmpty ? "(Tümü *)" : "(\(selectedColumns.count) seçili)")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(DataXTheme.textMuted)
                Spacer()
                Button("Tümü (*)") { selectedColumns = [] }
                    .buttonStyle(ObsidianGhostButtonStyle())
            }

            ForEach(participatingTables) { tbl in
                VStack(alignment: .leading, spacing: 5) {
                    Text(tbl.name)
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(DataXTheme.amber)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(tbl.columns) { col in
                                let key = "\(tbl.name).\(col.name)"
                                let active = selectedColumns.contains(key)
                                Button {
                                    if active { selectedColumns.remove(key) }
                                    else { selectedColumns.insert(key) }
                                } label: {
                                    Text(col.name)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(active ? DataXTheme.emeraldTextOnFill : DataXTheme.textSecondary)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(active ? DataXTheme.emerald : DataXTheme.bgElevated, in: Capsule())
                                        .overlay(Capsule().stroke(active ? DataXTheme.emerald : DataXTheme.border, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            Rectangle().fill(DataXTheme.border).frame(height: 1)

            HStack(spacing: 16) {
                HStack(spacing: 6) {
                    Text("ORDER BY:")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(DataXTheme.amber)
                    Picker("", selection: $orderByCol) {
                        Text("Yok").tag("")
                        ForEach(allColumns, id: \.self) { col in
                            Text(col).tag(col)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 200)

                    Picker("", selection: $orderAsc) {
                        Text("ASC").tag(true)
                        Text("DESC").tag(false)
                    }
                    .labelsHidden()
                    .frame(width: 82)
                }

                HStack(spacing: 6) {
                    Text("LIMIT:")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(DataXTheme.amber)
                    TextField("200", value: $resultLimit, format: .number)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 80)
                }
            }
        }
        .padding(14)
        .obsidianCard(cornerRadius: 12)
    }

    // MARK: - 4. Live SQL Preview
    private var sqlPreviewSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("OLUŞTURULAN JOIN SQL")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(DataXTheme.textMuted)
                Spacer()
                Text("Canlı Önizleme")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(DataXTheme.emerald)
            }
            Text(generatedSQL())
                .font(.system(size: 12.5, design: .monospaced))
                .foregroundStyle(DataXTheme.emerald)
                .textSelection(.enabled)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .obsidianCard(cornerRadius: 10, highlighted: true)
        }
    }

    // MARK: - 5. Results Grid
    private var resultsSection: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("JOIN Sonuçları")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(DataXTheme.textSecondary)

                if let statusText {
                    EmeraldStatusPill(text: statusText)
                }
                if let errorText {
                    EmeraldStatusPill(text: errorText, isError: true)
                }

                Spacer()

                if !joinResult.columns.isEmpty {
                    Text("\(joinResult.rows.count) satır · \(String(format: "%.2f", joinResult.executionTimeMs)) ms")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(DataXTheme.emerald)

                    Menu {
                        Button("CSV Olarak Kaydet...") {
                            appState.exportResult(joinResult, format: "csv", defaultName: "\(baseTableName)_join")
                        }
                        Button("JSON Olarak Kaydet...") {
                            appState.exportResult(joinResult, format: "json", defaultName: "\(baseTableName)_join")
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
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(DataXTheme.bgSurface)

            Rectangle().fill(DataXTheme.border).frame(height: 1)

            if joinResult.columns.isEmpty {
                ContentUnavailableView(
                    "JOIN Çalıştırmaya Hazır",
                    systemImage: "circle.lefthalf.filled.righthalf.striped.horizontal",
                    description: Text("Tablolarınızı bağlayıp sağ üstten 'JOIN Çalıştır' butonuna basın.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(DataXTheme.bgDeep)
            } else {
                DataGridView(columns: joinResult.columns, rows: joinResult.rows)
            }
        }
    }

    // MARK: - Helpers & SQL Generation
    private func availableLeftTables(beforeIndex index: Int) -> [String] {
        var list = [baseTableName]
        for i in 0..<index where i < chain.count {
            let rt = chain[i].rightTable
            if !list.contains(rt) { list.append(rt) }
        }
        return list
    }

    private func fkSuggestions() -> [JoinChainStep] {
        let alreadyIn = Set(participatingTables.map(\.name))
        var results: [JoinChainStep] = []

        for tbl in participatingTables {
            // Outgoing FKs
            for fk in tbl.foreignKeys where !alreadyIn.contains(fk.toTable) {
                if !results.contains(where: { $0.rightTable == fk.toTable }) {
                    results.append(JoinChainStep(
                        kind: activeKind,
                        leftTable: tbl.name,
                        leftColumn: fk.fromColumn,
                        rightTable: fk.toTable,
                        rightColumn: fk.toColumn
                    ))
                }
            }
            // Incoming FKs
            for other in appState.tables where !alreadyIn.contains(other.name) {
                for fk in other.foreignKeys where fk.toTable == tbl.name {
                    if !results.contains(where: { $0.rightTable == other.name }) {
                        results.append(JoinChainStep(
                            kind: activeKind,
                            leftTable: tbl.name,
                            leftColumn: fk.toColumn,
                            rightTable: other.name,
                            rightColumn: fk.fromColumn
                        ))
                    }
                }
            }
        }
        return results
    }

    private func addManualJoinStep() {
        let already = Set(participatingTables.map(\.name))
        let nextTable = appState.tables.first(where: { !already.contains($0.name) }) ?? appState.tables.first
        guard let target = nextTable else { return }
        let leftTbl = participatingTables.last ?? appState.tables.first
        chain.append(JoinChainStep(
            kind: activeKind,
            leftTable: leftTbl?.name ?? baseTableName,
            leftColumn: leftTbl?.columns.first?.name ?? "id",
            rightTable: target.name,
            rightColumn: target.primaryKeyColumns.first?.name ?? target.columns.first?.name ?? "id"
        ))
    }

    private func initializeIfNeeded(force: Bool = false) {
        if !force && !baseTableName.isEmpty && appState.tables.contains(where: { $0.name == baseTableName }) {
            return
        }
        // Prefer selected table, or a table with outgoing foreign keys so JOIN works immediately!
        if let sel = appState.selectedTableName, appState.tables.contains(where: { $0.name == sel }) {
            baseTableName = sel
        } else if let withFK = appState.tables.first(where: { !$0.foreignKeys.isEmpty }) {
            baseTableName = withFK.name
        } else {
            baseTableName = appState.tables.first?.name ?? ""
        }
        chain = []
        selectedColumns = []
        autoAddFirstFKJoinIfAvailable()
    }

    private func autoAddFirstFKJoinIfAvailable() {
        if let firstSug = fkSuggestions().first {
            chain = [firstSug]
        }
    }

    private func quoteRef(_ ref: String) -> String {
        ref.split(separator: ".").map { SQLiteEngine.quoteIdent(String($0)) }.joined(separator: ".")
    }

    private func generatedSQL() -> String {
        guard !baseTableName.isEmpty else { return "-- Ana tablo seçin" }
        let colsClause: String
        if selectedColumns.isEmpty {
            colsClause = "*"
        } else {
            let ordered = allColumns.filter { selectedColumns.contains($0) }
            colsClause = ordered.map { quoteRef($0) }.joined(separator: ", ")
        }

        var lines = [
            "SELECT \(colsClause)",
            "FROM \(SQLiteEngine.quoteIdent(baseTableName))"
        ]

        var antiWhereConditions: [String] = []
        for step in chain {
            let rTbl = SQLiteEngine.quoteIdent(step.rightTable)
            if step.kind == .cross {
                lines.append("CROSS JOIN \(rTbl)")
            } else {
                let lRef = "\(SQLiteEngine.quoteIdent(step.leftTable)).\(SQLiteEngine.quoteIdent(step.leftColumn))"
                let rRef = "\(rTbl).\(SQLiteEngine.quoteIdent(step.rightColumn))"
                lines.append("\(step.kind.sqlKeyword) \(rTbl) ON \(lRef) = \(rRef)")
                if step.kind == .leftAnti {
                    antiWhereConditions.append("\(rRef) IS NULL")
                }
            }
        }

        if !antiWhereConditions.isEmpty {
            lines.append("WHERE " + antiWhereConditions.joined(separator: " AND "))
        }

        if !orderByCol.isEmpty {
            lines.append("ORDER BY \(quoteRef(orderByCol)) \(orderAsc ? "ASC" : "DESC")")
        }

        lines.append("LIMIT \(max(1, resultLimit));")
        return lines.joined(separator: "\n")
    }

    private func runJoinQuery() async {
        errorText = nil
        statusText = nil
        let sql = generatedSQL()
        do {
            let res = try await appState.engine.executeScript(sql)
            joinResult = res
            statusText = "\(res.rows.count) eşleşen satır"
        } catch {
            errorText = error.localizedDescription
        }
    }
}

/// Crisp mini Venn diagram rendered via SwiftUI Canvas for each SQL JOIN type.
private struct VennIcon: View {
    let kind: VisualJoinKind
    let isSelected: Bool

    var body: some View {
        Canvas { context, size in
            let r: CGFloat = min(size.height * 0.42, 16)
            let cy = size.height / 2
            let leftCenter = CGPoint(x: size.width * 0.37, y: cy)
            let rightCenter = CGPoint(x: size.width * 0.63, y: cy)

            let leftRect = CGRect(x: leftCenter.x - r, y: leftCenter.y - r, width: r * 2, height: r * 2)
            let rightRect = CGRect(x: rightCenter.x - r, y: rightCenter.y - r, width: r * 2, height: r * 2)
            let leftCircle = Path(ellipseIn: leftRect)
            let rightCircle = Path(ellipseIn: rightRect)

            let fillCol = (isSelected ? DataXTheme.emerald : DataXTheme.emerald.opacity(0.55))
            let mutedFill = DataXTheme.bgSurface

            // Base circles
            context.fill(leftCircle, with: .color(mutedFill))
            context.fill(rightCircle, with: .color(mutedFill))

            switch kind {
            case .inner:
                context.drawLayer { layer in
                    layer.clip(to: leftCircle)
                    layer.fill(rightCircle, with: .color(fillCol))
                }
            case .left:
                context.fill(leftCircle, with: .color(fillCol.opacity(0.85)))
            case .right:
                context.fill(rightCircle, with: .color(fillCol.opacity(0.85)))
            case .fullOuter, .cross:
                context.fill(leftCircle, with: .color(fillCol.opacity(0.82)))
                context.fill(rightCircle, with: .color(fillCol.opacity(0.82)))
            case .leftAnti:
                context.fill(leftCircle, with: .color(fillCol.opacity(0.9)))
                context.fill(rightCircle, with: .color(mutedFill))
            }

            // Crisp outlines
            let strokeColor = isSelected ? DataXTheme.emerald : DataXTheme.textMuted
            context.stroke(leftCircle, with: .color(strokeColor), lineWidth: 1.4)
            context.stroke(rightCircle, with: .color(strokeColor), lineWidth: 1.4)
        }
    }
}
