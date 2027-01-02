import CSQLite
import Foundation

/// Reads a database someone else wrote, and trusts nothing in it.
final class SQLiteReader {
    private let handle: OpaquePointer
    private let file: URL
    private var columnsByTable: [String: Set<String>] = [:]

    init(data: Data, folder: URL = FileManager.default.temporaryDirectory) throws {
        guard data.starts(with: Data("SQLite format 3\0".utf8)) else { throw TransferError.damagedDatabase("not an SQLite file") }
        let file = folder.appendingPathComponent("skerry-import-\(UUID().uuidString).db")
        do {
            try data.write(to: file)
        } catch {
            Self.remove(file)
            throw TransferError.storage(error.localizedDescription)
        }
        // `immutable` also lets SQLite open a file still flagged for write-ahead logging, which Android's are, without side files.
        var handle: OpaquePointer?
        let status = sqlite3_open_v2(file.absoluteString + "?immutable=1", &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_NOMUTEX, nil)
        guard status == SQLITE_OK, let handle else {
            sqlite3_close(handle)
            Self.remove(file)
            throw TransferError.damagedDatabase(String(cString: sqlite3_errstr(status)))
        }
        self.handle = handle
        self.file = file
        try rows("PRAGMA trusted_schema=OFF") { _ in }
        // Views and virtual tables are left out on purpose: reading one runs code the file brought along.
        var tables: [String] = []
        try rows("SELECT name FROM sqlite_master WHERE type='table' AND sql NOT LIKE 'CREATE VIRTUAL%'") { row in
            if let name = row.text(0) { tables.append(name) }
        }
        for table in tables {
            try rows("PRAGMA table_info(\"\(table.replacingOccurrences(of: "\"", with: "\"\""))\")") { row in
                if let name = row.text(1) { columnsByTable[table, default: []].insert(name) }
            }
        }
    }

    deinit {
        sqlite3_close(handle)
        Self.remove(file)
    }

    /// The system empties this folder by itself, so a failure here costs the user nothing.
    private static func remove(_ file: URL) { try? FileManager.default.removeItem(at: file) }

    func has(_ table: String) -> Bool { columnsByTable[table] != nil }

    /// Rows with `columns` in the given order. A column the table lacks reads as NULL, and a missing table has no rows.
    func select(_ columns: [String], from table: String, where condition: String? = nil, orderBy order: [String] = [], _ body: (Row) -> Void) throws {
        guard let existing = columnsByTable[table] else { return }
        var sql = "SELECT " + columns.map { existing.contains($0) ? $0 : "NULL" }.joined(separator: ", ") + " FROM " + table
        if let condition { sql += " WHERE " + condition }
        let order = order.filter { existing.contains($0.replacingOccurrences(of: " DESC", with: "")) }
        if !order.isEmpty { sql += " ORDER BY " + order.joined(separator: ", ") }
        try rows(sql, body)
    }

    private func rows(_ sql: String, _ body: (Row) -> Void) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw failure() }
        defer { sqlite3_finalize(statement) }
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: body(Row(statement: statement))
            case SQLITE_DONE: return
            default: throw failure()
            }
        }
    }

    private func failure() -> TransferError { .damagedDatabase(String(cString: sqlite3_errmsg(handle))) }

    struct Row {
        fileprivate let statement: OpaquePointer
        func text(_ column: Int32) -> String? {
            guard let bytes = sqlite3_column_text(statement, column) else { return nil }
            return String(decoding: UnsafeBufferPointer(start: bytes, count: Int(sqlite3_column_bytes(statement, column))), as: UTF8.self)
        }
        func int(_ column: Int32) -> Int? {
            sqlite3_column_type(statement, column) == SQLITE_NULL ? nil : Int(sqlite3_column_int64(statement, column))
        }
    }
}
