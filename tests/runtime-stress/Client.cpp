// SPDX-License-Identifier: MIT
#include "Stats.h"
#include "SustainedFixture.hpp"
#include <atomic>
#include <cassert>
#include <chrono>
#include <future>
#include <iostream>
#include <mutex>
#include <sstream>
#include <thread>
#include <vector>
using namespace std;
using namespace vey::client;
namespace {
using clk = chrono::steady_clock;
double elapsed(clk::time_point t) { return chrono::duration<double, milli>(clk::now() - t).count(); }
void record(string name, int round, double ms = 0, Json details = Json::object()) {
    const auto m = nowMem();
    Json data = {{"label", name},
                 {"round", round},
                 {"ms", ms},
                 {"rss", m.rss},
                 {"footprint", m.footprint},
                 {"live", m.live},
                 {"peakRSS", m.peakRSS},
                 {"peakPhysical", m.peakPhysical},
                 {"peakLive", m.peakLive},
                 {"samples", m.samples}};
    data.update(details);
    fprintf(stdout, "%s\n", data.dump().c_str());
    fflush(stdout);
}
void streamFrames(int n, size_t width) {
    Script peer;
    peer.service("deepseek", flash, "deepseek-flash", true);
    auto query = peer.ready();
    string unit = "朝、風の中を歩く市民。🐚 ";
    string payload, expected;
    const string base =
        "data: " +
        Json{{"choices", Json::array({Json{{"delta", {{"content", unit}}}, {"index", 0}}})}}.dump() +
        "\r\n\r\n";
    for (int i = 0; i < 256; i++) {
        payload += base;
        expected += unit;
    }
    payload += "data: "
               "{\"choices\":[{\"delta\":{},\"index\":0,\"finish_reason\":\"stop\"}],\"usage\":{"
               "\"prompt_tokens\":20,\"completion_tokens\":4096}}\r\n\r\ndata: [DONE]\r\n\r\n";
    peer.next = [&](const Request &req, const Sink &sink) {
        assert(req.modelRequest);
        size_t bytes = 0;
        for (size_t i = 0; i < payload.size(); i += width) {
            auto data = std::string_view(payload).substr(i, width);
            bool consumed = sink(data);
            assert(consumed);
            bytes += data.size();
        }
        assert(bytes == payload.size());
        return Response{200, 0, {}, {}};
    };
    auto start = clk::now();
    auto answer = peer.call(query);
    assert(peer.delta() == expected && expected == answer.at("text"));
    assert(answer.at("info").at("usage").at("outputTokens") == 4096);
    record("fragment", n, elapsed(start),
           {{"width", width},
            {"events", 256},
            {"wireBytes", payload.size()},
            {"outputBytes", expected.size()}});
}
void interrupt(int n) {
    Script peer;
    peer.service("deepseek", flash, "deepseek-flash", true);
    auto query = peer.ready();
    const string first = "data: {\"choices\":[{\"delta\":{\"content\":\"Started\"},\"index\":0}]}\n\n";
    const string finish =
        "data: "
        "{\"choices\":[{\"delta\":{\"content\":\"Done\"},\"index\":0,\"finish_reason\":\"stop\"}],"
        "\"usage\":{\"prompt_tokens\":20,\"completion_tokens\":2}}\n\ndata: [DONE]\n\n";
    peer.next = [&](const Request &req, const Sink &sink) {
        assert(sink(first));
        cancel(req.id);
        (void)sink(finish);
        return Response{200, 0, {}, {}};
    };
    auto t = clk::now();
    peer.call(query, "cancelled");
    assert(peer.delta() == "Started" && peer.requests.size() == 1);
    peer.events.clear();
    peer.next = [&](const Request &, const Sink &sink) {
        assert(sink(finish));
        return Response{200, 0, {}, {}};
    };
    assert(peer.call(peer.ready()).at("text") == "Done" && peer.delta() == "Done" &&
           peer.requests.size() == 2);
    record("cancelAndRecover", n, elapsed(t));
}
void runShort(int n) {
    Script peer;
    peer.service();
    auto q = peer.ready();
    int phase = 0;
    peer.next = [&](const Request &request, const Sink &sink) {
        auto body = Json::parse(request.body);
        if (!phase++) {
            const auto menu = body.at("tools").dump();
            assert(menu.find("calculate") != string::npos && menu.find("local_time") != string::npos);
            return deliver(sink, arithmetic(41, 7));
        }
        assert(body["messages"].back().at("role") == "tool");
        assert(body["messages"].back().at("content").dump().find("42") != string::npos);
        return deliver(sink, done());
    };
    auto start = clk::now();
    auto result = peer.call(q);
    assert(phase == 2 && peer.requests.size() == 2 && result.at("text") == "Complete.");
    assert(result["info"].at("rounds") == 2 && result["info"].at("calls") == 1);
    record("toolRoundTrip", n, elapsed(start));
}
struct Quiet : std::streambuf {
    int overflow(int x) override { return x; }
};
} // namespace
int main(int argc, char **argv) {
    assert(argc == 2);
    int rows = stoi(argv[1]);
    Quiet quiet;
    auto old = cout.rdbuf(&quiet);
    beginSampler();
    record("boot", 0);
    for (int n = 0; n < rows; n++) {
        runShort(n);
        interrupt(n);
        for (size_t width : {1, 7, 23, 4096, 65536})
            streamFrames(n, width);
        if (n % 4 == 0) {
            auto t = clk::now();
            combinedCeilings();
            record("allLimits", n, elapsed(t));
        }
    }
    record("stop", rows);
    this_thread::sleep_for(chrono::milliseconds(150));
    record("settled", rows);
    endSampler();
    cout.rdbuf(old);
}
