import Foundation
import SkerryModel

/// The user's library, in one SQLite file. Every throwing call throws `LibraryError`.
public actor LibraryStore {
    let db: Database
    private let broadcaster = ChangeBroadcaster()

    /// Opens or creates the library. `path` may be ":memory:". The folder must exist.
    public init(path: String) throws {
        db = try Database(path: path)
        try Schema.migrate(db)
    }

    /// A new stream on every read, so any number of listeners can each keep one.
    /// Changes are sent after they are committed, and the stream ends when the store goes away.
    public nonisolated var changes: AsyncStream<LibraryChange> { broadcaster.stream() }

    /// Runs `body` in a transaction, then tells listeners.
    @discardableResult
    func write<T>(_ changes: LibraryChange..., body: () throws -> T) throws -> T {
        let result = try db.transaction(body)
        broadcaster.send(changes)
        return result
    }

    func announce(_ changes: [LibraryChange]) { broadcaster.send(changes) }
}

/// Text without case, accents, width differences or differences in how characters are composed.
func fold(_ text: String) -> String {
    if text.utf8.allSatisfy({ $0 < 0x80 }) { return text.lowercased() }
    return text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).precomposedStringWithCanonicalMapping
}

/// SQL and arguments that match rows whose title or channel (table alias `m`) holds every word of `search`.
func searchCondition(_ search: String) -> (sql: String, arguments: [(any SQLBindable)?]) {
    let words = fold(search).split(whereSeparator: \.isWhitespace).map(String.init)
    return (words.map { _ in " AND (instr(m.title_fold, ?) > 0 OR instr(m.channel_fold, ?) > 0)" }.joined(), words.flatMap { [$0, $0] })
}

/// Gives the rows named by `ids` the order of that list. Rows it leaves out follow, in their present order.
func reorder(_ table: String, _ ids: [UUID], in db: Database) throws {
    let existing = try db.query("SELECT id FROM \(table) ORDER BY sort_order") { try $0.uuid(0) }
    let known = Set(existing), listed = Set(ids)
    for (i, id) in (ids.filter(known.contains) + existing.filter { !listed.contains($0) }).enumerated() {
        try db.run("UPDATE \(table) SET sort_order = ? WHERE id = ?", i, id)
    }
}
