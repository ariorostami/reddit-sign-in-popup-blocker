import CSQLite
import Foundation

/// A value that can be bound to a statement parameter.
protocol SQLBindable {
    func bind(to statement: OpaquePointer, at index: Int32) -> Int32
}

// SQLITE_TRANSIENT is a C macro Swift cannot import: it tells SQLite to copy the bytes.
private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

extension Int: SQLBindable {
    func bind(to s: OpaquePointer, at i: Int32) -> Int32 { sqlite3_bind_int64(s, i, Int64(self)) }
}
extension Int64: SQLBindable {
    func bind(to s: OpaquePointer, at i: Int32) -> Int32 { sqlite3_bind_int64(s, i, self) }
}
extension Bool: SQLBindable {
    func bind(to s: OpaquePointer, at i: Int32) -> Int32 { sqlite3_bind_int64(s, i, self ? 1 : 0) }
}
extension Double: SQLBindable {
    func bind(to s: OpaquePointer, at i: Int32) -> Int32 { sqlite3_bind_double(s, i, self) }
}
extension Date: SQLBindable {
    func bind(to s: OpaquePointer, at i: Int32) -> Int32 { timeIntervalSince1970.bind(to: s, at: i) }
}
extension String: SQLBindable {
    func bind(to s: OpaquePointer, at i: Int32) -> Int32 {
        // With an explicit length, text holding NUL is stored whole.
        var copy = self
        return copy.withUTF8 { bytes in
            bytes.withMemoryRebound(to: CChar.self) {
                // An empty buffer may have no address, which SQLite would read as NULL.
                $0.baseAddress == nil ? sqlite3_bind_text(s, i, "", 0, transient) : sqlite3_bind_text(s, i, $0.baseAddress, Int32($0.count), transient)
            }
        }
    }
}
extension URL: SQLBindable {
    func bind(to s: OpaquePointer, at i: Int32) -> Int32 { absoluteString.bind(to: s, at: i) }
}
extension UUID: SQLBindable {
    func bind(to s: OpaquePointer, at i: Int32) -> Int32 { uuidString.bind(to: s, at: i) }
}

/// The current row of a running query. Valid only inside the mapping closure.
struct Row {
    fileprivate let statement: OpaquePointer

    func isNull(_ i: Int) -> Bool { sqlite3_column_type(statement, Int32(i)) == SQLITE_NULL }
    func int(_ i: Int) -> Int { Int(sqlite3_column_int64(statement, Int32(i))) }
    func int64(_ i: Int) -> Int64 { sqlite3_column_int64(statement, Int32(i)) }
    func bool(_ i: Int) -> Bool { int(i) != 0 }
    func double(_ i: Int) -> Double { sqlite3_column_double(statement, Int32(i)) }
    func date(_ i: Int) -> Date { Date(timeIntervalSince1970: double(i)) }
    func string(_ i: Int) -> String {
        guard let text = sqlite3_column_text(statement, Int32(i)) else { return "" }
        return String(decoding: UnsafeBufferPointer(start: text, count: Int(sqlite3_column_bytes(statement, Int32(i)))), as: UTF8.self)
    }
    func uuid(_ i: Int) throws -> UUID {
        guard let id = UUID(uuidString: string(i)) else { throw LibraryError.corruptRecord(string(i)) }
        return id
    }

    func optionalInt(_ i: Int) -> Int? { isNull(i) ? nil : int(i) }
    func optionalInt64(_ i: Int) -> Int64? { isNull(i) ? nil : int64(i) }
    func optionalDouble(_ i: Int) -> Double? { isNull(i) ? nil : double(i) }
    func optionalDate(_ i: Int) -> Date? { isNull(i) ? nil : date(i) }
    func optionalString(_ i: Int) -> String? { isNull(i) ? nil : string(i) }
    func url(_ i: Int) -> URL? { optionalString(i).flatMap(URL.init(string:)) }
}

/// A single SQLite connection. Not thread-safe: `LibraryStore` keeps it on its own actor.
final class Database {
    private let handle: OpaquePointer
    private var statements: [String: OpaquePointer] = [:]
    private var inTransaction = false

    init(path: String) throws {
        var opened: OpaquePointer?
        let code = sqlite3_open_v2(path, &opened, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOMUTEX, nil)
        guard code == SQLITE_OK, let opened else {
            let message = opened.map { String(cString: sqlite3_errmsg($0)) } ?? "out of memory"
            sqlite3_close_v2(opened)
            throw LibraryError.cannotOpen(message)
        }
        handle = opened
        sqlite3_extended_result_codes(handle, 1)
        sqlite3_busy_timeout(handle, 5_000)
        do {
            try execute("PRAGMA journal_mode = WAL; PRAGMA synchronous = NORMAL; PRAGMA foreign_keys = ON;")
        } catch LibraryError.database(_, let message) {
            throw LibraryError.cannotOpen(message)
        }
    }

    deinit {
        for s in statements.values { sqlite3_finalize(s) }
        sqlite3_close_v2(handle)
    }

    /// Runs one or more statements that take no parameters.
    func execute(_ sql: String) throws {
        guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else { throw lastError() }
    }

    /// Runs one statement and returns the number of rows it changed.
    @discardableResult
    func run(_ sql: String, _ arguments: (any SQLBindable)?...) throws -> Int {
        _ = try query(sql, arguments: arguments) { _ in }
        return Int(sqlite3_changes(handle))
    }

    func query<T>(_ sql: String, _ arguments: (any SQLBindable)?..., map: (Row) throws -> T) throws -> [T] {
        try query(sql, arguments: arguments, map: map)
    }

    func first<T>(_ sql: String, _ arguments: (any SQLBindable)?..., map: (Row) throws -> T) throws -> T? {
        try query(sql, arguments: arguments, map: map).first
    }

    func query<T>(_ sql: String, arguments: [(any SQLBindable)?], map: (Row) throws -> T) throws -> [T] {
        let statement = try prepare(sql)
        defer {
            sqlite3_reset(statement)
            sqlite3_clear_bindings(statement)
        }
        guard sqlite3_bind_parameter_count(statement) == Int32(arguments.count) else {
            throw LibraryError.database(code: Int(SQLITE_RANGE), message: "wrong number of arguments for: \(sql)")
        }
        for (i, argument) in arguments.enumerated() {
            let code = argument?.bind(to: statement, at: Int32(i + 1)) ?? sqlite3_bind_null(statement, Int32(i + 1))
            guard code == SQLITE_OK else { throw lastError() }
        }
        var rows: [T] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: rows.append(try map(Row(statement: statement)))
            case SQLITE_DONE: return rows
            default: throw lastError()
            }
        }
    }

    /// Runs `body` atomically. Nested calls join the outer transaction.
    @discardableResult
    func transaction<T>(_ body: () throws -> T) throws -> T {
        if inTransaction { return try body() }
        try execute("BEGIN IMMEDIATE")
        inTransaction = true
        defer { inTransaction = false }
        do {
            let result = try body()
            try execute("COMMIT")
            return result
        } catch {
            // SQLite may already have rolled back by itself (disk full, for one); the first error is the one to report.
            if sqlite3_get_autocommit(handle) == 0 { try? execute("ROLLBACK") }
            throw error
        }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer {
        if let cached = statements[sql] { return cached }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw lastError() }
        statements[sql] = statement
        return statement
    }

    private func lastError() -> LibraryError {
        .database(code: Int(sqlite3_extended_errcode(handle)), message: String(cString: sqlite3_errmsg(handle)))
    }
}
