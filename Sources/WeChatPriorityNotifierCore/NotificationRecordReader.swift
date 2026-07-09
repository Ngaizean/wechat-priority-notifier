import Foundation
import SQLite3

public enum NotificationRecordReaderError: Error, CustomStringConvertible, Equatable {
    case missingRecordTable
    case missingDataColumn
    case openFailed(path: String, message: String)
    case prepareFailed(sql: String, message: String)
    case stepFailed(sql: String, message: String)
    case payloadParseFailed(recordId: String, message: String)

    public var description: String {
        switch self {
        case .missingRecordTable:
            "record table was not found"
        case .missingDataColumn:
            "record.data column was not found"
        case .openFailed(let path, let message):
            "failed to open database at \(path): \(message)"
        case .prepareFailed(let sql, let message):
            "failed to prepare SQL [\(sql)]: \(message)"
        case .stepFailed(let sql, let message):
            "failed to step SQL [\(sql)]: \(message)"
        case .payloadParseFailed(let recordId, let message):
            "failed to parse payload for record \(recordId): \(message)"
        }
    }
}

public enum NotificationRecordReader {
    public static func fetchLatestRecords(
        from dbURL: URL,
        limit: Int = 50
    ) throws -> [RawNotificationRecord] {
        // Single read-only connection for the whole read. Previously this
        // opened the DB twice (once here, once inside inspectDatabase); now it
        // reuses one connection via SQLiteHelper + SQLiteConnection (RAII).
        let connection = try SQLiteHelper.openReadOnly(at: dbURL)

        let columnNames = Set(try SQLiteSchemaInspector.columnNames(on: connection, table: "record"))
        guard columnNames.contains("data") else {
            throw NotificationRecordReaderError.missingDataColumn
        }

        let deliveredExpression = columnNames.contains("delivered_date")
            ? "delivered_date"
            : "NULL"
        let query = """
        SELECT rowid, \(deliveredExpression), data
        FROM record
        ORDER BY rowid DESC
        LIMIT ?
        """

        var statement: OpaquePointer?
        try SQLiteHelper.prepare(query, on: connection, statement: &statement)
        defer { sqlite3_finalize(statement) }

        sqlite3_bind_int(statement, 1, Int32(max(1, limit)))

        var records: [RawNotificationRecord] = []
        while true {
            let result = sqlite3_step(statement)
            if result == SQLITE_ROW {
                let recordId = String(sqlite3_column_int64(statement, 0))
                let deliveredAt = deliveredDate(from: statement, column: 1)
                guard let data = blobData(from: statement, column: 2) else {
                    continue
                }
                do {
                    let payload = try PayloadParser.parse(data)
                    records.append(
                        RawNotificationRecord(
                            sourceRecordId: recordId,
                            deliveredAt: deliveredAt,
                            bundleIdentifier: payload.app,
                            payload: payload
                        )
                    )
                } catch {
                    throw NotificationRecordReaderError.payloadParseFailed(
                        recordId: recordId,
                        message: String(describing: error)
                    )
                }
            } else if result == SQLITE_DONE {
                return records
            } else {
                throw NotificationRecordReaderError.stepFailed(
                    sql: query,
                    message: SQLiteHelper.errorMessage(connection.handle)
                )
            }
        }
    }

    private static func deliveredDate(from statement: OpaquePointer?, column: Int32) -> Date? {
        guard sqlite3_column_type(statement, column) != SQLITE_NULL else {
            return nil
        }
        let value = sqlite3_column_double(statement, column)
        if value <= 0 {
            return nil
        }

        // Notification Center timestamps are commonly CFAbsoluteTime seconds.
        let unixOffset = Date(timeIntervalSinceReferenceDate: 0).timeIntervalSince1970
        return Date(timeIntervalSince1970: value + unixOffset)
    }

    private static func blobData(from statement: OpaquePointer?, column: Int32) -> Data? {
        guard let bytes = sqlite3_column_blob(statement, column) else {
            return nil
        }
        let count = Int(sqlite3_column_bytes(statement, column))
        guard count > 0 else {
            return nil
        }
        return Data(bytes: bytes, count: count)
    }
}
