import std;
import os;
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

struct RenameUserExtra {
    id: i64 = 0,
    name: const u8[:] = "",
    extra: i64 = 0,
}

struct StrictAge {
    deleted_at: i64 = 0,
}

struct UserSummary {
    id: i64 = 0,
    age: i64 = 0,
}

root struct ReservedRow {
    id: i64 = 0,
    group: u8[>..] = [],
    select: i64 = 0,
}

struct CreateReservedRow {
    id: i64 = 0,
    group: const u8[:] = "",
    select: i64 = 0,
}

struct EmptyRow {}

struct AllNums {
    id: i64 = 0,
    a: i8 = 0,
    b: i16 = 0,
    c: i32 = 0,
    d: u8 = 0,
    e: u16 = 0,
    f: u32 = 0,
    g: u64 = 0,
    h: f32 = 0.0,
    k: f64 = 0.0,
}

struct BigU64 {
    v: u64 = 0,
}

struct SmallI8 {
    v: i8 = 0,
}

root struct BlobDoc {
    id: i64 = 0,
    title: u8[>..] = [],
    payload: umi::Blob = umi::Blob { data: [] },
}

struct CreateBlobDoc {
    title: const u8[:] = "",
    payload: umi::BlobRef = umi::BlobRef { data: "" },
}

struct UpsertItem {
    code: const u8[:] = "",
    qty: i64 = 0,
}

struct NoPkItem {
    k: const u8[:] = "",
    v: i64 = 0,
}

fn test_schema_and_crud() {
    let errs = umi::run() {
        let db = umi::open(":memory:");
        defer umi::close(db);

        umi::migrate(db, 1, "init_users") {
            umi::create_table<User>(db, "users");
        };
        assert(umi::current_version(db) == 1);
        assert(umi::has_migration(db, 1));
        assert(!umi::has_migration(db, 2));

        // Idempotent: second run of migration 1 is a no-op.
        umi::migrate(db, 1) {
            sqlite::fail("migration 1 should not re-run");
        };

        let id1 = umi::insert(db, "users", CreateUser { name: "Shaheen", age: 23, deleted_at: umi::some(100), active: true });
        let id2 = umi::insert(db, "users", CreateUser { name: "Bob", age: 19, deleted_at: umi::none<i64>(), active: false });
        assert(id1 == 1 && id2 == 2);
        assert(umi::count(db, "SELECT COUNT(*) FROM users") == 2);
        assert(umi::exists(db, "SELECT 1 FROM users WHERE id = :id", ById { id: id1 }));
        assert(!umi::exists(db, "SELECT 1 FROM users WHERE id = :id", ById { id: 999 }));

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

        var empty_each: i64 = 0;
        umi::each<User>(db, "SELECT id, name, age, deleted_at, active FROM users WHERE age > 999") { _ =>
            empty_each += 1;
        };
        assert(empty_each == 0);

        var summaries: UserSummary[>..] = [];
        umi::all(db, "SELECT id, age FROM users WHERE age >= :min_age ORDER BY id", ByAge { min_age: 18 }, summaries);
        assert(summaries.len == 2 && summaries[0].id == 1 && summaries[1].age == 19);

        umi::all(db, "SELECT id, age FROM users WHERE age > 999", summaries);
        assert(summaries.len == 0);

        // bind_named skips extra struct fields not referenced in SQL.
        let changed = umi::exec(db, "UPDATE users SET name = :name WHERE id = :id", RenameUserExtra { id: id2, name: "Bobby", extra: 99 });
        assert(changed == 1);
        assert(umi::count(db, "SELECT COUNT(*) FROM users WHERE age >= :min_age", ByAge { min_age: 18 }) == 2);

        let deleted = umi::exec(db, "DELETE FROM users WHERE id = :id", ById { id: id2 });
        assert(deleted == 1);
        assert(umi::count(db, "SELECT COUNT(*) FROM users") == 1);

        let ins_changes = umi::exec_changes(db, "DELETE FROM users WHERE id = 999");
        assert(ins_changes == 0 && umi::changes(db) == 0);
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
    for e in errs {
        print("test_identifiers err:", e.message);
    }
    assert(errs.len == 0);
}

fn test_identifiers_blobs_and_types() {
    let errs = umi::run() {
        let db = umi::open(":memory:");
        defer umi::close(db);

        // Reserved SQLite keywords as table and column names.
        umi::create_table<ReservedRow>(db, "order", "id", true);
        let _ = umi::insert(db, "order", CreateReservedRow { id: 1, group: "admin", select: 42 });
        let _ = umi::update(db, "order", CreateReservedRow { id: 1, group: "staff", select: 99 });
        var rr = ReservedRow { .. };
        assert(umi::one_strict(db, "SELECT id, \"group\", \"select\" FROM \"order\" WHERE id = 1", rr));
        assert(rr.group == "staff" && rr.select == 99);
        umi::drop_table(db, "order");

        // 0-field struct: create_table fails cleanly, insert uses DEFAULT VALUES.
        let empty_tbl_err = umi::run() {
            umi::create_table<EmptyRow>(db, "empty");
        };
        assert(empty_tbl_err.len == 1);
        umi::exec(db, "CREATE TABLE empty (id INTEGER PRIMARY KEY AUTOINCREMENT)");
        assert(umi::insert(db, "empty", EmptyRow {}) == 1);

        // Blob + u8[] field round-trip with embedded NUL byte.
        umi::create_table<BlobDoc>(db, "docs");
        let raw_bytes: u8[4] = [0x01, 0x00, 0xFE, 0xFF];
        let bid = umi::insert(db, "docs", CreateBlobDoc { title: "bin", payload: umi::blob_ref(raw_bytes) });
        var doc = BlobDoc { .. };
        assert(umi::one_strict(db, "SELECT id, title, payload FROM docs WHERE id = :id", ById { id: bid }, doc));
        assert(doc.title == "bin" && doc.payload.data.len == 4 && doc.payload.data[1] == 0x00 && doc.payload.data[3] == 0xFF);

        // Numeric types round-trip.
        umi::create_table<AllNums>(db, "nums");
        let _ = umi::insert(db, "nums", AllNums { id: 1, a: -128, b: -32768, c: -2147483648, d: 255, e: 65535, f: 4294967295, g: 9223372036854775807, h: 1.5, k: 2.25 });
        var nums = AllNums { .. };
        assert(umi::one_strict(db, "SELECT id, a, b, c, d, e, f, g, h, k FROM nums WHERE id = 1", nums));
        assert(nums.a == -128 && nums.d == 255 && nums.g == 9223372036854775807 && nums.k == 2.25);

        // Range errors.
        let u64_err = umi::run() {
            let _ = umi::exec(db, "SELECT :v", BigU64 { v: (9223372036854775807 as u64) + 1 });
        };
        assert(u64_err.len == 1);

        let neg_u64_err = umi::run() {
            var bu = BigU64 { .. };
            let _ = umi::one(db, "SELECT -1 AS v", bu);
        };
        assert(neg_u64_err.len == 1);

        let i8_err = umi::run() {
            var si = SmallI8 { .. };
            let _ = umi::one(db, "SELECT 200 AS v", si);
        };
        assert(i8_err.len == 1);

        // Column type mismatch errors.
        let mismatch_int = umi::run() {
            var si = ById { .. };
            let _ = umi::one(db, "SELECT 'not_an_int' AS id", si);
        };
        assert(mismatch_int.len == 1);

        let mismatch_blob = umi::run() {
            var bd = BlobDoc { .. };
            let _ = umi::one(db, "SELECT 'text_not_blob' AS payload", bd);
        };
        assert(mismatch_blob.len == 1);

        // Strict scan rejects unmapped columns and missing non-optional fields.
        let strict_unmapped = umi::run() {
            var sum = UserSummary { .. };
            let _ = umi::one_strict(db, "SELECT 1 AS id, 2 AS age, 3 AS extra", sum);
        };
        assert(strict_unmapped.len == 1);

        let strict_missing = umi::run() {
            var sum = UserSummary { .. };
            let _ = umi::one_strict(db, "SELECT 1 AS id", sum);
        };
        assert(strict_missing.len == 1);
        assert(umi::close(db));
    };
    for e in errs {
        print("test_identifiers err:", e.message);
    }
    assert(errs.len == 0);
}

fn test_batch_upsert_scalars_pos_and_stmt() {
    let errs = umi::run() {
        let db = umi::open(":memory:");
        defer umi::close(db);

        umi::create_table<UpsertItem>(db, "items", "code");
        let batch: UpsertItem[3] = [
            UpsertItem { code: "a", qty: 1 },
            UpsertItem { code: "b", qty: 2 },
            UpsertItem { code: "c", qty: 3 },
        ];
        assert(umi::insert_many(db, "items", batch) == 3);
        let _ = umi::insert_or_ignore(db, "items", UpsertItem { code: "a", qty: 99 });
        assert(umi::count(db, "SELECT qty FROM items WHERE code = 'a'") == 1);

        assert(umi::upsert(db, "items", UpsertItem { code: "a", qty: 10 }, "code") == 1);
        let q, ok_q = umi::scalar_i64(db, "SELECT qty FROM items WHERE code = :code", UpsertItem { code: "a", qty: 0 });
        assert(ok_q && q == 10);

        let q0, ok_q0 = umi::scalar_i64(db, "SELECT qty FROM items WHERE code = 'missing'");
        assert(!ok_q0 && q0 == 0);

        let fval, ok_f = umi::scalar_f64(db, "SELECT 3.5");
        assert(ok_f && fval == 3.5);

        var tbuf: u8[>..] = [];
        assert(umi::scalar_text(db, "SELECT 'hello'", tbuf) && tbuf == "hello");

        var opt_s = umi::none<i64>();
        assert(umi::scalar_opt(db, "SELECT NULL", opt_s) && !opt_s.has);
        assert(umi::scalar_opt(db, "SELECT 77", opt_s) && opt_s.has && opt_s.val == 77);

        // Positional Val bindings.
        let pos_changed = umi::exec_args(db, "UPDATE items SET qty = ? WHERE code = ?", [umi::val_i64(55), umi::val_text("b")]);
        assert(pos_changed == 1);
        var sum_list: UserSummary[>..] = [];
        umi::all_args(db, "SELECT qty AS id, qty AS age FROM items WHERE qty >= ?", [umi::val_i64(50)], sum_list);
        assert(sum_list.len == 1 && sum_list[0].id == 55);
        var one_sum = UserSummary { .. };
        assert(umi::one_args(db, "SELECT qty AS id, qty AS age FROM items WHERE code = ?", [umi::val_text("b")], one_sum) && one_sum.id == 55);

        // Prepared Stmt reuse.
        let st = umi::prepare(db, "SELECT qty AS id, qty AS age FROM items WHERE code = :code");
        defer umi::finalize(st);
        umi::bind(st, UpsertItem { code: "a", qty: 0 });
        assert(umi::step_one(st, one_sum) && one_sum.id == 10);
        umi::bind(st, UpsertItem { code: "c", qty: 0 });
        umi::step_all(st, sum_list);
        assert(sum_list.len == 1 && sum_list[0].id == 3);

        // DDL helpers: no-PK table, create_index, add_column.
        umi::create_table<NoPkItem>(db, "kv", "");
        umi::create_index(db, "kv", "idx_kv_k", "k", true);
        umi::add_column(db, "kv", "note", "TEXT", true, "''");
        let _ = umi::insert(db, "kv", NoPkItem { k: "x", v: 1 });
        assert(umi::count(db, "SELECT COUNT(*) FROM kv") == 1);

        // Strict migrations + rollback on failure.
        umi::migrate_strict(db, 1, "v1") {};
        let ooo_err = umi::run() {
            umi::migrate_strict(db, 3, "v3") {};
        };
        assert(ooo_err.len == 1);
        let fail_mig = umi::run() {
            umi::migrate_strict(db, 2, "v2_fail") {
                sqlite::fail("boom");
            };
        };
        assert(fail_mig.len == 1);
        assert(!umi::has_migration(db, 2) && umi::current_version(db) == 1);
    };
    for e in errs {
        print("test_identifiers err:", e.message);
    }
    assert(errs.len == 0);
}

fn test_file_wal_and_readonly() {
    var dir: u8[>..] = [];
    var path: u8[>..] = [];
    if env("TMPDIR", dir) && dir.len > 0 { format(path, dir, "/umi_test_wal.db"); }
    else { path.append("/tmp/umi_test_wal.db"); }
    delete_file(path);
    for suffix in ["-wal", "-shm"] { delete_file(str(path, suffix)); }

    let errs = umi::run() {
        let db = umi::open(path, true, 5000);
        umi::create_table<User>(db, "users");
        let _ = umi::insert(db, "users", CreateUser { name: "Disk", age: 25, deleted_at: umi::none<i64>(), active: true });
        let _ = umi::close(db);

        let ro = umi::open(path, true, 5000, sqlite::READ_ONLY);
        defer umi::close(ro);
        assert(umi::count(ro, "SELECT COUNT(*) FROM users") == 1);
        let ro_write = umi::run() {
            let _ = umi::insert(ro, "users", CreateUser { name: "Fail", age: 1, deleted_at: umi::none<i64>(), active: true });
        };
        assert(ro_write.len == 1);
    };
    delete_file(path);
    for suffix in ["-wal", "-shm"] { delete_file(str(path, suffix)); }
    for e in errs {
        print("test_identifiers err:", e.message);
    }
    assert(errs.len == 0);
}

fn main() {
    test_schema_and_crud();
    test_null_rejection_and_transactions();
    test_identifiers_blobs_and_types();
    test_batch_upsert_scalars_pos_and_stmt();
    test_file_wal_and_readonly();
    print("umi_test: ok");
}
