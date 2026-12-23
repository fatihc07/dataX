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

    // Advanced SQL Clauses in JOIN Studio
    @State private var aggregates: [AggregateExpression] = []
    @State private var whereFilters: [CRUDFilter] = []
    @State private var groupByColumns: [String] = []
    @State private var groupByPickerSelection: String = ""
    @State private var havingConditions: [HavingCondition] = []
    @State private var orderByRules: [OrderByRule] = []
    @State private var resultLimit: Int = 200
    @State private var resultOffset: Int = 0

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

    private var allColumnsWithTypes: [(key: String, type: String)] {
        participatingTables.flatMap { tbl in
            tbl.columns.map { (key: "\(tbl.name).\($0.name)", type: $0.type) }
        }
    }

    private var allColumns: [String] {
        allColumnsWithTypes.map(\.key)
    }

    private var defaultNumericColumn: String {
        if let num = allColumnsWithTypes.first(where: {
            let t = $0.type.uppercased()
            return (t.contains("REAL") || t.contains("FLOAT") || t.contains("DOUBLE") || t.contains("INT") || t.contains("NUM"))
                && !$0.key.hasSuffix(".id")
        }) {
            return num.key
        }
        return allColumns.first ?? ""
    }

    private var orderByOptions: [String] {
        var opts = allColumns
        for agg in aggregates {
            let alias = agg.alias.trimmingCharacters(in: .whitespaces)
            if !alias.isEmpty {
                opts.append(alias)
            } else {
                opts.append(agg.function.sqlExpression(column: quoteRef(agg.column)))
            }
        }
        return opts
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
                            vennSelectorSection
                            joinChainSection
                            columnsAndAggregatesSection
                            sqlPreviewSection
                        }
                        .padding(16)
                    }
                    .background(DataXTheme.bgDeep)
                    .frame(minHeight: 280, idealHeight: 440)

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
                aggregates = []
                whereFilters = []
                groupByColumns = []
                havingConditions = []
                orderByRules = []
                resultLimit = 200
                resultOffset = 0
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

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), spacing: 10)], spacing: 10) {
                ForEach(VisualJoinKind.allCases) { kind in
                    let isSelected = activeKind == kind
                    Button {
                        activeKind = kind
                        if chain.count == 1 {
                            chain[0].kind = kind
                        }
                    } label: {
                        VStack(spacing: 6) {
                            VennIcon(kind: kind, isSelected: isSelected)
                                .frame(width: 68, height: 36)

                            Text(kind.shortLabel)
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(isSelected ? DataXTheme.emerald : DataXTheme.textPrimary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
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

    // MARK: - 2. Base Table & Multi-Table Join Chain + Inline Clauses Dropdown
    private var joinChainSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text("2. ANA TABLO, JOIN ZİNCİRİ & KOŞULLAR")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(DataXTheme.emerald)

                Spacer()

                // Dedicated Dropdown for WHERE / GROUP BY / HAVING / ORDER BY / Aggregates right next to JOIN!
                Menu {
                    Button {
                        whereFilters.append(CRUDFilter(column: allColumns.first ?? ""))
                    } label: {
                        Label("WHERE Koşulu Ekle", systemImage: "line.3.horizontal.decrease.circle")
                    }

                    Button {
                        if let col = allColumns.first(where: { !groupByColumns.contains($0) }) ?? allColumns.first {
                            if !groupByColumns.contains(col) { groupByColumns.append(col) }
                        }
                    } label: {
                        Label("GROUP BY Ekle", systemImage: "square.stack.3d.up")
                    }

                    Button {
                        havingConditions.append(
                            HavingCondition(function: .countAll, column: defaultNumericColumn, op: .greaterThan, value: "1")
                        )
                    } label: {
                        Label("HAVING Koşulu Ekle", systemImage: "slider.horizontal.below.rectangle")
                    }

                    Button {
                        orderByRules.append(OrderByRule(target: orderByOptions.first ?? "", ascending: false))
                    } label: {
                        Label("ORDER BY Ekle", systemImage: "arrow.up.arrow.down")
                    }

                    Divider()

                    Button {
                        aggregates.append(AggregateExpression(function: .countAll, column: "", alias: "toplam_kayit"))
                    } label: {
                        Label("COUNT(*) Ekle", systemImage: "number")
                    }
                    Button {
                        let col = defaultNumericColumn
                        let shortCol = col.split(separator: ".").last.map(String.init) ?? "deger"
                        aggregates.append(AggregateExpression(function: .sum, column: col, alias: "sum_\(shortCol)"))
                    } label: {
                        Label("SUM(...) Ekle", systemImage: "sum")
                    }
                    Button {
                        let col = defaultNumericColumn
                        let shortCol = col.split(separator: ".").last.map(String.init) ?? "deger"
                        aggregates.append(AggregateExpression(function: .avg, column: col, alias: "avg_\(shortCol)"))
                    } label: {
                        Label("AVG(...) Ekle", systemImage: "chart.bar")
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "plus.circle.fill")
                        Text("Koşul Ekle (WHERE · GROUP · HAVING · ORDER)")
                        Image(systemName: "chevron.down").font(.system(size: 9))
                    }
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(DataXTheme.emerald)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5.5)
                    .background(DataXTheme.emeraldSoft, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(DataXTheme.emerald.opacity(0.4), lineWidth: 1))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                Button {
                    addManualJoinStep()
                } label: {
                    Label("JOIN Adımı Ekle", systemImage: "plus")
                }
                .buttonStyle(ObsidianGhostButtonStyle(isActive: true))
            }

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
                    aggregates = []
                    whereFilters = []
                    groupByColumns = []
                    havingConditions = []
                    orderByRules = []
                    autoAddFirstFKJoinIfAvailable()
                }

                Spacer()
            }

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

            // Inline WHERE, GROUP BY, HAVING, ORDER BY right under the JOIN chain!
            inlineClausesInsideJoinCard
        }
        .padding(14)
        .obsidianCard(cornerRadius: 12)
    }

    @ViewBuilder
    private var inlineClausesInsideJoinCard: some View {
        // Active WHERE rows
        if !whereFilters.isEmpty {
            Rectangle().fill(DataXTheme.border).frame(height: 1)
            VStack(alignment: .leading, spacing: 6) {
                Text("WHERE")
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(DataXTheme.amber)
                ForEach(Array(whereFilters.enumerated()), id: \.element.id) { idx, _ in
                    HStack(spacing: 8) {
                        if idx > 0 {
                            Picker("", selection: $whereFilters[idx].combinator) {
                                ForEach(LogicalCombinator.allCases) { c in Text(c.rawValue).tag(c) }
                            }
                            .labelsHidden()
                            .frame(width: 66)
                        }
                        Picker("", selection: $whereFilters[idx].column) {
                            ForEach(allColumns, id: \.self) { col in Text(col).tag(col) }
                        }
                        .labelsHidden()
                        .frame(width: 185)

                        Picker("", selection: $whereFilters[idx].op) {
                            ForEach(FilterOperator.allCases) { op in Text(op.rawValue).tag(op) }
                        }
                        .labelsHidden()
                        .frame(width: 115)

                        if whereFilters[idx].op.needsValue {
                            TextField(whereFilters[idx].op.needsSecondValue ? "Başlangıç..." : "Değer...", text: $whereFilters[idx].value)
                                .textFieldStyle(.roundedBorder)
                            if whereFilters[idx].op.needsSecondValue {
                                Text("AND").font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(DataXTheme.amber)
                                TextField("Bitiş...", text: $whereFilters[idx].secondValue)
                                    .textFieldStyle(.roundedBorder)
                            }
                        } else {
                            Spacer()
                        }

                        Button {
                            let id = whereFilters[idx].id
                            whereFilters.removeAll { $0.id == id }
                        } label: {
                            Image(systemName: "trash").foregroundStyle(DataXTheme.danger)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }

        // Active GROUP BY row (with dropdown to add more)
        if !groupByColumns.isEmpty {
            Rectangle().fill(DataXTheme.border).frame(height: 1)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text("GROUP BY")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(DataXTheme.amber)

                    Picker("", selection: $groupByPickerSelection) {
                        Text("+ Sütun ekle...").tag("")
                        ForEach(allColumns, id: \.self) { col in Text(col).tag(col) }
                    }
                    .labelsHidden()
                    .frame(width: 190)
                    .onChange(of: groupByPickerSelection) { _, newCol in
                        if !newCol.isEmpty && !groupByColumns.contains(newCol) {
                            groupByColumns.append(newCol)
                        }
                        groupByPickerSelection = ""
                    }

                    Spacer()
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(groupByColumns, id: \.self) { col in
                            HStack(spacing: 5) {
                                Text(col).font(.system(size: 11, weight: .semibold, design: .monospaced))
                                Button { groupByColumns.removeAll { $0 == col } } label: {
                                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                                }
                                .buttonStyle(.plain)
                            }
                            .foregroundStyle(DataXTheme.emeraldTextOnFill)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4.5)
                            .background(DataXTheme.emerald, in: Capsule())
                        }
                    }
                }
            }
        }

        // Active HAVING rows
        if !havingConditions.isEmpty {
            Rectangle().fill(DataXTheme.border).frame(height: 1)
            VStack(alignment: .leading, spacing: 6) {
                Text("HAVING")
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(DataXTheme.amber)
                ForEach(Array(havingConditions.enumerated()), id: \.element.id) { idx, _ in
                    HStack(spacing: 8) {
                        if idx > 0 {
                            Picker("", selection: $havingConditions[idx].combinator) {
                                ForEach(LogicalCombinator.allCases) { c in Text(c.rawValue).tag(c) }
                            }
                            .labelsHidden()
                            .frame(width: 66)
                        }
                        Picker("", selection: $havingConditions[idx].function) {
                            ForEach(AggregateFunction.allCases) { fn in Text(fn.rawValue).tag(fn) }
                        }
                        .labelsHidden()
                        .frame(width: 145)

                        if havingConditions[idx].function.needsColumn {
                            Picker("", selection: $havingConditions[idx].column) {
                                ForEach(allColumns, id: \.self) { col in Text(col).tag(col) }
                            }
                            .labelsHidden()
                            .frame(width: 185)
                        }

                        Picker("", selection: $havingConditions[idx].op) {
                            ForEach([FilterOperator.greaterThan, .greaterOrEqual, .lessThan, .lessOrEqual, .equals, .notEquals], id: \.self) { op in
                                Text(op.rawValue).tag(op)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 72)

                        TextField("Eşik değer (örn. 1000)", text: $havingConditions[idx].value)
                            .textFieldStyle(.roundedBorder)

                        Button {
                            let id = havingConditions[idx].id
                            havingConditions.removeAll { $0.id == id }
                        } label: {
                            Image(systemName: "trash").foregroundStyle(DataXTheme.danger)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }

        // Active ORDER BY rows
        if !orderByRules.isEmpty {
            Rectangle().fill(DataXTheme.border).frame(height: 1)
            VStack(alignment: .leading, spacing: 6) {
                Text("ORDER BY")
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(DataXTheme.amber)
                let sortOpts = orderByOptions
                ForEach($orderByRules) { $rule in
                    HStack(spacing: 8) {
                        Picker("", selection: $rule.target) {
                            ForEach(sortOpts, id: \.self) { opt in Text(opt).tag(opt) }
                        }
                        .labelsHidden()
                        .frame(width: 220)

                        Picker("", selection: $rule.ascending) {
                            Text("Artan (ASC)").tag(true)
                            Text("Azalan (DESC)").tag(false)
                        }
                        .labelsHidden()
                        .frame(width: 130)

                        Spacer()

                        Button {
                            orderByRules.removeAll { $0.id == rule.id }
                        } label: {
                            Image(systemName: "trash").foregroundStyle(DataXTheme.danger)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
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

    // MARK: - 3. Columns & Aggregates (SUM, AVG, MIN, MAX, COUNT)
    private var columnsAndAggregatesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("3. SÜTUNLAR & AGREGASYONLAR (SUM · AVG · MIN · MAX · COUNT)")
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

            // Quick Aggregate Pills + Dropdown Rows
            HStack(spacing: 6) {
                Text("Agregasyon Ekle:")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DataXTheme.textSecondary)

                ForEach([AggregateFunction.countAll, .sum, .avg, .min, .max], id: \.self) { fn in
                    Button("+ \(fn.rawValue)") {
                        let col = fn.needsColumn ? defaultNumericColumn : ""
                        let shortCol = col.split(separator: ".").last.map(String.init) ?? "deger"
                        let alias = fn == .countAll ? "toplam_kayit" : "\(fn.rawValue.lowercased())_\(shortCol)"
                        aggregates.append(AggregateExpression(function: fn, column: col, alias: alias))
                    }
                    .buttonStyle(ObsidianGhostButtonStyle())
                }
                Spacer()
            }

            ForEach($aggregates) { $agg in
                HStack(spacing: 8) {
                    Picker("", selection: $agg.function) {
                        ForEach(AggregateFunction.allCases) { fn in Text(fn.rawValue).tag(fn) }
                    }
                    .labelsHidden()
                    .frame(width: 145)

                    if agg.function.needsColumn {
                        Picker("", selection: $agg.column) {
                            ForEach(allColumns, id: \.self) { col in Text(col).tag(col) }
                        }
                        .labelsHidden()
                        .frame(width: 195)
                    }

                    Text("AS")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(DataXTheme.amber)

                    TextField("takma_ad", text: $agg.alias)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 165)

                    Spacer()

                    Button {
                        aggregates.removeAll { $0.id == agg.id }
                    } label: {
                        Image(systemName: "trash").foregroundStyle(DataXTheme.danger)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .obsidianCard(cornerRadius: 12)
    }

    // MARK: - 4. WHERE, GROUP BY, HAVING, ORDER BY Dropdowns + LIMIT/OFFSET
    private var whereGroupHavingOrderSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("4. WHERE · GROUP BY · HAVING · ORDER BY")
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(DataXTheme.emerald)

            // WHERE
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("WHERE (Satır Filtresi)")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(DataXTheme.amber)
                    Spacer()
                    Button {
                        whereFilters.append(CRUDFilter(column: allColumns.first ?? ""))
                    } label: {
                        Label("WHERE Ekle", systemImage: "plus")
                    }
                    .buttonStyle(ObsidianGhostButtonStyle(isActive: !whereFilters.isEmpty))
                }

                ForEach(Array(whereFilters.enumerated()), id: \.element.id) { idx, _ in
                    HStack(spacing: 8) {
                        if idx > 0 {
                            Picker("", selection: $whereFilters[idx].combinator) {
                                ForEach(LogicalCombinator.allCases) { c in Text(c.rawValue).tag(c) }
                            }
                            .labelsHidden()
                            .frame(width: 66)
                        }

                        Picker("", selection: $whereFilters[idx].column) {
                            ForEach(allColumns, id: \.self) { col in Text(col).tag(col) }
                        }
                        .labelsHidden()
                        .frame(width: 185)

                        Picker("", selection: $whereFilters[idx].op) {
                            ForEach(FilterOperator.allCases) { op in Text(op.rawValue).tag(op) }
                        }
                        .labelsHidden()
                        .frame(width: 115)

                        if whereFilters[idx].op.needsValue {
                            TextField(
                                whereFilters[idx].op.needsSecondValue ? "Başlangıç..." : "Değer...",
                                text: $whereFilters[idx].value
                            )
                            .textFieldStyle(.roundedBorder)

                            if whereFilters[idx].op.needsSecondValue {
                                Text("AND").font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(DataXTheme.amber)
                                TextField("Bitiş...", text: $whereFilters[idx].secondValue)
                                    .textFieldStyle(.roundedBorder)
                            }
                        } else {
                            Spacer()
                        }

                        Button {
                            let id = whereFilters[idx].id
                            whereFilters.removeAll { $0.id == id }
                        } label: {
                            Image(systemName: "trash").foregroundStyle(DataXTheme.danger)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Rectangle().fill(DataXTheme.border).frame(height: 1)

            // GROUP BY (Dropdown + Chips)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text("GROUP BY (Gruplama)")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(DataXTheme.amber)

                    Spacer()

                    Picker("", selection: $groupByPickerSelection) {
                        Text("Sütun seçin...").tag("")
                        ForEach(allColumns, id: \.self) { col in
                            Text(col).tag(col)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 210)

                    Button {
                        let target = groupByPickerSelection.isEmpty ? (allColumns.first ?? "") : groupByPickerSelection
                        if !target.isEmpty && !groupByColumns.contains(target) {
                            groupByColumns.append(target)
                        }
                        groupByPickerSelection = ""
                    } label: {
                        Label("GROUP BY Ekle", systemImage: "plus")
                    }
                    .buttonStyle(ObsidianGhostButtonStyle(isActive: !groupByColumns.isEmpty))
                }

                if !groupByColumns.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(groupByColumns, id: \.self) { col in
                                HStack(spacing: 5) {
                                    Text(col)
                                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    Button {
                                        groupByColumns.removeAll { $0 == col }
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 9, weight: .bold))
                                    }
                                    .buttonStyle(.plain)
                                }
                                .foregroundStyle(DataXTheme.emeraldTextOnFill)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(DataXTheme.emerald, in: Capsule())
                            }
                        }
                    }
                }
            }

            Rectangle().fill(DataXTheme.border).frame(height: 1)

            // HAVING (Dropdowns)
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("HAVING (Grup Koşulu)")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(DataXTheme.amber)
                    Spacer()
                    Button {
                        havingConditions.append(
                            HavingCondition(function: .countAll, column: defaultNumericColumn, op: .greaterThan, value: "1")
                        )
                    } label: {
                        Label("HAVING Ekle", systemImage: "plus")
                    }
                    .buttonStyle(ObsidianGhostButtonStyle(isActive: !havingConditions.isEmpty))
                }

                ForEach(Array(havingConditions.enumerated()), id: \.element.id) { idx, _ in
                    HStack(spacing: 8) {
                        if idx > 0 {
                            Picker("", selection: $havingConditions[idx].combinator) {
                                ForEach(LogicalCombinator.allCases) { c in Text(c.rawValue).tag(c) }
                            }
                            .labelsHidden()
                            .frame(width: 66)
                        }

                        Picker("", selection: $havingConditions[idx].function) {
                            ForEach(AggregateFunction.allCases) { fn in Text(fn.rawValue).tag(fn) }
                        }
                        .labelsHidden()
                        .frame(width: 145)

                        if havingConditions[idx].function.needsColumn {
                            Picker("", selection: $havingConditions[idx].column) {
                                ForEach(allColumns, id: \.self) { col in Text(col).tag(col) }
                            }
                            .labelsHidden()
                            .frame(width: 185)
                        }

                        Picker("", selection: $havingConditions[idx].op) {
                            ForEach([FilterOperator.greaterThan, .greaterOrEqual, .lessThan, .lessOrEqual, .equals, .notEquals], id: \.self) { op in
                                Text(op.rawValue).tag(op)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 72)

                        TextField("Eşik değer (örn. 1000)", text: $havingConditions[idx].value)
                            .textFieldStyle(.roundedBorder)

                        Button {
                            let id = havingConditions[idx].id
                            havingConditions.removeAll { $0.id == id }
                        } label: {
                            Image(systemName: "trash").foregroundStyle(DataXTheme.danger)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Rectangle().fill(DataXTheme.border).frame(height: 1)

            // ORDER BY (Multi-rule Dropdowns) + LIMIT / OFFSET
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("ORDER BY (Sıralama) & LIMIT / OFFSET")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(DataXTheme.amber)
                    Spacer()
                    Button {
                        orderByRules.append(OrderByRule(target: orderByOptions.first ?? "", ascending: false))
                    } label: {
                        Label("ORDER BY Ekle", systemImage: "arrow.up.arrow.down")
                    }
                    .buttonStyle(ObsidianGhostButtonStyle(isActive: !orderByRules.isEmpty))
                }

                let sortOpts = orderByOptions
                ForEach($orderByRules) { $rule in
                    HStack(spacing: 8) {
                        Picker("", selection: $rule.target) {
                            ForEach(sortOpts, id: \.self) { opt in Text(opt).tag(opt) }
                        }
                        .labelsHidden()
                        .frame(width: 220)

                        Picker("", selection: $rule.ascending) {
                            Text("Artan (ASC)").tag(true)
                            Text("Azalan (DESC)").tag(false)
                        }
                        .labelsHidden()
                        .frame(width: 130)

                        Spacer()

                        Button {
                            orderByRules.removeAll { $0.id == rule.id }
                        } label: {
                            Image(systemName: "trash").foregroundStyle(DataXTheme.danger)
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack(spacing: 18) {
                    HStack(spacing: 6) {
                        Text("LIMIT:")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(DataXTheme.amber)
                        TextField("200", value: $resultLimit, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 80)
                    }
                    HStack(spacing: 6) {
                        Text("OFFSET:")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(DataXTheme.amber)
                        TextField("0", value: $resultOffset, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 80)
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(14)
        .obsidianCard(cornerRadius: 12)
    }

    // MARK: - 5. Live SQL Preview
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

    // MARK: - 6. Results Grid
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
        if let sel = appState.selectedTableName, appState.tables.contains(where: { $0.name == sel }) {
            baseTableName = sel
        } else if let withFK = appState.tables.first(where: { !$0.foreignKeys.isEmpty }) {
            baseTableName = withFK.name
        } else {
            baseTableName = appState.tables.first?.name ?? ""
        }
        chain = []
        selectedColumns = []
        aggregates = []
        whereFilters = []
        groupByColumns = []
        havingConditions = []
        orderByRules = []
        autoAddFirstFKJoinIfAvailable()
    }

    private func autoAddFirstFKJoinIfAvailable() {
        if let firstSug = fkSuggestions().first {
            chain = [firstSug]
        }
    }

    private func quoteRef(_ ref: String) -> String {
        if ref.contains("(") { return ref }
        return ref.split(separator: ".").map { SQLiteEngine.quoteIdent(String($0)) }.joined(separator: ".")
    }

    private func formatValue(_ raw: String, type: String) -> String {
        let upper = type.uppercased()
        if (upper.contains("INT") || upper.contains("REAL") || upper.contains("NUM") || upper.contains("FLOAT") || upper.contains("DOUBLE")),
           Double(raw) != nil {
            return raw
        }
        return "'\(raw.replacingOccurrences(of: "'", with: "''"))'"
    }

    private func generatedSQL() -> String {
        guard !baseTableName.isEmpty else { return "-- Ana tablo seçin" }
        let typeMap = Dictionary(uniqueKeysWithValues: allColumnsWithTypes.map { ($0.key, $0.type) })

        var selectItems: [String] = []
        let hasAggs = !aggregates.isEmpty
        let hasGroup = !groupByColumns.isEmpty

        if hasAggs || hasGroup {
            var colsToShow = groupByColumns
            for col in allColumns where selectedColumns.contains(col) && !colsToShow.contains(col) {
                colsToShow.append(col)
            }
            for col in colsToShow {
                selectItems.append(quoteRef(col))
            }
            for agg in aggregates {
                let expr = agg.function.sqlExpression(column: quoteRef(agg.column))
                let alias = agg.alias.trimmingCharacters(in: .whitespacesAndNewlines)
                selectItems.append(alias.isEmpty ? expr : "\(expr) AS \(SQLiteEngine.quoteIdent(alias))")
            }
        } else if selectedColumns.isEmpty {
            selectItems = ["*"]
        } else {
            selectItems = allColumns.filter { selectedColumns.contains($0) }.map { quoteRef($0) }
        }
        if selectItems.isEmpty { selectItems = ["*"] }

        var lines = [
            "SELECT \(selectItems.joined(separator: ", "))",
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

        // WHERE (anti-join conditions + user filters)
        var whereParts: [String] = []
        if !antiWhereConditions.isEmpty {
            whereParts.append(antiWhereConditions.joined(separator: " AND "))
        }
        let validFilters = whereFilters.filter { !$0.column.isEmpty && (!$0.op.needsValue || !$0.value.trimmingCharacters(in: .whitespaces).isEmpty) }
        if !validFilters.isEmpty {
            var userWhere = ""
            for (idx, f) in validFilters.enumerated() {
                let qc = quoteRef(f.column)
                let colType = typeMap[f.column] ?? "TEXT"
                let cond: String
                switch f.op {
                case .isNull, .isNotNull:
                    cond = "\(qc) \(f.op.rawValue)"
                case .contains:
                    let esc = f.value.replacingOccurrences(of: "'", with: "''")
                    cond = "CAST(\(qc) AS TEXT) LIKE '%\(esc)%'"
                case .notContains:
                    let esc = f.value.replacingOccurrences(of: "'", with: "''")
                    cond = "CAST(\(qc) AS TEXT) NOT LIKE '%\(esc)%'"
                case .inList, .notInList:
                    let items = f.value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                    cond = "\(qc) \(f.op.rawValue) (\(items.map { formatValue($0, type: colType) }.joined(separator: ", ")))"
                case .between:
                    let v1 = formatValue(f.value, type: colType)
                    let v2 = formatValue(f.secondValue.isEmpty ? f.value : f.secondValue, type: colType)
                    cond = "\(qc) BETWEEN \(v1) AND \(v2)"
                default:
                    cond = "\(qc) \(f.op.rawValue) \(formatValue(f.value, type: colType))"
                }
                if idx == 0 { userWhere = cond }
                else { userWhere += " \(f.combinator.rawValue) \(cond)" }
            }
            whereParts.append(userWhere)
        }
        if !whereParts.isEmpty {
            lines.append("WHERE " + whereParts.joined(separator: " AND "))
        }

        // GROUP BY
        if !groupByColumns.isEmpty {
            lines.append("GROUP BY " + groupByColumns.map { quoteRef($0) }.joined(separator: ", "))
        }

        // HAVING
        let validHavings = havingConditions.filter { !$0.value.trimmingCharacters(in: .whitespaces).isEmpty }
        if !validHavings.isEmpty {
            var havingExpr = ""
            for (idx, h) in validHavings.enumerated() {
                let lhs = h.function.sqlExpression(column: quoteRef(h.column))
                let rhs = Double(h.value) != nil ? h.value : "'\(h.value.replacingOccurrences(of: "'", with: "''"))'"
                let cond = "\(lhs) \(h.op.rawValue) \(rhs)"
                if idx == 0 { havingExpr = cond }
                else { havingExpr += " \(h.combinator.rawValue) \(cond)" }
            }
            lines.append("HAVING \(havingExpr)")
        }

        // ORDER BY
        let validOrders = orderByRules.filter { !$0.target.isEmpty }
        if !validOrders.isEmpty {
            lines.append("ORDER BY " + validOrders.map { "\(quoteRef($0.target)) \($0.ascending ? "ASC" : "DESC")" }.joined(separator: ", "))
        }

        // LIMIT & OFFSET
        var limitLine = "LIMIT \(max(1, resultLimit))"
        if resultOffset > 0 { limitLine += " OFFSET \(resultOffset)" }
        lines.append(limitLine + ";")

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

            let strokeColor = isSelected ? DataXTheme.emerald : DataXTheme.textMuted
            context.stroke(leftCircle, with: .color(strokeColor), lineWidth: 1.4)
            context.stroke(rightCircle, with: .color(strokeColor), lineWidth: 1.4)
        }
    }
}
