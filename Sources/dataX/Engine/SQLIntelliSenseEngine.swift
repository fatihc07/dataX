import Foundation

public enum SQLSuggestionKind: String, Sendable {
    case keyword = "KW"
    case table = "TABLO"
    case column = "SÜTUN"
    case op = "OP"
    case function = "FN"
    case snippet = "ŞABLON"
}

public struct SQLSuggestion: Identifiable, Hashable, Sendable {
    public let id: String
    public let label: String
    public let insertText: String
    public let detail: String
    public let kind: SQLSuggestionKind
    public let replaceLength: Int

    public init(
        label: String,
        insertText: String,
        detail: String,
        kind: SQLSuggestionKind,
        replaceLength: Int
    ) {
        self.id = "\(kind.rawValue):\(label):\(insertText)"
        self.label = label
        self.insertText = insertText
        self.detail = detail
        self.kind = kind
        self.replaceLength = replaceLength
    }
}

public struct SQLCompletionContext: Equatable, Sendable {
    public let suggestions: [SQLSuggestion]
    public let ghostText: String
    public let guideTitle: String
    public let guideRule: String
    public let currentStepHint: String

    public init(
        suggestions: [SQLSuggestion],
        ghostText: String,
        guideTitle: String,
        guideRule: String,
        currentStepHint: String
    ) {
        self.suggestions = suggestions
        self.ghostText = ghostText
        self.guideTitle = guideTitle
        self.guideRule = guideRule
        self.currentStepHint = currentStepHint
    }

    public init(
        suggestions: [SQLSuggestion],
        ghostText: String,
        guideTitle: String,
        guideRule: String,
        stepHint: String
    ) {
        self.init(
            suggestions: suggestions,
            ghostText: ghostText,
            guideTitle: guideTitle,
            guideRule: guideRule,
            currentStepHint: stepHint
        )
    }

    public static let empty = SQLCompletionContext(
        suggestions: [],
        ghostText: "",
        guideTitle: "",
        guideRule: "",
        currentStepHint: ""
    )
}

/// Context-aware SQL autocomplete & step-by-step guided writing engine.
/// Understands statement structure (UPDATE, SELECT, INSERT, DELETE, JOIN, WHERE, GROUP BY, HAVING, ORDER BY)
/// and automatically guides the user through table names, SET/VALUES, columns, values, and WHERE conditions.
public enum SQLIntelliSenseEngine {

    public static func analyze(text: String, cursorUTF16Offset: Int, tables: [TableInfo]) -> SQLCompletionContext {
        let nsText = text as NSString
        let safeOffset = max(0, min(cursorUTF16Offset, nsText.length))
        let prefixAll = nsText.substring(to: safeOffset)

        // Isolate the current statement (after the last semicolon)
        let statementPrefix: String
        if let semiRange = prefixAll.range(of: ";", options: .backwards) {
            statementPrefix = String(prefixAll[semiRange.upperBound...])
        } else {
            statementPrefix = prefixAll
        }

        // Don't autocomplete inside an open single-quoted string or line comment
        if isInsideStringOrComment(statementPrefix) {
            return .empty
        }

        // Extract current partial token (letters, digits, underscore, dot)
        let (beforeToken, currentToken) = splitTrailingToken(statementPrefix)
        let trimmedBefore = beforeToken.trimmingCharacters(in: .whitespacesAndNewlines)
        let upperTokens = tokenize(trimmedBefore)
        let activeTableNames = detectActiveTables(in: statementPrefix, allTables: tables)
        let activeTables = activeTableNames.compactMap { name in
            tables.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame })
        }

        // 1. Start of a new statement (e.g. user typed "u", "s", "i", "d", "c", "a")
        if upperTokens.isEmpty {
            return suggestStatementStart(token: currentToken)
        }

        let firstKW = upperTokens.first ?? ""
        let lastKW = upperTokens.last ?? ""
        let prevKW = upperTokens.count >= 2 ? upperTokens[upperTokens.count - 2] : ""

        // 2. UPDATE Guided Flow:
        //    UPDATE -> <table_name>\nSET -> <col> = -> <val> -> , <col2> = / \nWHERE -> <pk> =
        if firstKW == "UPDATE" {
            return analyzeUpdateFlow(
                upperTokens: upperTokens,
                lastKW: lastKW,
                prevKW: prevKW,
                currentToken: currentToken,
                statementPrefix: statementPrefix,
                tables: tables,
                activeTables: activeTables
            )
        }

        // 3. DELETE Guided Flow:
        //    DELETE -> FROM -> <table_name>\nWHERE -> <pk> =
        if firstKW == "DELETE" {
            return analyzeDeleteFlow(
                upperTokens: upperTokens,
                lastKW: lastKW,
                currentToken: currentToken,
                tables: tables,
                activeTables: activeTables
            )
        }

        // 4. INSERT Guided Flow:
        //    INSERT -> INTO -> <table_name> (cols)\nVALUES (
        if firstKW == "INSERT" {
            return analyzeInsertFlow(
                upperTokens: upperTokens,
                lastKW: lastKW,
                currentToken: currentToken,
                tables: tables
            )
        }

        // 5. ALTER / DROP Guided Flow
        if (firstKW == "ALTER" || firstKW == "DROP") && (lastKW == "TABLE" || lastKW == "VIEW") {
            return makeTableContext(
                token: currentToken,
                tables: tables,
                autoSuffix: firstKW == "ALTER" ? "\nADD COLUMN " : ";",
                guideTitle: "\(firstKW) TABLE",
                guideRule: firstKW == "ALTER" ? "ALTER TABLE <tablo> ADD COLUMN <sütun> <tip>;" : "DROP TABLE <tablo>;",
                stepHint: "Hedef tabloyu seçin (Tab)"
            )
        }

        // 6. SELECT / General SQL Flow
        return analyzeSelectFlow(
            upperTokens: upperTokens,
            lastKW: lastKW,
            prevKW: prevKW,
            currentToken: currentToken,
            statementPrefix: statementPrefix,
            tables: tables,
            activeTables: activeTables
        )
    }

    // MARK: - Statement Start ("u" -> UPDATE, "s" -> SELECT, "i" -> INSERT INTO, "d" -> DELETE FROM)
    private static func suggestStatementStart(token: String) -> SQLCompletionContext {
        let lower = token.lowercased()
        let starters: [(label: String, insert: String, detail: String, rule: String)] = [
            ("SELECT", "SELECT ", "Kayıtları listele ve sorgula", "SELECT <sütunlar> FROM <tablo> WHERE <koşul>;"),
            ("UPDATE", "UPDATE ", "Mevcut kayıtları güncelle", "UPDATE <tablo> SET <sütun> = <değer> WHERE <koşul>;"),
            ("INSERT INTO", "INSERT INTO ", "Tabloya yeni kayıt ekle", "INSERT INTO <tablo> (<sütunlar>) VALUES (<değerler>);"),
            ("DELETE FROM", "DELETE FROM ", "Tablodan kayıt sil", "DELETE FROM <tablo> WHERE <koşul>;"),
            ("CREATE TABLE", "CREATE TABLE ", "Yeni tablo oluştur", "CREATE TABLE <tablo> (id INTEGER PRIMARY KEY, ...);"),
            ("ALTER TABLE", "ALTER TABLE ", "Tablo yapısını değiştir", "ALTER TABLE <tablo> ADD COLUMN <sütun> <tip>;"),
            ("DROP TABLE", "DROP TABLE ", "Tabloyu sil", "DROP TABLE <tablo>;"),
            ("PRAGMA", "PRAGMA ", "SQLite şema ve performans komutları", "PRAGMA table_info(<tablo>);")
        ]

        let matches: [SQLSuggestion]
        if lower.isEmpty {
            matches = starters.prefix(5).map {
                SQLSuggestion(label: $0.label, insertText: $0.insert, detail: $0.detail, kind: .keyword, replaceLength: 0)
            }
            return SQLCompletionContext(
                suggestions: matches,
                ghostText: "",
                guideTitle: "SQL Komutu",
                guideRule: "s → SELECT · u → UPDATE · i → INSERT · d → DELETE (Tab ile tamamla)",
                currentStepHint: "Bir SQL komutu yazmaya başlayın"
            )
        }

        let filtered = starters.filter { $0.label.lowercased().hasPrefix(lower) }
        matches = filtered.map {
            SQLSuggestion(label: $0.label, insertText: $0.insert, detail: $0.detail, kind: .keyword, replaceLength: token.utf16.count)
        }

        guard let first = filtered.first else { return .empty }
        let ghost = computeGhostSuffix(typed: token, target: first.insert)
        return SQLCompletionContext(
            suggestions: matches,
            ghostText: ghost,
            guideTitle: first.label,
            guideRule: first.rule,
            currentStepHint: "Tab'a basarak '\(first.label)' komutunu tamamlayın"
        )
    }

    // MARK: - UPDATE Flow
    private static func analyzeUpdateFlow(
        upperTokens: [String],
        lastKW: String,
        prevKW: String,
        currentToken: String,
        statementPrefix: String,
        tables: [TableInfo],
        activeTables: [TableInfo]
    ) -> SQLCompletionContext {
        let rule = "UPDATE <tablo> SET <sütun> = <değer> WHERE <koşul>;"

        // Step 1: Right after UPDATE -> suggest table names, and automatically append "\nSET " on Tab!
        if upperTokens.count == 1 && lastKW == "UPDATE" {
            return makeTableContext(
                token: currentToken,
                tables: tables,
                autoSuffix: "\nSET ",
                guideTitle: "UPDATE · Adım 1/4: Tablo Seçimi",
                guideRule: rule,
                stepHint: "Güncellenecek tabloyu seçin (Tab → otomatik SET eklenir)"
            )
        }

        let hasSet = upperTokens.contains("SET")
        let hasWhere = upperTokens.contains("WHERE")

        // Step 2: Table typed, no SET yet -> suggest SET
        if !hasSet {
            let suggestion = SQLSuggestion(
                label: "SET",
                insertText: "SET ",
                detail: "Güncellenecek sütun ve değerleri belirt",
                kind: .keyword,
                replaceLength: currentToken.utf16.count
            )
            let ghost = currentToken.isEmpty ? "SET " : computeGhostSuffix(typed: currentToken, target: "SET ")
            return SQLCompletionContext(
                suggestions: [suggestion],
                ghostText: ghost,
                guideTitle: "UPDATE · Adım 2/4: SET",
                guideRule: rule,
                stepHint: "Tab ile SET anahtar kelimesini ekleyin"
            )
        }

        // Step 3: Inside SET clause (before WHERE)
        if !hasWhere {
            // Right after SET or comma -> suggest columns of the updated table with " = " auto-suffix!
            let trimmed = statementPrefix.trimmingCharacters(in: .whitespacesAndNewlines)
            if lastKW == "SET" || trimmed.hasSuffix(",") || (currentToken.isEmpty && lastKW == ",") {
                return makeColumnContext(
                    token: currentToken,
                    activeTables: activeTables,
                    allTables: tables,
                    autoSuffix: " = ",
                    preferPrimaryKey: false,
                    guideTitle: "UPDATE · Adım 3/4: Sütun Seçimi (SET)",
                    guideRule: rule,
                    stepHint: "Değer atayacağınız sütunu seçin (Tab → '= ' eklenir)"
                )
            }

            // Right after "=" -> show value type hint for that column!
            if lastKW == "=" && currentToken.isEmpty {
                let colName = prevKW.replacingOccurrences(of: "\"", with: "")
                let colInfo = activeTables.first?.columns.first(where: { $0.name.caseInsensitiveCompare(colName) == .orderedSame })
                let typeHint = colInfo?.type ?? "TEXT"
                let isNumeric = typeHint.contains("INT") || typeHint.contains("REAL") || typeHint.contains("NUM")
                let placeholder = isNumeric ? "0" : "''"
                return SQLCompletionContext(
                    suggestions: [
                        SQLSuggestion(label: isNumeric ? "0 (Sayı)" : "'' (Metin)", insertText: placeholder, detail: "\(colName) (\(typeHint)) için değer", kind: .snippet, replaceLength: 0),
                        SQLSuggestion(label: "NULL", insertText: "NULL", detail: "Boş değer ata", kind: .keyword, replaceLength: 0)
                    ],
                    ghostText: isNumeric ? "0" : "'değer'",
                    guideTitle: "UPDATE · Değer Girin (\(colName): \(typeHint))",
                    guideRule: rule,
                    stepHint: "'\(colName)' sütunu için yeni değeri yazın, ardından ',' veya WHERE ekleyin"
                )
            }

            // User typed a value after "= <val>" -> suggest WHERE or comma for another column!
            let whereSug = SQLSuggestion(label: "WHERE", insertText: "WHERE ", detail: "Hangi satırların güncelleneceğini filtrele", kind: .keyword, replaceLength: currentToken.utf16.count)
            let commaSug = SQLSuggestion(label: ", (Yeni Sütun)", insertText: ", ", detail: "Başka bir sütun daha güncelle", kind: .op, replaceLength: currentToken.utf16.count)

            let lower = currentToken.lowercased()
            if lower.isEmpty {
                return SQLCompletionContext(
                    suggestions: [whereSug, commaSug],
                    ghostText: "WHERE ",
                    guideTitle: "UPDATE · Adım 4/4: WHERE veya Yeni Sütun",
                    guideRule: rule,
                    stepHint: "Tab ile WHERE ekleyin veya ',' ile başka sütun güncelleyin"
                )
            } else if "where".hasPrefix(lower) {
                return SQLCompletionContext(
                    suggestions: [whereSug],
                    ghostText: computeGhostSuffix(typed: currentToken, target: "WHERE "),
                    guideTitle: "UPDATE · Adım 4/4: WHERE",
                    guideRule: rule,
                    stepHint: "Tab ile WHERE koşulunu başlatın"
                )
            } else {
                // Might still be typing a column name right after SET or comma
                return makeColumnContext(
                    token: currentToken,
                    activeTables: activeTables,
                    allTables: tables,
                    autoSuffix: " = ",
                    preferPrimaryKey: false,
                    guideTitle: "UPDATE · Sütun Seçimi",
                    guideRule: rule,
                    stepHint: "Sütun seçin (Tab → '= ' eklenir)"
                )
            }
        }

        // Step 4: Inside WHERE clause
        return analyzeWhereClause(
            lastKW: lastKW,
            currentToken: currentToken,
            activeTables: activeTables,
            allTables: tables,
            guideTitle: "UPDATE · Adım 4/4: WHERE Koşulu",
            guideRule: rule
        )
    }

    // MARK: - DELETE Flow
    private static func analyzeDeleteFlow(
        upperTokens: [String],
        lastKW: String,
        currentToken: String,
        tables: [TableInfo],
        activeTables: [TableInfo]
    ) -> SQLCompletionContext {
        let rule = "DELETE FROM <tablo> WHERE <koşul>;"

        if upperTokens.count == 1 && lastKW == "DELETE" {
            let sug = SQLSuggestion(label: "FROM", insertText: "FROM ", detail: "Silinecek tabloyu belirt", kind: .keyword, replaceLength: currentToken.utf16.count)
            return SQLCompletionContext(
                suggestions: [sug],
                ghostText: computeGhostSuffix(typed: currentToken, target: "FROM "),
                guideTitle: "DELETE · Adım 1/3",
                guideRule: rule,
                stepHint: "Tab ile FROM ekleyin"
            )
        }

        if lastKW == "FROM" {
            return makeTableContext(
                token: currentToken,
                tables: tables,
                autoSuffix: "\nWHERE ",
                guideTitle: "DELETE · Adım 2/3: Tablo Seçimi",
                guideRule: rule,
                stepHint: "Tablo seçin (Tab → otomatik WHERE eklenir)"
            )
        }

        if upperTokens.contains("WHERE") {
            return analyzeWhereClause(
                lastKW: lastKW,
                currentToken: currentToken,
                activeTables: activeTables,
                allTables: tables,
                guideTitle: "DELETE · Adım 3/3: WHERE Koşulu",
                guideRule: rule
            )
        }

        let whereSug = SQLSuggestion(label: "WHERE", insertText: "WHERE ", detail: "Silinecek satır koşulu", kind: .keyword, replaceLength: currentToken.utf16.count)
        return SQLCompletionContext(
            suggestions: [whereSug],
            ghostText: computeGhostSuffix(typed: currentToken, target: "WHERE "),
            guideTitle: "DELETE · WHERE",
            guideRule: rule,
            stepHint: "Tab ile WHERE ekleyin"
        )
    }

    // MARK: - INSERT Flow
    private static func analyzeInsertFlow(
        upperTokens: [String],
        lastKW: String,
        currentToken: String,
        tables: [TableInfo]
    ) -> SQLCompletionContext {
        let rule = "INSERT INTO <tablo> (<sütunlar>) VALUES (<değerler>);"

        if upperTokens.count == 1 && lastKW == "INSERT" {
            let sug = SQLSuggestion(label: "INTO", insertText: "INTO ", detail: "Hedef tabloyu belirt", kind: .keyword, replaceLength: currentToken.utf16.count)
            return SQLCompletionContext(
                suggestions: [sug],
                ghostText: computeGhostSuffix(typed: currentToken, target: "INTO "),
                guideTitle: "INSERT · Adım 1/3",
                guideRule: rule,
                stepHint: "Tab ile INTO ekleyin"
            )
        }

        if lastKW == "INTO" {
            let lower = currentToken.lowercased()
            let matching = tables.filter { lower.isEmpty || $0.name.lowercased().hasPrefix(lower) || $0.name.lowercased().contains(lower) }
            let sugs = matching.map { tbl -> SQLSuggestion in
                let nonAutoCols = tbl.columns.filter { !($0.isPrimaryKey && $0.type.contains("INT")) }.map(\.name)
                let colsToUse = nonAutoCols.isEmpty ? tbl.columns.map(\.name) : nonAutoCols
                let colList = colsToUse.joined(separator: ", ")
                return SQLSuggestion(
                    label: tbl.name,
                    insertText: "\(tbl.name) (\(colList))\nVALUES (",
                    detail: "\(colsToUse.count) sütun otomatik doldurulur",
                    kind: .table,
                    replaceLength: currentToken.utf16.count
                )
            }
            let ghost = sugs.first.map { computeGhostSuffix(typed: currentToken, target: $0.label) } ?? ""
            return SQLCompletionContext(
                suggestions: sugs,
                ghostText: ghost,
                guideTitle: "INSERT · Adım 2/3: Tablo Seçimi",
                guideRule: rule,
                stepHint: "Tablo seçin (Tab → sütun listesi ve VALUES otomatik yazılır)"
            )
        }

        return .empty
    }

    // MARK: - SELECT Flow
    private static func analyzeSelectFlow(
        upperTokens: [String],
        lastKW: String,
        prevKW: String,
        currentToken: String,
        statementPrefix: String,
        tables: [TableInfo],
        activeTables: [TableInfo]
    ) -> SQLCompletionContext {
        let rule = "SELECT <sütunlar> FROM <tablo> [JOIN ...] [WHERE ...] [GROUP BY ...] [HAVING ...] [ORDER BY ...] [LIMIT n];"

        // After FROM -> suggest tables!
        if lastKW == "FROM" {
            return makeTableContext(
                token: currentToken,
                tables: tables,
                autoSuffix: " ",
                guideTitle: "SELECT · Tablo Seçimi (FROM)",
                guideRule: rule,
                stepHint: "Sorgulanacak tabloyu seçin (Tab)"
            )
        }

        // After JOIN -> suggest related FK tables first, with automatic ON clause!
        if lastKW == "JOIN" {
            return makeJoinTableContext(
                token: currentToken,
                activeTables: activeTables,
                allTables: tables,
                guideRule: rule
            )
        }

        // After WHERE / AND / OR -> suggest columns or operators
        if upperTokens.contains("WHERE") && !upperTokens.contains("GROUP") && !upperTokens.contains("ORDER") && !upperTokens.contains("LIMIT") {
            return analyzeWhereClause(
                lastKW: lastKW,
                currentToken: currentToken,
                activeTables: activeTables,
                allTables: tables,
                guideTitle: "SELECT · WHERE Filtresi",
                guideRule: rule
            )
        }

        // After GROUP BY or ORDER BY -> suggest columns
        if (prevKW == "GROUP" && lastKW == "BY") || (prevKW == "ORDER" && lastKW == "BY") ||
           (lastKW == "," && (upperTokens.contains("GROUP") || upperTokens.contains("ORDER"))) {
            return makeColumnContext(
                token: currentToken,
                activeTables: activeTables,
                allTables: tables,
                autoSuffix: " ",
                preferPrimaryKey: false,
                guideTitle: prevKW == "GROUP" ? "SELECT · GROUP BY Sütunu" : "SELECT · ORDER BY Sütunu",
                guideRule: rule,
                stepHint: "Sütun seçin (Tab)"
            )
        }

        // After HAVING -> suggest aggregate functions
        if lastKW == "HAVING" {
            let aggs: [(String, String, String)] = [
                ("COUNT(*) > ", "COUNT(*) > ", "Grup kayıt sayısı filtresi"),
                ("SUM(", "SUM(", "Grup toplam filtresi"),
                ("AVG(", "AVG(", "Grup ortalama filtresi"),
                ("MIN(", "MIN(", "Grup minimum filtresi"),
                ("MAX(", "MAX(", "Grup maksimum filtresi")
            ]
            let lower = currentToken.lowercased()
            let filtered = aggs.filter { lower.isEmpty || $0.0.lowercased().hasPrefix(lower) }
            let sugs = filtered.map { SQLSuggestion(label: $0.0, insertText: $0.1, detail: $0.2, kind: .function, replaceLength: currentToken.utf16.count) }
            let ghost = sugs.first.map { computeGhostSuffix(typed: currentToken, target: $0.insertText) } ?? ""
            return SQLCompletionContext(
                suggestions: sugs,
                ghostText: ghost,
                guideTitle: "SELECT · HAVING Koşulu",
                guideRule: rule,
                stepHint: "Agregasyon filtresi seçin (Tab)"
            )
        }

        // Right after SELECT or comma before FROM -> suggest *, DISTINCT, aggregates, columns
        if !upperTokens.contains("FROM") {
            if lastKW == "SELECT" || lastKW == "DISTINCT" || statementPrefix.trimmingCharacters(in: .whitespaces).hasSuffix(",") {
                var items: [SQLSuggestion] = [
                    SQLSuggestion(label: "* FROM", insertText: "* FROM ", detail: "Tüm sütunları getir ve FROM'a geç", kind: .snippet, replaceLength: currentToken.utf16.count),
                    SQLSuggestion(label: "DISTINCT", insertText: "DISTINCT ", detail: "Tekil kayıtları getir", kind: .keyword, replaceLength: currentToken.utf16.count),
                    SQLSuggestion(label: "COUNT(*)", insertText: "COUNT(*) ", detail: "Toplam satır sayısı", kind: .function, replaceLength: currentToken.utf16.count),
                    SQLSuggestion(label: "SUM()", insertText: "SUM(", detail: "Toplam hesapla", kind: .function, replaceLength: currentToken.utf16.count),
                    SQLSuggestion(label: "AVG()", insertText: "AVG(", detail: "Ortalama hesapla", kind: .function, replaceLength: currentToken.utf16.count),
                    SQLSuggestion(label: "MIN()", insertText: "MIN(", detail: "En küçük değer", kind: .function, replaceLength: currentToken.utf16.count),
                    SQLSuggestion(label: "MAX()", insertText: "MAX(", detail: "En büyük değer", kind: .function, replaceLength: currentToken.utf16.count)
                ]
                let lower = currentToken.lowercased()
                if !lower.isEmpty {
                    items = items.filter { $0.label.lowercased().hasPrefix(lower) }
                }
                let ghost = items.first.map { computeGhostSuffix(typed: currentToken, target: $0.insertText) } ?? ""
                return SQLCompletionContext(
                    suggestions: items,
                    ghostText: ghost,
                    guideTitle: "SELECT · Sütun / Fonksiyon",
                    guideRule: rule,
                    stepHint: "Tab ile '* FROM ' ekleyebilir veya sütun/agregasyon seçebilirsiniz"
                )
            } else {
                // User already typed column(s) before FROM -> suggest FROM!
                let fromSug = SQLSuggestion(label: "FROM", insertText: "FROM ", detail: "Tablo adını belirt", kind: .keyword, replaceLength: currentToken.utf16.count)
                let lower = currentToken.lowercased()
                if lower.isEmpty || "from".hasPrefix(lower) {
                    return SQLCompletionContext(
                        suggestions: [fromSug],
                        ghostText: computeGhostSuffix(typed: currentToken, target: "FROM "),
                        guideTitle: "SELECT · FROM",
                        guideRule: rule,
                        stepHint: "Tab ile FROM ekleyin"
                    )
                }
            }
        }

        // After FROM <table> -> suggest next SQL clauses (WHERE, JOIN, GROUP BY, ORDER BY, LIMIT)
        let clauses: [(String, String, String)] = [
            ("WHERE", "WHERE ", "Satırları filtrele"),
            ("INNER JOIN", "INNER JOIN ", "Eşleşen tabloyu birleştir"),
            ("LEFT JOIN", "LEFT JOIN ", "Sol tabloyu koruyarak birleştir"),
            ("GROUP BY", "GROUP BY ", "Sütuna göre grupla"),
            ("HAVING", "HAVING ", "Grupları filtrele"),
            ("ORDER BY", "ORDER BY ", "Sonuçları sırala"),
            ("LIMIT", "LIMIT ", "Satır sayısını sınırla")
        ]
        let lower = currentToken.lowercased()
        let filtered = clauses.filter { lower.isEmpty || $0.0.lowercased().hasPrefix(lower) }
        let sugs = filtered.map { SQLSuggestion(label: $0.0, insertText: $0.1, detail: $0.2, kind: .keyword, replaceLength: currentToken.utf16.count) }
        let ghost = sugs.first.map { computeGhostSuffix(typed: currentToken, target: $0.insertText) } ?? ""
        return SQLCompletionContext(
            suggestions: sugs,
            ghostText: ghost,
            guideTitle: "SELECT · Sonraki İfade",
            guideRule: rule,
            stepHint: "WHERE, JOIN, GROUP BY, ORDER BY veya LIMIT ekleyebilirsiniz (Tab)"
        )
    }

    // MARK: - Shared WHERE Clause Helper
    private static func analyzeWhereClause(
        lastKW: String,
        currentToken: String,
        activeTables: [TableInfo],
        allTables: [TableInfo],
        guideTitle: String,
        guideRule: String
    ) -> SQLCompletionContext {
        if lastKW == "WHERE" || lastKW == "AND" || lastKW == "OR" {
            return makeColumnContext(
                token: currentToken,
                activeTables: activeTables,
                allTables: allTables,
                autoSuffix: " = ",
                preferPrimaryKey: true,
                guideTitle: guideTitle,
                guideRule: guideRule,
                stepHint: "Filtrelenecek sütunu seçin (PK en üstte · Tab → '= ' eklenir)"
            )
        }

        // If user just typed a column name in WHERE, suggest comparison operators
        let lastClean = lastKW.replacingOccurrences(of: "\"", with: "")
        let isColumn = activeTables.contains { tbl in
            tbl.columns.contains { $0.name.caseInsensitiveCompare(lastClean) == .orderedSame }
        }
        if isColumn {
            let ops: [(String, String, String)] = [
                ("=", "= ", "Eşittir"),
                ("!=", "!= ", "Eşit değildir"),
                ("LIKE", "LIKE '%%'", "İçerir (metin arama)"),
                (">", "> ", "Büyüktür"),
                ("<", "< ", "Küçüktür"),
                ("IN", "IN ()", "Liste içinde"),
                ("BETWEEN", "BETWEEN  AND ", "Aralıkta"),
                ("IS NULL", "IS NULL", "Boş ise"),
                ("IS NOT NULL", "IS NOT NULL", "Boş değilse")
            ]
            let lower = currentToken.lowercased()
            let filtered = ops.filter { lower.isEmpty || $0.0.lowercased().hasPrefix(lower) }
            let sugs = filtered.map { SQLSuggestion(label: $0.0, insertText: $0.1, detail: $0.2, kind: .op, replaceLength: currentToken.utf16.count) }
            let ghost = sugs.first.map { computeGhostSuffix(typed: currentToken, target: $0.insertText) } ?? ""
            return SQLCompletionContext(
                suggestions: sugs,
                ghostText: ghost,
                guideTitle: "\(guideTitle) · Operatör",
                guideRule: guideRule,
                stepHint: "Karşılaştırma operatörü seçin (Tab)"
            )
        }

        // Otherwise, if typing a column name or AND/OR
        if !currentToken.isEmpty {
            let lower = currentToken.lowercased()
            var sugs: [SQLSuggestion] = []
            if "and".hasPrefix(lower) {
                sugs.append(SQLSuggestion(label: "AND", insertText: "AND ", detail: "Ve koşulu ekle", kind: .keyword, replaceLength: currentToken.utf16.count))
            }
            if "or".hasPrefix(lower) {
                sugs.append(SQLSuggestion(label: "OR", insertText: "OR ", detail: "Veya koşulu ekle", kind: .keyword, replaceLength: currentToken.utf16.count))
            }
            if "order".hasPrefix(lower) {
                sugs.append(SQLSuggestion(label: "ORDER BY", insertText: "ORDER BY ", detail: "Sıralama ekle", kind: .keyword, replaceLength: currentToken.utf16.count))
            }
            if "group".hasPrefix(lower) {
                sugs.append(SQLSuggestion(label: "GROUP BY", insertText: "GROUP BY ", detail: "Gruplama ekle", kind: .keyword, replaceLength: currentToken.utf16.count))
            }
            if "limit".hasPrefix(lower) {
                sugs.append(SQLSuggestion(label: "LIMIT", insertText: "LIMIT ", detail: "Limit ekle", kind: .keyword, replaceLength: currentToken.utf16.count))
            }
            if !sugs.isEmpty {
                let ghost = computeGhostSuffix(typed: currentToken, target: sugs[0].insertText)
                return SQLCompletionContext(suggestions: sugs, ghostText: ghost, guideTitle: guideTitle, guideRule: guideRule, currentStepHint: "Tab ile tamamlayın")
            }
        }

        return .empty
    }

    // MARK: - Table / Column / JOIN Context Builders
    private static func makeTableContext(
        token: String,
        tables: [TableInfo],
        autoSuffix: String,
        guideTitle: String,
        guideRule: String,
        stepHint: String
    ) -> SQLCompletionContext {
        let lower = token.lowercased()
        let filtered = tables.filter {
            lower.isEmpty || $0.name.lowercased().hasPrefix(lower) || $0.name.lowercased().contains(lower)
        }
        let sugs = filtered.map { tbl in
            SQLSuggestion(
                label: tbl.name,
                insertText: "\(tbl.name)\(autoSuffix)",
                detail: "\(tbl.columns.count) sütun · \(tbl.rowCount) satır",
                kind: .table,
                replaceLength: token.utf16.count
            )
        }
        let ghost = sugs.first.map { computeGhostSuffix(typed: token, target: $0.label) } ?? ""
        return SQLCompletionContext(
            suggestions: sugs,
            ghostText: ghost,
            guideTitle: guideTitle,
            guideRule: guideRule,
            currentStepHint: stepHint
        )
    }

    private static func makeJoinTableContext(
        token: String,
        activeTables: [TableInfo],
        allTables: [TableInfo],
        guideRule: String
    ) -> SQLCompletionContext {
        let lower = token.lowercased()
        var sugs: [SQLSuggestion] = []
        var addedTables = Set<String>()

        // 1. Prioritize FK-related tables with automatic ON clause!
        for active in activeTables {
            for fk in active.foreignKeys where !addedTables.contains(fk.toTable) {
                if lower.isEmpty || fk.toTable.lowercased().hasPrefix(lower) || fk.toTable.lowercased().contains(lower) {
                    addedTables.insert(fk.toTable)
                    sugs.append(SQLSuggestion(
                        label: "\(fk.toTable) (FK)",
                        insertText: "\(fk.toTable) ON \(active.name).\(fk.fromColumn) = \(fk.toTable).\(fk.toColumn) ",
                        detail: "ON \(active.name).\(fk.fromColumn) = \(fk.toTable).\(fk.toColumn)",
                        kind: .table,
                        replaceLength: token.utf16.count
                    ))
                }
            }
            for other in allTables where !addedTables.contains(other.name) {
                for fk in other.foreignKeys where fk.toTable == active.name {
                    if lower.isEmpty || other.name.lowercased().hasPrefix(lower) || other.name.lowercased().contains(lower) {
                        addedTables.insert(other.name)
                        sugs.append(SQLSuggestion(
                            label: "\(other.name) (FK)",
                            insertText: "\(other.name) ON \(active.name).\(fk.toColumn) = \(other.name).\(fk.fromColumn) ",
                            detail: "ON \(active.name).\(fk.toColumn) = \(other.name).\(fk.fromColumn)",
                            kind: .table,
                            replaceLength: token.utf16.count
                        ))
                    }
                }
            }
        }

        // 2. Remaining tables
        for tbl in allTables where !addedTables.contains(tbl.name) {
            if lower.isEmpty || tbl.name.lowercased().hasPrefix(lower) || tbl.name.lowercased().contains(lower) {
                sugs.append(SQLSuggestion(
                    label: tbl.name,
                    insertText: "\(tbl.name) ON ",
                    detail: "\(tbl.columns.count) sütun",
                    kind: .table,
                    replaceLength: token.utf16.count
                ))
            }
        }

        let ghost = sugs.first.map { computeGhostSuffix(typed: token, target: $0.insertText) } ?? ""
        return SQLCompletionContext(
            suggestions: sugs,
            ghostText: ghost,
            guideTitle: "JOIN · İlişkili Tablo Seçimi",
            guideRule: guideRule,
            currentStepHint: "Tablo seçin (FK ilişkisi varsa ON koşulu otomatik tamamlanır)"
        )
    }

    private static func makeColumnContext(
        token: String,
        activeTables: [TableInfo],
        allTables: [TableInfo],
        autoSuffix: String,
        preferPrimaryKey: Bool,
        guideTitle: String,
        guideRule: String,
        stepHint: String
    ) -> SQLCompletionContext {
        let lower = token.lowercased()
        let pool = activeTables.isEmpty ? Array(allTables.prefix(2)) : activeTables
        let qualify = activeTables.count > 1

        var cols: [(table: TableInfo, col: ColumnInfo)] = []
        for tbl in pool {
            for col in tbl.columns {
                cols.append((tbl, col))
            }
        }
        if preferPrimaryKey {
            cols.sort { a, b in
                if a.col.isPrimaryKey != b.col.isPrimaryKey { return a.col.isPrimaryKey }
                return a.col.cid < b.col.cid
            }
        }

        let filtered = cols.filter { pair in
            let full = qualify ? "\(pair.table.name).\(pair.col.name)" : pair.col.name
            return lower.isEmpty
                || pair.col.name.lowercased().hasPrefix(lower)
                || full.lowercased().hasPrefix(lower)
                || pair.col.name.lowercased().contains(lower)
        }

        let sugs = filtered.map { pair -> SQLSuggestion in
            let name = qualify ? "\(pair.table.name).\(pair.col.name)" : pair.col.name
            var tag = pair.col.type
            if pair.col.isPrimaryKey { tag = "PK · \(tag)" }
            else if pair.table.isForeignKey(pair.col.name) { tag = "FK · \(tag)" }
            return SQLSuggestion(
                label: name,
                insertText: "\(name)\(autoSuffix)",
                detail: tag,
                kind: .column,
                replaceLength: token.utf16.count
            )
        }

        let ghost = sugs.first.map { computeGhostSuffix(typed: token, target: $0.label) } ?? ""
        return SQLCompletionContext(
            suggestions: sugs,
            ghostText: ghost,
            guideTitle: guideTitle,
            guideRule: guideRule,
            currentStepHint: stepHint
        )
    }

    // MARK: - Low-level Text Parsing Helpers
    private static func isInsideStringOrComment(_ s: String) -> Bool {
        var inSingleQuote = false
        let chars = Array(s)
        var i = 0
        while i < chars.count {
            if !inSingleQuote && chars[i] == "-" && i + 1 < chars.count && chars[i + 1] == "-" {
                // Inside line comment until newline
                if let nl = chars[i...].firstIndex(of: "\n") {
                    i = nl + 1
                    continue
                } else {
                    return true
                }
            }
            if chars[i] == "'" {
                inSingleQuote.toggle()
            }
            i += 1
        }
        return inSingleQuote
    }

    private static func splitTrailingToken(_ s: String) -> (before: String, token: String) {
        var idx = s.endIndex
        while idx > s.startIndex {
            let prev = s.index(before: idx)
            let ch = s[prev]
            if ch.isLetter || ch.isNumber || ch == "_" || ch == "." {
                idx = prev
            } else {
                break
            }
        }
        return (String(s[..<idx]), String(s[idx...]))
    }

    private static func tokenize(_ s: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        for ch in s {
            if ch.isWhitespace {
                if !current.isEmpty { tokens.append(current.uppercased()); current = "" }
            } else if ch == "," || ch == "=" || ch == "(" || ch == ")" {
                if !current.isEmpty { tokens.append(current.uppercased()); current = "" }
                tokens.append(String(ch))
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { tokens.append(current.uppercased()) }
        return tokens
    }

    private static func detectActiveTables(in statement: String, allTables: [TableInfo]) -> [String] {
        let pattern = "\\b(?:UPDATE|FROM|INTO|JOIN)\\s+\"?([A-Za-z_][A-Za-z0-9_]*)\"?"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let ns = statement as NSString
        let matches = regex.matches(in: statement, range: NSRange(location: 0, length: ns.length))
        var found: [String] = []
        let validNames = Set(allTables.map { $0.name.lowercased() })
        for m in matches where m.numberOfRanges >= 2 {
            let raw = ns.substring(with: m.range(at: 1))
            if validNames.contains(raw.lowercased()), !found.contains(where: { $0.caseInsensitiveCompare(raw) == .orderedSame }) {
                found.append(raw)
            }
        }
        return found
    }

    private static func computeGhostSuffix(typed: String, target: String) -> String {
        if typed.isEmpty { return target }
        if target.lowercased().hasPrefix(typed.lowercased()) {
            return String(target.dropFirst(typed.count))
        }
        return ""
    }
}
