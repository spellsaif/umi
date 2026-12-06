namespace umi;

import std;
import sqlite from "github.com/kaitk/goose-sqlite@v0.0.3";
import .schema;

let MAX_I64: u64 = 9223372036854775807;
let MISMATCH: i32 = 20;

fn quote_ident(out, name: const u8[:]) {
    if name.len == 0 {
        sqlite::fail(sqlite::MISUSE, "empty SQL identifier");
    }
    out.push('"');
    for i in name.len {
        let c = name[i];
        if c == 0 {
            sqlite::fail(sqlite::MISUSE, "NUL byte in SQL identifier");
        }
        if c == '"' { out.push('"'); }
        out.push(c);
    }
    out.push('"');
}

fn open(path, wal: bool = true, busy_ms: i64 = 5000,
        flags: i32 = sqlite::READ_WRITE | sqlite::CREATE,
        foreign_keys: bool = true, sync_normal: bool = true) -> sqlite::Db {
    let db = sqlite::open(path, flags, foreign_keys);
    if busy_ms > 0 { sqlite::busy_timeout(db, busy_ms); }
    let is_readonly = (flags & sqlite::READ_ONLY) != 0 && (flags & sqlite::READ_WRITE) == 0;
    if wal && !is_readonly && path != ":memory:" {
        sqlite::exec(db, "PRAGMA journal_mode = WAL");
        if sync_normal {
            sqlite::exec(db, "PRAGMA synchronous = NORMAL");
        }
    }
    return db;
}

fn close(db: sqlite::Db) -> bool {
    return sqlite::close(db);
}

inline fn run<F>() -> sqlite::Error[] {
    return sqlite::run() { F(); };
}

inline fn tx<F>(db: sqlite::Db) -> sqlite::Error[] {
    return sqlite::transaction(db) { F(); };
}

fn exec(db: sqlite::Db, sql) {
    sqlite::exec(db, sql);
}

fn exec_changes(db: sqlite::Db, sql) -> i64 {
    sqlite::exec(db, sql);
    return sqlite::changes(db);
}

fn changes(db: sqlite::Db) -> i64 {
    return sqlite::changes(db);
}

struct Blob {
    data: u8[>..] = [],
}

struct BlobRef {
    data: const u8[:] = "",
}

fn blob(bytes: const u8[:]) -> Blob {
    var d: u8[>..] = [];
    d.append(bytes);
    return Blob { data: d };
}

fn blob_ref(bytes: const u8[:]) -> BlobRef {
    return BlobRef { data: bytes };
}

struct Opt<T> {
    has: bool = false,
    val: T,
}

fn some<T>(v: T) -> Opt<T> {
    return Opt<T> { has: true, val: v };
}

fn none<T>() -> Opt<T> {
    return Opt<T> { has: false, val: default<T>() };
}

struct Val {
    kind: i32 = 0, // 0=NULL, 1=INT, 2=FLOAT, 3=TEXT, 4=BLOB
    i: i64 = 0,
    f: f64 = 0.0,
    b: const u8[:] = "",
}

fn val_null() -> Val { return Val { kind: 0 }; }
fn val_i64(v: i64) -> Val { return Val { kind: 1, i: v }; }
fn val_bool(v: bool) -> Val { return Val { kind: 1, i: if v { 1 } else { 0 } }; }
fn val_f64(v: f64) -> Val { return Val { kind: 2, f: v }; }
fn val_text(v: const u8[:]) -> Val { return Val { kind: 3, b: v }; }
fn val_blob(v: const u8[:]) -> Val { return Val { kind: 4, b: v }; }

fn bind_val(s, idx: i64, v: i8, rank: i32) { sqlite::bind_i64(s, idx, v); }
fn bind_val(s, idx: i64, v: i16, rank: i32) { sqlite::bind_i64(s, idx, v); }
fn bind_val(s, idx: i64, v: i32, rank: i32) { sqlite::bind_i64(s, idx, v); }
fn bind_val(s, idx: i64, v: i64, rank: i32) { sqlite::bind_i64(s, idx, v); }
fn bind_val(s, idx: i64, v: u8, rank: i32) { sqlite::bind_i64(s, idx, v); }
fn bind_val(s, idx: i64, v: u16, rank: i32) { sqlite::bind_i64(s, idx, v); }
fn bind_val(s, idx: i64, v: u32, rank: i32) { sqlite::bind_i64(s, idx, v); }

fn bind_val(s, idx: i64, v: u64, rank: i32) {
    if v > MAX_I64 { sqlite::fail(sqlite::RANGE, "u64 exceeds sqlite i64 range"); }
    sqlite::bind_i64(s, idx, v as! i64);
}

fn bind_val(s, idx: i64, v: f32, rank: i32) { sqlite::bind_f64(s, idx, v); }
fn bind_val(s, idx: i64, v: f64, rank: i32) { sqlite::bind_f64(s, idx, v); }
fn bind_val(s, idx: i64, v: bool, rank: i32) { sqlite::bind_i64(s, idx, if v { 1 } else { 0 }); }
fn bind_val(s, idx: i64, v: const u8[:], rank: i32) { sqlite::bind_text(s, idx, v); }
fn bind_val(s, idx: i64, v: const u8[>..]& , rank: i32) { sqlite::bind_text(s, idx, v); }
fn bind_val(s, idx: i64, v: const Blob&, rank: i32) { sqlite::bind_blob(s, idx, v.data); }
fn bind_val(s, idx: i64, v: BlobRef, rank: i32) { sqlite::bind_blob(s, idx, v.data); }

fn bind_val(s, idx: i64, v: const Val&, rank: i32) {
    if v.kind == 1 { sqlite::bind_i64(s, idx, v.i); }
    else if v.kind == 2 { sqlite::bind_f64(s, idx, v.f); }
    else if v.kind == 3 { sqlite::bind_text(s, idx, v.b); }
    else if v.kind == 4 { sqlite::bind_blob(s, idx, v.b); }
    else { sqlite::bind_null(s, idx); }
}

fn bind_val<T>(s, idx: i64, v: const Opt<T>&, rank: i32) {
    if v.has {
        bind_val(s, idx, v.val, 0 as i32);
    } else {
        sqlite::bind_null(s, idx);
    }
}

fn bind_named<P>(s: sqlite::Stmt, params: P) {
    var key: u8[>..] = [];
    const for <N, A> in fields<P> {
        key.clear();
        key.push(':');
        key.append(N);
        let idx = sqlite::bind_index_c(s.id, key);
        if idx > 0 {
            bind_val(s, idx, params.A, 0 as i32);
        }
    }
}

fn bind_pos_list(s, args: const Val[:]) {
    var idx: i64 = 1;
    for a in args {
        bind_val(s, idx, a, 0 as i32);
        idx += 1;
    }
}

fn require_col_type(s, col: i64, expected: i32, type_name: const u8[:]) {
    let ct = sqlite::column_type(s, col);
    if ct != expected {
        sqlite::fail(MISMATCH, str("column type mismatch: expected ", type_name));
    }
}

fn read_col_nonnull(s, col: i64, out: i8&, rank: i32) {
    require_col_type(s, col, sqlite::INTEGER, "INTEGER");
    let v = sqlite::column_i64(s, col);
    if v < -128 || v > 127 { sqlite::fail(sqlite::RANGE, "i8 out of range"); }
    out = v as! i8;
}

fn read_col_nonnull(s, col: i64, out: i16&, rank: i32) {
    require_col_type(s, col, sqlite::INTEGER, "INTEGER");
    let v = sqlite::column_i64(s, col);
    if v < -32768 || v > 32767 { sqlite::fail(sqlite::RANGE, "i16 out of range"); }
    out = v as! i16;
}

fn read_col_nonnull(s, col: i64, out: i32&, rank: i32) {
    require_col_type(s, col, sqlite::INTEGER, "INTEGER");
    let v = sqlite::column_i64(s, col);
    if v < -2147483648 || v > 2147483647 { sqlite::fail(sqlite::RANGE, "i32 out of range"); }
    out = v as! i32;
}

fn read_col_nonnull(s, col: i64, out: i64&, rank: i32) {
    require_col_type(s, col, sqlite::INTEGER, "INTEGER");
    out = sqlite::column_i64(s, col);
}

fn read_col_nonnull(s, col: i64, out: u8&, rank: i32) {
    require_col_type(s, col, sqlite::INTEGER, "INTEGER");
    let v = sqlite::column_i64(s, col);
    if v < 0 || v > 255 { sqlite::fail(sqlite::RANGE, "u8 out of range"); }
    out = v as! u8;
}

fn read_col_nonnull(s, col: i64, out: u16&, rank: i32) {
    require_col_type(s, col, sqlite::INTEGER, "INTEGER");
    let v = sqlite::column_i64(s, col);
    if v < 0 || v > 65535 { sqlite::fail(sqlite::RANGE, "u16 out of range"); }
    out = v as! u16;
}

fn read_col_nonnull(s, col: i64, out: u32&, rank: i32) {
    require_col_type(s, col, sqlite::INTEGER, "INTEGER");
    let v = sqlite::column_i64(s, col);
    if v < 0 || v > 4294967295 { sqlite::fail(sqlite::RANGE, "u32 out of range"); }
    out = v as! u32;
}

fn read_col_nonnull(s, col: i64, out: u64&, rank: i32) {
    require_col_type(s, col, sqlite::INTEGER, "INTEGER");
    let v = sqlite::column_i64(s, col);
    if v < 0 { sqlite::fail(sqlite::RANGE, "u64 cannot be negative"); }
    out = v as! u64;
}

fn read_col_nonnull(s, col: i64, out: f32&, rank: i32) {
    let ct = sqlite::column_type(s, col);
    if ct != sqlite::FLOAT && ct != sqlite::INTEGER {
        sqlite::fail(MISMATCH, "column type mismatch: expected REAL");
    }
    out = sqlite::column_f64(s, col) as f32;
}

fn read_col_nonnull(s, col: i64, out: f64&, rank: i32) {
    let ct = sqlite::column_type(s, col);
    if ct != sqlite::FLOAT && ct != sqlite::INTEGER {
        sqlite::fail(MISMATCH, "column type mismatch: expected REAL");
    }
    out = sqlite::column_f64(s, col);
}

fn read_col_nonnull(s, col: i64, out: bool&, rank: i32) {
    require_col_type(s, col, sqlite::INTEGER, "INTEGER");
    out = sqlite::column_i64(s, col) != 0;
}

fn read_col_nonnull(s, col: i64, out: u8[>..]&, rank: i32) {
    require_col_type(s, col, sqlite::TEXT, "TEXT");
    out.clear();
    sqlite::column_text(s, col, out);
}

fn read_col_nonnull(s, col: i64, out: Blob&, rank: i32) {
    require_col_type(s, col, sqlite::BLOB, "BLOB");
    out.data.clear();
    sqlite::column_blob(s, col, out.data);
}

fn read_col<T>(s, col: i64, out: Opt<T>&, rank: i32) {
    if sqlite::is_null(s, col) {
        out.has = false;
        return;
    }
    out.has = true;
    read_col_nonnull(s, col, &out.val, 0 as i32);
}

fn read_col<T>(s, col: i64, out: T&, rank: f64) {
    if sqlite::is_null(s, col) {
        sqlite::fail(sqlite::MISUSE, "unexpected NULL for non-optional field");
    }
    read_col_nonnull(s, col, out, 0 as i32);
}

fn is_opt_field<T>(v: const Opt<T>&, rank: i32) -> bool { return true; }
fn is_opt_field<T>(v: const T&, rank: f64) -> bool { return false; }

fn scan_row<T>(s: sqlite::Stmt, out: T&) {
    let n = sqlite::column_count(s);
    var col_name: u8[>..] = [];
    for col in n {
        col_name.clear();
        sqlite::column_name(s, col, col_name);
        var matched = false;
        const for <N, A> in fields<T> {
            if !matched && col_name == N {
                matched = true;
                read_col(s, col, &out.A, 0 as i32);
            }
        }
    }
}

fn scan_row_strict<T>(s: sqlite::Stmt, out: T&) {
    let n = sqlite::column_count(s);
    var col_name: u8[>..] = [];
    var seen_mask: u64 = 0;
    for col in n {
        col_name.clear();
        sqlite::column_name(s, col, col_name);
        var matched = false;
        var fidx: u64 = 0;
        const for <N, A> in fields<T> {
            if !matched && col_name == N {
                matched = true;
                if fidx < 64 { seen_mask = seen_mask | ((1 as u64) << fidx); }
                read_col(s, col, &out.A, 0 as i32);
            }
            fidx += 1;
        }
        if !matched {
            sqlite::fail(sqlite::MISUSE, str("unmapped column in strict scan: ", col_name));
        }
    }
    var fidx: u64 = 0;
    const for <N, A> in fields<T> {
        if fidx < 64 && (seen_mask & ((1 as u64) << fidx)) == 0 && !is_opt_field(out.A, 0 as i32) {
            sqlite::fail(sqlite::MISUSE, str("missing non-optional field in strict scan: ", N));
        }
        fidx += 1;
    }
}

struct Stmt {
    raw: sqlite::Stmt,
}

fn prepare(db: sqlite::Db, sql) -> Stmt {
    return Stmt { raw: sqlite::prepare(db, sql) };
}

fn finalize(st: Stmt) { sqlite::finalize(st.raw); }
fn reset(st: Stmt) { sqlite::reset(st.raw); }
fn clear_bindings(st: Stmt) { sqlite::clear_bindings(st.raw); }

fn bind<P>(st: Stmt, params: P) {
    sqlite::reset(st.raw);
    sqlite::clear_bindings(st.raw);
    bind_named(st.raw, params);
}

fn bind_args(st, args: const Val[:]) {
    sqlite::reset(st.raw);
    sqlite::clear_bindings(st.raw);
    bind_pos_list(st.raw, args);
}

fn step_exec(db, st: Stmt) -> i64 {
    while sqlite::step(st.raw) {}
    return sqlite::changes(db);
}

fn step_one<T>(st: Stmt, out: T&) -> bool {
    guard sqlite::step(st.raw) else { return false; }
    scan_row(st.raw, out);
    return true;
}

fn step_all<T>(st: Stmt, out: T[>..]&) {
    out.clear();
    while sqlite::step(st.raw) {
        var row = T { .. };
        scan_row(st.raw, row);
        out.push(row);
    }
}

fn rethrow_errs(errs: const sqlite::Error[:]) {
    for e in errs {
        sqlite::fail(e.code, e.message);
    }
}

fn exec<P>(db: sqlite::Db, sql: const u8[:], params: P) -> i64 {
    let s = sqlite::prepare(db, sql);
    let errs = sqlite::run() {
        bind_named(s, params);
        while sqlite::step(s) {}
    };
    sqlite::finalize(s);
    rethrow_errs(errs);
    return sqlite::changes(db);
}

fn exec_args(db: sqlite::Db, sql, args: const Val[:]) -> i64 {
    let s = sqlite::prepare(db, sql);
    let errs = sqlite::run() {
        bind_pos_list(s, args);
        while sqlite::step(s) {}
    };
    sqlite::finalize(s);
    rethrow_errs(errs);
    return sqlite::changes(db);
}

fn build_insert_sql<T>(table: const u8[:], or_ignore: bool, sql: u8[>..]&) {
    sql.append(if or_ignore { "INSERT OR IGNORE INTO " } else { "INSERT INTO " });
    quote_ident(sql, table);
    var count: i64 = 0;
    const for <N, A> in fields<T> {
        count += 1;
    }
    if count == 0 {
        sql.append(" DEFAULT VALUES");
        return;
    }
    sql.append(" (");
    var idx: i64 = 0;
    const for <N, A> in fields<T> {
        if idx > 0 { sql.append(", "); }
        quote_ident(sql, N);
        idx += 1;
    }
    sql.append(") VALUES (");
    for i in count {
        if i > 0 { sql.append(", "); }
        sql.push('?');
    }
    sql.push(')');
}

fn insert_impl<T>(db: sqlite::Db, table: const u8[:], row: T, or_ignore: bool) -> i64 {
    var sql: u8[>..] = [];
    build_insert_sql<T>(table, or_ignore, sql);
    let s = sqlite::prepare(db, sql);
    let errs = sqlite::run() {
        var idx: i64 = 1;
        const for <N, A> in fields<T> {
            bind_val(s, idx, row.A, 0 as i32);
            idx += 1;
        }
        while sqlite::step(s) {}
    };
    sqlite::finalize(s);
    rethrow_errs(errs);
    return sqlite::last_insert_rowid(db);
}

fn insert<T>(db: sqlite::Db, table: const u8[:], row: T) -> i64 {
    return insert_impl(db, table, row, false);
}

fn insert_or_ignore<T>(db: sqlite::Db, table: const u8[:], row: T) -> i64 {
    return insert_impl(db, table, row, true);
}

fn insert_many<T>(db: sqlite::Db, table: const u8[:], rows: const T[:]) -> i64 {
    guard rows.len > 0 else { return 0; }
    var sql: u8[>..] = [];
    build_insert_sql<T>(table, false, sql);
    let s = sqlite::prepare(db, sql);
    var total: i64 = 0;
    let errs = sqlite::run() {
        for r in rows {
            sqlite::reset(s);
            sqlite::clear_bindings(s);
            var idx: i64 = 1;
            const for <N, A> in fields<T> {
                bind_val(s, idx, r.A, 0 as i32);
                idx += 1;
            }
            while sqlite::step(s) {}
            total += sqlite::changes(db);
        }
    };
    sqlite::finalize(s);
    rethrow_errs(errs);
    return total;
}

fn upsert<T>(db: sqlite::Db, table: const u8[:], row: T, conflict_col: const u8[:]) -> i64 {
    var sql: u8[>..] = [];
    build_insert_sql<T>(table, false, sql);
    sql.append(" ON CONFLICT(");
    quote_ident(sql, conflict_col);
    sql.append(") DO UPDATE SET ");
    var updated: i64 = 0;
    const for <N, A> in fields<T> {
        if N != conflict_col {
            if updated > 0 { sql.append(", "); }
            quote_ident(sql, N);
            sql.append(" = excluded.");
            quote_ident(sql, N);
            updated += 1;
        }
    }
    if updated == 0 {
        sql.clear();
        build_insert_sql<T>(table, true, sql);
    }
    let s = sqlite::prepare(db, sql);
    let errs = sqlite::run() {
        var idx: i64 = 1;
        const for <N, A> in fields<T> {
            bind_val(s, idx, row.A, 0 as i32);
            idx += 1;
        }
        while sqlite::step(s) {}
    };
    sqlite::finalize(s);
    rethrow_errs(errs);
    return sqlite::changes(db);
}

fn update<T>(db: sqlite::Db, table: const u8[:], row: T, pk: const u8[:] = "id") -> i64 {
    var sql: u8[>..] = [];
    sql.append("UPDATE ");
    quote_ident(sql, table);
    sql.append(" SET ");
    var set_count: i64 = 0;
    var has_pk = false;
    const for <N, A> in fields<T> {
        if N == pk {
            has_pk = true;
        } else {
            if set_count > 0 { sql.append(", "); }
            quote_ident(sql, N);
            sql.append(" = ?");
            set_count += 1;
        }
    }
    if !has_pk || set_count == 0 {
        sqlite::fail(sqlite::MISUSE, "update requires pk field and at least one non-pk field");
    }
    sql.append(" WHERE ");
    quote_ident(sql, pk);
    sql.append(" = ?");

    let s = sqlite::prepare(db, sql);
    let errs = sqlite::run() {
        var idx: i64 = 1;
        const for <N, A> in fields<T> {
            if N != pk {
                bind_val(s, idx, row.A, 0 as i32);
                idx += 1;
            }
        }
        const for <N, A> in fields<T> {
            if N == pk {
                bind_val(s, idx, row.A, 0 as i32);
            }
        }
        while sqlite::step(s) {}
    };
    sqlite::finalize(s);
    rethrow_errs(errs);
    return sqlite::changes(db);
}

inline fn each<T, F>(db: sqlite::Db, sql: const u8[:]) {
    let s = sqlite::prepare(db, sql);
    defer sqlite::finalize(s);
    while sqlite::step(s) {
        var row = T { .. };
        scan_row(s, row);
        F(row);
    }
}

inline fn each<T, P, F>(db: sqlite::Db, sql: const u8[:], params: P) {
    let s = sqlite::prepare(db, sql);
    defer sqlite::finalize(s);
    bind_named(s, params);
    while sqlite::step(s) {
        var row = T { .. };
        scan_row(s, row);
        F(row);
    }
}

inline fn each_strict<T, P, F>(db: sqlite::Db, sql: const u8[:], params: P) {
    let s = sqlite::prepare(db, sql);
    defer sqlite::finalize(s);
    bind_named(s, params);
    while sqlite::step(s) {
        var row = T { .. };
        scan_row_strict(s, row);
        F(row);
    }
}

fn all<T>(db: sqlite::Db, sql: const u8[:], out: T[>..]&) {
    out.clear();
    let s = sqlite::prepare(db, sql);
    let errs = sqlite::run() {
        while sqlite::step(s) {
            var row = T { .. };
            scan_row(s, row);
            out.push(row);
        }
    };
    sqlite::finalize(s);
    rethrow_errs(errs);
}

fn all<T, P>(db: sqlite::Db, sql: const u8[:], params: P, out: T[>..]&) {
    out.clear();
    let s = sqlite::prepare(db, sql);
    let errs = sqlite::run() {
        bind_named(s, params);
        while sqlite::step(s) {
            var row = T { .. };
            scan_row(s, row);
            out.push(row);
        }
    };
    sqlite::finalize(s);
    rethrow_errs(errs);
}

fn all_args<T>(db: sqlite::Db, sql: const u8[:], args: const Val[:], out: T[>..]&) {
    out.clear();
    let s = sqlite::prepare(db, sql);
    let errs = sqlite::run() {
        bind_pos_list(s, args);
        while sqlite::step(s) {
            var row = T { .. };
            scan_row(s, row);
            out.push(row);
        }
    };
    sqlite::finalize(s);
    rethrow_errs(errs);
}

fn one<T>(db: sqlite::Db, sql: const u8[:], out: T&) -> bool {
    let s = sqlite::prepare(db, sql);
    var ok = false;
    let errs = sqlite::run() {
        if sqlite::step(s) {
            scan_row(s, out);
            ok = true;
        }
    };
    sqlite::finalize(s);
    rethrow_errs(errs);
    return ok;
}

fn one<T, P>(db: sqlite::Db, sql: const u8[:], params: P, out: T&) -> bool {
    let s = sqlite::prepare(db, sql);
    var ok = false;
    let errs = sqlite::run() {
        bind_named(s, params);
        if sqlite::step(s) {
            scan_row(s, out);
            ok = true;
        }
    };
    sqlite::finalize(s);
    rethrow_errs(errs);
    return ok;
}

fn one_strict<T>(db: sqlite::Db, sql: const u8[:], out: T&) -> bool {
    let s = sqlite::prepare(db, sql);
    var ok = false;
    let errs = sqlite::run() {
        if sqlite::step(s) {
            scan_row_strict(s, out);
            ok = true;
        }
    };
    sqlite::finalize(s);
    rethrow_errs(errs);
    return ok;
}

fn one_strict<T, P>(db: sqlite::Db, sql: const u8[:], params: P, out: T&) -> bool {
    let s = sqlite::prepare(db, sql);
    var ok = false;
    let errs = sqlite::run() {
        bind_named(s, params);
        if sqlite::step(s) {
            scan_row_strict(s, out);
            ok = true;
        }
    };
    sqlite::finalize(s);
    rethrow_errs(errs);
    return ok;
}

fn one_args<T>(db: sqlite::Db, sql: const u8[:], args: const Val[:], out: T&) -> bool {
    let s = sqlite::prepare(db, sql);
    var ok = false;
    let errs = sqlite::run() {
        bind_pos_list(s, args);
        if sqlite::step(s) {
            scan_row(s, out);
            ok = true;
        }
    };
    sqlite::finalize(s);
    rethrow_errs(errs);
    return ok;
}

fn count(db: sqlite::Db, sql) -> i64 {
    let s = sqlite::prepare(db, sql);
    var res: i64 = 0;
    let errs = sqlite::run() {
        if sqlite::step(s) {
            res = sqlite::column_i64(s, 0);
        }
    };
    sqlite::finalize(s);
    rethrow_errs(errs);
    return res;
}

fn count<P>(db: sqlite::Db, sql: const u8[:], params: P) -> i64 {
    let s = sqlite::prepare(db, sql);
    var res: i64 = 0;
    let errs = sqlite::run() {
        bind_named(s, params);
        if sqlite::step(s) {
            res = sqlite::column_i64(s, 0);
        }
    };
    sqlite::finalize(s);
    rethrow_errs(errs);
    return res;
}

fn exists(db: sqlite::Db, sql) -> bool {
    let s = sqlite::prepare(db, sql);
    var ok = false;
    let errs = sqlite::run() {
        ok = sqlite::step(s);
    };
    sqlite::finalize(s);
    rethrow_errs(errs);
    return ok;
}

fn exists<P>(db: sqlite::Db, sql: const u8[:], params: P) -> bool {
    let s = sqlite::prepare(db, sql);
    var ok = false;
    let errs = sqlite::run() {
        bind_named(s, params);
        ok = sqlite::step(s);
    };
    sqlite::finalize(s);
    rethrow_errs(errs);
    return ok;
}

fn scalar_i64(db: sqlite::Db, sql) -> i64, bool {
    let s = sqlite::prepare(db, sql);
    var v: i64 = 0;
    var ok = false;
    let errs = sqlite::run() {
        if sqlite::step(s) && !sqlite::is_null(s, 0) {
            read_col_nonnull(s, 0, &v, 0 as i32);
            ok = true;
        }
    };
    sqlite::finalize(s);
    rethrow_errs(errs);
    return v, ok;
}

fn scalar_i64<P>(db: sqlite::Db, sql: const u8[:], params: P) -> i64, bool {
    let s = sqlite::prepare(db, sql);
    var v: i64 = 0;
    var ok = false;
    let errs = sqlite::run() {
        bind_named(s, params);
        if sqlite::step(s) && !sqlite::is_null(s, 0) {
            read_col_nonnull(s, 0, &v, 0 as i32);
            ok = true;
        }
    };
    sqlite::finalize(s);
    rethrow_errs(errs);
    return v, ok;
}

fn scalar_f64(db: sqlite::Db, sql) -> f64, bool {
    let s = sqlite::prepare(db, sql);
    var v: f64 = 0.0;
    var ok = false;
    let errs = sqlite::run() {
        if sqlite::step(s) && !sqlite::is_null(s, 0) {
            read_col_nonnull(s, 0, &v, 0 as i32);
            ok = true;
        }
    };
    sqlite::finalize(s);
    rethrow_errs(errs);
    return v, ok;
}

fn scalar_f64<P>(db: sqlite::Db, sql: const u8[:], params: P) -> f64, bool {
    let s = sqlite::prepare(db, sql);
    var v: f64 = 0.0;
    var ok = false;
    let errs = sqlite::run() {
        bind_named(s, params);
        if sqlite::step(s) && !sqlite::is_null(s, 0) {
            read_col_nonnull(s, 0, &v, 0 as i32);
            ok = true;
        }
    };
    sqlite::finalize(s);
    rethrow_errs(errs);
    return v, ok;
}

fn scalar_text(db: sqlite::Db, sql, out: u8[>..]&) -> bool {
    out.clear();
    let s = sqlite::prepare(db, sql);
    var ok = false;
    let errs = sqlite::run() {
        if sqlite::step(s) && !sqlite::is_null(s, 0) {
            read_col_nonnull(s, 0, out, 0 as i32);
            ok = true;
        }
    };
    sqlite::finalize(s);
    rethrow_errs(errs);
    return ok;
}

fn scalar_text<P>(db: sqlite::Db, sql: const u8[:], params: P, out: u8[>..]&) -> bool {
    out.clear();
    let s = sqlite::prepare(db, sql);
    var ok = false;
    let errs = sqlite::run() {
        bind_named(s, params);
        if sqlite::step(s) && !sqlite::is_null(s, 0) {
            read_col_nonnull(s, 0, out, 0 as i32);
            ok = true;
        }
    };
    sqlite::finalize(s);
    rethrow_errs(errs);
    return ok;
}

fn scalar_opt<T>(db: sqlite::Db, sql: const u8[:], out: Opt<T>&) -> bool {
    let s = sqlite::prepare(db, sql);
    var ok = false;
    let errs = sqlite::run() {
        if sqlite::step(s) {
            read_col(s, 0, out, 0 as i32);
            ok = true;
        } else {
            out.has = false;
        }
    };
    sqlite::finalize(s);
    rethrow_errs(errs);
    return ok;
}

fn scalar_opt<T, P>(db: sqlite::Db, sql: const u8[:], params: P, out: Opt<T>&) -> bool {
    let s = sqlite::prepare(db, sql);
    var ok = false;
    let errs = sqlite::run() {
        bind_named(s, params);
        if sqlite::step(s) {
            read_col(s, 0, out, 0 as i32);
            ok = true;
        } else {
            out.has = false;
        }
    };
    sqlite::finalize(s);
    rethrow_errs(errs);
    return ok;
}
