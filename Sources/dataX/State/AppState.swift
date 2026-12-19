import Foundation
import SwiftUI
import AppKit
import UniformTypeIdentifiers

@MainActor
public final class AppState: ObservableObject {
    public let engine = SQLiteEngine()

    @Published public var metadata: DatabaseMetadata?
    @Published public var tables: [TableInfo] = []
    @Published public var indexes: [IndexInfo] = []
    @Published public var selectedTableName: String?
    @Published public var activeMode: AppMode = .browser

    // Table Browser state
    @Published public var browserResult: QueryResult = .empty
    @Published public var browserTotalCount: Int = 0
    @Published public var browserSearchText: String = ""
    @Published public var browserPage: Int = 0
    @Published public var browserPageSize: Int = 500
    @Published public var browserSortColumn: String?
    @Published public var browserSortAscending: Bool = true
    @Published public var selectedRowIndex: Int?
    @Published public var showSchemaInspector: Bool = false

    // SQL Editor state
    @Published public var sqlTabs: [SQLTab] = [
        SQLTab(
            title: "Sorgu 1",
            sql: """
            -- dataX SQL Editör (⌘ + Enter ile çalıştır)
            SELECT
                c.full_name AS musteri,
                o.id AS siparis_no,
                o.status AS durum,
                o.total_amount AS toplam_tutar
            FROM orders o
            JOIN customers c ON c.id = o.customer_id
            ORDER BY o.total_amount DESC
            LIMIT 50;
            """
        )
    ]
    @Published public var activeSQLTabID: UUID?
    @Published public var queryHistory: [QueryHistoryItem] = []

    // Status & busy indicator
    @Published public var isLoading: Bool = false
    @Published public var statusMessage: String = "Hazır"
    @Published public var errorMessage: String?

    private let lastDBPathKey = "dataX.lastDatabasePath"

    public init() {
        activeSQLTabID = sqlTabs.first?.id
        Task {
            await restoreLastOrSampleDatabase()
        }
    }

    public var selectedTable: TableInfo? {
        guard let name = selectedTableName else { return nil }
        return tables.first { $0.name == name }
    }

    public var allForeignKeys: [ForeignKeyInfo] {
        tables.flatMap { $0.foreignKeys }
    }

    public var activeSQLTabIndex: Int? {
        guard let id = activeSQLTabID else { return sqlTabs.indices.first }
        return sqlTabs.firstIndex { $0.id == id }
    }

    // MARK: - Database Lifecycle
    public func restoreLastOrSampleDatabase() async {
        if let savedPath = UserDefaults.standard.string(forKey: lastDBPathKey),
           FileManager.default.fileExists(atPath: savedPath) {
            await openDatabaseFile(url: URL(fileURLWithPath: savedPath))
            return
        }
        await loadDefaultSampleDatabase()
    }

    public func loadDefaultSampleDatabase() async {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("dataX", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let sampleURL = dir.appendingPathComponent("ornek_eticaret_v2.sqlite")

        isLoading = true
        defer { isLoading = false }
        do {
            if FileManager.default.fileExists(atPath: sampleURL.path) {
                metadata = try await engine.openDatabase(at: sampleURL.path)
            } else {
                metadata = try await engine.createSampleDatabase(at: sampleURL.path)
            }
            UserDefaults.standard.set(sampleURL.path, forKey: lastDBPathKey)
            await refreshSchema(selectFirstIfNeeded: true)
            statusMessage = "Veritabanı yüklendi: \(sampleURL.lastPathComponent)"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func resetSampleDatabase() async {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("dataX", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let sampleURL = dir.appendingPathComponent("ornek_eticaret_v2.sqlite")

        isLoading = true
        defer { isLoading = false }
        do {
            metadata = try await engine.createSampleDatabase(at: sampleURL.path)
            selectedTableName = nil
            await refreshSchema(selectFirstIfNeeded: true)
            statusMessage = "Örnek veritabanı sıfırlandı"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func openDatabaseFile(url: URL) async {
        let ext = url.pathExtension.lowercased()
        if ext == "csv" {
            await importCSVFile(url: url)
            return
        } else if ext == "json" {
            await importJSONFile(url: url)
            return
        } else if ext == "sql" {
            await importSQLFile(url: url)
            return
        }

        isLoading = true
        defer { isLoading = false }
        do {
            metadata = try await engine.openDatabase(at: url.path)
            UserDefaults.standard.set(url.path, forKey: lastDBPathKey)
            selectedTableName = nil
            browserPage = 0
            browserSearchText = ""
            browserSortColumn = nil
            await refreshSchema(selectFirstIfNeeded: true)
            statusMessage = "\(url.lastPathComponent) açıldı"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func createNewDatabaseFile() {
        let panel = NSSavePanel()
        panel.title = "Yeni SQLite Veritabanı Oluştur"
        panel.nameFieldStringValue = "yeni_veritabani.sqlite"
        panel.allowedContentTypes = [.database, .data]
        if panel.runModal() == .OK, let url = panel.url {
            Task {
                isLoading = true
                defer { isLoading = false }
                do {
                    if FileManager.default.fileExists(atPath: url.path) {
                        try? FileManager.default.removeItem(at: url)
                    }
                    metadata = try await engine.openDatabase(at: url.path)
                    UserDefaults.standard.set(url.path, forKey: lastDBPathKey)
                    selectedTableName = nil
                    browserResult = .empty
                    await refreshSchema(selectFirstIfNeeded: false)
                    statusMessage = "Yeni veritabanı oluşturuldu: \(url.lastPathComponent)"
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    public func presentOpenPanel() {
        let panel = NSOpenPanel()
        panel.title = "Veritabanı veya Veri Dosyası Aç (.sqlite, .db, .sql, .csv, .json)"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            Task { await openDatabaseFile(url: url) }
        }
    }

    public func importCSVFile(url: URL) async {
        isLoading = true
        defer { isLoading = false }
        let tableName = url.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: " ", with: "_")
            .replacingOccurrences(of: "-", with: "_")
        do {
            let count = try await engine.importCSV(from: url, tableName: tableName)
            await refreshSchema(selectFirstIfNeeded: false)
            selectedTableName = tableName
            await loadSelectedTablePage(resetPage: true)
            statusMessage = "CSV içe aktarıldı: '\(tableName)' tablosuna \(count) satır eklendi"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func importJSONFile(url: URL) async {
        isLoading = true
        defer { isLoading = false }
        let tableName = url.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: " ", with: "_")
            .replacingOccurrences(of: "-", with: "_")
        do {
            let count = try await engine.importJSON(from: url, tableName: tableName)
            await refreshSchema(selectFirstIfNeeded: false)
            selectedTableName = tableName
            await loadSelectedTablePage(resetPage: true)
            statusMessage = "JSON içe aktarıldı: '\(tableName)' tablosuna \(count) satır eklendi"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func importSQLFile(url: URL) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let sql = try String(contentsOf: url, encoding: .utf8)
            let res = try await engine.executeScript(sql)
            await refreshSchema(selectFirstIfNeeded: true)
            statusMessage = "\(url.lastPathComponent) çalıştırıldı (\(String(format: "%.1f", res.executionTimeMs)) ms)"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Schema & Table Browser
    public func refreshSchema(selectFirstIfNeeded: Bool = false) async {
        do {
            let loaded = try await engine.loadSchema()
            self.tables = loaded.tables
            self.indexes = loaded.indexes
            self.metadata = loaded.metadata

            if let current = selectedTableName, !tables.contains(where: { $0.name == current }) {
                selectedTableName = tables.first?.name
            } else if selectFirstIfNeeded && selectedTableName == nil {
                selectedTableName = tables.first?.name
            }

            if selectedTableName != nil {
                await loadSelectedTablePage(resetPage: false)
            } else {
                browserResult = .empty
                browserTotalCount = 0
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func selectTable(_ name: String) {
        selectedTableName = name
        browserPage = 0
        browserSearchText = ""
        browserSortColumn = nil
        selectedRowIndex = nil
        Task {
            await loadSelectedTablePage(resetPage: true)
        }
    }

    public func loadSelectedTablePage(resetPage: Bool = false) async {
        guard let table = selectedTable else { return }
        if resetPage { browserPage = 0 }
        selectedRowIndex = nil
        do {
            let offset = browserPage * browserPageSize
            let fetched = try await engine.fetchTablePage(
                table: table.name,
                searchText: browserSearchText,
                columns: table.columns,
                sortColumn: browserSortColumn,
                sortAscending: browserSortAscending,
                limit: browserPageSize,
                offset: offset
            )
            browserResult = fetched.result
            browserTotalCount = fetched.totalFilteredCount
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func toggleSort(column: String) {
        if browserSortColumn == column {
            browserSortAscending.toggle()
        } else {
            browserSortColumn = column
            browserSortAscending = true
        }
        Task { await loadSelectedTablePage(resetPage: true) }
    }

    // MARK: - SQL Editor Execution
    public func addSQLTab(initialSQL: String = "", title: String? = nil) {
        let tab = SQLTab(
            title: title ?? "Sorgu \(sqlTabs.count + 1)",
            sql: initialSQL
        )
        sqlTabs.append(tab)
        activeSQLTabID = tab.id
    }

    public func closeSQLTab(_ id: UUID) {
        guard sqlTabs.count > 1 else { return }
        sqlTabs.removeAll { $0.id == id }
        if activeSQLTabID == id {
            activeSQLTabID = sqlTabs.last?.id
        }
    }

    public func runActiveSQL(overrideSQL: String? = nil) async {
        guard let idx = activeSQLTabIndex else { return }
        let sqlToRun = (overrideSQL ?? sqlTabs[idx].sql).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sqlToRun.isEmpty else { return }

        isLoading = true
        defer { isLoading = false }
        do {
            let result = try await engine.executeScript(sqlToRun)
            sqlTabs[idx].lastResult = result
            sqlTabs[idx].lastError = nil
            queryHistory.insert(
                QueryHistoryItem(
                    sql: sqlToRun,
                    timestamp: Date(),
                    executionTimeMs: result.executionTimeMs,
                    rowCount: result.rows.isEmpty ? result.affectedRows : result.rows.count,
                    error: nil
                ),
                at: 0
            )
            if queryHistory.count > 100 { queryHistory.removeLast() }

            statusMessage = "Sorgu tamamlandı: \(String(format: "%.2f", result.executionTimeMs)) ms · \(result.rows.isEmpty ? "\(result.affectedRows) satır etkilendi" : "\(result.rows.count) satır")"

            let upper = sqlToRun.uppercased()
            if upper.contains("CREATE ") || upper.contains("DROP ") || upper.contains("ALTER ") ||
               upper.contains("INSERT ") || upper.contains("UPDATE ") || upper.contains("DELETE ") {
                await refreshSchema(selectFirstIfNeeded: false)
            }
        } catch {
            sqlTabs[idx].lastError = error.localizedDescription
            queryHistory.insert(
                QueryHistoryItem(
                    sql: sqlToRun,
                    timestamp: Date(),
                    executionTimeMs: 0,
                    rowCount: 0,
                    error: error.localizedDescription
                ),
                at: 0
            )
            statusMessage = "Sorgu hatası"
        }
    }

    public func dropTable(_ table: TableInfo) async {
        isLoading = true
        defer { isLoading = false }
        let kind = table.type == "view" ? "VIEW" : "TABLE"
        let quoted = SQLiteEngine.quoteIdent(table.name)
        let sql = """
        PRAGMA foreign_keys = OFF;
        DROP \(kind) IF EXISTS \(quoted);
        PRAGMA foreign_keys = ON;
        """
        do {
            _ = try await engine.executeScript(sql)
            if selectedTableName == table.name {
                selectedTableName = nil
                browserResult = .empty
                browserTotalCount = 0
            }
            await refreshSchema(selectFirstIfNeeded: true)
            statusMessage = "'\(table.name)' kalıcı olarak silindi"
        } catch {
            errorMessage = "'\(table.name)' silinemedi: \(error.localizedDescription)"
        }
    }

    // MARK: - Export Helpers
    public func exportResult(_ result: QueryResult, format: String, defaultName: String) {
        let panel = NSSavePanel()
        panel.title = "Sonuçları \(format.uppercased()) Olarak Dışa Aktar"
        panel.nameFieldStringValue = "\(defaultName).\(format)"
        if panel.runModal() == .OK, let url = panel.url {
            let content = format == "json"
                ? SQLiteEngine.exportResultToJSON(result)
                : SQLiteEngine.exportResultToCSV(result)
            do {
                try content.write(to: url, atomically: true, encoding: .utf8)
                statusMessage = "Dışa aktarıldı: \(url.lastPathComponent)"
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
