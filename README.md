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

- `umi::open(path, wal = true, busy_ms = 5000) -> sqlite::Db`: Opens a database, configures `busy_timeout`, and enables `PRAGMA journal_mode = WAL` for file-backed databases.
- `umi::close(db) -> bool`: Closes the database handle.
- `umi::run() { ... } -> sqlite::Error[]`: Captures `sqlite::fail` errors from the enclosed block.
- `umi::tx(db) { ... } -> sqlite::Error[]`: Runs a transaction (or nested savepoint) that commits on normal exit and rolls back on failure.

### Queries and Struct Mapping

- `umi::exec(db, sql)` and `umi::exec(db, sql, params) -> i64`: Executes raw SQL or `:name`-parameterized statements, returning `sqlite::changes(db)`.
- `umi::insert(db, table, row) -> i64`: Builds `INSERT INTO <table> (...) VALUES (...)` from `fields<T>`, binds all fields, and returns `sqlite::last_insert_rowid(db)`.
- `umi::one(db, sql, out) -> bool` and `umi::one(db, sql, params, out) -> bool`: Fetches the first row into `out` by matching SQLite column names to `fields<T>`.
- `umi::each<T>(db, sql) { row => ... }` and `umi::each<T>(db, sql, params) { row => ... }`: Streams matching rows without allocating a result array (works with `u8[>..]` and `root struct` types).
- `umi::all(db, sql, out)` and `umi::all(db, sql, params, out)`: Collects rows into `T[>..]` for fixed-size structs.
- `umi::count(db, sql) -> i64` and `umi::count(db, sql, params) -> i64`: Reads the first integer column of the first row.
- `umi::Opt<T>`, `umi::some(v)`, `umi::none<T>()`: Explicit nullable column wrapper (`NULL` maps to `has: false`, non-optional fields fail on `NULL`).

### Schema and Migrations

- `umi::create_table<T>(db, table, pk = "id")`: Creates the table if it does not exist, mapping `fields<T>` to SQLite `INTEGER`, `REAL`, `TEXT`, `PRIMARY KEY`, and `NOT NULL` constraints.
- `umi::migrate(db, version) { ... }`: Applies `version` once inside a transaction and records it in `_umi_migrations`.

## Testing

```sh
goose check test/umi_test.goose
goose build test/umi_test.goose -o test/umi_test && ./test/umi_test
```

## Credits

- [Goose](https://github.com/aardappel/goose) for compile-time struct reflection (`fields<T>`, `const for`) and `attempt` unwinding.
- [`goose-sqlite`](https://github.com/kaitk/goose-sqlite) for the vendored SQLite bindings and transaction primitives.
