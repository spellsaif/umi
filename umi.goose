namespace umi;

import std;
import sqlite from "github.com/kaitk/goose-sqlite@v0.0.3";
import .schema;

let MAX_I64: u64 = 9223372036854775807;

fn open(path, wal: bool = true, busy_ms: i64 = 5000) -> sqlite::Db {
    let db = sqlite::open(path);
    if busy_ms > 0 { sqlite::busy_timeout(db, busy_ms); }
    if wal && path != ":memory:" {
        sqlite::exec(db, "PRAGMA journal_mode = WAL");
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
        let idx = sqlite::parameter(s, key);
        if idx > 0 {
            bind_val(s, idx, params.A, 0 as i32);
        }
    }
}

fn read_col_nonnull(s, col: i64, out: i8&, rank: i32) {
    let v = sqlite::column_i64(s, col);
    if v < -128 || v > 127 { sqlite::fail(sqlite::RANGE, "i8 out of range"); }
    out = v as! i8;
}

fn read_col_nonnull(s, col: i64, out: i16&, rank: i32) {
    let v = sqlite::column_i64(s, col);
    if v < -32768 || v > 32767 { sqlite::fail(sqlite::RANGE, "i16 out of range"); }
    out = v as! i16;
}

fn read_col_nonnull(s, col: i64, out: i32&, rank: i32) {
    let v = sqlite::column_i64(s, col);
    if v < -2147483648 || v > 2147483647 { sqlite::fail(sqlite::RANGE, "i32 out of range"); }
    out = v as! i32;
}

fn read_col_nonnull(s, col: i64, out: i64&, rank: i32) {
    out = sqlite::column_i64(s, col);
}

fn read_col_nonnull(s, col: i64, out: u8&, rank: i32) {
    let v = sqlite::column_i64(s, col);
    if v < 0 || v > 255 { sqlite::fail(sqlite::RANGE, "u8 out of range"); }
    out = v as! u8;
}

fn read_col_nonnull(s, col: i64, out: u16&, rank: i32) {
    let v = sqlite::column_i64(s, col);
    if v < 0 || v > 65535 { sqlite::fail(sqlite::RANGE, "u16 out of range"); }
    out = v as! u16;
}

fn read_col_nonnull(s, col: i64, out: u32&, rank: i32) {
    let v = sqlite::column_i64(s, col);
    if v < 0 || v > 4294967295 { sqlite::fail(sqlite::RANGE, "u32 out of range"); }
    out = v as! u32;
}

fn read_col_nonnull(s, col: i64, out: u64&, rank: i32) {
    let v = sqlite::column_i64(s, col);
    if v < 0 { sqlite::fail(sqlite::RANGE, "u64 cannot be negative"); }
    out = v as! u64;
}

fn read_col_nonnull(s, col: i64, out: f32&, rank: i32) {
    out = sqlite::column_f64(s, col) as f32;
}

fn read_col_nonnull(s, col: i64, out: f64&, rank: i32) {
    out = sqlite::column_f64(s, col);
}

fn read_col_nonnull(s, col: i64, out: bool&, rank: i32) {
    out = sqlite::column_i64(s, col) != 0;
}

fn read_col_nonnull(s, col: i64, out: u8[>..]&, rank: i32) {
    out.clear();
    sqlite::column_text(s, col, out);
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

fn scan_row<T>(s: sqlite::Stmt, out: T&) {
    let n = sqlite::column_count(s);
    var col_name: u8[>..] = [];
    for col in n {
        col_name.clear();
        sqlite::column_name(s, col, col_name);
        const for <N, A> in fields<T> {
            if col_name == N {
                read_col(s, col, &out.A, 0 as i32);
            }
        }
    }
}

fn exec<P>(db: sqlite::Db, sql: const u8[:], params: P) -> i64 {
    let s = sqlite::prepare(db, sql);
    defer sqlite::finalize(s);
    bind_named(s, params);
    while sqlite::step(s) {}
    return sqlite::changes(db);
}

fn insert<T>(db: sqlite::Db, table: const u8[:], row: T) -> i64 {
    var sql: u8[>..] = [];
    sql.append("INSERT INTO ");
    sql.append(table);
    sql.append(" (");
    var count: i64 = 0;
    const for <N, A> in fields<T> {
        if count > 0 { sql.append(", "); }
        sql.append(N);
        count += 1;
    }
    sql.append(") VALUES (");
    for i in count {
        if i > 0 { sql.append(", "); }
        sql.push('?');
    }
    sql.push(')');

    let s = sqlite::prepare(db, sql);
    defer sqlite::finalize(s);
    var idx: i64 = 1;
    const for <N, A> in fields<T> {
        bind_val(s, idx, row.A, 0 as i32);
        idx += 1;
    }
    while sqlite::step(s) {}
    return sqlite::last_insert_rowid(db);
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

fn all<T>(db: sqlite::Db, sql: const u8[:], out: T[>..]&) {
    out.clear();
    let s = sqlite::prepare(db, sql);
    defer sqlite::finalize(s);
    while sqlite::step(s) {
        var row = T { .. };
        scan_row(s, row);
        out.push(row);
    }
}

fn all<T, P>(db: sqlite::Db, sql: const u8[:], params: P, out: T[>..]&) {
    out.clear();
    let s = sqlite::prepare(db, sql);
    defer sqlite::finalize(s);
    bind_named(s, params);
    while sqlite::step(s) {
        var row = T { .. };
        scan_row(s, row);
        out.push(row);
    }
}

fn one<T>(db: sqlite::Db, sql: const u8[:], out: T&) -> bool {
    let s = sqlite::prepare(db, sql);
    defer sqlite::finalize(s);
    guard sqlite::step(s) else { return false; }
    scan_row(s, out);
    return true;
}

fn one<T, P>(db: sqlite::Db, sql: const u8[:], params: P, out: T&) -> bool {
    let s = sqlite::prepare(db, sql);
    defer sqlite::finalize(s);
    bind_named(s, params);
    guard sqlite::step(s) else { return false; }
    scan_row(s, out);
    return true;
}

fn count(db: sqlite::Db, sql) -> i64 {
    let s = sqlite::prepare(db, sql);
    defer sqlite::finalize(s);
    guard sqlite::step(s) else { return 0; }
    return sqlite::column_i64(s, 0);
}

fn count<P>(db: sqlite::Db, sql: const u8[:], params: P) -> i64 {
    let s = sqlite::prepare(db, sql);
    defer sqlite::finalize(s);
    bind_named(s, params);
    guard sqlite::step(s) else { return 0; }
    return sqlite::column_i64(s, 0);
}
