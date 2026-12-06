# Umi

Umi is a minimal SQLite query and struct-mapping library for the [Goose](https://github.com/aardappel/goose) programming language, built on top of [`goose-sqlite`](https://github.com/kaitk/goose-sqlite).

Umi uses Goose's compile-time `fields<T>` struct reflection and `attempt` unwinding (via `goose-sqlite`) to provide parameterized `:name` bindings, column-name row decoding, scoped transactions, and idempotent schema migrations, pairing cleanly with [Nami](https://github.com/spellsaif/nami) in Goose backends.

## Requirements

- [Goose](https://github.com/aardappel/goose) `v2026.4`
- A C compiler (`gcc` or `clang`)

`goose-sqlite` vendors the SQLite amalgamation directly, so no system SQLite package is required.

## Quickstart

```goose
import std;
import sqlite from "github.com/kaitk/goose-sqlite@v0.0.3";
import umi from "..";

struct User {
    id: i64 = 0,
    age: i64 = 0,
    deleted_at: umi::Opt<i64> = umi::Opt<i64> { has: false, val: 0 },
    active: bool = true,
    name: u8[>..] = [],
}

struct CreateUser {
    name: const u8[:] = "",
    age: i64 = 0,
    deleted_at: umi::Opt<i64> = umi::Opt<i64> { has: false, val: 0 },
    active: bool = true,
}

struct ById {
    id: i64 = 0,
}

fn main() {
    let errs = umi::run() {
        let db = umi::open(":memory:");
        defer umi::close(db);

        umi::migrate(db, 1) {
            umi::create_table<User>(db, "users");
        };

        let id = umi::insert(db, "users", CreateUser {
            name: "Shaheen",
            age: 23,
            deleted_at: umi::none<i64>(),
            active: true,
        });

        var user = User { .. };
        if umi::one(db, "SELECT id, name, age, deleted_at, active FROM users WHERE id = :id", ById { id: id }, user) {
            print(user.id, user.name, user.age);
        }
    };
    for e in errs {
        print("umi error:", e.message);
    }
}
```

## Public API

### Connection and Transactions

- `umi::open(path, wal = true, busy_ms = 5000, flags = sqlite::READ_WRITE | sqlite::CREATE, foreign_keys = true, sync_normal = true) -> sqlite::Db`: Opens a database with `flags` and `foreign_keys`, configures `busy_timeout`, and enables `PRAGMA journal_mode = WAL` (and `PRAGMA synchronous = NORMAL` if `sync_normal`) for writable file-backed databases.
- `umi::close(db) -> bool`: Closes the database handle.
- `umi::run() { ... } -> sqlite::Error[]`: Captures `sqlite::fail` errors from the enclosed block.
- `umi::tx(db) { ... } -> sqlite::Error[]`: Runs a transaction (or nested savepoint) that commits on normal exit and rolls back on failure.

### Queries and Struct Mapping

- `umi::exec(db, sql)`, `umi::exec_changes(db, sql) -> i64`, `umi::exec(db, sql, params) -> i64`, and `umi::exec_args(db, sql, args) -> i64`: Executes raw SQL, `:name`-parameterized statements, or positional `umi::Val` arguments (`val_null`, `val_i64`, `val_f64`, `val_bool`, `val_text`, `val_blob`).
- `umi::insert(db, table, row) -> i64`, `umi::insert_or_ignore(db, table, row) -> i64`, `umi::insert_many(db, table, rows) -> i64`, `umi::upsert(db, table, row, conflict_col) -> i64`, and `umi::update(db, table, row, pk = "id") -> i64`: Quotes identifiers safely, builds parameterized statements from `fields<T>`, and supports `DEFAULT VALUES` for 0-field structs.
- `umi::one(db, sql, out) -> bool`, `umi::one(db, sql, params, out) -> bool`, `umi::one_args(db, sql, args, out) -> bool`, and `umi::one_strict(...)`: Fetches the first row into `out` with strict SQLite column type validation; `one_strict` also fails on unmapped columns or missing non-optional fields.
- `umi::each<T>(db, sql) { row => ... }`, `umi::each<T>(db, sql, params) { row => ... }`, and `umi::each_strict<T>(db, sql, params) { row => ... }`: Streams matching rows without allocating a result array.
- `umi::all(db, sql, out)`, `umi::all(db, sql, params, out)`, and `umi::all_args(db, sql, args, out)`: Collects rows into `T[>..]` for fixed-size structs.
- `umi::count(db, sql) -> i64`, `umi::exists(db, sql) -> bool`, `umi::scalar_i64(db, sql) -> i64, bool`, `umi::scalar_f64(db, sql) -> f64, bool`, `umi::scalar_text(db, sql, out) -> bool`, and `umi::scalar_opt(db, sql, out) -> bool` (each with optional `params`).
- `umi::prepare(db, sql) -> umi::Stmt`, `umi::bind(st, params)`, `umi::bind_args(st, args)`, `umi::step_exec(db, st) -> i64`, `umi::step_one(st, out) -> bool`, `umi::step_all(st, out)`, `umi::reset(st)`, `umi::clear_bindings(st)`, `umi::finalize(st)`: Reusable prepared statement API.
- `umi::Opt<T>`, `umi::some(v)`, `umi::none<T>()`: Explicit nullable column wrapper (`NULL` maps to `has: false`, non-optional fields fail on `NULL`).
- `umi::Blob`, `umi::blob(bytes)`, `umi::BlobRef`, `umi::blob_ref(bytes)`: Explicit `BLOB` binding and scanning.

### Schema and Migrations

- `umi::create_table<T>(db, table, pk = "id", autoincrement = false)`: Creates the table if it does not exist, quoting identifiers and mapping `fields<T>` to SQLite `INTEGER`, `REAL`, `TEXT`, `BLOB`, `PRIMARY KEY` (`AUTOINCREMENT`), and `NOT NULL` constraints.
- `umi::create_index(db, table, index_name, cols, unique = false)`, `umi::add_column(db, table, col_name, col_type, not_null = false, default_sql = "")`, `umi::drop_table(db, table)`: DDL helpers.
- `umi::migrate(db, version, name = "") { ... }` and `umi::migrate_strict(db, version, name = "") { ... }`: Applies `version` once inside a transaction, recording `version`, `name`, and `applied_at` in `_umi_migrations` (`migrate_strict` enforces sequential versions).
- `umi::current_version(db) -> i64` and `umi::has_migration(db, version) -> bool`: Migration inspection helpers.

## Testing

```sh
goose check test/umi_test.goose
goose build test/umi_test.goose -o test/umi_test && ./test/umi_test
```

## Credits

- [Goose](https://github.com/aardappel/goose) for compile-time struct reflection (`fields<T>`, `const for`) and `attempt` unwinding.
- [`goose-sqlite`](https://github.com/kaitk/goose-sqlite) for the vendored SQLite bindings and transaction primitives.
