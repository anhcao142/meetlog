import Foundation
import SQLite3
import System

struct DatabaseError: CustomNSError {
    let code: Int32

    var errorCode: Int { Int(code) }

    var isCuredByRebuild: Bool {
        // SQLite on macOS reports this for a file that was deleted while it was open.
        let deletedWhileOpen = SQLITE_IOERR | (27 << 8)
        // A missing table is a plain SQLITE_ERROR.
        let curedCodes = [SQLITE_CORRUPT, SQLITE_NOTADB, SQLITE_ERROR, SQLITE_READONLY]
        return code == deletedWhileOpen || curedCodes.contains(code & 0xff)
    }
}

enum DatabaseValue {
    case null
    case integer(Int64)
    case real(Double)
    case text(String)
}

final class Database {
    private static let busyMilliseconds: Int32 = 5000

    private let connection: OpaquePointer

    init(file: URL) throws {
        let path = file.path(percentEncoded: false)
        // SQLite would create the file readable for everyone. The files it puts beside it copy the rights of this one.
        try FileDescriptor.open(FilePath(path), .readWrite, options: .create, permissions: .ownerReadWrite).close()

        var opened: OpaquePointer?
        let code = sqlite3_open_v2(path, &opened, SQLITE_OPEN_READWRITE, nil)
        guard code == SQLITE_OK, let opened else {
            sqlite3_close_v2(opened)
            throw DatabaseError(code: code)
        }
        connection = opened
        try check(sqlite3_extended_result_codes(connection, 1))
        try check(sqlite3_busy_timeout(connection, Self.busyMilliseconds))
        try execute("PRAGMA secure_delete = ON; PRAGMA temp_store = MEMORY")
    }

    deinit {
        sqlite3_close_v2(connection)
    }

    func execute(_ sql: String) throws {
        try check(sqlite3_exec(connection, sql, nil, nil, nil))
    }

    func run(_ sql: String, _ values: [DatabaseValue]) throws {
        _ = try rows(sql, values) { _ in }
    }

    func rows<Row>(_ sql: String, _ values: [DatabaseValue] = [], read: (DatabaseRow) -> Row) throws -> [Row] {
        var prepared: OpaquePointer?
        try check(sqlite3_prepare_v2(connection, sql, -1, &prepared, nil))
        guard let statement = prepared else { throw DatabaseError(code: SQLITE_MISUSE) }
        defer { sqlite3_finalize(statement) }

        for (index, value) in values.enumerated() {
            try check(bind(value, to: statement, at: Int32(index + 1)))
        }
        var rows: [Row] = []
        while true {
            let code = sqlite3_step(statement)
            if code == SQLITE_DONE { return rows }
            guard code == SQLITE_ROW else { throw DatabaseError(code: code) }
            rows.append(read(DatabaseRow(statement: statement)))
        }
    }

    func transaction(_ body: () throws -> Void) throws {
        try execute("BEGIN IMMEDIATE")
        do {
            try body()
            try execute("COMMIT")
        } catch {
            // SQLite has already rolled back after some errors, and then this one fails.
            try? execute("ROLLBACK")
            throw error
        }
    }

    private func bind(_ value: DatabaseValue, to statement: OpaquePointer, at position: Int32) -> Int32 {
        switch value {
        case .null:
            return sqlite3_bind_null(statement, position)
        case .integer(let integer):
            return sqlite3_bind_int64(statement, position, integer)
        case .real(let real):
            return sqlite3_bind_double(statement, position, real)
        case .text(let text):
            let copied = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            return text.withCString {
                sqlite3_bind_text64(
                    statement, position, $0, sqlite3_uint64(text.utf8.count), copied, UInt8(SQLITE_UTF8))
            }
        }
    }

    private func check(_ code: Int32) throws {
        guard code == SQLITE_OK else { throw DatabaseError(code: code) }
    }
}

struct DatabaseRow {
    fileprivate let statement: OpaquePointer

    func integer(_ column: Int32) -> Int64 {
        sqlite3_column_int64(statement, column)
    }

    func real(_ column: Int32) -> Double {
        sqlite3_column_double(statement, column)
    }

    func text(_ column: Int32) -> String? {
        guard let bytes = sqlite3_column_text(statement, column) else { return nil }
        let count = Int(sqlite3_column_bytes(statement, column))
        return String(decoding: UnsafeBufferPointer(start: bytes, count: count), as: UTF8.self)
    }
}
