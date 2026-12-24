// SPDX-License-Identifier: MIT
#pragma once

#include "store.hpp"

namespace im {
struct Message {
    S room, remote, sender, text, thread;
    Int at = 0;
    S id(const Scope &s) const { return s.provider == "matrix" ? remote : room + "/" + remote; }
    J object(const Scope &s) const {
        return {{"provider", s.provider}, {"account", s.account}, {"direction", "in"},
                {"state", "unread"},      {"id", id(s)},          {"remoteID", remote},
                {"sender", sender},       {"text", text},         {"thread", thread},
                {"room", room},           {"createdAt", at}};
    }
};

inline bool telegram_message(const J &update, Message &m) {
    auto &item = update.contains("message") ? field(update, "message") : field(update, "channel_post");
    if (!item.is_object()) return false;
    auto &sender = field(item, "from");
    if (flag(sender, "is_bot")) return false;
    m.text = str(item, "text", str(item, "caption"));
    if (m.text.empty()) return false;
    m.room = identifier(field(item, "chat"), "id");
    m.remote = identifier(item, "message_id");
    check(decimal(m.remote), "invalid_message");
    m.thread = identifier(item, "message_thread_id");
    m.sender = identifier(sender, "id");
    if (m.sender.empty()) m.sender = identifier(field(item, "sender_chat"), "id");
    m.at = integer(item, "date", 0, 0, latest_ms / 1000) * 1000;
    return true;
}
inline bool slack_message(const J &event, const S &room, Message &m) {
    auto &item = event.contains("event") ? field(event, "event") : event;
    if (!one(str(item, "type", "message"), {"message", "app_mention"}) || item.contains("bot_id") ||
        !one(str(item, "subtype"), {"", "file_share", "me_message", "thread_broadcast"}))
        return false;
    m.text = str(item, "text");
    if (m.text.empty()) return false;
    m.room = str(item, "channel", room);
    if (!room.empty()) check(m.room == room, "channel_mismatch");
    m.sender = str(item, "user");
    m.remote = str(item, "ts");
    m.thread = str(item, "thread_ts");
    if (m.thread == m.remote) m.thread.clear();
    m.at = slack_stamp(m.remote);
    return true;
}
inline bool matrix_message(const J &item, const S &room, Message &m) {
    if (str(item, "type") != "m.room.message") return false;
    const auto &content = field(item, "content");
    auto &rel = field(content, "m.relates_to");
    if (!one(str(content, "msgtype"), {"m.text", "m.emote"}) || str(rel, "rel_type") == "m.replace")
        return false;
    m.text = str(content, "body");
    if (m.text.empty()) return false;
    m.room = str(item, "room_id", room);
    if (!room.empty()) check(m.room == room, "channel_mismatch");
    m.sender = str(item, "sender");
    m.remote = str(item, "event_id");
    if (str(rel, "rel_type") == "m.thread") m.thread = str(rel, "event_id");
    m.at = integer(item, "origin_server_ts", 0);
    return true;
}
inline bool normalize(const Scope &s, const J &o, const J &event, const S &room, Message &m) {
    check(event.is_object(), "invalid_event");
    bool supported = s.provider == "telegram" ? telegram_message(event, m)
                     : s.provider == "slack"  ? slack_message(event, room, m)
                                              : matrix_message(event, room, m);
    if (!supported) return false;
    valid_room(s, m.room);
    valid_thread(s, m.thread);
    valid_text(s, m.text, false);
    check(safe(m.remote) && safe(m.sender), "invalid_message");
    if (m.sender == str(o, "selfID")) return false;
    if (!m.at) m.at = s.now;
    return true;
}

struct Checkpoint {
    S channel, position, page, watermark;
    Int revision = 0;
    Checkpoint(DB db, const Scope &s, const J &o) {
        if (s.provider == "slack") {
            channel = str(o, "room");
            valid_room(s, channel);
        }
        Query q(db,
                "SELECT revision,position,page,watermark FROM checkpoints WHERE provider=? AND "
                "account=? AND channel=?",
                s.provider, s.account, channel);
        if (q.row()) {
            revision = q.num(0);
            position = q.text(1);
            page = q.text(2);
            watermark = q.text(3);
        }
    }
    void advance(DB db, const Scope &s) {
        check(position.size() <= 8192 && page.size() <= 8192 && watermark.size() <= 8192,
              "invalid_cursor");
        ++revision;
        Query(db,
              "INSERT INTO checkpoints VALUES (?,?,?,?,?,?,?) "
              "ON CONFLICT(provider,account,channel) DO UPDATE SET revision=excluded.revision,"
              "position=excluded.position,page=excluded.page,watermark=excluded.watermark",
              s.provider, s.account, channel, revision, position, page, watermark)
            .run();
    }
};

inline J poll(DB db, const Scope &s, const J &o) {
    Checkpoint c(db, s, o);
    auto timeout = integer(o, "timeout", 0, 0, 50);
    J plan;
    if (s.provider == "telegram") {
        J fields = {{"timeout", timeout}, {"limit", integer(o, "limit", 50, 1, 100)}};
        if (!c.position.empty()) fields["offset"] = number(c.position, 0, latest_ms);
        plan = http(s, o, "POST", "/getUpdates", std::move(fields));
    } else if (s.provider == "slack") {
        S path = "/conversations.history?channel=" + percent(c.channel) +
                 "&limit=" + std::to_string(integer(o, "limit", 15, 1, 200)) + "&inclusive=false";
        if (!c.position.empty()) path += "&oldest=" + percent(c.position);
        if (starts(c.page, "ts:"))
            path += "&latest=" + percent(View(c.page).substr(3));
        else if (!c.page.empty())
            path += "&cursor=" + percent(c.page);
        plan = http(s, o, "GET", path);
    } else {
        auto path = "/sync?timeout=" + std::to_string(timeout * 1000) + "&set_presence=offline";
        if (!c.position.empty()) path += "&since=" + percent(c.position);
        plan = http(s, o, "GET", path);
    }
    plan["revision"] = c.revision;
    return plan;
}

struct Ingest {
    DB db;
    const Scope &s;
    const J &o;
    size_t inserted = 0, duplicates = 0, ignored = 0, consumed = 0;
    J gaps = J::array();

    Ingest(DB db, const Scope &s, const J &o) : db(db), s(s), o(o) {}
    bool own(const J &event, const Message &m) const {
        if (s.provider == "matrix") {
            auto tx = str(field(event, "unsigned"), "transaction_id");
            if (!tx.empty() && Query(db,
                                     "SELECT 1 FROM messages WHERE provider=? AND account=? "
                                     "AND direction='out' AND id=? AND room=?",
                                     s.provider, s.account, tx, m.room)
                                   .row())
                return true;
        }
        return Query(db,
                     "SELECT 1 FROM messages WHERE provider=? AND account=? AND room=? AND "
                     "direction='out'"
                     " AND remote_id<>'' AND remote_id=?",
                     s.provider, s.account, m.room, m.remote)
            .row();
    }
    void event(const J &e, const S &room) {
        check(++consumed <= 4096, "batch_limit");
        if (s.provider == "matrix" && one(str(e, "type"), {"m.room.encryption", "m.room.encrypted"})) {
            auto name = str(e, "room_id", room);
            valid_room(s, name);
            if (!room.empty()) check(name == room, "channel_mismatch");
            block_room(db, s, name);
            ++ignored;
            return;
        }
        Message m;
        if (!normalize(s, o, e, room, m) || encrypted(db, s, m.room) || own(e, m)) {
            ++ignored;
            return;
        }
        int count =
            Query(
                db,
                "INSERT INTO messages(provider,account,direction,id,room,sender,thread,body,created_at,"
                "updated_at,state,remote_id) VALUES(?,?,'in',?,?,?,?,?,?,?,'unread',?) "
                "ON CONFLICT(provider,account,direction,id) DO NOTHING",
                s.provider, s.account, m.id(s), m.room, m.sender, m.thread, m.text, m.at, s.now,
                m.remote)
                .run();
        if (count)
            ++inserted;
        else
            ++duplicates;
    }
    bool telegram(const J &data, Checkpoint &c) {
        check(flag(data, "ok") && field(data, "result").is_array(), "provider_error");
        auto &items = data.at("result");
        Int offset = c.position.empty() ? 0 : number(c.position, 0, latest_ms);
        for (auto &entry : items) {
            auto value = integer(entry, "update_id", -1, 0, latest_ms - 1);
            check(value >= 0, "invalid_event");
            offset = std::max(offset, value + 1);
            event(entry, "");
        }
        if (offset) c.position = std::to_string(offset);
        return items.size() >= size_t(integer(o, "limit", 50, 1, 100));
    }
    bool slack(const J &data, Checkpoint &c) {
        check(flag(data, "ok") && field(data, "messages").is_array(), "provider_error");
        auto &items = data.at("messages");
        S oldest;
        // Slack returns newest first. Insert each page from oldest to newest.
        for (auto it = items.rbegin(); it != items.rend(); ++it) {
            auto ts = str(*it, "ts");
            slack_stamp(ts);
            if (oldest.empty() || later(oldest, ts)) oldest = ts;
            if (later(ts, c.watermark)) c.watermark = ts;
            event(*it, c.channel);
        }
        auto page = str(field(data, "response_metadata"), "next_cursor");
        if (page.empty() && flag(data, "has_more")) {
            check(!oldest.empty(), "invalid_cursor");
            page = "ts:" + oldest;
        }
        if (!page.empty()) check(page != c.page, "cursor_loop");
        c.page = std::move(page);
        if (!c.page.empty()) return true;
        if (later(c.watermark, c.position)) c.position = c.watermark;
        c.watermark.clear();
        return false;
    }
    bool matrix(const J &data, Checkpoint &c) {
        auto token = str(data, "next_batch");
        check(safe(token, 8192), "invalid_cursor");
        auto &joined = field(field(data, "rooms"), "join");
        check(joined.is_null() || joined.is_object(), "invalid_event");
        for (const auto &[room, value] : joined.items()) {
            valid_room(s, room);
            auto &timeline = field(value, "timeline");
            auto &events = field(timeline, "events");
            check(events.is_array() || events.is_null(), "invalid_event");
            if (flag(timeline, "limited"))
                gaps.push_back({{"room", room}, {"prevBatch", str(timeline, "prev_batch")}});
            // Check state before considering any plaintext in this room.
            for (auto key : {"state", "state_after", "timeline"}) {
                auto &list = field(field(value, key), "events");
                if (list.is_null()) continue;
                check(list.is_array(), "invalid_event");
                if (std::any_of(list.begin(), list.end(), [](const J &e) {
                        return one(str(e, "type"), {"m.room.encryption", "m.room.encrypted"});
                    })) {
                    block_room(db, s, room);
                    break;
                }
            }
            if (encrypted(db, s, room)) {
                ignored += events.size();
                continue;
            }
            for (auto &entry : events)
                event(entry, room);
        }
        c.position = std::move(token);
        return false;
    }
    J accept() {
        auto &data = field(o, "data");
        check(data.is_object(), "invalid_event");
        bool batch = s.provider == "telegram" ? data.contains("result")
                     : s.provider == "slack"  ? data.contains("messages")
                                              : data.contains("next_batch");
        if ((data.contains("ok") && !flag(data, "ok")) || data.contains("errcode") ||
            data.contains("error"))
            throw Error{"provider_error"};
        Int revision = 0;
        bool more = false;
        if (batch) {
            Checkpoint c(db, s, o);
            check(integer(o, "revision", -1) == c.revision, "stale_revision");
            more = s.provider == "telegram" ? telegram(data, c)
                   : s.provider == "slack"  ? slack(data, c)
                                            : matrix(data, c);
            c.advance(db, s);
            revision = c.revision;
        } else {
            check(!o.contains("revision"), "invalid_batch");
            event(data, str(o, "room"));
        }
        return {{"ok", true},
                {"inserted", inserted},
                {"ignored", ignored},
                {"duplicates", duplicates},
                {"revision", revision},
                {"more", more},
                {"gaps", std::move(gaps)}};
    }
};
} // namespace im
