import std;
import sqlite from "github.com/kaitk/goose-sqlite@v0.0.3";
import umi from "..";

root struct User {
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

struct ByAge {
    min_age: i64 = 0,
}

struct RenameUser {
    id: i64 = 0,
    name: const u8[:] = "",
}

struct StrictAge {
    deleted_at: i64 = 0,
}

struct UserSummary {
    id: i64 = 0,
    age: i64 = 0,
}

fn test_schema_and_crud() {
    let errs = umi::run() {
        let db = umi::open(":memory:");
        defer umi::close(db);

        umi::migrate(db, 1) {
            umi::create_table<User>(db, "users");
        };
        // Idempotent: second run of migration 1 is a no-op.
        umi::migrate(db, 1) {
            sqlite::fail("migration 1 should not re-run");
        };

        let id1 = umi::insert(db, "users", CreateUser { name: "Shaheen", age: 23, deleted_at: umi::some(100), active: true });
        let id2 = umi::insert(db, "users", CreateUser { name: "Bob", age: 19, deleted_at: umi::none<i64>(), active: false });
        assert(id1 == 1 && id2 == 2);
        assert(umi::count(db, "SELECT COUNT(*) FROM users") == 2);

        var u1 = User { .. };
        let found1 = umi::one(db, "SELECT id, name, age, deleted_at, active FROM users WHERE id = :id", ById { id: id1 }, u1);
        assert(found1);
        assert(u1.id == 1 && u1.name == "Shaheen" && u1.age == 23 && u1.active);
        assert(u1.deleted_at.has && u1.deleted_at.val == 100);

        var u2 = User { .. };
        let found2 = umi::one(db, "SELECT id, name, age, deleted_at, active FROM users WHERE id = :id", ById { id: id2 }, u2);
        assert(found2);
        assert(u2.name == "Bob" && !u2.active);
        assert(!u2.deleted_at.has);

        var missing = User { .. };
        assert(!umi::one(db, "SELECT id, name, age, deleted_at, active FROM users WHERE id = :id", ById { id: 999 }, missing));

        var seen: i64 = 0;
        umi::each<User>(db, "SELECT id, name, age, deleted_at, active FROM users WHERE age >= :min_age ORDER BY id", ByAge { min_age: 20 }) { row =>
            assert(row.name == "Shaheen");
            seen += 1;
        };
        assert(seen == 1);

        var summaries: UserSummary[>..] = [];
        umi::all(db, "SELECT id, age FROM users WHERE age >= :min_age ORDER BY id", ByAge { min_age: 18 }, summaries);
        assert(summaries.len == 2 && summaries[0].id == 1 && summaries[1].age == 19);

        let changed = umi::exec(db, "UPDATE users SET name = :name WHERE id = :id", RenameUser { id: id2, name: "Bobby" });
        assert(changed == 1);
        assert(umi::count(db, "SELECT COUNT(*) FROM users WHERE age >= :min_age", ByAge { min_age: 18 }) == 2);

        let deleted = umi::exec(db, "DELETE FROM users WHERE id = :id", ById { id: id2 });
        assert(deleted == 1);
        assert(umi::count(db, "SELECT COUNT(*) FROM users") == 1);
    };
    for e in errs {
        print("unexpected error:", e.message);
        assert(false);
    }
}

fn test_null_rejection_and_transactions() {
    let errs = umi::run() {
        let db = umi::open(":memory:");
        defer umi::close(db);
        umi::create_table<User>(db, "users");
        let _ = umi::insert(db, "users", CreateUser { name: "NullDel", age: 30, deleted_at: umi::none<i64>(), active: true });

        // Reading NULL into a non-optional field must fail inside run().
        let null_err = umi::run() {
            var bad = StrictAge { .. };
            let _ = umi::one(db, "SELECT deleted_at FROM users WHERE id = 1", bad);
        };
        assert(null_err.len == 1);

        // Transaction rollback on failure.
        let tx_fail = umi::tx(db) {
            let _ = umi::insert(db, "users", CreateUser { name: "RolledBack", age: 40, deleted_at: umi::none<i64>(), active: true });
            sqlite::fail("abort");
        };
        assert(tx_fail.len == 1);
        assert(umi::count(db, "SELECT COUNT(*) FROM users") == 1);

        // Outer tx commits while inner savepoint rolls back.
        let tx_ok = umi::tx(db) {
            let _ = umi::insert(db, "users", CreateUser { name: "Kept", age: 41, deleted_at: umi::none<i64>(), active: true });
            let inner = umi::tx(db) {
                let _ = umi::insert(db, "users", CreateUser { name: "InnerAbort", age: 42, deleted_at: umi::none<i64>(), active: true });
                sqlite::fail("inner abort");
            };
            assert(inner.len == 1);
        };
        assert(tx_ok.len == 0);
        assert(umi::count(db, "SELECT COUNT(*) FROM users") == 2);
    };
    assert(errs.len == 0);
}

fn main() {
    test_schema_and_crud();
    test_null_rejection_and_transactions();
    print("umi_test: ok");
}
