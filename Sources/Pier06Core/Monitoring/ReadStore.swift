import Foundation
import SQLite3

enum StoreError: Error {
    case absent, access, schema

    var feed: Feed {
        switch self {
        case .absent: return .missing
        case .access: return .unavailable
        case .schema: return .incompatible
        }
    }
}

extension FileStat {
    init?(_ path: String) {
        guard let info = Self.lstat(path), info.isRegularFile else { return nil }
        self = info
    }
}

struct DatabaseStamp: Equatable {
    let main: FileStat?
    let wal: FileStat?
    let shared: Bool
    init(_ url: URL) {
        let path = url.path
        main = FileStat(path)
        wal = FileStat(path + "-wal")
        shared = FileStat(path + "-shm") != nil
    }
}

/// 所有连接在监控队列中短期使用。源数据库只读，缺失侧文件时不替客户端创建。
final class ReadStore {
    private let db: OpaquePointer
    private let file: URL
    private let stamp: DatabaseStamp
    private let reuseQueries: Bool
    private var prepared: [String: OpaquePointer] = [:]

    init(_ file: URL, reuseQueries: Bool = false) throws {
        self.reuseQueries = reuseQueries
        self.file = file
        stamp = DatabaseStamp(file)
        guard stamp.main != nil else { throw StoreError.absent }
        guard (stamp.wal != nil) == stamp.shared else { throw StoreError.access }
        let uri = file.absoluteString + (stamp.shared ? "?mode=ro" : "?mode=ro&immutable=1")
        var ptr: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_NOMUTEX
        guard sqlite3_open_v2(uri, &ptr, flags, nil) == SQLITE_OK, let handle = ptr else {
            sqlite3_close(ptr)
            throw StoreError.access
        }
        db = handle
        sqlite3_busy_timeout(handle, 65)
        // 同一轮的 steps、模型和执行记录读取同一份快照，连接关闭时结束只读事务。
        guard sqlite3_exec(handle, "BEGIN", nil, nil, nil) == SQLITE_OK else { throw StoreError.access }
    }

    deinit {
        for stmt in prepared.values { sqlite3_finalize(stmt) }
        sqlite3_close(db)
    }

    func checkSnapshot() throws {
        if !stamp.shared && DatabaseStamp(file) != stamp { throw StoreError.access }
    }

    func columns(_ table: String) -> Set<String> {
        Set(((try? query("SELECT name FROM pragma_table_info(?)", [table])) ?? []).map { $0[0] })
    }

    func scan(_ sql: String, _ args: [String] = [], visit: (OpaquePointer) throws -> Void) throws {
        // Codex 按会话多次查询同一张表。只在这一轮只读事务内复用语句。
        let stmt: OpaquePointer
        if reuseQueries, let cached = prepared.removeValue(forKey: sql) {
            stmt = cached
        } else {
            var result: OpaquePointer?
            let code = sqlite3_prepare_v2(db, sql, -1, &result, nil)
            guard code == SQLITE_OK, let result else {
                throw code == SQLITE_ERROR ? StoreError.schema : StoreError.access
            }
            stmt = result
        }
        defer {
            if reuseQueries, prepared.count < 8, prepared[sql] == nil,
               sqlite3_reset(stmt) == SQLITE_OK, sqlite3_clear_bindings(stmt) == SQLITE_OK {
                prepared[sql] = stmt
            } else {
                sqlite3_finalize(stmt)
            }
        }
        guard sqlite3_stmt_readonly(stmt) != 0 else { throw StoreError.access }
        for (index, arg) in args.enumerated() {
            guard
                sqlite3_bind_text(
                    stmt, Int32(index + 1), arg, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
                    == SQLITE_OK
            else {
                throw StoreError.access
            }
        }
        while true {
            switch sqlite3_step(stmt) {
            case SQLITE_DONE: return
            case SQLITE_ROW: try visit(stmt)
            default: throw StoreError.access
            }
        }
    }

    func query(_ sql: String, _ args: [String] = []) throws -> [[String]] {
        var rows: [[String]] = []
        try scan(sql, args) { stmt in
            rows.append(
                (0..<sqlite3_column_count(stmt)).map { i in
                    sqlite3_column_text(stmt, i).map { String(cString: $0) } ?? ""
                })
        }
        return rows
    }

    static func blob<T>(_ stmt: OpaquePointer, _ column: Int32, _ read: (UnsafeRawBufferPointer) -> T) -> T? {
        guard let pointer = sqlite3_column_blob(stmt, column) else { return nil }
        return read(UnsafeRawBufferPointer(start: pointer, count: Int(sqlite3_column_bytes(stmt, column))))
    }

    /// gen_metadata 里可能有很大的输入。从 SQLite 的增量 blob 接口只取字段头和模型名。
    func generation(row: Int64) -> AntigravityGeneration? {
        var blob: OpaquePointer?
        guard sqlite3_blob_open(db, "main", "gen_metadata", "data", row, 0, &blob) == SQLITE_OK, let handle = blob
        else { return nil }
        defer { sqlite3_blob_close(handle) }
        let size = Int(sqlite3_blob_bytes(handle))
        guard size > 0, size <= AntigravityBlobs.maxSkimBytes else { return nil }
        let extracted = AntigravityBlobs.skimGeneration(length: size) { start, count in
            guard start >= 0 && count <= 65536 && count > 0 && start + count <= size else {
                throw StoreError.schema
            }
            var bytes = [UInt8](repeating: 0, count: count)
            guard sqlite3_blob_read(handle, &bytes, Int32(count), Int32(start)) == SQLITE_OK else {
                throw StoreError.access
            }
            return bytes
        }
        if case .line(let info) = extracted { return info }
        return nil
    }
}
