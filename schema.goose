namespace umi;

import std;
import sqlite from "github.com/kaitk/goose-sqlite@v0.0.3";
import .umi;

fn sql_type_of<T>() -> const u8[:] {
    const if same<T, i8> || same<T, i16> || same<T, i32> || same<T, i64>
          || same<T, u8> || same<T, u16> || same<T, u32> || same<T, u64>
          || same<T, bool> {
        return "INTEGER";
    } else const if same<T, f32> || same<T, f64> {
        return "REAL";
    } else {
        return "TEXT";
    }
}

fn sql_col_type<T>(v: const Opt<T>&, rank: i32) -> const u8[:] {
    return sql_type_of<T>();
}

fn sql_col_type<T>(v: const T&, rank: f64) -> const u8[:] {
    return sql_type_of<T>();
}

fn is_optional_type<T>(v: const Opt<T>&, rank: i32) -> bool { return true; }
fn is_optional_type<T>(v: const T&, rank: f64) -> bool { return false; }

fn create_table<T>(db: sqlite::Db, table: const u8[:], pk: const u8[:] = "id") {
    var row = T { .. };
    var sql: u8[>..] = [];
    sql.append("CREATE TABLE IF NOT EXISTS ");
    sql.append(table);
    sql.append(" (");
    var first = true;
    const for <N, A> in fields<T> {
        if !first { sql.append(", "); }
        first = false;
        sql.append(N);
        sql.push(' ');
        sql.append(sql_col_type(row.A, 0 as i32));
        if N == pk {
            sql.append(" PRIMARY KEY");
        } else if !is_optional_type(row.A, 0 as i32) {
            sql.append(" NOT NULL");
        }
    }
    sql.push(')');
    sqlite::exec(db, sql);
}

struct MigrationVersion {
    version: i64 = 0,
}

inline fn migrate<F>(db: sqlite::Db, version: i64) {
    sqlite::exec(db, "CREATE TABLE IF NOT EXISTS _umi_migrations (version INTEGER PRIMARY KEY)");
    let n = umi::count(db, "SELECT COUNT(*) FROM _umi_migrations WHERE version = :version", MigrationVersion { version: version });
    if n > 0 { return; }
    let errs = sqlite::transaction(db) {
        F();
        let _ = umi::exec(db, "INSERT INTO _umi_migrations (version) VALUES (:version)", MigrationVersion { version: version });
    };
    for e in errs {
        sqlite::fail(e.code, e.message);
    }
}
