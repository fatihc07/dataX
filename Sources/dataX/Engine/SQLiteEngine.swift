import Foundation
import SQLite3

public enum SQLiteEngineError: LocalizedError {
    case notOpen
    case openFailed(String)
    case prepareFailed(String)
    case executionFailed(String)
    case importFailed(String)

    public var errorDescription: String? {
        switch self {
        case .notOpen: return "Açık bir veritabanı yok."
        case .openFailed(let msg): return "Veritabanı açılamadı: \(msg)"
        case .prepareFailed(let msg): return "SQL sözdizimi hatası: \(msg)"
        case .executionFailed(let msg): return "SQL çalıştırma hatası: \(msg)"
        case .importFailed(let msg): return "İçe aktarma hatası: \(msg)"
        }
    }
}

/// High-performance, thread-safe native SQLite3 engine.
/// All I/O and query execution happen on a dedicated serial background queue so the UI stays 120fps responsive.
public final class SQLiteEngine: @unchecked Sendable {
    private var db: OpaquePointer?
    private var currentPath: String = ":memory:"
    private let queue = DispatchQueue(label: "com.datax.sqlite.engine", qos: .userInitiated)
    private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public init() {}

    deinit {
        closeSync()
    }

    private func lastErrorMessage() -> String {
        guard let db else { return "Bilinmeyen hata" }
        if let cStr = sqlite3_errmsg(db) {
            return String(cString: cStr)
        }
        return "Bilinmeyen SQLite hatası"
    }

    private func closeSync() {
        if let db {
            sqlite3_close_v2(db)
            self.db = nil
        }
    }

    public func openDatabase(at path: String) async throws -> DatabaseMetadata {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                self.closeSync()
                var handle: OpaquePointer?
                let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
                let rc = sqlite3_open_v2(path, &handle, flags, nil)
                guard rc == SQLITE_OK, let opened = handle else {
                    let msg = handle.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "Kod: \(rc)"
                    if let handle { sqlite3_close_v2(handle) }
                    continuation.resume(throwing: SQLiteEngineError.openFailed(msg))
                    return
                }
                self.db = opened
                self.currentPath = path
                self.applyPerformancePragmas(opened)
                let meta = self.readMetadataSync()
                continuation.resume(returning: meta)
            }
        }
    }

    private func applyPerformancePragmas(_ handle: OpaquePointer) {
        // Optimize for large datasets without burning RAM/CPU:
        // - 32 MB page cache
        // - 256 MB memory-mapped I/O for instant large-table reads
        // - Temp structures in memory
        // - Foreign keys enabled for relational integrity
        let pragmas = [
            "PRAGMA foreign_keys = ON;",
            "PRAGMA cache_size = -32000;",
            "PRAGMA mmap_size = 268435456;",
            "PRAGMA temp_store = MEMORY;",
            "PRAGMA busy_timeout = 5000;"
        ]
        for p in pragmas {
            sqlite3_exec(handle, p, nil, nil, nil)
        }
    }

    private func readMetadataSync() -> DatabaseMetadata {
        let isMemory = currentPath == ":memory:"
        let fileName = isMemory ? "Bellek İçi (Yeni DB)" : URL(fileURLWithPath: currentPath).lastPathComponent
        var size: Int64 = 0
        if !isMemory, let attrs = try? FileManager.default.attributesOfItem(atPath: currentPath),
           let num = attrs[.size] as? NSNumber {
            size = num.int64Value
        }
        let version = String(cString: sqlite3_libversion())
        let journal = (try? singleStringPragma("PRAGMA journal_mode;")) ?? "delete"
        let pageSize = Int((try? singleIntPragma("PRAGMA page_size;")) ?? 4096)
        return DatabaseMetadata(
            path: currentPath,
            fileName: fileName,
            fileSizeBytes: size,
            sqliteVersion: version,
            journalMode: journal.uppercased(),
            pageSize: pageSize,
            isInMemory: isMemory
        )
    }

    public func getMetadata() async -> DatabaseMetadata {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: self.readMetadataSync())
            }
        }
    }

    private func singleStringPragma(_ sql: String) throws -> String {
        let res = try executeSingleStatementSync(sql, maxRows: 1)
        return res.rows.first?.first?.displayString ?? ""
    }

    private func singleIntPragma(_ sql: String) throws -> Int64 {
        let res = try executeSingleStatementSync(sql, maxRows: 1)
        if case .integer(let v) = res.rows.first?.first { return v }
        return 0
    }

    public func loadSchema() async throws -> (tables: [TableInfo], indexes: [IndexInfo], metadata: DatabaseMetadata) {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    guard self.db != nil else { throw SQLiteEngineError.notOpen }
                    let objectsRes = try self.executeSingleStatementSync(
                        """
                        SELECT name, type, sql
                        FROM sqlite_master
                        WHERE type IN ('table', 'view')
                          AND name NOT LIKE 'sqlite_%'
                        ORDER BY type ASC, name ASC;
                        """,
                        maxRows: 5000
                    )

                    var tables: [TableInfo] = []
                    for row in objectsRes.rows {
                        guard row.count >= 3 else { continue }
                        let name = row[0].displayString
                        let type = row[1].displayString
                        let createSQL = row[2].isNull ? nil : row[2].displayString
                        let escaped = Self.quoteIdent(name)

                        // Single-column UNIQUE indexes via PRAGMA index_list + index_info
                        var uniqueSingleColumns = Set<String>()
                        if type == "table",
                           let idxList = try? self.executeSingleStatementSync("PRAGMA index_list(\(escaped));", maxRows: 200) {
                            for iRow in idxList.rows where iRow.count >= 3 {
                                let idxName = iRow[1].displayString
                                let isUnique = iRow[2].displayString == "1"
                                if isUnique,
                                   let idxInfo = try? self.executeSingleStatementSync("PRAGMA index_info(\(Self.quoteIdent(idxName)));", maxRows: 50),
                                   idxInfo.rows.count == 1,
                                   idxInfo.rows[0].count >= 3 {
                                    uniqueSingleColumns.insert(idxInfo.rows[0][2].displayString)
                                }
                            }
                        }

                        // Columns via PRAGMA table_info
                        let colRes = try self.executeSingleStatementSync("PRAGMA table_info(\(escaped));", maxRows: 1000)
                        var columns: [ColumnInfo] = []
                        for cRow in colRes.rows where cRow.count >= 6 {
                            let cid = Int(cRow[0].displayString) ?? 0
                            let colName = cRow[1].displayString
                            let colType = cRow[2].displayString.isEmpty ? "ANY" : cRow[2].displayString.uppercased()
                            let notNull = cRow[3].displayString == "1"
                            let defVal = cRow[4].isNull ? nil : cRow[4].displayString
                            let pkIdx = Int(cRow[5].displayString) ?? 0
                            columns.append(ColumnInfo(
                                cid: cid,
                                name: colName,
                                type: colType,
                                notNull: notNull,
                                defaultValue: defVal,
                                pkIndex: pkIdx,
                                isUnique: uniqueSingleColumns.contains(colName)
                            ))
                        }

                        // Foreign keys via PRAGMA foreign_key_list
                        var fks: [ForeignKeyInfo] = []
                        if type == "table" {
                            let fkRes = try self.executeSingleStatementSync("PRAGMA foreign_key_list(\(escaped));", maxRows: 500)
                            for fkRow in fkRes.rows where fkRow.count >= 7 {
                                let fkId = "\(name)-\(fkRow[0].displayString)-\(fkRow[1].displayString)"
                                let toTable = fkRow[2].displayString
                                let fromCol = fkRow[3].displayString
                                let toCol = fkRow[4].isNull || fkRow[4].displayString.isEmpty ? "id" : fkRow[4].displayString
                                let onUpdate = fkRow[5].displayString
                                let onDelete = fkRow[6].displayString
                                fks.append(ForeignKeyInfo(
                                    id: fkId,
                                    fromTable: name,
                                    fromColumn: fromCol,
                                    toTable: toTable,
                                    toColumn: toCol,
                                    onUpdate: onUpdate,
                                    onDelete: onDelete
                                ))
                            }
                        }

                        // Fast row count
                        var count = 0
                        if let cntRes = try? self.executeSingleStatementSync("SELECT COUNT(*) FROM \(escaped);", maxRows: 1),
                           case .integer(let v) = cntRes.rows.first?.first {
                            count = Int(v)
                        }

                        tables.append(TableInfo(
                            name: name,
                            type: type,
                            columns: columns,
                            foreignKeys: fks,
                            rowCount: count,
                            createSQL: createSQL
                        ))
                    }

                    // Indexes
                    let idxRes = try self.executeSingleStatementSync(
                        """
                        SELECT name, tbl_name, sql
                        FROM sqlite_master
                        WHERE type = 'index' AND name NOT LIKE 'sqlite_%'
                        ORDER BY tbl_name, name;
                        """,
                        maxRows: 2000
                    )
                    var indexes: [IndexInfo] = []
                    for row in idxRes.rows where row.count >= 3 {
                        let sqlStr = row[2].isNull ? nil : row[2].displayString
                        indexes.append(IndexInfo(
                            name: row[0].displayString,
                            tableName: row[1].displayString,
                            isUnique: sqlStr?.uppercased().contains("UNIQUE") ?? false,
                            sql: sqlStr
                        ))
                    }

                    let meta = self.readMetadataSync()
                    continuation.resume(returning: (tables, indexes, meta))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    public func fetchTablePage(
        table: String,
        searchText: String = "",
        columns: [ColumnInfo] = [],
        sortColumn: String? = nil,
        sortAscending: Bool = true,
        limit: Int = 500,
        offset: Int = 0
    ) async throws -> (result: QueryResult, totalFilteredCount: Int) {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    let quotedTable = Self.quoteIdent(table)
                    var whereClause = ""
                    let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty && !columns.isEmpty {
                        let escapedSearch = trimmed.replacingOccurrences(of: "'", with: "''")
                        let conditions = columns.map { "CAST(\(Self.quoteIdent($0.name)) AS TEXT) LIKE '%\(escapedSearch)%'" }
                        whereClause = "WHERE " + conditions.joined(separator: " OR ")
                    }

                    var orderClause = ""
                    if let sortCol = sortColumn {
                        orderClause = "ORDER BY \(Self.quoteIdent(sortCol)) \(sortAscending ? "ASC" : "DESC")"
                    }

                    let countSQL = "SELECT COUNT(*) FROM \(quotedTable) \(whereClause);"
                    let cntRes = try self.executeSingleStatementSync(countSQL, maxRows: 1)
                    var total = 0
                    if case .integer(let v) = cntRes.rows.first?.first {
                        total = Int(v)
                    }

                    let dataSQL = "SELECT * FROM \(quotedTable) \(whereClause) \(orderClause) LIMIT \(limit) OFFSET \(offset);"
                    let result = try self.executeSingleStatementSync(dataSQL, maxRows: limit)
                    continuation.resume(returning: (result, total))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Executes one or multiple semicolon-separated SQL statements. Returns the last meaningful result.
    public func executeScript(_ sql: String, maxRows: Int = 20_000) async throws -> QueryResult {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    guard let db = self.db else { throw SQLiteEngineError.notOpen }
                    let start = CFAbsoluteTimeGetCurrent()
                    let cString = sql.utf8CString
                    var lastResult = QueryResult.empty
                    var totalAffected = 0
                    var statementsRun = 0

                    try cString.withUnsafeBufferPointer { buffer in
                        guard var ptr = buffer.baseAddress else { return }
                        let end = ptr.advanced(by: buffer.count - 1) // exclude null terminator

                        while ptr < end {
                            var stmt: OpaquePointer?
                            var tail: UnsafePointer<CChar>?
                            let rc = sqlite3_prepare_v2(db, ptr, -1, &stmt, &tail)
                            if rc != SQLITE_OK {
                                throw SQLiteEngineError.prepareFailed(self.lastErrorMessage())
                            }
                            defer {
                                if let stmt { sqlite3_finalize(stmt) }
                            }

                            if let stmt {
                                statementsRun += 1
                                let colCount = Int(sqlite3_column_count(stmt))
                                if colCount > 0 {
                                    var colNames: [String] = []
                                    colNames.reserveCapacity(colCount)
                                    for i in 0..<colCount {
                                        let name = sqlite3_column_name(stmt, Int32(i)).map { String(cString: $0) } ?? "col_\(i)"
                                        colNames.append(name)
                                    }

                                    var rows: [[CellValue]] = []
                                    var truncated = false
                                    while true {
                                        let stepRc = sqlite3_step(stmt)
                                        if stepRc == SQLITE_ROW {
                                            if rows.count >= maxRows {
                                                truncated = true
                                                break
                                            }
                                            var row: [CellValue] = []
                                            row.reserveCapacity(colCount)
                                            for i in 0..<colCount {
                                                row.append(Self.readCell(stmt: stmt, index: Int32(i)))
                                            }
                                            rows.append(row)
                                        } else if stepRc == SQLITE_DONE {
                                            break
                                        } else {
                                            throw SQLiteEngineError.executionFailed(self.lastErrorMessage())
                                        }
                                    }

                                    let elapsed = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
                                    let msg = truncated
                                        ? "Bellek koruması: İlk \(maxRows) satır gösteriliyor. LIMIT kullanabilirsiniz."
                                        : nil
                                    lastResult = QueryResult(
                                        columns: colNames,
                                        rows: rows,
                                        affectedRows: rows.count,
                                        executionTimeMs: elapsed,
                                        sql: sql,
                                        message: msg
                                    )
                                } else {
                                    let stepRc = sqlite3_step(stmt)
                                    if stepRc != SQLITE_DONE && stepRc != SQLITE_ROW {
                                        throw SQLiteEngineError.executionFailed(self.lastErrorMessage())
                                    }
                                    totalAffected += Int(sqlite3_changes(db))
                                }
                            }

                            if let nextTail = tail, nextTail > ptr {
                                ptr = nextTail
                            } else {
                                break
                            }
                        }
                    }

                    let elapsed = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
                    if lastResult.columns.isEmpty {
                        lastResult = QueryResult(
                            columns: [],
                            rows: [],
                            affectedRows: totalAffected,
                            executionTimeMs: elapsed,
                            sql: sql,
                            message: "\(statementsRun) ifade başarıyla çalıştırıldı (\(totalAffected) satır etkilendi)."
                        )
                    }
                    continuation.resume(returning: lastResult)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func executeSingleStatementSync(_ sql: String, maxRows: Int) throws -> QueryResult {
        guard let db else { throw SQLiteEngineError.notOpen }
        let start = CFAbsoluteTimeGetCurrent()
        var stmt: OpaquePointer?
        let rc = sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        guard rc == SQLITE_OK, let statement = stmt else {
            throw SQLiteEngineError.prepareFailed(lastErrorMessage())
        }
        defer { sqlite3_finalize(statement) }

        let colCount = Int(sqlite3_column_count(statement))
        var colNames: [String] = []
        colNames.reserveCapacity(colCount)
        for i in 0..<colCount {
            let name = sqlite3_column_name(statement, Int32(i)).map { String(cString: $0) } ?? "col_\(i)"
            colNames.append(name)
        }

        var rows: [[CellValue]] = []
        while true {
            let stepRc = sqlite3_step(statement)
            if stepRc == SQLITE_ROW {
                if rows.count >= maxRows { break }
                var row: [CellValue] = []
                row.reserveCapacity(colCount)
                for i in 0..<colCount {
                    row.append(Self.readCell(stmt: statement, index: Int32(i)))
                }
                rows.append(row)
            } else if stepRc == SQLITE_DONE {
                break
            } else {
                throw SQLiteEngineError.executionFailed(lastErrorMessage())
            }
        }

        let elapsed = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
        return QueryResult(
            columns: colNames,
            rows: rows,
            affectedRows: colCount == 0 ? Int(sqlite3_changes(db)) : rows.count,
            executionTimeMs: elapsed,
            sql: sql,
            message: nil
        )
    }

    private static func readCell(stmt: OpaquePointer, index: Int32) -> CellValue {
        let type = sqlite3_column_type(stmt, index)
        switch type {
        case SQLITE_NULL:
            return .null
        case SQLITE_INTEGER:
            return .integer(sqlite3_column_int64(stmt, index))
        case SQLITE_FLOAT:
            return .double(sqlite3_column_double(stmt, index))
        case SQLITE_TEXT:
            if let ptr = sqlite3_column_text(stmt, index) {
                return .text(String(cString: ptr))
            }
            return .text("")
        case SQLITE_BLOB:
            let bytes = Int(sqlite3_column_bytes(stmt, index))
            return .blob(bytes)
        default:
            return .null
        }
    }

    // MARK: - High-speed Streaming CSV Importer
    public func importCSV(from url: URL, tableName: String) async throws -> Int {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    guard let db = self.db else { throw SQLiteEngineError.notOpen }
                    let content = try String(contentsOf: url, encoding: .utf8)
                    let lines = content.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                    guard let headerLine = lines.first else {
                        throw SQLiteEngineError.importFailed("CSV dosyası boş.")
                    }

                    // Auto-detect delimiter (comma or semicolon)
                    let commaCount = headerLine.filter { $0 == "," }.count
                    let semiCount = headerLine.filter { $0 == ";" }.count
                    let delimiter: Character = semiCount > commaCount ? ";" : ","

                    let rawHeaders = Self.parseCSVLine(headerLine, delimiter: delimiter)
                    let headers = rawHeaders.enumerated().map { idx, h -> String in
                        let cleaned = h.trimmingCharacters(in: .whitespacesAndNewlines)
                            .replacingOccurrences(of: " ", with: "_")
                        return cleaned.isEmpty ? "col_\(idx + 1)" : cleaned
                    }

                    // Infer column types from first 50 rows
                    let sampleEnd = min(lines.count, 51)
                    var isIntCol = Array(repeating: true, count: headers.count)
                    var isRealCol = Array(repeating: true, count: headers.count)
                    var hasAnyValue = Array(repeating: false, count: headers.count)

                    if sampleEnd > 1 {
                        for i in 1..<sampleEnd {
                            let vals = Self.parseCSVLine(lines[i], delimiter: delimiter)
                            for c in 0..<min(vals.count, headers.count) {
                                let v = vals[c].trimmingCharacters(in: .whitespacesAndNewlines)
                                if v.isEmpty { continue }
                                hasAnyValue[c] = true
                                if Int64(v) == nil { isIntCol[c] = false }
                                if Double(v) == nil { isRealCol[c] = false }
                            }
                        }
                    }

                    let colDefs = headers.enumerated().map { idx, name -> String in
                        let sqlType: String
                        if !hasAnyValue[idx] { sqlType = "TEXT" }
                        else if isIntCol[idx] { sqlType = "INTEGER" }
                        else if isRealCol[idx] { sqlType = "REAL" }
                        else { sqlType = "TEXT" }
                        return "\(Self.quoteIdent(name)) \(sqlType)"
                    }

                    let safeTable = Self.quoteIdent(tableName)
                    let createSQL = "CREATE TABLE IF NOT EXISTS \(safeTable) (\(colDefs.joined(separator: ", ")));"
                    guard sqlite3_exec(db, createSQL, nil, nil, nil) == SQLITE_OK else {
                        throw SQLiteEngineError.importFailed(self.lastErrorMessage())
                    }

                    let placeholders = Array(repeating: "?", count: headers.count).joined(separator: ", ")
                    let insertSQL = "INSERT INTO \(safeTable) (\(headers.map { Self.quoteIdent($0) }.joined(separator: ", "))) VALUES (\(placeholders));"

                    var stmt: OpaquePointer?
                    guard sqlite3_prepare_v2(db, insertSQL, -1, &stmt, nil) == SQLITE_OK, let statement = stmt else {
                        throw SQLiteEngineError.importFailed(self.lastErrorMessage())
                    }
                    defer { sqlite3_finalize(statement) }

                    sqlite3_exec(db, "BEGIN TRANSACTION;", nil, nil, nil)
                    var inserted = 0
                    for i in 1..<lines.count {
                        let vals = Self.parseCSVLine(lines[i], delimiter: delimiter)
                        sqlite3_reset(statement)
                        sqlite3_clear_bindings(statement)
                        for c in 0..<headers.count {
                            let paramIdx = Int32(c + 1)
                            let raw = c < vals.count ? vals[c].trimmingCharacters(in: .whitespacesAndNewlines) : ""
                            if raw.isEmpty {
                                sqlite3_bind_null(statement, paramIdx)
                            } else if isIntCol[c], let intVal = Int64(raw) {
                                sqlite3_bind_int64(statement, paramIdx, intVal)
                            } else if isRealCol[c], let dblVal = Double(raw) {
                                sqlite3_bind_double(statement, paramIdx, dblVal)
                            } else {
                                sqlite3_bind_text(statement, paramIdx, raw, -1, self.SQLITE_TRANSIENT)
                            }
                        }
                        if sqlite3_step(statement) == SQLITE_DONE {
                            inserted += 1
                        }
                    }
                    sqlite3_exec(db, "COMMIT;", nil, nil, nil)
                    continuation.resume(returning: inserted)
                } catch {
                    if let db = self.db { sqlite3_exec(db, "ROLLBACK;", nil, nil, nil) }
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    // MARK: - JSON Importer
    public func importJSON(from url: URL, tableName: String) async throws -> Int {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    guard let db = self.db else { throw SQLiteEngineError.notOpen }
                    let data = try Data(contentsOf: url)
                    guard let array = try JSONSerialization.jsonObject(with: data) as? [[String: Any]], !array.isEmpty else {
                        throw SQLiteEngineError.importFailed("JSON dosyası nesne dizisi ([{...}]) formatında olmalıdır.")
                    }

                    var keySet = Set<String>()
                    for obj in array.prefix(200) {
                        for k in obj.keys { keySet.insert(k) }
                    }
                    let headers = Array(keySet).sorted()
                    let safeTable = Self.quoteIdent(tableName)
                    let colDefs = headers.map { "\(Self.quoteIdent($0)) TEXT" }.joined(separator: ", ")
                    guard sqlite3_exec(db, "CREATE TABLE IF NOT EXISTS \(safeTable) (\(colDefs));", nil, nil, nil) == SQLITE_OK else {
                        throw SQLiteEngineError.importFailed(self.lastErrorMessage())
                    }

                    let placeholders = Array(repeating: "?", count: headers.count).joined(separator: ", ")
                    let insertSQL = "INSERT INTO \(safeTable) (\(headers.map { Self.quoteIdent($0) }.joined(separator: ", "))) VALUES (\(placeholders));"
                    var stmt: OpaquePointer?
                    guard sqlite3_prepare_v2(db, insertSQL, -1, &stmt, nil) == SQLITE_OK, let statement = stmt else {
                        throw SQLiteEngineError.importFailed(self.lastErrorMessage())
                    }
                    defer { sqlite3_finalize(statement) }

                    sqlite3_exec(db, "BEGIN TRANSACTION;", nil, nil, nil)
                    var count = 0
                    for obj in array {
                        sqlite3_reset(statement)
                        sqlite3_clear_bindings(statement)
                        for (idx, key) in headers.enumerated() {
                            let paramIdx = Int32(idx + 1)
                            guard let val = obj[key], !(val is NSNull) else {
                                sqlite3_bind_null(statement, paramIdx)
                                continue
                            }
                            if let num = val as? NSNumber {
                                if CFNumberIsFloatType(num) {
                                    sqlite3_bind_double(statement, paramIdx, num.doubleValue)
                                } else {
                                    sqlite3_bind_int64(statement, paramIdx, num.int64Value)
                                }
                            } else if let str = val as? String {
                                sqlite3_bind_text(statement, paramIdx, str, -1, self.SQLITE_TRANSIENT)
                            } else {
                                let str = String(describing: val)
                                sqlite3_bind_text(statement, paramIdx, str, -1, self.SQLITE_TRANSIENT)
                            }
                        }
                        if sqlite3_step(statement) == SQLITE_DONE { count += 1 }
                    }
                    sqlite3_exec(db, "COMMIT;", nil, nil, nil)
                    continuation.resume(returning: count)
                } catch {
                    if let db = self.db { sqlite3_exec(db, "ROLLBACK;", nil, nil, nil) }
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    // MARK: - Sample Relational Database (E-Commerce)
    public func createSampleDatabase(at path: String) async throws -> DatabaseMetadata {
        if FileManager.default.fileExists(atPath: path) {
            try? FileManager.default.removeItem(atPath: path)
        }
        _ = try await openDatabase(at: path)
        let seedSQL = """
        PRAGMA foreign_keys = ON;

        CREATE TABLE categories (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL UNIQUE,
            description TEXT
        );

        CREATE TABLE customers (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            full_name TEXT NOT NULL,
            email TEXT NOT NULL UNIQUE,
            city TEXT NOT NULL,
            tier TEXT NOT NULL DEFAULT 'Standard',
            created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
        );

        CREATE TABLE products (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            category_id INTEGER NOT NULL,
            sku TEXT NOT NULL UNIQUE,
            name TEXT NOT NULL,
            price REAL NOT NULL,
            stock INTEGER NOT NULL DEFAULT 0,
            FOREIGN KEY (category_id) REFERENCES categories(id) ON DELETE RESTRICT
        );

        CREATE TABLE orders (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            customer_id INTEGER NOT NULL,
            status TEXT NOT NULL DEFAULT 'pending',
            total_amount REAL NOT NULL DEFAULT 0,
            ordered_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
            FOREIGN KEY (customer_id) REFERENCES customers(id) ON DELETE CASCADE
        );

        CREATE TABLE order_items (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            order_id INTEGER NOT NULL,
            product_id INTEGER NOT NULL,
            quantity INTEGER NOT NULL,
            unit_price REAL NOT NULL,
            FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE,
            FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE RESTRICT
        );

        CREATE TABLE reviews (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            product_id INTEGER NOT NULL,
            customer_id INTEGER NOT NULL,
            rating INTEGER NOT NULL CHECK(rating BETWEEN 1 AND 5),
            comment TEXT,
            created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
            FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE,
            FOREIGN KEY (customer_id) REFERENCES customers(id) ON DELETE CASCADE
        );

        -- 1:1 İlişki Örneği (customer_id hem PK hem FK)
        CREATE TABLE customer_profiles (
            customer_id INTEGER PRIMARY KEY,
            phone TEXT,
            loyalty_points INTEGER NOT NULL DEFAULT 0,
            birth_year INTEGER,
            FOREIGN KEY (customer_id) REFERENCES customers(id) ON DELETE CASCADE
        );

        -- M:N İlişki ve Composite Primary Key Örneği
        CREATE TABLE tags (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            label TEXT NOT NULL UNIQUE
        );

        CREATE TABLE product_tags (
            product_id INTEGER NOT NULL,
            tag_id INTEGER NOT NULL,
            assigned_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
            PRIMARY KEY (product_id, tag_id),
            FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE,
            FOREIGN KEY (tag_id) REFERENCES tags(id) ON DELETE CASCADE
        );

        CREATE INDEX idx_products_category ON products(category_id);
        CREATE INDEX idx_orders_customer ON orders(customer_id);
        CREATE INDEX idx_order_items_order ON order_items(order_id);

        INSERT INTO categories (name, description) VALUES
            ('Bilgisayar', 'Dizüstü ve masaüstü iş istasyonları'),
            ('Aksesuar', 'Klavye, fare, monitör standı ve kablolar'),
            ('Ses Sistemleri', 'Stüdyo kulaklıkları ve hoparlörler'),
            ('Monitör', '4K ve 5K profesyonel ekranlar');

        INSERT INTO customers (full_name, email, city, tier) VALUES
            ('Ahmet Yılmaz', 'ahmet@example.com', 'İstanbul', 'VIP'),
            ('Zeynep Kaya', 'zeynep@example.com', 'Ankara', 'Pro'),
            ('Mehmet Demir', 'mehmet@example.com', 'İzmir', 'Standard'),
            ('Elif Çelik', 'elif@example.com', 'Bursa', 'VIP'),
            ('Can Öztürk', 'can@example.com', 'Antalya', 'Pro'),
            ('Selin Arslan', 'selin@example.com', 'İstanbul', 'Standard');

        INSERT INTO products (category_id, sku, name, price, stock) VALUES
            (1, 'MBP-14-M4', 'MacBook Pro 14 M4 Pro', 89999.0, 14),
            (1, 'MBA-15-M3', 'MacBook Air 15 M3', 54999.0, 28),
            (2, 'KEY-MECH-01', 'Mekanik Alüminyum Klavye', 4250.0, 65),
            (2, 'MSE-ERG-02', 'Kablosuz Ergonomik Mouse', 2890.0, 82),
            (3, 'AUD-PRO-99', 'Aktif Gürültü Engelleyici Kulaklık', 12490.0, 31),
            (4, 'MON-5K-27', '27 inç 5K Studio Ekran', 64500.0, 9),
            (4, 'MON-4K-32', '32 inç 4K IPS Monitör', 24900.0, 19);

        INSERT INTO orders (customer_id, status, total_amount) VALUES
            (1, 'completed', 94249.0),
            (2, 'shipped', 67390.0),
            (3, 'processing', 12490.0),
            (4, 'completed', 79899.0),
            (5, 'pending', 7140.0),
            (1, 'completed', 24900.0);

        INSERT INTO order_items (order_id, product_id, quantity, unit_price) VALUES
            (1, 1, 1, 89999.0),
            (1, 3, 1, 4250.0),
            (2, 6, 1, 64500.0),
            (2, 4, 1, 2890.0),
            (3, 5, 1, 12490.0),
            (4, 2, 1, 54999.0),
            (4, 7, 1, 24900.0),
            (5, 3, 1, 4250.0),
            (5, 4, 1, 2890.0),
            (6, 7, 1, 24900.0);

        INSERT INTO reviews (product_id, customer_id, rating, comment) VALUES
            (1, 1, 5, 'M4 Pro performansı ve pil ömrü olağanüstü.'),
            (6, 2, 5, 'Renk doğruluğu ve keskinlik harika.'),
            (5, 3, 4, 'Gürültü engelleme çok iyi, uzun kullanımda rahat.'),
            (2, 4, 5, 'İnce, sessiz ve çok hızlı.');

        INSERT INTO customer_profiles (customer_id, phone, loyalty_points, birth_year) VALUES
            (1, '+90 532 100 0001', 2450, 1992),
            (2, '+90 533 200 0002', 1120, 1995),
            (3, '+90 535 300 0003', 480, 1989),
            (4, '+90 536 400 0004', 3100, 1994);

        INSERT INTO tags (label) VALUES
            ('Yeni Sezon'),
            ('Profesyonel'),
            ('Kablosuz'),
            ('İndirimli'),
            ('Apple Silicon');

        INSERT INTO product_tags (product_id, tag_id) VALUES
            (1, 1), (1, 2), (1, 5),
            (2, 1), (2, 5),
            (3, 2), (3, 3),
            (4, 3), (4, 4),
            (5, 3),
            (6, 2), (7, 4);
        """
        _ = try await executeScript(seedSQL)
        return await getMetadata()
    }

    // MARK: - Helpers
    public static func quoteIdent(_ identifier: String) -> String {
        "\"\(identifier.replacingOccurrences(of: "\"", with: "\"\""))\""
    }

    public static func parseCSVLine(_ line: String, delimiter: Character) -> [String] {
        var result: [String] = []
        var current = ""
        var inQuotes = false
        let chars = Array(line)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch == "\"" {
                if inQuotes && i + 1 < chars.count && chars[i + 1] == "\"" {
                    current.append("\"")
                    i += 1
                } else {
                    inQuotes.toggle()
                }
            } else if ch == delimiter && !inQuotes {
                result.append(current)
                current = ""
            } else {
                current.append(ch)
            }
            i += 1
        }
        result.append(current)
        return result
    }

    public static func exportResultToCSV(_ result: QueryResult) -> String {
        func escape(_ s: String) -> String {
            if s.contains(",") || s.contains("\"") || s.contains("\n") {
                return "\"\(s.replacingOccurrences(of: "\"", with: "\"\""))\""
            }
            return s
        }
        var lines: [String] = []
        lines.append(result.columns.map(escape).joined(separator: ","))
        for row in result.rows {
            lines.append(row.map { $0.isNull ? "" : escape($0.displayString) }.joined(separator: ","))
        }
        return lines.joined(separator: "\n")
    }

    public static func exportResultToJSON(_ result: QueryResult) -> String {
        var objs: [[String: Any]] = []
        for row in result.rows {
            var dict: [String: Any] = [:]
            for (i, col) in result.columns.enumerated() where i < row.count {
                switch row[i] {
                case .null: dict[col] = NSNull()
                case .integer(let v): dict[col] = v
                case .double(let v): dict[col] = v
                case .text(let s): dict[col] = s
                case .blob(let n): dict[col] = "<BLOB \(n) bytes>"
                }
            }
            objs.append(dict)
        }
        if let data = try? JSONSerialization.data(withJSONObject: objs, options: [.prettyPrinted, .sortedKeys]),
           let str = String(data: data, encoding: .utf8) {
            return str
        }
        return "[]"
    }
}
