import Foundation
import SQLite3

/// Low-level SQLite helpers shared by `SQLiteSchemaInspector` and
/// `NotificationRecordReader`. Centralizing open/prepare/step here removes
/// duplicated boilerplate and guarantees every opened handle is closed exactly
/// once (RAII via `SQLiteConnection`).
public enum SQLiteHelper {
    /// Opens a read-only connection. Throws `.openFailed` on failure.
    public static func openReadOnly(at url: URL) throws -> SQLiteConnection {
        var database: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
        let openResult = sqlite3_open_v2(url.path, &database, flags, nil)
        guard openResult == SQLITE_OK, let database else {
            let message = errorMessage(database)
            if let database {
                sqlite3_close(database)
            }
            throw SQLiteInspectionError.openFailed(path: url.path, message: message)
        }
        return SQLiteConnection(database)
    }

    /// Prepares a SQL statement on the given connection.
    public static func prepare(
        _ sql: String,
        on connection: SQLiteConnection,
        statement: inout OpaquePointer?
    ) throws {
        let result = sqlite3_prepare_v2(connection.handle, sql, -1, &statement, nil)
        if result != SQLITE_OK {
            throw SQLiteInspectionError.prepareFailed(sql: sql, message: errorMessage(connection.handle))
        }
    }

    /// Human-readable last error message for a handle (or a placeholder).
    public static func errorMessage(_ database: OpaquePointer?) -> String {
        guard let database, let message = sqlite3_errmsg(database) else {
            return "unknown SQLite error"
        }
        return String(cString: message)
    }

    /// Reads a TEXT column as a Swift `String` (empty when NULL).
    public static func columnText(_ statement: OpaquePointer?, _ index: Int32) -> String {
        guard let raw = sqlite3_column_text(statement, index) else {
            return ""
        }
        return String(cString: UnsafeRawPointer(raw).assumingMemoryBound(to: CChar.self))
    }

    /// Quotes an identifier for safe embedding in `PRAGMA table_info("...")`.
    public static func quoteIdentifier(_ identifier: String) -> String {
        "\"\(identifier.replacingOccurrences(of: "\"", with: "\"\""))\""
    }
}

/// RAII wrapper around a SQLite handle: the handle is opened by `SQLiteHelper`
/// and closed exactly once on `deinit`, so callers cannot leak it.
///
/// `handle` is an opaque C pointer that is not `Sendable`; we mark the class
/// `@unchecked Sendable` because connections are opened with the single-threaded
/// `NOMUTEX` flag and only ever used synchronously within one call stack.
public final class SQLiteConnection: @unchecked Sendable {
    public let handle: OpaquePointer?

    init(_ handle: OpaquePointer?) {
        self.handle = handle
    }

    deinit {
        if let handle {
            sqlite3_close(handle)
        }
    }
}
