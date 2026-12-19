import Foundation

public enum AppMode: String, CaseIterable, Identifiable {
    case browser = "Tablolar"
    case crud = "CRUD"
    case join = "JOIN"
    case sql = "SQL Editör"
    case uml = "UML"
    case catalog = "Katalog"

    public var id: String { rawValue }

    public var systemImage: String {
        switch self {
        case .browser: return "tablecells"
        case .crud: return "slider.horizontal.3"
        case .join: return "circle.lefthalf.filled.righthalf.striped.horizontal"
        case .sql: return "terminal"
        case .uml: return "point.3.connected.trianglepath.dotted"
        case .catalog: return "globe.americas.fill"
        }
    }
}

public enum CRUDMode: String, CaseIterable, Identifiable {
    case select = "SELECT"
    case insert = "INSERT"
    case update = "UPDATE"
    case delete = "DELETE"

    public var id: String { rawValue }
}

public struct ColumnInfo: Identifiable, Hashable, Sendable {
    public let cid: Int
    public let name: String
    public let type: String
    public let notNull: Bool
    public let defaultValue: String?
    public let pkIndex: Int
    public let isUnique: Bool

    public var isPrimaryKey: Bool { pkIndex > 0 }
    public var id: String { "\(cid)-\(name)" }
}

public enum RelationshipCardinality: String, Hashable, Sendable {
    case oneToOne = "1:1"
    case oneToMany = "1:N"
    case manyToMany = "M:N"
}

public struct ForeignKeyInfo: Identifiable, Hashable, Sendable {
    public let id: String
    public let fromTable: String
    public let fromColumn: String
    public let toTable: String
    public let toColumn: String
    public let onUpdate: String
    public let onDelete: String
}

public struct IndexInfo: Identifiable, Hashable, Sendable {
    public let name: String
    public let tableName: String
    public let isUnique: Bool
    public let sql: String?

    public var id: String { name }
}

public struct TableInfo: Identifiable, Hashable, Sendable {
    public let name: String
    public let type: String // "table" or "view"
    public let columns: [ColumnInfo]
    public let foreignKeys: [ForeignKeyInfo]
    public let rowCount: Int
    public let createSQL: String?

    public var id: String { name }

    public var primaryKeyColumns: [ColumnInfo] {
        columns.filter { $0.isPrimaryKey }.sorted { $0.pkIndex < $1.pkIndex }
    }

    public var hasCompositePrimaryKey: Bool {
        primaryKeyColumns.count > 1
    }

    public func isForeignKey(_ columnName: String) -> Bool {
        foreignKeys.contains { $0.fromColumn == columnName }
    }

    /// Detects if a specific FK represents a 1:1 relationship (FK column is UNIQUE or the sole Primary Key).
    public func cardinality(for fk: ForeignKeyInfo) -> RelationshipCardinality {
        guard let col = columns.first(where: { $0.name == fk.fromColumn }) else { return .oneToMany }
        let isSolePK = col.isPrimaryKey && primaryKeyColumns.count == 1
        if isSolePK || col.isUnique {
            return .oneToOne
        }
        return .oneToMany
    }

    /// Detects if this table acts as a Many-to-Many (M:N) junction/bridge table.
    public var isJunctionTable: Bool {
        let distinctTargets = Set(foreignKeys.map(\.toTable))
        guard distinctTargets.count >= 2 else { return false }
        // Classic composite PK made of FKs (e.g. PRIMARY KEY (product_id, tag_id))
        if hasCompositePrimaryKey && primaryKeyColumns.allSatisfy({ isForeignKey($0.name) }) {
            return true
        }
        // Or a bridge table with surrogate id + 2+ FKs (e.g. order_items)
        let fkColCount = Set(foreignKeys.map(\.fromColumn)).count
        let nonPKCols = columns.filter { !$0.isPrimaryKey }
        return fkColCount >= 2 && nonPKCols.count <= fkColCount + 3
    }
}

public enum CellValue: Hashable, Sendable {
    case null
    case integer(Int64)
    case double(Double)
    case text(String)
    case blob(Int) // Byte count for memory safety on huge blobs

    public var displayString: String {
        switch self {
        case .null: return "NULL"
        case .integer(let v): return String(v)
        case .double(let v):
            if v.truncatingRemainder(dividingBy: 1) == 0 && abs(v) < 1e15 {
                return String(format: "%.0f", v)
            }
            return String(v)
        case .text(let s): return s
        case .blob(let count): return "<BLOB \(ByteCountFormatter.string(fromByteCount: Int64(count), countStyle: .binary))>"
        }
    }

    public var isNumeric: Bool {
        switch self {
        case .integer, .double: return true
        default: return false
        }
    }

    public var isNull: Bool {
        if case .null = self { return true }
        return false
    }

    public var sqlLiteral: String {
        switch self {
        case .null: return "NULL"
        case .integer(let v): return String(v)
        case .double(let v): return String(v)
        case .text(let s): return "'\(s.replacingOccurrences(of: "'", with: "''"))'"
        case .blob: return "NULL"
        }
    }
}

public struct QueryResult: Sendable {
    public let columns: [String]
    public let rows: [[CellValue]]
    public let affectedRows: Int
    public let executionTimeMs: Double
    public let sql: String
    public let message: String?

    public static let empty = QueryResult(
        columns: [],
        rows: [],
        affectedRows: 0,
        executionTimeMs: 0,
        sql: "",
        message: nil
    )
}

public struct QueryHistoryItem: Identifiable, Hashable, Sendable {
    public let id = UUID()
    public let sql: String
    public let timestamp: Date
    public let executionTimeMs: Double
    public let rowCount: Int
    public let error: String?
}

public struct SQLTab: Identifiable, Hashable {
    public let id = UUID()
    public var title: String
    public var sql: String
    public var lastResult: QueryResult?
    public var lastError: String?

    public static func == (lhs: SQLTab, rhs: SQLTab) -> Bool {
        lhs.id == rhs.id && lhs.title == rhs.title && lhs.sql == rhs.sql && lhs.lastError == rhs.lastError
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

public enum FilterOperator: String, CaseIterable, Identifiable {
    case equals = "="
    case notEquals = "!="
    case contains = "LIKE"
    case notContains = "NOT LIKE"
    case greaterThan = ">"
    case greaterOrEqual = ">="
    case lessThan = "<"
    case lessOrEqual = "<="
    case inList = "IN"
    case notInList = "NOT IN"
    case between = "BETWEEN"
    case isNull = "IS NULL"
    case isNotNull = "IS NOT NULL"

    public var id: String { rawValue }

    public var needsValue: Bool {
        self != .isNull && self != .isNotNull
    }

    public var needsSecondValue: Bool {
        self == .between
    }
}

public enum LogicalCombinator: String, CaseIterable, Identifiable {
    case and = "AND"
    case or = "OR"
    public var id: String { rawValue }
}

public struct CRUDFilter: Identifiable, Hashable {
    public let id = UUID()
    public var combinator: LogicalCombinator = .and
    public var column: String
    public var op: FilterOperator = .contains
    public var value: String = ""
    public var secondValue: String = ""
}

public enum AggregateFunction: String, CaseIterable, Identifiable {
    case countAll = "COUNT(*)"
    case count = "COUNT"
    case countDistinct = "COUNT(DISTINCT)"
    case sum = "SUM"
    case avg = "AVG"
    case min = "MIN"
    case max = "MAX"
    case groupConcat = "GROUP_CONCAT"

    public var id: String { rawValue }

    public var needsColumn: Bool {
        self != .countAll
    }

    public func sqlExpression(column: String) -> String {
        switch self {
        case .countAll: return "COUNT(*)"
        case .countDistinct: return "COUNT(DISTINCT \(column))"
        default: return "\(rawValue)(\(column))"
        }
    }
}

public struct AggregateExpression: Identifiable, Hashable {
    public let id = UUID()
    public var function: AggregateFunction = .sum
    public var column: String = ""
    public var alias: String = ""
}

public struct HavingCondition: Identifiable, Hashable {
    public let id = UUID()
    public var combinator: LogicalCombinator = .and
    public var function: AggregateFunction = .countAll
    public var column: String = ""
    public var op: FilterOperator = .greaterThan
    public var value: String = ""
}

public enum JoinType: String, CaseIterable, Identifiable {
    case inner = "INNER JOIN"
    case left = "LEFT JOIN"
    case cross = "CROSS JOIN"
    public var id: String { rawValue }
}

public struct CRUDJoin: Identifiable, Hashable {
    public let id = UUID()
    public var joinType: JoinType = .inner
    public var targetTable: String
    public var leftColumn: String
    public var rightColumn: String
}

public struct OrderByRule: Identifiable, Hashable {
    public let id = UUID()
    public var target: String
    public var ascending: Bool = true
}

public struct DatabaseMetadata: Sendable {
    public let path: String
    public let fileName: String
    public let fileSizeBytes: Int64
    public let sqliteVersion: String
    public let journalMode: String
    public let pageSize: Int
    public let isInMemory: Bool
}
