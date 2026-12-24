// SPDX-License-Identifier: MIT
#pragma once

#include "store.hpp"
#include <array>

namespace im {
inline S new_lease() {
    std::array<unsigned char, 16> bytes{};
    sqlite3_randomness(static_cast<int>(bytes.size()), bytes.data());
    static constexpr char alphabet[] = "0123456789abcdef";
    S value;
    value.reserve(32);
    for (auto c : bytes) {
        value += alphabet[c >> 4];
        value += alphabet[c & 15];
    }
    return value;
}
inline J enqueue(DB db, const Scope &s, const J &o) {
    auto id = str(o, "id"), room = identifier(o, "room"), thread = identifier(o, "thread"),
         text = str(o, "text");
    check(token(id), "invalid_id");
    valid_room(s, room);
    valid_thread(s, thread);
    valid_text(s, text, true);
    check(!encrypted(db, s, room) && !flag(o, "roomEncrypted"), "encrypted_room");
    auto previous = find(db, s, id);
    if (!previous.is_null()) {
        check(previous.at("room") == room && previous.at("thread") == thread &&
                  previous.at("text") == text,
              "id_conflict");
        return {{"ok", true}, {"item", std::move(previous)}, {"duplicate", true}};
    }
    Query(db,
          "INSERT INTO "
          "messages(provider,account,direction,id,room,thread,body,created_at,updated_at,state,due_at) "
          "VALUES(?,?,'out',?,?,?,?,?,?,'pending',?)",
          s.provider, s.account, id, room, thread, text, s.now, s.now, s.now)
        .run();
    return {{"ok", true}, {"item", find(db, s, id)}, {"duplicate", false}};
}

inline J claim(DB db, const Scope &s, const J &o) {
    auto id = str(o, "id");
    check(id.empty() || token(id), "invalid_id");
    Int duration = integer(o, "leaseMs", 300000, 5000, 3900000);
    recover(db, s);
    auto choose = [&]() -> S {
        // The single-message query can use its unique index. Both fragments are constants.
        const S selection = id.empty() ? "SELECT m.id FROM messages m INDEXED BY ready WHERE ?=''"
                                       : "SELECT m.id FROM messages m WHERE m.id=?";
        const S sql = selection + R"SQL(
            AND m.provider=? AND m.account=? AND m.direction='out'
            AND m.state IN ('pending','retry') AND m.due_at<=?
            AND NOT EXISTS (SELECT 1 FROM messages prev INDEXED BY blockers
              WHERE prev.provider=m.provider AND prev.account=m.account AND prev.room=m.room
              AND prev.direction='out' AND prev.seq<m.seq
              AND prev.state IN ('pending','retry','leased','sending','uncertain'))
            AND NOT EXISTS (SELECT 1 FROM cooldowns c
              WHERE c.provider=m.provider AND c.account=m.account AND c.room IN ('',m.room)
              AND c.until_ms>?)
            ORDER BY m.due_at,m.seq LIMIT 1
        )SQL";
        Query q(db, sql.c_str(), id, s.provider, s.account, s.now, s.now);
        return q.row() ? q.text(0) : "";
    };
    id = choose();
    if (id.empty()) return {{"ok", true}, {"item", nullptr}, {"lease", ""}};
    auto lease = new_lease();
    auto changed =
        Query(db,
              "UPDATE messages SET state='leased',lease=?,lease_until=?,updated_at=?,error='' "
              "WHERE provider=? AND account=? AND direction='out' AND id=? AND state IN "
              "('pending','retry')",
              lease, s.now + duration, s.now, s.provider, s.account, id)
            .run();
    check(changed == 1, "stale_lease");
    return {
        {"ok", true}, {"item", find(db, s, id)}, {"lease", lease}, {"leaseUntil", s.now + duration}};
}

inline J leased(DB db, const Scope &s, const J &o, const S &state) {
    auto lease = str(o, "lease");
    check(lease.size() == 32 && token(lease), "stale_lease");
    Query q(db,
            "SELECT * FROM messages WHERE provider=? AND account=? AND direction='out' AND id=? "
            "AND state=? AND lease=? AND lease_until>?",
            s.provider, s.account, str(o, "id"), state, lease, s.now);
    check(q.row(), "stale_lease");
    return record(q);
}
inline J plan_for(const Scope &s, const J &o, const J &item) {
    auto room = str(item, "room"), text = str(item, "text"), thread = str(item, "thread");
    if (s.provider == "telegram") {
        J body = {{"text", text}, {"link_preview_options", {{"is_disabled", true}}}};
        if (starts(room, "@"))
            body["chat_id"] = room;
        else
            body["chat_id"] = number(room, -9007199254740991LL, 9007199254740991LL);
        if (!thread.empty()) body["message_thread_id"] = number(thread, 1, 2147483647);
        return http(s, o, "POST", "/sendMessage", std::move(body));
    }
    if (s.provider == "slack") {
        J body = {{"channel", room},
                  {"text", text},
                  {"mrkdwn", false},
                  {"unfurl_links", false},
                  {"unfurl_media", false}};
        if (!thread.empty()) body["thread_ts"] = thread;
        return http(s, o, "POST", "/chat.postMessage", std::move(body));
    }
    J body = {{"msgtype", "m.text"}, {"body", text}};
    if (!thread.empty())
        body["m.relates_to"] = {{"rel_type", "m.thread"},
                                {"event_id", thread},
                                {"is_falling_back", true},
                                {"m.in_reply_to", {{"event_id", thread}}}};
    return http(s, o, "PUT",
                "/rooms/" + percent(room) + "/send/m.room.message/" + percent(str(item, "id")),
                std::move(body));
}
inline J request(DB db, const Scope &s, const J &o) {
    auto item = leased(db, s, o, "leased");
    check(!encrypted(db, s, str(item, "room")) && !flag(o, "roomEncrypted"), "encrypted_room");
    auto plan = plan_for(s, o, item);
    Query(db, "UPDATE messages SET state='sending', attempts=attempts+1, updated_at=? WHERE seq=?",
          s.now, integer(item, "row", 0))
        .run();
    return plan;
}

struct Outcome {
    S state = "uncertain", reason = "delivery_unknown", remote;
    Int delay = 0;
    bool limit = false;
};

inline Outcome outcome(const Scope &s, const J &o, const J &item) {
    auto status = integer(o, "status", 0, 0, 599);
    auto failure = str(o, "failure");
    check(one(failure, {"", "not_sent", "unknown"}), "invalid_failure");
    check(!status || failure.empty(), "invalid_failure");
    auto &payload = field(o, "data");
    check(payload.is_null() || payload.is_object(), "invalid_response");
    bool success = status >= 200 && status < 300;
    bool reject = false, limited = status == 429;
    S rid;
    if (s.provider == "telegram") {
        auto code = integer(payload, "error_code", 0, 0, 599);
        limited = limited || code == 429;
        reject = code >= 400 && code < 500;
        auto &result = field(payload, "result");
        if (success && flag(payload, "ok")) {
            rid = identifier(result, "message_id");
            auto room = identifier(field(result, "chat"), "id");
            if (!decimal(rid) ||
                (!room.empty() && !starts(str(item, "room"), "@") && room != str(item, "room")))
                rid.clear();
        }
    } else if (s.provider == "slack") {
        auto err = str(payload, "error");
        limited = limited || one(err, {"ratelimited", "rate_limited"});
        reject = !err.empty() &&
                 !one(err, {"internal_error", "fatal_error", "request_timeout", "service_unavailable"});
        if (success && flag(payload, "ok") &&
            str(payload, "channel", str(item, "room")) == str(item, "room")) {
            rid = str(payload, "ts");
            if (!rid.empty()) slack_stamp(rid);
        }
    } else {
        limited = limited || str(payload, "errcode") == "M_LIMIT_EXCEEDED";
        if (success && !payload.contains("errcode")) {
            rid = str(payload, "event_id");
            if (!starts(rid, "$")) rid.clear();
        }
    }
    if (!limited && safe(rid)) return {"sent", "", std::move(rid)};
    const bool clear_failure = reject || (status >= 400 && status < 500 && status != 408);
    if (!limited && clear_failure) return {"failed", "rejected", ""};
    const bool safe_to_retry = limited || failure == "not_sent" || s.provider == "matrix";
    if (!safe_to_retry) return {};
    const auto attempt = std::max<Int>(integer(item, "attempts", 1, 0, max_attempts), 1);
    unsigned char jitter = 0;
    sqlite3_randomness(1, &jitter);
    Int delay = (1000LL << (attempt - 1)) + jitter;
    delay = std::max(delay, integer(o, "retryAfterMs", 0, 0, 86400000));
    if (s.provider == "telegram")
        delay =
            std::max(delay, 1000 * integer(field(payload, "parameters"), "retry_after", 0, 0, 86400));
    if (s.provider == "matrix")
        delay = std::max(delay, integer(payload, "retry_after_ms", 0, 0, 86400000));
    if (attempt >= max_attempts) {
        // Even the last attempt can impose a service-wide cooldown.
        if (limited || failure == "not_sent")
            return {"failed", "attempt_limit", "", limited ? delay : 0, limited};
        return {};
    }
    return {"retry", limited ? "rate_limited" : "transient", "", delay, limited};
}
inline J settle(DB db, const Scope &s, const J &o) {
    auto item = leased(db, s, o, "sending");
    const auto result = outcome(s, o, item);
    const auto at = result.delay ? s.now + result.delay : 0;
    Query(db,
          "UPDATE messages SET "
          "state=?,error=?,remote_id=?,due_at=?,updated_at=?,lease='',lease_until=0 WHERE seq=?",
          result.state, result.reason, result.remote, result.state == "retry" ? at : 0, s.now,
          integer(item, "row", 0))
        .run();
    if (result.limit) cooldown(db, s, "", at);
    if (s.provider == "slack" && result.state == "sent")
        cooldown(db, s, str(item, "room"), s.now + 1000);
    return {{"ok", true}, {"item", find(db, s, str(item, "id"))}};
}

inline J release(DB db, const Scope &s, const J &o) {
    auto item = leased(db, s, o, "leased");
    auto due = s.now + integer(o, "delayMs", 0, 0, 86400000);
    Query(
        db,
        "UPDATE messages SET state='pending',lease='',lease_until=0,due_at=?,updated_at=? WHERE seq=?",
        due, s.now, integer(item, "row", 0))
        .run();
    return {{"ok", true}, {"item", find(db, s, str(item, "id"))}};
}
inline J change(DB db, const Scope &s, const J &o, const S &op) {
    auto id = str(o, "id");
    auto dir = op == "ack" ? "in" : "out";
    auto item = find(db, s, id, dir);
    check(!item.is_null(), "not_found");
    auto state = str(item, "state"), remote = str(item, "remoteID");
    auto count = integer(item, "attempts", 0);
    Int when = 0;
    if (op == "ack")
        state = "read";
    else if (op == "cancel") {
        check(one(state, {"pending", "retry", "leased", "cancelled"}), "invalid_state");
        state = "cancelled";
    } else if (op == "retry") {
        check(one(state, {"failed", "uncertain"}), "invalid_state");
        check(state != "uncertain" || flag(o, "confirmDuplicateRisk"), "confirmation_required");
        check(!encrypted(db, s, str(item, "room")), "encrypted_room");
        state = "pending";
        when = s.now;
        count = 0;
    } else if (op == "resolve") {
        check(state == "uncertain" && o.contains("delivered"), "invalid_state");
        if (flag(o, "delivered")) {
            remote = str(o, "remoteID");
            check(safe(remote), "invalid_message");
            state = "sent";
        } else
            state = "cancelled";
    } else
        throw Error{"unknown_operation"};
    Query(db,
          "UPDATE messages SET "
          "state=?,remote_id=?,due_at=?,attempts=?,updated_at=?,lease='',lease_until=0,error='' WHERE "
          "seq=?",
          state, remote, when, count, s.now, integer(item, "row", 0))
        .run();
    return {{"ok", true}, {"item", find(db, s, id, dir)}};
}
} // namespace im
