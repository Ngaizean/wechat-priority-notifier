import Foundation
import SQLite3

public struct SQLiteDatabaseSchema: Equatable {
    public let tables: [SQLiteTableSchema]
}

public struct SQLiteTableSchema: Equatable {
    public let name: String
    public let columns: [SQLiteColumnSchema]
}

public struct SQLiteColumnSchema: Equatable {
    public let index: Int
    public let name: String
    public let type: String
    public let isNotNull: Bool
    public let primaryKeyPosition: Int
}

public enum SQLiteInspectionError: Error, CustomStringConvertible, Equatable {
    case databaseNotFound(String)
    case openFailed(path: String, message: String)
    case prepareFailed(sql: String, message: String)
    case stepFailed(sql: String, message: String)

    public var description: String {
        switch self {
        case .databaseNotFound(let path):
            "database not found: \(path)"
        case .openFailed(let path, let message):
            "failed to open database at \(path): \(message)"
        case .prepareFailed(let sql, let message):
            "failed to prepare SQL [\(sql)]: \(message)"
        case .stepFailed(let sql, let message):
            "failed to step SQL [\(sql)]: \(message)"
        }
    }
}

public enum SQLiteSchemaInspector {
    public static func inspectDatabase(at url: URL) throws -> SQLiteDatabaseSchema {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw SQLiteInspectionError.databaseNotFound(url.path)
        }

        let connection = try SQLiteHelper.openReadOnly(at: url)
        let tableNames = try queryTableNames(connection)
        let tables = try tableNames.map { tableName in
            SQLiteTableSchema(
                name: tableName,
                columns: try queryColumns(connection, tableName: tableName)
            )
        }
        return SQLiteDatabaseSchema(tables: tables)
    }

    /// Column names of a single table on an already-open connection (avoids a
    /// second `open` when a caller already holds one — used by the record reader).
    public static func columnNames(on connection: SQLiteConnection, table: String) throws -> [String] {
        try queryColumns(connection, tableName: table).map(\.name)
    }

    private static func queryTableNames(_ connection: SQLiteConnection) throws -> [String] {
        let sql = """
        SELECT name
        FROM sqlite_master
        WHERE type = 'table'
          AND name NOT LIKE 'sqlite_%'
        ORDER BY name
        """
        var statement: OpaquePointer?
        try SQLiteHelper.prepare(sql, on: connection, statement: &statement)
        defer { sqlite3_finalize(statement) }

        var names: [String] = []
        while true {
            let result = sqlite3_step(statement)
            if result == SQLITE_ROW {
                names.append(SQLiteHelper.columnText(statement, 0))
            } else if result == SQLITE_DONE {
                return names
            } else {
                throw SQLiteInspectionError.stepFailed(sql: sql, message: SQLiteHelper.errorMessage(connection.handle))
            }
        }
    }

    private static func queryColumns(
        _ connection: SQLiteConnection,
        tableName: String
    ) throws -> [SQLiteColumnSchema] {
        let sql = "PRAGMA table_info(\(SQLiteHelper.quoteIdentifier(tableName)))"
        var statement: OpaquePointer?
        try SQLiteHelper.prepare(sql, on: connection, statement: &statement)
        defer { sqlite3_finalize(statement) }

        var columns: [SQLiteColumnSchema] = []
        while true {
            let result = sqlite3_step(statement)
            if result == SQLITE_ROW {
                columns.append(
                    SQLiteColumnSchema(
                        index: Int(sqlite3_column_int(statement, 0)),
                        name: SQLiteHelper.columnText(statement, 1),
                        type: SQLiteHelper.columnText(statement, 2),
                        isNotNull: sqlite3_column_int(statement, 3) != 0,
                        primaryKeyPosition: Int(sqlite3_column_int(statement, 5))
                    )
                )
            } else if result == SQLITE_DONE {
                return columns
            } else {
                throw SQLiteInspectionError.stepFailed(sql: sql, message: SQLiteHelper.errorMessage(connection.handle))
            }
        }
    }
}
