// SPDX-License-Identifier: MIT
#pragma once

#include "common.hpp"
#include <map>
#include <memory>
#include <mutex>
#include <sqlite3.h>

namespace im {

inline void sql_check(int result) {
    if (result == SQLITE_OK) return;
    if ((result & 0xff) == SQLITE_BUSY || (result & 0xff) == SQLITE_LOCKED) throw Error{"busy"};
    if ((result & 0xff) == SQLITE_FULL) throw Error{"storage_full"};
    throw Error{"database"};
}
// A gateway serializes access to its SQLite connection. The set of SQL
// templates is fixed at compile time and independent of message content.
struct Plan {
    std::unique_ptr<sqlite3_stmt, decltype(&sqlite3_finalize)> statement{nullptr, sqlite3_finalize};
    bool active = false;
};
struct Connection {
    sqlite3 *raw = nullptr;
    std::map<S, Plan, std::less<>> plans;
    Plan &borrow(const char *sql) {
        auto it = plans.find(sql);
        if (it == plans.end()) {
            sqlite3_stmt *p = nullptr;
            auto result = sqlite3_prepare_v3(raw, sql, -1, SQLITE_PREPARE_PERSISTENT, &p, nullptr);
            Plan entry;
            entry.statement.reset(p);
            sql_check(result);
            it = plans.emplace(sql, std::move(entry)).first;
        }
        check(!it->second.active, "database");
        it->second.active = true;
        return it->second;
    }
    ~Connection() {
        plans.clear();
        if (raw) sqlite3_close_v2(raw);
    }
};
using DB = Connection *;

inline void exec(DB db, const char *sql) {
    sql_check(sqlite3_exec(db->raw, sql, nullptr, nullptr, nullptr));
}

// Release bound values on all paths. The cache retains SQL instructions only.
class Query {
    Plan &plan;
    sqlite3_stmt *stmt;
    void clear() noexcept {
        sqlite3_reset(stmt);
        sqlite3_clear_bindings(stmt);
        plan.active = false;
    }
    int index = 1;
    void add(const S &value) {
        sql_check(sqlite3_bind_text(stmt, index++, value.c_str(), static_cast<int>(value.size()),
                                    SQLITE_TRANSIENT));
    }
    void add(const char *value) {
        sql_check(sqlite3_bind_text(stmt, index++, value, -1, SQLITE_TRANSIENT));
    }
    void add(Int value) { sql_check(sqlite3_bind_int64(stmt, index++, value)); }

  public:
    template <class... Args>
    Query(DB db, const char *sql, const Args &...args)
        : plan(db->borrow(sql)), stmt(plan.statement.get()) {
        try {
            (add(args), ...);
            check(sqlite3_bind_parameter_count(stmt) == index - 1, "database");
        } catch (...) {
            clear();
            throw;
        }
    }
    Query(const Query &) = delete;
    Query &operator=(const Query &) = delete;
    ~Query() { clear(); }
    bool row() {
        auto step = sqlite3_step(stmt);
        if (step == SQLITE_ROW) return true;
        if (step == SQLITE_DONE) return false;
        sql_check(step);
        return false;
    }
    Int num(int i) const { return sqlite3_column_int64(stmt, i); }
    S text(int i) const {
        const auto *data = reinterpret_cast<const char *>(sqlite3_column_text(stmt, i));
        auto bytes = sqlite3_column_bytes(stmt, i);
        return data ? S(data, static_cast<size_t>(bytes)) : S();
    }
    int run() {
        check(!row(), "database");
        return sqlite3_changes(sqlite3_db_handle(stmt));
    }
};

class Transaction {
    DB db;
    bool committed = false;

  public:
    explicit Transaction(DB db) : db(db) { exec(db, "BEGIN IMMEDIATE"); }
    Transaction(const Transaction &) = delete;
    Transaction &operator=(const Transaction &) = delete;
    void commit() {
        exec(db, "COMMIT");
        committed = true;
    }
    ~Transaction() {
        if (!committed) sqlite3_exec(db->raw, "ROLLBACK", nullptr, nullptr, nullptr);
    }
};

inline Int value(DB db, const char *sql) {
    Query row(db, sql);
    check(row.row(), "database");
    return row.num(0);
}

inline void initialize(DB db) {
    sqlite3_busy_timeout(db->raw, 3000);
    sqlite3_limit(db->raw, SQLITE_LIMIT_LENGTH, static_cast<int>(max_packet));
    exec(db, "PRAGMA trusted_schema=OFF; PRAGMA foreign_keys=ON; PRAGMA secure_delete=ON;");
    Transaction t(db);
    const auto owner = value(db, "PRAGMA application_id");
    const auto version = value(db, "PRAGMA user_version");
    if (owner == 0 && version == 0) {
        check(value(db, "SELECT count(*) FROM sqlite_master WHERE name NOT LIKE 'sqlite_%'") == 0,
              "database");
        exec(db, R"SQL(
            CREATE TABLE messages (
                seq INTEGER PRIMARY KEY AUTOINCREMENT,
                provider TEXT NOT NULL,
                account TEXT NOT NULL,
                direction TEXT NOT NULL CHECK(direction IN ('in','out')),
                id TEXT NOT NULL,
                room TEXT NOT NULL,
                sender TEXT NOT NULL DEFAULT '',
                thread TEXT NOT NULL DEFAULT '',
                body TEXT NOT NULL,
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL,
                state TEXT NOT NULL,
                attempts INTEGER NOT NULL DEFAULT 0,
                due_at INTEGER NOT NULL DEFAULT 0,
                lease TEXT NOT NULL DEFAULT '',
                lease_until INTEGER NOT NULL DEFAULT 0,
                remote_id TEXT NOT NULL DEFAULT '',
                error TEXT NOT NULL DEFAULT '',
                UNIQUE(provider,account,direction,id)
            );
            CREATE INDEX by_account ON messages(provider,account,seq);
            CREATE INDEX by_room ON messages(provider,account,room,seq);
            CREATE INDEX by_delivery ON messages(provider,account,direction,state,due_at,seq);
            CREATE INDEX by_lease ON messages(provider,account,lease_until) WHERE lease_until>0;
            CREATE INDEX by_remote ON messages(provider,account,room,remote_id) WHERE remote_id<>'';
            CREATE TABLE checkpoints (
                provider TEXT NOT NULL,
                account TEXT NOT NULL,
                channel TEXT NOT NULL,
                revision INTEGER NOT NULL,
                position TEXT NOT NULL,
                page TEXT NOT NULL,
                watermark TEXT NOT NULL,
                PRIMARY KEY(provider,account,channel)
            ) WITHOUT ROWID;
            CREATE TABLE encrypted_rooms(
                account TEXT NOT NULL, room TEXT NOT NULL, PRIMARY KEY(account,room)
            ) WITHOUT ROWID;
            CREATE TABLE cooldowns (
                provider TEXT NOT NULL, account TEXT NOT NULL, room TEXT NOT NULL,
                until_ms INTEGER NOT NULL, PRIMARY KEY(provider,account,room)
            ) WITHOUT ROWID;
            PRAGMA application_id=1447644465;
            PRAGMA user_version=1;
        )SQL");
    } else
        check(owner == 1447644465 && version == 1, "database");
    // Exclude completed history from the dispatch hot path, including on a
    // database created by an earlier build of the same schema.
    exec(db, R"SQL(
        CREATE INDEX IF NOT EXISTS ready ON messages(provider,account,due_at,seq)
            WHERE direction='out' AND state IN ('pending','retry');
        CREATE INDEX IF NOT EXISTS blockers ON messages(provider,account,room,seq)
            WHERE direction='out' AND state IN ('pending','retry','leased','sending','uncertain');
    )SQL");
    t.commit();
    exec(db, "PRAGMA journal_mode=WAL;PRAGMA synchronous=FULL;PRAGMA wal_autocheckpoint=512;");
}

inline J record(const Query &q) {
    return {{"row", q.num(0)},        {"provider", q.text(1)},  {"account", q.text(2)},
            {"direction", q.text(3)}, {"id", q.text(4)},        {"room", q.text(5)},
            {"sender", q.text(6)},    {"thread", q.text(7)},    {"text", q.text(8)},
            {"createdAt", q.num(9)},  {"updatedAt", q.num(10)}, {"state", q.text(11)},
            {"attempts", q.num(12)},  {"dueAt", q.num(13)},     {"remoteID", q.text(16)},
            {"error", q.text(17)}};
}
inline J find(DB db, const Scope &s, const S &id, const S &direction = "out") {
    Query q(db, "SELECT * FROM messages WHERE provider=? AND account=? AND direction=? AND id=?",
            s.provider, s.account, direction, id);
    if (!q.row()) return nullptr;
    return record(q);
}
inline bool encrypted(DB db, const Scope &s, const S &room) {
    return s.provider == "matrix" &&
           Query(db, "SELECT 1 FROM encrypted_rooms WHERE account=? AND room=?", s.account, room).row();
}
inline void block_room(DB db, const Scope &s, const S &room) {
    Query(db, "INSERT OR IGNORE INTO encrypted_rooms(account,room) VALUES(?,?)", s.account, room).run();
    Query(db,
          "UPDATE messages SET state='failed', "
          "error='encrypted_room',updated_at=?,lease='',lease_until=0 "
          "WHERE provider='matrix' AND account=? AND room=? AND state IN ('pending','retry','leased')",
          s.now, s.account, room)
        .run();
}
inline void cooldown(DB db, const Scope &s, const S &room, Int until) {
    Query(db,
          "INSERT INTO cooldowns VALUES(?,?,?,?) ON CONFLICT(provider,account,room) DO UPDATE SET "
          "until_ms=max(until_ms,excluded.until_ms)",
          s.provider, s.account, room, until)
        .run();
}

// A lease without a request plan is safe to release. Once a plan exists,
// replay safety depends on whether the provider honors a transaction ID.
inline void recover(DB db, const Scope &s) {
    Query(db, R"SQL(
        UPDATE messages SET
          state=CASE WHEN state='leased' OR (provider='matrix' AND attempts<?) THEN 'retry' ELSE 'uncertain' END,
          lease='', lease_until=0, updated_at=?, due_at=?, error='expired_lease'
        WHERE provider=? AND account=? AND direction='out' AND lease_until>0 AND lease_until<=?
          AND state IN ('leased','sending')
    )SQL",
          Int(max_attempts), s.now, s.now, s.provider, s.account, s.now)
        .run();
}
inline J list(DB db, const Scope &s, const J &o) {
    auto room = str(o, "room"), dir = str(o, "direction");
    check(one(dir, {"", "in", "out"}), "invalid_direction");
    if (!room.empty()) valid_room(s, room);
    const auto limit = integer(o, "limit", 50, 1, 200);
    Int before =
        integer(o, "before", std::numeric_limits<Int>::max(), 1, std::numeric_limits<Int>::max());
    Query q(db,
            "SELECT * FROM messages WHERE provider=? AND account=? AND seq<? "
            "AND (?='' OR room=?) AND (?='' OR direction=?) ORDER BY seq DESC LIMIT ?",
            s.provider, s.account, before, room, room, dir, dir, limit + 1);
    J rows = J::array();
    size_t size = 0;
    bool more = false;
    while (q.row()) {
        auto item = record(q);
        size += item.dump().size();
        if (rows.size() >= size_t(limit) || size > max_packet) {
            more = true;
            break;
        }
        rows.push_back(std::move(item));
    }
    return {{"ok", true}, {"items", std::move(rows)}, {"more", more}};
}
inline J stats(DB db, const Scope &s) {
    Query q(db, "SELECT state,count(*) FROM messages WHERE provider=? AND account=? GROUP BY state",
            s.provider, s.account);
    J counts = J::object();
    Int total = 0;
    while (q.row()) {
        counts[q.text(0)] = q.num(1);
        total += q.num(1);
    }
    return {{"ok", true}, {"counts", std::move(counts)}, {"total", total}};
}
} // namespace im
