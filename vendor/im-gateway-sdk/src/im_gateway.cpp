// SPDX-License-Identifier: MIT
#include "im_gateway.h"
#include "inbound.hpp"
#include "outbound.hpp"

#include <cstdlib>
#include <cstring>

struct vey_im {
    im::Connection db;
    std::mutex mutex;
};

namespace {
using namespace im;
J run(DB db, const J &o) {
    Scope s(o);
    auto op = str(o, "op");
    if (op == "normalize") {
        Message m;
        bool accepted = normalize(s, o, field(o, "data"), str(o, "room"), m);
        return {{"ok", true}, {"message", accepted ? m.object(s) : J(nullptr)}};
    }
    if (op == "poll") return poll(db, s, o);
    if (op == "roomCheck") {
        check(s.provider == "matrix", "unknown_operation");
        auto room = str(o, "room");
        valid_room(s, room);
        check(!encrypted(db, s, room), "encrypted_room");
        return http(s, o, "GET", "/rooms/" + percent(room) + "/state/m.room.encryption");
    }
    Transaction t(db);
    J result;
    if (op == "ingest")
        result = Ingest(db, s, o).accept();
    else if (op == "enqueue")
        result = enqueue(db, s, o);
    else if (op == "claim")
        result = claim(db, s, o);
    else if (op == "request")
        result = request(db, s, o);
    else if (op == "release")
        result = release(db, s, o);
    else if (op == "settle")
        result = settle(db, s, o);
    else if (op == "stats" || op == "list") {
        recover(db, s);
        result = op == "stats" ? stats(db, s) : list(db, s, o);
    } else if (op == "prune") {
        Int before = integer(o, "before", 0);
        check(before > 0 && before <= s.now, "invalid_time");
        int changed = Query(db,
                            "DELETE FROM messages WHERE provider=? AND account=? AND updated_at<? "
                            "AND state IN ('read','sent','cancelled')",
                            s.provider, s.account, before)
                          .run();
        result = {{"ok", true}, {"removed", changed}};
    } else if (one(op, {"ack", "cancel", "retry", "resolve"}))
        result = change(db, s, o, op);
    else
        throw Error{"unknown_operation"};
    t.commit();
    return result;
}
char *copy(const J &result) {
    auto json = result.dump();
    auto *p = static_cast<char *>(std::malloc(json.size() + 1));
    if (p) std::memcpy(p, json.c_str(), json.size() + 1);
    return p;
}
char *failure(const char *code) noexcept {
    try {
        return copy({{"ok", false}, {"error", code}});
    } catch (...) {
        return nullptr;
    }
}
} // namespace

extern "C" {
vey_im *vey_im_open(const char *path) {
    try {
        im::check(path && *path && !im::starts(path, "file:"), "invalid_path");
        auto handle = std::make_unique<vey_im>();
        int flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX;
#ifdef SQLITE_OPEN_NOFOLLOW
        flags |= SQLITE_OPEN_NOFOLLOW;
#endif
        im::sql_check(sqlite3_open_v2(path, &handle->db.raw, flags, nullptr));
        im::initialize(&handle->db);
        return handle.release();
    } catch (...) {
        return nullptr;
    }
}
void vey_im_close(vey_im *gateway) {
    delete gateway;
}
void vey_im_free(char *result) {
    std::free(result);
}
char *vey_im_call(vey_im *gateway, const char *json) {
    try {
        im::check(gateway);
        auto request = im::parse(json);
        std::lock_guard<std::mutex> lock(gateway->mutex);
        return copy(run(&gateway->db, request));
    } catch (const im::Error &e) {
        return failure(e.code);
    } catch (const std::bad_alloc &) {
        return nullptr;
    } catch (const im::J::exception &) {
        return failure("invalid_json");
    } catch (...) {
        return failure("invalid_input");
    }
}
}
