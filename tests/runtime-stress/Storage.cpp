// SPDX-License-Identifier: MIT
#include "Stats.h"
#include "vey_store.h"
#include <algorithm>
#include <assert.h>
#include <atomic>
#include <chrono>
#include <cstdio>
#include <exception>
#include <filesystem>
#include <iostream>
#include <mutex>
#include <nlohmann/json.hpp>
#include <random>
#include <sqlite3.h>
#include <string>
#include <thread>
namespace fs = std::filesystem;
using J = nlohmann::json;
using namespace std;
using clock_type = std::chrono::steady_clock;
static double ms(clock_type::time_point t) {
    return chrono::duration<double, milli>(clock_type::now() - t).count();
}
static std::mutex writeConsole;
static void row(string op, int round, double elapsed, J more = J::object()) {
    const auto stamp = nowMem();
    J obj = {{"label", op},
             {"round", round},
             {"ms", elapsed},
             {"rss", stamp.rss},
             {"footprint", stamp.footprint},
             {"live", stamp.live},
             {"peakRSS", stamp.peakRSS},
             {"peakPhysical", stamp.peakPhysical},
             {"peakLive", stamp.peakLive},
             {"samples", stamp.samples}};
    obj.update(more);
    lock_guard<mutex> lock(writeConsole);
    cout << obj.dump() << '\n';
}
struct Store {
    vey_store *p;
    explicit Store(const string &name) : p(vey_store_open(name.c_str())) { assert(p); }
    ~Store() { vey_store_close(p); }
    Store(const Store &) = delete;
    J get(const J &q, const string &err = "") {
        auto s = q.dump();
        auto b = vey_store_call(p, s.c_str());
        assert(b);
        J result = J::parse(b);
        vey_store_release(b);
        if (result.value("ok", false) != err.empty() || result.value("error", "") != err) {
            cerr << "Unexpected reply " << q.at("op") << ' ' << result.value("error", "OK") << endl;
            abort();
        }
        return result;
    }
    size_t bytes(const J &q) {
        auto s = q.dump();
        auto b = vey_store_call(p, s.c_str());
        assert(b && strstr(b, "\"ok\":true"));
        size_t n = strlen(b);
        vey_store_release(b);
        return n;
    }
};
J message(string parent, int id, int width) {
    string uuid = parent + "-m" + to_string(id);
    string content = parent + " " + to_string(id) + " 👣 中文日本語 " + string(width, 'm');
    return {{"kind", "message"},
            {"id", uuid},
            {"parent", parent},
            {"stamp", 1000 + id},
            {"order", 1000 + id},
            {"origin", parent},
            {"data",
             {{"id", uuid},
              {"role", id % 2 ? "assistant" : "user"},
              {"text", content},
              {"complete", true},
              {"time", 1000 + id}}}};
}
void makeRecords(Store &s, int count, int width) {
    auto t = clock_type::now();
    for (int id = 0; id < count; id += 100) {
        J ops = J::array();
        for (int i = id; i < min(count, id + 100); i++)
            ops.push_back(message("A", i, width));
        const int n = ops.size();
        assert(s.get({{"op", "write"}, {"records", std::move(ops)}}).at("changed") == n);
    }
    row("seed", count, ms(t), {{"width", width}});
}
void stressHistory(const string &p, int steps, int count, int width) {
    Store s(p);
    makeRecords(s, count, width);
    J win = {{"op", "window"}, {"parent", "A"},    {"id", "A-m" + to_string(count - 1)},
             {"limit", 12288}, {"extended", true}, {"bytes", 5 * 1024 * 1024}};
    J page = {{"op", "list"}, {"parent", "A"}, {"kind", "message"}, {"limit", 80}, {"offset", 0}};
    J search = page;
    search["op"] = "search";
    search["query"] = "willneverbecontained";
    J right = {{"op", "earlier"},
               {"parent", "A"},
               {"before", count + 1000},
               {"terms", J::array({"which", "numbers"})}};
    auto result = s.get(win);
    auto n = result["records"].size();
    assert(n > 0 && result["records"].back()["id"] == win.at("id"));
    for (const auto &r : result["records"])
        assert(r["data"]["id"] == r["id"]);
    result.clear();
    J future = win;
    future["parent"] = "B";
    s.get(future, "unknown_turn");
    for (int i = 0; i < steps; i++) {
        for (auto entry : {pair<const char *, J *>("window", &win),
                           {"page", &page},
                           {"search", &search},
                           {"earlier", &right}}) {
            auto t = clock_type::now();
            auto size = s.bytes(*entry.second);
            row(entry.first, i, ms(t), {{"bytes", size}, {"winRows", n}});
        }
    }
}
void concurrent(const string &p, int steps, int threads, bool shared) {
    {
        Store s(p);
        vector<unique_ptr<Store>> workers;
        for (int i = 0; i < threads; i++)
            workers.emplace_back(make_unique<Store>(p));
        vector<thread> all;
        atomic<int> ready{0}, winners{0};
        for (int who = 0; who < threads; who++)
            all.emplace_back([&, who] {
                string name = "T" + to_string(who);
                Store &db = shared ? s : *workers[who];
                ready.fetch_add(1);
                while (ready.load() < threads)
                    this_thread::yield();
                for (int i = 0; i < steps; i++) {
                    auto t = clock_type::now();
                    string id = name + "-m" + to_string(i);
                    auto item = message(name, i, i % 16 == 0 ? 2000 : 64);
                    const J write = {{"op", "write"}, {"records", J::array({item})}};
                    assert(db.get(write).at("changed") == 1);
                    J window = {
                        {"op", "window"}, {"parent", name}, {"id", id}, {"limit", 8}, {"bytes", 8192}};
                    auto found = db.get(window).at("records");
                    assert(found.back().at("id") == id);
                    for (const auto &r : found)
                        assert(r.at("data").at("text").get<string>().rfind(name + " ", 0) == 0);
                    auto key = "once-" + to_string(i);
                    bool claimed = db.get({{"op", "claim"}, {"id", key}, {"stamp", i + 1}})
                                       .at("granted")
                                       .get<bool>();
                    if (claimed)
                        winners.fetch_add(1);
                    if (i % 13 == 0) {
                        auto wrong = item;
                        wrong["parent"] = "outside";
                        J collision = {{"op", "merge"},
                                       {"records", J::array({message(name, steps + i, 32), wrong})}};
                        db.get(collision, "parent_collision");
                        auto check = window;
                        check["id"] = name + "-m" + to_string(steps + i);
                        db.get(check, "unknown_turn");
                    }
                    row("parallel", i, ms(t), {{"worker", who}, {"claimed", claimed}});
                }
            });
        for (auto &t : all)
            t.join();
        assert(winners == steps);
        const auto total = steps * threads;
        assert(s.get({{"op", "stats"}}).at("counts").at("message") == total);
        row("consistency", total, 0,
            {{"claimWinners", winners.load()}, {"rolledBack", int((steps + 12) / 13) * threads}});
        s.get({{"op", "flush"}});
    }
    {
        Store reopened(p);
        assert(reopened.get({{"op", "stats"}}).at("counts").at("message") == steps * threads);
        for (int i = 0; i < steps; i++) {
            auto r = reopened.get({{"op", "claim"}, {"id", "once-" + to_string(i)}, {"stamp", i + 1}});
            assert(!r.at("granted").get<bool>());
        }
    }
}
int main(int argc, char **argv) {
    assert(argc == 6);
    string path = argv[1], mode = argv[2];
    int steps = stoi(argv[3]), rows = stoi(argv[4]), width = stoi(argv[5]);
    assert(!path.empty() && !fs::exists(path));
    beginSampler();
    row("boot", 0, 0);
    if (mode == "history")
        stressHistory(path, steps, rows, width);
    else if (mode == "shared" || mode == "separate")
        concurrent(path, steps, rows, mode == "shared");
    else
        abort();
    sqlite3 *db = nullptr;
    sqlite3_stmt *st = nullptr;
    assert(sqlite3_open_v2(path.c_str(), &db, SQLITE_OPEN_READONLY, nullptr) == SQLITE_OK);
    assert(sqlite3_prepare_v2(db, "PRAGMA integrity_check", -1, &st, nullptr) == SQLITE_OK);
    assert(sqlite3_step(st) == SQLITE_ROW &&
           string(reinterpret_cast<const char *>(sqlite3_column_text(st, 0))) == "ok");
    sqlite3_finalize(st);
    sqlite3_close_v2(db);
    row("stop", steps, 0, {{"dbBytes", fs::file_size(path)}, {"integrity", true}});
    this_thread::sleep_for(chrono::milliseconds(180));
    row("settled", steps, 0);
    drainPressure();
    row("drained", steps, 0);
    endSampler();
    return 0;
}
