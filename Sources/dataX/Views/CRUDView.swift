import SwiftUI

public struct CRUDView: View {
    @EnvironmentObject var appState: AppState

    @State private var crudMode: CRUDMode = .select

    // Advanced SELECT Query Builder state
    @State private var isDistinct: Bool = false
    @State private var selectedColumns: Set<String> = []
    @State private var aggregates: [AggregateExpression] = []
    @State private var joins: [CRUDJoin] = []
    @State private var filters: [CRUDFilter] = []
    @State private var groupByColumns: [String] = []
    @State private var havingConditions: [HavingCondition] = []
    @State private var orderByRules: [OrderByRule] = []
    @State private var selectLimit: Int = 200
    @State private var selectOffset: Int = 0

    // INSERT / UPDATE form values
    @State private var formValues: [String: String] = [:]
    @State private var nullColumns: Set<String> = []

    // UPDATE / DELETE target PK
    @State private var targetWhereColumn: String = ""
    @State private var targetWhereValue: String = ""

    // Execution result
    @State private var crudResult: QueryResult = .empty
    @State private var crudStatus: String?
    @State private var crudError: String?

    public var body: some View {
        VStack(spacing: 0) {
            if let table = appState.selectedTable {
                topBar(for: table)
                Rectangle().fill(DataXTheme.border).frame(height: 1)

                VSplitView {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            Group {
                                switch crudMode {
                                case .select: selectBuilder(for: table)
                                case .insert: insertBuilder(for: table)
                                case .update: updateBuilder(for: table)
                                case .delete: deleteBuilder(for: table)
                                }
                            }
                            .padding(16)
                            .obsidianCard(cornerRadius: 12)

                            sqlPreviewBox(sql: generatedSQL(for: table))
                        }
                        .padding(16)
                    }
                    .background(DataXTheme.bgDeep)
                    .frame(minHeight: 260, idealHeight: 390)

                    VStack(spacing: 0) {
                        HStack(spacing: 10) {
                            Text("Sonuç Önizleme")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(DataXTheme.textSecondary)
                            if let status = crudStatus {
                                EmeraldStatusPill(text: status)
                            }
                            if let err = crudError {
                                EmeraldStatusPill(text: err, isError: true)
                            }
                            Spacer()
                            if !crudResult.columns.isEmpty {
                                Text("\(crudResult.rows.count) satır · \(String(format: "%.2f", crudResult.executionTimeMs)) ms")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(DataXTheme.emerald)

                                Menu {
                                    Button("CSV Olarak Kaydet...") {
                                        appState.exportResult(crudResult, format: "csv", defaultName: "\(table.name)_sorgu")
                                    }
                                    Button("JSON Olarak Kaydet...") {
                                        appState.exportResult(crudResult, format: "json", defaultName: "\(table.name)_sorgu")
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

                        if crudResult.columns.isEmpty {
                            ContentUnavailableView(
                                "Sonuç Yok",
                                systemImage: "play.rectangle",
                                description: Text("Yukarıdan CRUD / Sorgu işlemini yapılandırıp 'Çalıştır' butonuna basın.")
                            )
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(DataXTheme.bgDeep)
                        } else {
                            DataGridView(
                                columns: crudResult.columns,
                                rows: crudResult.rows,
                                onRowDoubleClick: { rowIdx in
                                    prefillUpdateFromResultRow(rowIdx, table: table)
                                }
                            )
                        }
                    }
                    .frame(minHeight: 190)
                }
                .onAppear { syncTableState(table) }
                .onChange(of: appState.selectedTableName) { _, _ in
                    if let t = appState.selectedTable { syncTableState(t) }
                }
            } else {
                ContentUnavailableView(
                    "CRUD İçin Tablo Seçin",
                    systemImage: "slider.horizontal.3",
                    description: Text("Sol taraftan bir tablo seçtiğinizde SELECT, INSERT, UPDATE ve DELETE arayüzü otomatik oluşacaktır.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(DataXTheme.bgDeep)
            }
        }
        .background(DataXTheme.bgDeep)
    }

    // All columns available in query (base table + any joined tables)
    private func availableColumns(for table: TableInfo) -> [(key: String, label: String, type: String)] {
        if joins.isEmpty {
            return table.columns.map { ($0.name, $0.name, $0.type) }
        }
        var list: [(key: String, label: String, type: String)] = table.columns.map {
            (key: "\(table.name).\($0.name)", label: "\(table.name).\($0.name)", type: $0.type)
        }
        for j in joins {
            if let joinedTbl = appState.tables.first(where: { $0.name == j.targetTable }) {
                for c in joinedTbl.columns {
                    let k = "\(joinedTbl.name).\(c.name)"
                    if !list.contains(where: { $0.key == k }) {
                        list.append((key: k, label: k, type: c.type))
                    }
                }
            }
        }
        return list
    }

    private func numericDefaultColumn(for table: TableInfo) -> String {
        let cols = availableColumns(for: table)
        if let num = cols.first(where: {
            let t = $0.type.uppercased()
            return (t.contains("REAL") || t.contains("FLOAT") || t.contains("DOUBLE") || t.contains("INT") || t.contains("NUM"))
                && !$0.label.hasSuffix("id")
        }) {
            return num.key
        }
        return cols.first?.key ?? ""
    }

    @ViewBuilder
    private func topBar(for table: TableInfo) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "tablecells.fill")
                    .foregroundStyle(DataXTheme.emerald)
                Text(table.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(DataXTheme.textPrimary)
            }

            HStack(spacing: 3) {
                ForEach(CRUDMode.allCases) { mode in
                    let active = crudMode == mode
                    let isDel = mode == .delete
                    Button {
                        crudMode = mode
                    } label: {
                        Text(mode.rawValue)
                            .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(
                                active
                                    ? (isDel ? Color.white : DataXTheme.emeraldTextOnFill)
                                    : DataXTheme.textSecondary
                            )
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(active ? (isDel ? DataXTheme.danger : DataXTheme.emerald) : Color.clear)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(DataXTheme.bgElevated, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(DataXTheme.border, lineWidth: 1))

            Spacer()

            if crudMode == .select {
                Button {
                    resetSelectBuilder(for: table)
                } label: {
                    Label("Sıfırla", systemImage: "arrow.counterclockwise")
                }
                .buttonStyle(ObsidianGhostButtonStyle())
            }

            Button {
                let sql = generatedSQL(for: table)
                appState.addSQLTab(initialSQL: sql, title: "\(crudMode.rawValue) \(table.name)")
                appState.activeMode = .sql
            } label: {
                Label("Editörde Aç", systemImage: "terminal")
            }
            .buttonStyle(ObsidianGhostButtonStyle())

            Button {
                Task { await executeCRUD(for: table) }
            } label: {
                Label("\(crudMode.rawValue) Çalıştır", systemImage: "play.fill")
            }
            .buttonStyle(EmeraldPrimaryButtonStyle(isDestructive: crudMode == .delete))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(DataXTheme.bgSurface)
    }

    // MARK: - Full Visual SELECT Query Builder
    @ViewBuilder
    private func selectBuilder(for table: TableInfo) -> some View {
        let cols = availableColumns(for: table)

        VStack(alignment: .leading, spacing: 14) {
            // 1. SELECT Columns + DISTINCT
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("1. SÜTUNLAR (SELECT)")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(DataXTheme.emerald)

                    Toggle("DISTINCT", isOn: $isDistinct)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(DataXTheme.amber)
                        .padding(.leading, 8)

                    Spacer()

                    Button("Tümü") { selectedColumns = Set(cols.map(\.key)) }
                        .buttonStyle(ObsidianGhostButtonStyle())
                    Button("Temizle") { selectedColumns = [] }
                        .buttonStyle(ObsidianGhostButtonStyle())
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 7)], alignment: .leading, spacing: 6) {
                    ForEach(cols, id: \.key) { col in
                        let isOn = selectedColumns.contains(col.key)
                        Button {
                            if isOn { selectedColumns.remove(col.key) }
                            else { selectedColumns.insert(col.key) }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: isOn ? "checkmark.square.fill" : "square")
                                    .font(.system(size: 11))
                                    .foregroundStyle(isOn ? DataXTheme.emerald : DataXTheme.textMuted)
                                Text(col.label)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(isOn ? DataXTheme.textPrimary : DataXTheme.textSecondary)
                                    .lineLimit(1)
                                Spacer()
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(isOn ? DataXTheme.emeraldSoft : DataXTheme.bgElevated, in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(isOn ? DataXTheme.emerald.opacity(0.35) : DataXTheme.border, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Rectangle().fill(DataXTheme.border).frame(height: 1)

            // 2. AGGREGATE FUNCTIONS (SUM, AVG, MIN, MAX, COUNT, COUNT(DISTINCT), GROUP_CONCAT)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text("2. AGREGASYONLAR (SUM · AVG · MIN · MAX · COUNT)")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(DataXTheme.emerald)
                    Spacer()

                    ForEach([AggregateFunction.countAll, .sum, .avg, .min, .max], id: \.self) { fn in
                        Button("+ \(fn.rawValue)") {
                            let defCol = fn.needsColumn ? numericDefaultColumn(for: table) : ""
                            let aliasBase = fn == .countAll ? "toplam_kayit" : "\(fn.rawValue.lowercased())_\(defCol.split(separator: ".").last.map(String.init) ?? "deger")"
                            aggregates.append(AggregateExpression(function: fn, column: defCol, alias: aliasBase))
                        }
                        .buttonStyle(ObsidianGhostButtonStyle(isActive: false))
                    }
                }

                if aggregates.isEmpty {
                    Text("Özet hesaplama için yukarıdan SUM, AVG, MIN, MAX veya COUNT(*) ekleyebilirsiniz.")
                        .font(.system(size: 11))
                        .foregroundStyle(DataXTheme.textMuted)
                }

                ForEach($aggregates) { $agg in
                    HStack(spacing: 8) {
                        Picker("", selection: $agg.function) {
                            ForEach(AggregateFunction.allCases) { fn in
                                Text(fn.rawValue).tag(fn)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 145)

                        if agg.function.needsColumn {
                            Picker("", selection: $agg.column) {
                                ForEach(cols, id: \.key) { col in
                                    Text(col.label).tag(col.key)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 180)
                        }

                        Text("AS")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(DataXTheme.amber)

                        TextField("takma_ad (opsiyonel)", text: $agg.alias)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 170)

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

            Rectangle().fill(DataXTheme.border).frame(height: 1)

            // 3. JOIN (Tablo Birleştirme)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text("3. TABLO BİRLEŞTİRME (JOIN)")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(DataXTheme.emerald)
                    Spacer()

                    let relatedFKs = suggestedJoins(for: table)
                    if !relatedFKs.isEmpty {
                        Menu {
                            ForEach(relatedFKs, id: \.targetTable) { sug in
                                Button("FK: \(sug.targetTable) (\(sug.leftColumn) = \(sug.rightColumn))") {
                                    joins.append(sug)
                                    // Qualify previously selected columns if this was the first join
                                    if joins.count == 1 {
                                        selectedColumns = Set(selectedColumns.map { $0.contains(".") ? $0 : "\(table.name).\($0)" })
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "link.badge.plus")
                                Text("FK İlişkisi Ekle")
                            }
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(DataXTheme.emerald)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(DataXTheme.emeraldSoft, in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(DataXTheme.emerald.opacity(0.35), lineWidth: 1))
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }

                    Button {
                        if let other = appState.tables.first(where: { $0.name != table.name }) {
                            joins.append(CRUDJoin(
                                joinType: .inner,
                                targetTable: other.name,
                                leftColumn: table.columns.first?.name ?? "id",
                                rightColumn: other.columns.first?.name ?? "id"
                            ))
                            if joins.count == 1 {
                                selectedColumns = Set(selectedColumns.map { $0.contains(".") ? $0 : "\(table.name).\($0)" })
                            }
                        }
                    } label: {
                        Label("JOIN Ekle", systemImage: "plus")
                    }
                    .buttonStyle(ObsidianGhostButtonStyle())
                    .disabled(appState.tables.count < 2)
                }

                ForEach($joins) { $j in
                    let targetCols = appState.tables.first(where: { $0.name == j.targetTable })?.columns ?? []
                    HStack(spacing: 8) {
                        Picker("", selection: $j.joinType) {
                            ForEach(JoinType.allCases) { jt in Text(jt.rawValue).tag(jt) }
                        }
                        .labelsHidden()
                        .frame(width: 115)

                        Picker("", selection: $j.targetTable) {
                            ForEach(appState.tables.filter { $0.name != table.name }) { t in
                                Text(t.name).tag(t.name)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 135)

                        if j.joinType != .cross {
                            Text("ON")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(DataXTheme.amber)

                            Picker("", selection: $j.leftColumn) {
                                ForEach(table.columns) { c in Text("\(table.name).\(c.name)").tag(c.name) }
                            }
                            .labelsHidden()
                            .frame(width: 150)

                            Text("=").foregroundStyle(DataXTheme.textSecondary)

                            Picker("", selection: $j.rightColumn) {
                                ForEach(targetCols) { c in Text("\(j.targetTable).\(c.name)").tag(c.name) }
                            }
                            .labelsHidden()
                            .frame(width: 150)
                        }

                        Spacer()
                        Button {
                            joins.removeAll { $0.id == j.id }
                            if joins.isEmpty {
                                selectedColumns = Set(table.columns.map(\.name))
                            }
                        } label: {
                            Image(systemName: "trash").foregroundStyle(DataXTheme.danger)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Rectangle().fill(DataXTheme.border).frame(height: 1)

            // 4. WHERE Filters (AND/OR, IN, BETWEEN, LIKE, IS NULL...)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("4. FİLTRELER (WHERE)")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(DataXTheme.emerald)
                    Spacer()
                    Button {
                        filters.append(CRUDFilter(column: cols.first?.key ?? ""))
                    } label: {
                        Label("WHERE Koşulu Ekle", systemImage: "plus")
                    }
                    .buttonStyle(ObsidianGhostButtonStyle(isActive: true))
                }

                ForEach(Array(filters.enumerated()), id: \.element.id) { index, _ in
                    HStack(spacing: 8) {
                        if index > 0 {
                            Picker("", selection: $filters[index].combinator) {
                                ForEach(LogicalCombinator.allCases) { c in Text(c.rawValue).tag(c) }
                            }
                            .labelsHidden()
                            .frame(width: 66)
                        }

                        Picker("", selection: $filters[index].column) {
                            ForEach(cols, id: \.key) { col in
                                Text(col.label).tag(col.key)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 165)

                        Picker("", selection: $filters[index].op) {
                            ForEach(FilterOperator.allCases) { op in
                                Text(op.rawValue).tag(op)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 115)

                        if filters[index].op.needsValue {
                            TextField(
                                filters[index].op == .inList || filters[index].op == .notInList
                                    ? "Değerler (virgülle: 1, 2, 3)"
                                    : (filters[index].op.needsSecondValue ? "Başlangıç..." : "Değer..."),
                                text: $filters[index].value
                            )
                            .textFieldStyle(.roundedBorder)

                            if filters[index].op.needsSecondValue {
                                Text("AND")
                                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(DataXTheme.amber)
                                TextField("Bitiş...", text: $filters[index].secondValue)
                                    .textFieldStyle(.roundedBorder)
                            }
                        } else {
                            Spacer()
                        }

                        Button {
                            let id = filters[index].id
                            filters.removeAll { $0.id == id }
                        } label: {
                            Image(systemName: "trash").foregroundStyle(DataXTheme.danger)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Rectangle().fill(DataXTheme.border).frame(height: 1)

            // 5. GROUP BY
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("5. GRUPLAMA (GROUP BY)")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(DataXTheme.emerald)
                    if !groupByColumns.isEmpty {
                        Text("\(groupByColumns.count) seçili")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(DataXTheme.emerald)
                    }
                    Spacer()
                    if !groupByColumns.isEmpty {
                        Button("Temizle") { groupByColumns = [] }
                            .buttonStyle(ObsidianGhostButtonStyle())
                    }
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(cols, id: \.key) { col in
                            let active = groupByColumns.contains(col.key)
                            Button {
                                if active { groupByColumns.removeAll { $0 == col.key } }
                                else { groupByColumns.append(col.key) }
                            } label: {
                                Text(col.label)
                                    .font(.system(size: 11.5, weight: active ? .semibold : .regular, design: .monospaced))
                                    .foregroundStyle(active ? DataXTheme.emeraldTextOnFill : DataXTheme.textSecondary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(active ? DataXTheme.emerald : DataXTheme.bgElevated, in: Capsule())
                                    .overlay(Capsule().stroke(active ? DataXTheme.emerald : DataXTheme.border, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            Rectangle().fill(DataXTheme.border).frame(height: 1)

            // 6. HAVING (Grup Filtreleri)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("6. GRUP FİLTRELERİ (HAVING)")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(DataXTheme.emerald)
                    Spacer()
                    Button {
                        havingConditions.append(
                            HavingCondition(function: .countAll, column: numericDefaultColumn(for: table), op: .greaterThan, value: "1")
                        )
                    } label: {
                        Label("HAVING Koşulu Ekle", systemImage: "plus")
                    }
                    .buttonStyle(ObsidianGhostButtonStyle(isActive: !havingConditions.isEmpty))
                }

                ForEach(Array(havingConditions.enumerated()), id: \.element.id) { index, _ in
                    HStack(spacing: 8) {
                        if index > 0 {
                            Picker("", selection: $havingConditions[index].combinator) {
                                ForEach(LogicalCombinator.allCases) { c in Text(c.rawValue).tag(c) }
                            }
                            .labelsHidden()
                            .frame(width: 66)
                        }

                        Picker("", selection: $havingConditions[index].function) {
                            ForEach(AggregateFunction.allCases) { fn in Text(fn.rawValue).tag(fn) }
                        }
                        .labelsHidden()
                        .frame(width: 145)

                        if havingConditions[index].function.needsColumn {
                            Picker("", selection: $havingConditions[index].column) {
                                ForEach(cols, id: \.key) { col in Text(col.label).tag(col.key) }
                            }
                            .labelsHidden()
                            .frame(width: 165)
                        }

                        Picker("", selection: $havingConditions[index].op) {
                            ForEach([FilterOperator.greaterThan, .greaterOrEqual, .lessThan, .lessOrEqual, .equals, .notEquals], id: \.self) { op in
                                Text(op.rawValue).tag(op)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 72)

                        TextField("Eşik değer (örn. 1000)", text: $havingConditions[index].value)
                            .textFieldStyle(.roundedBorder)

                        Button {
                            let id = havingConditions[index].id
                            havingConditions.removeAll { $0.id == id }
                        } label: {
                            Image(systemName: "trash").foregroundStyle(DataXTheme.danger)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Rectangle().fill(DataXTheme.border).frame(height: 1)

            // 7. ORDER BY (Multiple) + LIMIT + OFFSET
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("7. SIRALAMA (ORDER BY) & SAYFALAMA (LIMIT / OFFSET)")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(DataXTheme.emerald)
                    Spacer()
                    Button {
                        let defaultTarget = orderByOptions(for: table).first ?? ""
                        orderByRules.append(OrderByRule(target: defaultTarget, ascending: false))
                    } label: {
                        Label("ORDER BY Ekle", systemImage: "arrow.up.arrow.down")
                    }
                    .buttonStyle(ObsidianGhostButtonStyle())
                }

                let sortOpts = orderByOptions(for: table)
                ForEach($orderByRules) { $rule in
                    HStack(spacing: 8) {
                        Picker("", selection: $rule.target) {
                            ForEach(sortOpts, id: \.self) { opt in
                                Text(opt).tag(opt)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 210)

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
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(DataXTheme.amber)
                        TextField("200", value: $selectLimit, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 85)
                    }

                    HStack(spacing: 6) {
                        Text("OFFSET:")
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(DataXTheme.amber)
                        TextField("0", value: $selectOffset, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 85)
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    private func orderByOptions(for table: TableInfo) -> [String] {
        var opts = availableColumns(for: table).map(\.key)
        for agg in aggregates {
            if !agg.alias.trimmingCharacters(in: .whitespaces).isEmpty {
                opts.append(agg.alias.trimmingCharacters(in: .whitespaces))
            } else {
                opts.append(agg.function.sqlExpression(column: quoteColumnRef(agg.column)))
            }
        }
        return opts
    }

    private func suggestedJoins(for table: TableInfo) -> [CRUDJoin] {
        var suggestions: [CRUDJoin] = []
        // Outgoing FKs
        for fk in table.foreignKeys {
            if !joins.contains(where: { $0.targetTable == fk.toTable }) {
                suggestions.append(CRUDJoin(
                    joinType: .inner,
                    targetTable: fk.toTable,
                    leftColumn: fk.fromColumn,
                    rightColumn: fk.toColumn
                ))
            }
        }
        // Incoming FKs from other tables
        for other in appState.tables where other.name != table.name {
            for fk in other.foreignKeys where fk.toTable == table.name {
                if !joins.contains(where: { $0.targetTable == other.name }) {
                    suggestions.append(CRUDJoin(
                        joinType: .left,
                        targetTable: other.name,
                        leftColumn: fk.toColumn,
                        rightColumn: fk.fromColumn
                    ))
                }
            }
        }
        return suggestions
    }

    // MARK: - INSERT Builder
    @ViewBuilder
    private func insertBuilder(for table: TableInfo) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Yeni Kayıt Ekle (INSERT)")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(DataXTheme.textPrimary)

            ForEach(table.columns) { col in
                HStack(spacing: 10) {
                    HStack(spacing: 5) {
                        if col.isPrimaryKey {
                            Image(systemName: "key.fill").foregroundStyle(DataXTheme.amber).font(.caption2)
                        }
                        Text(col.name)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(DataXTheme.textPrimary)
                    }
                    .frame(width: 170, alignment: .leading)

                    Text(col.type)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(DataXTheme.emerald)
                        .frame(width: 72, alignment: .leading)

                    TextField(
                        col.isPrimaryKey ? "Otomatik (boş bırakılabilir)" : (col.defaultValue ?? "Değer girin..."),
                        text: Binding(
                            get: { formValues[col.name] ?? "" },
                            set: { formValues[col.name] = $0 }
                        )
                    )
                    .textFieldStyle(.roundedBorder)
                    .disabled(nullColumns.contains(col.name))

                    Toggle("NULL", isOn: Binding(
                        get: { nullColumns.contains(col.name) },
                        set: { isNull in
                            if isNull { nullColumns.insert(col.name) }
                            else { nullColumns.remove(col.name) }
                        }
                    ))
                    .frame(width: 64)
                }
            }
        }
    }

    // MARK: - UPDATE Builder
    @ViewBuilder
    private func updateBuilder(for table: TableInfo) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text("Hedef Kayıt (WHERE):")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(DataXTheme.emerald)
                Picker("", selection: $targetWhereColumn) {
                    ForEach(table.columns) { col in
                        Text(col.name).tag(col.name)
                    }
                }
                .labelsHidden()
                .frame(width: 160)
                Text("=")
                    .font(.headline)
                    .foregroundStyle(DataXTheme.textPrimary)
                TextField("Kayıt ID / Değer", text: $targetWhereValue)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 170)
                Spacer()
                Text("Tabloda satıra çift tıklayarak doldurabilirsiniz")
                    .font(.caption)
                    .foregroundStyle(DataXTheme.textMuted)
            }

            Rectangle().fill(DataXTheme.border).frame(height: 1)

            Text("Yeni Değerler (SET) — yalnızca doldurduklarınız güncellenir")
                .font(.caption.bold())
                .foregroundStyle(DataXTheme.textSecondary)

            ForEach(table.columns) { col in
                HStack(spacing: 10) {
                    Text(col.name)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(DataXTheme.textPrimary)
                        .frame(width: 170, alignment: .leading)

                    TextField(
                        "Değiştirmek için değer girin...",
                        text: Binding(
                            get: { formValues[col.name] ?? "" },
                            set: { formValues[col.name] = $0 }
                        )
                    )
                    .textFieldStyle(.roundedBorder)
                    .disabled(nullColumns.contains(col.name))

                    Toggle("NULL", isOn: Binding(
                        get: { nullColumns.contains(col.name) },
                        set: { isNull in
                            if isNull { nullColumns.insert(col.name) }
                            else { nullColumns.remove(col.name) }
                        }
                    ))
                    .frame(width: 64)
                }
            }
        }
    }

    // MARK: - DELETE Builder
    @ViewBuilder
    private func deleteBuilder(for table: TableInfo) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(DataXTheme.danger)
                Text("Kayıt Silme (DELETE) — Geri alınamaz, WHERE koşulunu dikkatlice doğrulayın.")
                    .font(.callout)
                    .foregroundStyle(DataXTheme.danger)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DataXTheme.danger.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(DataXTheme.danger.opacity(0.3), lineWidth: 1))

            HStack(spacing: 10) {
                Text("WHERE")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(DataXTheme.amber)
                Picker("", selection: $targetWhereColumn) {
                    ForEach(table.columns) { col in
                        Text(col.name).tag(col.name)
                    }
                }
                .labelsHidden()
                .frame(width: 180)
                Text("=")
                    .font(.headline)
                TextField("Silinecek değer (örn. 5)", text: $targetWhereValue)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 220)
            }
        }
    }

    @ViewBuilder
    private func sqlPreviewBox(sql: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("OLUŞTURULAN SQL")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(DataXTheme.textMuted)
                Spacer()
                Text("Canlı Önizleme")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(DataXTheme.emerald)
            }
            Text(sql)
                .font(.system(size: 12.5, design: .monospaced))
                .foregroundStyle(DataXTheme.emerald)
                .textSelection(.enabled)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .obsidianCard(cornerRadius: 10, highlighted: true)
        }
    }

    // MARK: - SQL Generation & Execution
    private func quoteColumnRef(_ ref: String) -> String {
        if ref.contains("(") { return ref } // Already an expression
        let parts = ref.split(separator: ".").map(String.init)
        return parts.map { SQLiteEngine.quoteIdent($0) }.joined(separator: ".")
    }

    private func formatValue(_ raw: String, type: String) -> String {
        let upper = type.uppercased()
        if (upper.contains("INT") || upper.contains("REAL") || upper.contains("NUM") || upper.contains("FLOAT") || upper.contains("DOUBLE")),
           Double(raw) != nil {
            return raw
        }
        return "'\(raw.replacingOccurrences(of: "'", with: "''"))'"
    }

    private func generatedSQL(for table: TableInfo) -> String {
        let qTable = SQLiteEngine.quoteIdent(table.name)

        switch crudMode {
        case .select:
            let allCols = availableColumns(for: table)
            let typeMap = Dictionary(uniqueKeysWithValues: allCols.map { ($0.key, $0.type) })

            var selectItems: [String] = []
            let hasAggregates = !aggregates.isEmpty
            let hasGroupBy = !groupByColumns.isEmpty

            if hasAggregates || hasGroupBy {
                // Include GROUP BY columns first, plus any explicitly selected columns if user narrowed them
                var includedCols = groupByColumns
                if includedCols.isEmpty && selectedColumns.count < allCols.count {
                    includedCols = allCols.map(\.key).filter { selectedColumns.contains($0) }
                }
                for col in includedCols {
                    selectItems.append(quoteColumnRef(col))
                }
                for agg in aggregates {
                    let expr = agg.function.sqlExpression(column: quoteColumnRef(agg.column))
                    let alias = agg.alias.trimmingCharacters(in: .whitespacesAndNewlines)
                    if alias.isEmpty {
                        selectItems.append(expr)
                    } else {
                        selectItems.append("\(expr) AS \(SQLiteEngine.quoteIdent(alias))")
                    }
                }
            } else {
                let picked = allCols.map(\.key).filter { selectedColumns.contains($0) }
                if picked.isEmpty || picked.count == allCols.count {
                    selectItems = ["*"]
                } else {
                    selectItems = picked.map { quoteColumnRef($0) }
                }
            }

            if selectItems.isEmpty { selectItems = ["*"] }

            let distinctKW = isDistinct ? "DISTINCT " : ""
            var lines: [String] = [
                "SELECT \(distinctKW)\(selectItems.joined(separator: ", "))",
                "FROM \(qTable)"
            ]

            // JOIN clauses
            for j in joins {
                let targetQ = SQLiteEngine.quoteIdent(j.targetTable)
                if j.joinType == .cross {
                    lines.append("CROSS JOIN \(targetQ)")
                } else {
                    lines.append("\(j.joinType.rawValue) \(targetQ) ON \(qTable).\(SQLiteEngine.quoteIdent(j.leftColumn)) = \(targetQ).\(SQLiteEngine.quoteIdent(j.rightColumn))")
                }
            }

            // WHERE clauses
            let validFilters = filters.filter { !$0.column.isEmpty && (!$0.op.needsValue || !$0.value.trimmingCharacters(in: .whitespaces).isEmpty) }
            if !validFilters.isEmpty {
                var whereExpr = ""
                for (idx, f) in validFilters.enumerated() {
                    let qc = quoteColumnRef(f.column)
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
                        let formatted = items.map { formatValue($0, type: colType) }.joined(separator: ", ")
                        cond = "\(qc) \(f.op.rawValue) (\(formatted))"
                    case .between:
                        let v1 = formatValue(f.value, type: colType)
                        let v2 = formatValue(f.secondValue.isEmpty ? f.value : f.secondValue, type: colType)
                        cond = "\(qc) BETWEEN \(v1) AND \(v2)"
                    default:
                        cond = "\(qc) \(f.op.rawValue) \(formatValue(f.value, type: colType))"
                    }
                    if idx == 0 {
                        whereExpr = cond
                    } else {
                        whereExpr += " \(f.combinator.rawValue) \(cond)"
                    }
                }
                lines.append("WHERE \(whereExpr)")
            }

            // GROUP BY
            if !groupByColumns.isEmpty {
                lines.append("GROUP BY \(groupByColumns.map { quoteColumnRef($0) }.joined(separator: ", "))")
            }

            // HAVING
            let validHavings = havingConditions.filter { !$0.value.trimmingCharacters(in: .whitespaces).isEmpty }
            if !validHavings.isEmpty {
                var havingExpr = ""
                for (idx, h) in validHavings.enumerated() {
                    let lhs = h.function.sqlExpression(column: quoteColumnRef(h.column))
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
                let orderStr = validOrders.map { "\(quoteColumnRef($0.target)) \($0.ascending ? "ASC" : "DESC")" }.joined(separator: ", ")
                lines.append("ORDER BY \(orderStr)")
            }

            // LIMIT & OFFSET
            var limitLine = "LIMIT \(max(1, selectLimit))"
            if selectOffset > 0 {
                limitLine += " OFFSET \(selectOffset)"
            }
            lines.append(limitLine + ";")
            return lines.joined(separator: "\n")

        case .insert:
            var cols: [String] = []
            var vals: [String] = []
            for col in table.columns {
                if nullColumns.contains(col.name) {
                    cols.append(SQLiteEngine.quoteIdent(col.name))
                    vals.append("NULL")
                } else if let raw = formValues[col.name], !raw.isEmpty {
                    cols.append(SQLiteEngine.quoteIdent(col.name))
                    vals.append(formatValue(raw, type: col.type))
                }
            }
            if cols.isEmpty { return "INSERT INTO \(qTable) DEFAULT VALUES;" }
            return "INSERT INTO \(qTable) (\(cols.joined(separator: ", ")))\nVALUES (\(vals.joined(separator: ", ")));"

        case .update:
            var sets: [String] = []
            for col in table.columns {
                if nullColumns.contains(col.name) {
                    sets.append("\(SQLiteEngine.quoteIdent(col.name)) = NULL")
                } else if let raw = formValues[col.name], !raw.isEmpty {
                    sets.append("\(SQLiteEngine.quoteIdent(col.name)) = \(formatValue(raw, type: col.type))")
                }
            }
            let setClause = sets.isEmpty ? "-- Güncellenecek sütun değeri girin" : sets.joined(separator: ", ")
            let whereCol = targetWhereColumn.isEmpty ? (table.primaryKeyColumns.first?.name ?? table.columns.first?.name ?? "id") : targetWhereColumn
            let colType = table.columns.first(where: { $0.name == whereCol })?.type ?? "TEXT"
            let valExpr = targetWhereValue.isEmpty ? "?" : formatValue(targetWhereValue, type: colType)
            return "UPDATE \(qTable)\nSET \(setClause)\nWHERE \(SQLiteEngine.quoteIdent(whereCol)) = \(valExpr);"

        case .delete:
            let whereCol = targetWhereColumn.isEmpty ? (table.primaryKeyColumns.first?.name ?? table.columns.first?.name ?? "id") : targetWhereColumn
            let colType = table.columns.first(where: { $0.name == whereCol })?.type ?? "TEXT"
            let valExpr = targetWhereValue.isEmpty ? "?" : formatValue(targetWhereValue, type: colType)
            return "DELETE FROM \(qTable)\nWHERE \(SQLiteEngine.quoteIdent(whereCol)) = \(valExpr);"
        }
    }

    private func executeCRUD(for table: TableInfo) async {
        crudError = nil
        crudStatus = nil
        let sql = generatedSQL(for: table)

        if (crudMode == .update || crudMode == .delete) && targetWhereValue.trimmingCharacters(in: .whitespaces).isEmpty {
            crudError = "WHERE değerini doldurmalısınız"
            return
        }

        do {
            let res = try await appState.engine.executeScript(sql)
            if crudMode == .select {
                crudResult = res
                crudStatus = "\(res.rows.count) satır getirildi"
            } else {
                crudStatus = res.message ?? "\(res.affectedRows) satır etkilendi"
                await appState.refreshSchema(selectFirstIfNeeded: false)
                let preview = try await appState.engine.fetchTablePage(table: table.name, limit: 100, offset: 0)
                crudResult = preview.result
            }
        } catch {
            crudError = error.localizedDescription
        }
    }

    private func resetSelectBuilder(for table: TableInfo) {
        isDistinct = false
        selectedColumns = Set(table.columns.map(\.name))
        aggregates = []
        joins = []
        filters = []
        groupByColumns = []
        havingConditions = []
        orderByRules = []
        selectLimit = 200
        selectOffset = 0
    }

    private func syncTableState(_ table: TableInfo) {
        resetSelectBuilder(for: table)
        formValues = [:]
        nullColumns = []
        targetWhereColumn = table.primaryKeyColumns.first?.name ?? table.columns.first?.name ?? ""
        targetWhereValue = ""

        if let rowIdx = appState.selectedRowIndex,
           rowIdx < appState.browserResult.rows.count {
            let row = appState.browserResult.rows[rowIdx]
            let cols = appState.browserResult.columns
            if let pkIdx = cols.firstIndex(of: targetWhereColumn), pkIdx < row.count {
                targetWhereValue = row[pkIdx].displayString
            }
            for (i, cName) in cols.enumerated() where i < row.count {
                if row[i].isNull { nullColumns.insert(cName) }
                else { formValues[cName] = row[i].displayString }
            }
        }
    }

    private func prefillUpdateFromResultRow(_ rowIdx: Int, table: TableInfo) {
        guard rowIdx < crudResult.rows.count else { return }
        let row = crudResult.rows[rowIdx]
        let pkCol = table.primaryKeyColumns.first?.name ?? table.columns.first?.name ?? ""
        targetWhereColumn = pkCol
        if let pkIdx = crudResult.columns.firstIndex(of: pkCol), pkIdx < row.count {
            targetWhereValue = row[pkIdx].displayString
        }
        formValues = [:]
        nullColumns = []
        for (i, colName) in crudResult.columns.enumerated() where i < row.count {
            if row[i].isNull { nullColumns.insert(colName) }
            else { formValues[colName] = row[i].displayString }
        }
        crudMode = .update
    }
}
