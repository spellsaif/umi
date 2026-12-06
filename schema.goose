namespace umi;

import std;
import sqlite from "github.com/kaitk/goose-sqlite@v0.0.3";
import .umi;

fn sql_type_of<T>() -> const u8[:], bool {
    const if same<T, i8> || same<T, i16> || same<T, i32> || same<T, i64>
          || same<T, u8> || same<T, u16> || same<T, u32> || same<T, u64>
          || same<T, bool> {
        return "INTEGER", true;
    } else const if same<T, f32> || same<T, f64> {
        return "REAL", true;
    } else const if same<T, Blob> || same<T, BlobRef> {
        return "BLOB", true;
    } else const if same<T, const u8[:]> || same<T, u8[>..]> || same<T, u8[]> {
        return "TEXT", true;
    } else {
        return "", false;
    }
}

fn sql_col_type<T>(v: const Opt<T>&, rank: i32) -> const u8[:], bool {
    return sql_type_of<T>();
}

fn sql_col_type<T>(v: const T&, rank: f64) -> const u8[:], bool {
    return sql_type_of<T>();
}

fn is_optional_type<T>(v: const Opt<T>&, rank: i32) -> bool { return true; }
fn is_optional_type<T>(v: const T&, rank: f64) -> bool { return false; }

fn create_table<T>(db: sqlite::Db, table: const u8[:], pk: const u8[:] = "id", autoincrement: bool = false) {
    var row = T { .. };
    var sql: u8[>..] = [];
    sql.append("CREATE TABLE IF NOT EXISTS ");
    quote_ident(sql, table);
    sql.append(" (");
    var count: i64 = 0;
    const for <N, A> in fields<T> {
        if count > 0 { sql.append(", "); }
        count += 1;
        quote_ident(sql, N);
        sql.push(' ');
        let col_t, ok = sql_col_type(row.A, 0 as i32);
        if !ok {
            sqlite::fail(sqlite::MISUSE, str("unsupported column type for field: ", N));
        }
        sql.append(col_t);
        if pk.len > 0 && N == pk {
            sql.append(" PRIMARY KEY");
            if autoincrement && col_t == "INTEGER" {
                sql.append(" AUTOINCREMENT");
            }
        } else if !is_optional_type(row.A, 0 as i32) {
            sql.append(" NOT NULL");
        }
    }
    if count == 0 {
        sqlite::fail(sqlite::MISUSE, "create_table requires a struct with at least one field");
    }
    sql.push(')');
    sqlite::exec(db, sql);
}

fn drop_table(db, table: const u8[:]) {
    var sql: u8[>..] = [];
    sql.append("DROP TABLE IF EXISTS ");
    quote_ident(sql, table);
    sqlite::exec(db, sql);
}

fn create_index(db, table: const u8[:], index_name: const u8[:], cols: const u8[:], unique: bool = false) {
    var sql: u8[>..] = [];
    sql.append(if unique { "CREATE UNIQUE INDEX IF NOT EXISTS " } else { "CREATE INDEX IF NOT EXISTS " });
    quote_ident(sql, index_name);
    sql.append(" ON ");
    quote_ident(sql, table);
    sql.append(" (");
    sql.append(cols);
    sql.push(')');
    sqlite::exec(db, sql);
}

fn add_column(db, table: const u8[:], col_name: const u8[:], col_type: const u8[:],
              not_null: bool = false, default_sql: const u8[:] = "") {
    var sql: u8[>..] = [];
    sql.append("ALTER TABLE ");
    quote_ident(sql, table);
    sql.append(" ADD COLUMN ");
    quote_ident(sql, col_name);
    sql.push(' ');
    sql.append(col_type);
    if not_null {
        sql.append(" NOT NULL");
    }
    if default_sql.len > 0 {
        sql.append(" DEFAULT ");
        sql.append(default_sql);
    }
    sqlite::exec(db, sql);
}

struct MigrationVersion {
    version: i64 = 0,
}

struct MigrationEntry {
    version: i64 = 0,
    name: const u8[:] = "",
}

fn ensure_migrations_table(db) {
    sqlite::exec(db, "CREATE TABLE IF NOT EXISTS _umi_migrations (version INTEGER PRIMARY KEY, name TEXT NOT NULL DEFAULT '', applied_at TEXT NOT NULL DEFAULT (datetime('now')))");
}

fn current_version(db) -> i64 {
    ensure_migrations_table(db);
    return umi::count(db, "SELECT COALESCE(MAX(version), 0) FROM _umi_migrations");
}

fn has_migration(db, version: i64) -> bool {
    ensure_migrations_table(db);
    return umi::count(db, "SELECT COUNT(*) FROM _umi_migrations WHERE version = :version", MigrationVersion { version: version }) > 0;
}

inline fn migrate<F>(db: sqlite::Db, version: i64, name: const u8[:] = "") {
    ensure_migrations_table(db);
    let n = umi::count(db, "SELECT COUNT(*) FROM _umi_migrations WHERE version = :version", MigrationVersion { version: version });
    if n > 0 { return; }
    let errs = sqlite::transaction(db) {
        F();
        let _ = umi::exec(db, "INSERT INTO _umi_migrations (version, name) VALUES (:version, :name)", MigrationEntry { version: version, name: name });
    };
    for e in errs {
        sqlite::fail(e.code, e.message);
    }
}

inline fn migrate_strict<F>(db: sqlite::Db, version: i64, name: const u8[:] = "") {
    ensure_migrations_table(db);
    if has_migration(db, version) { return; }
    let cur = current_version(db);
    if version != cur + 1 {
        sqlite::fail(sqlite::MISUSE, "out-of-order migration version");
    }
    let errs = sqlite::transaction(db) {
        F();
        let _ = umi::exec(db, "INSERT INTO _umi_migrations (version, name) VALUES (:version, :name)", MigrationEntry { version: version, name: name });
    };
    for e in errs {
        sqlite::fail(e.code, e.message);
    }
}
