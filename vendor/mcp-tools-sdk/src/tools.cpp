#include "vey/tools.h"
#include "intent.hpp"
#include "turn_controls.hpp"
#include <optional>
#include <locale>
#include <nlohmann/json.hpp>
#include <sstream>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdlib>
#include <deque>
#include <cstring>
#include <limits>
#include <map>
#include <memory>
#include <set>
#include <string>
#include <utility>
#include <vector>

namespace {
using J = nlohmann::json;
using S = std::string;

struct Error {
    const char *code;
    const char *message;
};

[[noreturn]] void reject(const char *code, const char *message) {
    throw Error{code, message};
}

constexpr size_t input_limit = 8 * 1024 * 1024;

J parse(const char *data, size_t size) {
    if (size == 0 || size > input_limit) reject("size", "Invalid request size");
    // Reject duplicate keys and excessive nesting before using the parsed object.
    std::vector<std::set<S>> keys;
    return J::parse(data, data + size, [&](int depth, J::parse_event_t type, J &value) {
        if (depth > 64) reject("nesting", "JSON nesting exceeds the limit");
        if (type == J::parse_event_t::object_start) keys.emplace_back();
        if (type == J::parse_event_t::object_end) keys.pop_back();
        if (type == J::parse_event_t::key && !keys.back().insert(value.get<S>()).second)
            reject("duplicate_key", "Duplicate JSON key");
        return true;
    });
}

J request(const char *p) {
    if (!p) reject("input", "Missing input");
    size_t n = 0;
    while (n <= input_limit && p[n] != '\0')
        ++n;
    auto j = parse(p, n);
    if (!j.is_object()) reject("input", "Expected a JSON object");
    return j;
}

int bounded(const J &j, const char *key, int fallback, int lo, int hi) {
    auto it = j.find(key);
    if (it == j.end()) return fallback;
    if (!it->is_number_integer() || *it < lo || *it > hi)
        reject("range", "Integer setting outside the supported range");
    return it->get<int>();
}

S field(const J &j, const char *name, const S &fallback = {}) {
    auto it = j.find(name);
    if (it == j.end()) return fallback;
    if (!it->is_string()) reject("type", "Expected a string field");
    return it->get<S>();
}

const J &list(const J &j, const char *key, size_t limit) {
    static const J empty = J::array();
    auto it = j.find(key);
    if (it == j.end()) return empty;
    if (!it->is_array() || it->size() > limit) reject("list", "Expected a bounded array");
    return *it;
}

S lower(S s) {
    for (char &c : s)
        if (c >= 'A' && c <= 'Z') c = char(c + ('a' - 'A'));
    return s;
}

S clip(const S &s, size_t bytes) {
    if (s.size() <= bytes) return s;
    while (bytes && (static_cast<unsigned char>(s[bytes]) & 0xc0) == 0x80)
        --bytes;
    return s.substr(0, bytes);
}

char *owned(const S &encoded) {
    auto *output = static_cast<char *>(std::malloc(encoded.size() + 1));
    if (output) std::memcpy(output, encoded.c_str(), encoded.size() + 1);
    return output;
}

template <typename F> char *invoke(F action) noexcept {
    try {
        try {
            J result = action();
            if (!result.contains("ok")) result["ok"] = true;
            return owned(result.dump());
        } catch (const Error &e) {
            return owned(
                J{{"ok", false}, {"error", {{"code", e.code}, {"message", e.message}}}}.dump());
        } catch (const J::exception &) {
            return owned(
                R"({"ok":false,"error":{"code":"format","message":"Invalid JSON or field type"}})");
        }
    } catch (...) {
        return nullptr;
    }
}

// Tokenize mixed Latin and CJK text without platform dependencies. Keep CJK
// bigrams so a single common character cannot select an entire document.
using Terms = std::set<S>;

template <class Emit> void visit_terms(const S &text, Emit emit) {
    static const Terms stop = {
        "a",      "about", "all",  "an",   "and",   "are",   "as",    "at",   "be",   "by",
        "can",    "could", "do",   "for",  "from",  "give",  "have",  "how",  "i",    "if",
        "in",     "is",    "it",   "me",   "my",    "of",    "on",    "or",   "our",  "please",
        "should", "show",  "that", "the",  "their", "there", "these", "this", "to",   "use",
        "want",   "was",   "we",   "what", "when",  "where", "which", "will", "with", "would",
        "you",    "your",  "一下", "一个", "什么",  "怎么",  "可以",  "需要", "我们", "我的",
        "帮我",   "这个",  "那个", "请问", "如何",  "です",  "ます",  "して", "さい", "くだ",
        "ださ",   "教え",  "えて", "につ", "つい",  "いて",  "たい"};
    S token, prior;
    auto add = [&](const S &s, size_t end) {
        if (!s.empty() && s.size() <= 96 && !stop.count(s)) emit(s, end - s.size());
    };
    auto flush = [&](size_t end) {
        add(token, end);
        token.clear();
    };
    for (size_t i = 0; i < text.size();) {
        const auto c = static_cast<unsigned char>(text[i]);
        if (c < 128) {
            prior.clear();
            if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9')) {
                if (token.size() < 97) token += c >= 'A' && c <= 'Z' ? char(c + 32) : char(c);
            } else
                flush(i);
            ++i;
            continue;
        }
        const size_t count = c < 224 ? 2 : c < 240 ? 3 : 4;
        auto part = text.substr(i, count);
        if (part.size() < count) break;
        i += count;
        if (count == 2) { // Non-ASCII alphabetic runs.
            prior.clear();
            if (token.size() < 97) token += part;
            continue;
        }
        flush(i - count);
        const auto b = static_cast<unsigned char>(part[1]);
        // Ignore punctuation, spaces and emoji.
        if (count == 4 || c < 227 || (c == 227 && b == 128) || c == 239) {
            prior.clear();
            continue;
        }
        if (!prior.empty()) add(prior + part, i);
        prior = std::move(part);
    }
    flush(text.size());
}

Terms terms(const S &text) {
    Terms output;
    visit_terms(text, [&](const S &term, size_t) { output.insert(term); });
    return output;
}

bool one_of(const S &value, std::initializer_list<const char *> allowed) {
    for (const auto *s : allowed)
        if (value == s) return true;
    return false;
}

bool header_token(const S &key) {
    if (key.empty() || key.size() > 128) return false;
    const S symbols = "!#$%&'*+-.^_`|~";
    for (auto c : key) {
        if ((c >= '0' && c <= '9') || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
            symbols.find(c) != S::npos)
            continue;
        return false;
    }
    return true;
}

S header_value(const S &value) {
    if (value.size() > 4096) reject("header_size", "Excessive MCP header value");
    bool encode = (!value.empty() && (value.front() == ' ' || value.back() == ' ' ||
                                      value.front() == '\t' || value.back() == '\t')) ||
                  (value.size() >= 11 && value.compare(0, 9, "=?base64?") == 0 &&
                   value.compare(value.size() - 2, 2, "?=") == 0);
    for (unsigned char c : value)
        if ((c < 32 && c != '\t') || c > 126) encode = true;
    if (!encode) return value;
    static constexpr char table[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    S out = "=?base64?";
    for (size_t pos = 0; pos < value.size(); pos += 3) {
        auto bits = static_cast<unsigned char>(value[pos]) << 16;
        if (pos + 1 < value.size()) bits |= static_cast<unsigned char>(value[pos + 1]) << 8;
        if (pos + 2 < value.size()) bits |= static_cast<unsigned char>(value[pos + 2]);
        out += table[(bits >> 18) & 63];
        out += table[(bits >> 12) & 63];
        out += pos + 1 < value.size() ? table[(bits >> 6) & 63] : '=';
        out += pos + 2 < value.size() ? table[bits & 63] : '=';
    }
    return out + "?=";
}

void collect_headers(const J &schema, const J *value, bool reachable, bool root, std::set<S> &names,
                     J &headers) {
    if (schema.is_array()) {
        for (const auto &item : schema)
            collect_headers(item, nullptr, false, false, names, headers);
        return;
    }
    if (!schema.is_object()) return;
    if (schema.contains("x-mcp-header")) {
        if (root || !reachable || !schema.at("x-mcp-header").is_string() || !schema.contains("type") ||
            !schema.at("type").is_string())
            reject("header_schema", "Invalid MCP header annotation path or type");
        const S key = schema.at("x-mcp-header"), type = schema.at("type");
        if (!header_token(key) || !names.insert(lower(key)).second ||
            !one_of(type, {"string", "boolean", "integer"}) || names.size() > 64)
            reject("header_schema", "Invalid MCP header name or type");
        if (value && !value->is_null()) {
            if ((type == "string" && !value->is_string()) ||
                (type == "integer" && (!value->is_number_integer() || *value < -9007199254740991LL ||
                                       *value > 9007199254740991LL)) ||
                (type == "boolean" && !value->is_boolean()))
                reject("header_value", "Invalid annotated parameter value");
            headers["Mcp-Param-" + key] =
                header_value(value->is_string() ? value->get<S>() : value->dump());
        }
    }
    for (auto it = schema.begin(); it != schema.end(); ++it) {
        if (it.key() == "properties" && it->is_object()) {
            for (auto prop = it->begin(); prop != it->end(); ++prop) {
                const J *item = value && value->is_object() && value->contains(prop.key())
                                    ? &value->at(prop.key())
                                    : nullptr;
                collect_headers(*prop, item, reachable, false, names, headers);
            }
        } else if (it->is_structured())
            collect_headers(*it, nullptr, false, false, names, headers);
    }
}

J headers_for(const J &schema, const J *args = nullptr) {
    std::set<S> names;
    J headers = J::object();
    collect_headers(schema, args, true, true, names, headers);
    if (headers.dump().size() > 16384) reject("header_size", "Excessive aggregate MCP headers");
    return headers;
}

bool valid_id(const J &id) {
    return (id.is_string() && !id.get_ref<const S &>().empty() &&
            id.get_ref<const S &>().size() <= 512) ||
           (id.is_number_integer() && id >= -9007199254740991LL && id <= 9007199254740991LL);
}

J rpc(const J &j) {
    const auto version = field(j, "version", "2026-07-28");
    const auto method = field(j, "method");
    const bool modern = version == "2026-07-28";
    const bool notify = method == "notifications/initialized";
    const bool init = method == "initialize";
    if (!modern && !one_of(version, {"2025-11-25", "2025-06-18", "2025-03-26"}))
        reject("version", "Unknown protocol revision");
    if (!one_of(method, {"tools/call", "tools/list", "ping", "server/discover", "initialize",
                         "notifications/initialized"}) ||
        (modern && (notify || init)) || (!modern && method == "server/discover"))
        reject("method", "Method unavailable for selected version");
    J body{{"jsonrpc", "2.0"}, {"method", method}};
    if (!notify) {
        if (!j.contains("id") || !valid_id(j.at("id"))) reject("id", "Invalid request ID");
        body["id"] = j.at("id");
    }
    J params = j.value("params", J::object());
    if (!params.is_object()) reject("params", "Expected an object");
    J headers{{"Accept", "application/json, text/event-stream"}, {"Content-Type", "application/json"}};
    const J client{{"name", "vey"}, {"version", "1.1.0"}};
    if (init)
        params = {{"clientInfo", client}, {"protocolVersion", version}, {"capabilities", J::object()}};
    if (method == "tools/list" && params.contains("cursor") && !params["cursor"].is_string())
        reject("cursor", "Expected opaque string cursor");
    if (method == "tools/call") {
        const auto name = field(params, "name");
        if (name.empty() || name.size() > 512) reject("name", "Invalid tool name");
        if (!params.contains("arguments")) params["arguments"] = J::object();
        if (!params["arguments"].is_object()) reject("params", "Expected arguments object");
        if (modern) {
            headers["Mcp-Name"] = header_value(name);
            if (j.contains("inputSchema"))
                headers.update(headers_for(j.at("inputSchema"), &params["arguments"]));
        }
    }
    if (modern) {
        headers["Mcp-Method"] = method;
        params["_meta"] = {{"io.modelcontextprotocol/protocolVersion", version},
                           {"io.modelcontextprotocol/clientInfo", client},
                           {"io.modelcontextprotocol/clientCapabilities", J::object()}};
    }
    if (!init && version != "2025-03-26") headers["MCP-Protocol-Version"] = version;
    if (!params.empty() && !notify) body["params"] = std::move(params);
    return {{"headers", std::move(headers)}, {"body", std::move(body)}};
}

J parse_reply(const J &raw, const J &id) {
    if (raw.is_object()) return raw;
    if (!raw.is_string()) reject("reply", "Expected a JSON response or SSE body");
    const auto &s = raw.get_ref<const S &>();
    auto start = s.find_first_not_of(" \t\r\n");
    if (start == S::npos) reject("empty", "Empty response");
    if (s[start] == '{') return parse(s.data(), s.size());
    S data;
    J found;
    for (size_t pos = 0; pos < s.size();) {
        auto end = s.find_first_of("\r\n", pos);
        if (end == S::npos) break;
        S line = s.substr(pos, end - pos);
        pos = end + 1;
        if (s[end] == '\r' && pos < s.size() && s[pos] == '\n') ++pos;
        if (line.empty() && !data.empty()) {
            auto event = parse(data.data(), data.size());
            data.clear();
            if (event.is_object() && event.contains("id") && event.at("id") == id) {
                if (!found.is_null()) reject("duplicate_reply", "Repeated response ID");
                found = std::move(event);
            }
        } else if (line.compare(0, 5, "data:") == 0) {
            if (!data.empty()) data.push_back('\n');
            data += line.substr(line.size() > 5 && line[5] == ' ' ? 6 : 5);
        }
    }
    if (found.is_null()) reject("incomplete", "No complete matching SSE event");
    return found;
}

bool valid_schema(const J &schema) {
    return schema.is_object() && schema.contains("type") && schema.at("type") == "object" &&
           (!schema.contains("properties") || schema.at("properties").is_object()) &&
           (!schema.contains("required") || schema.at("required").is_array()) &&
           schema.dump().size() <= 131072;
}

J reply(const J &j) {
    const auto method = field(j, "method");
    if (!j.contains("id") || !valid_id(j.at("id"))) reject("id", "Invalid request ID");
    auto response = parse_reply(j.at("data"), j.at("id"));
    if (!response.is_object() || field(response, "jsonrpc") != "2.0" || !response.contains("id") ||
        response.at("id") != j.at("id") || response.contains("result") == response.contains("error") ||
        response.contains("method"))
        reject("reply", "Malformed or mismatched response");
    if (response.contains("error")) {
        const auto &error = response.at("error");
        if (!error.contains("code") || !error.at("code").is_number_integer())
            reject("reply", "Invalid error envelope");
        J out{{"ok", false},
              {"rpc_code", error.at("code")},
              {"error", {{"code", "rpc_error"}, {"message", "Remote protocol error"}}}};
        if (error.contains("data") && error.at("data").contains("supported"))
            out["supported"] = list(error.at("data"), "supported", 64);
        return out;
    }
    const auto &result = response.at("result");
    if (!result.is_object()) reject("result", "Invalid result");
    if (field(result, "resultType", "complete") != "complete")
        reject("interaction_required", "An additional interaction is required");
    if (method == "tools/list") {
        if (!result.contains("tools")) reject("result", "Missing tool catalog");
        J tools = J::array(), skipped = J::array();
        for (const auto &t : list(result, "tools", 4096)) {
            if (!t.is_object() || !t.contains("name") || !t.at("name").is_string() ||
                !t.contains("inputSchema") || !valid_schema(t.at("inputSchema"))) {
                skipped.push_back("definition");
                continue;
            }
            try {
                (void)headers_for(t.at("inputSchema"));
            } catch (const Error &e) {
                skipped.push_back(e.code);
                continue;
            }
            if (field(t, "name").empty() || field(t, "name").size() > 512 ||
                (t.contains("description") && !t.at("description").is_string())) {
                skipped.push_back("definition");
                continue;
            }
            // Never promote remote annotations to local dispatch policies.
            tools.push_back({{"name", t.at("name")},
                             {"description", field(t, "description")},
                             {"inputSchema", t.at("inputSchema")}});
        }
        J out{{"tools", std::move(tools)}, {"skipped", std::move(skipped)}};
        if (result.contains("nextCursor")) out["nextCursor"] = field(result, "nextCursor");
        // List freshness is advisory. Return a safe value even for legacy peers
        // and keep all cache directives separate from model-facing definitions.
        const auto ttl = result.find("ttlMs");
        const auto scope = result.find("cacheScope");
        out["ttlMs"] = 0;
        out["cacheScope"] = "private";
        if (scope != result.end() && (*scope == "public" || *scope == "private") &&
            ttl != result.end() && ttl->is_number_integer() && *ttl > 0) {
            out["ttlMs"] = std::min<uint64_t>(ttl->get<uint64_t>(), 300000);
            out["cacheScope"] = *scope;
        }
        return out;
    }
    if (method == "tools/call") {
        S text;
        if (!result.contains("content")) reject("result", "Missing tool result content");
        const auto &items = list(result, "content", 4096);
        for (const auto &part : items)
            if (field(part, "type") == "text") {
                if (!text.empty()) text += '\n';
                text += field(part, "text");
            }
        J out{{"isError", result.value("isError", false)}, {"content", items}, {"text", text}};
        if (result.contains("structuredContent"))
            out["structuredContent"] = result.at("structuredContent");
        return out;
    }
    if (!one_of(method, {"server/discover", "initialize", "ping"}))
        reject("method", "Unknown result method");
    return {{"result", result}};
}

bool matches_type(const J &value, const S &type) {
    if (type == "object") return value.is_object();
    if (type == "array") return value.is_array();
    if (type == "string") return value.is_string();
    if (type == "integer")
        return value.is_number_integer() ||
               (value.is_number_float() && value.get<double>() == std::trunc(value.get<double>()));
    if (type == "number") return value.is_number();
    if (type == "boolean") return value.is_boolean();
    if (type == "null") return value.is_null();
    reject("schema", "Unknown parameter type");
}

enum class Match { no, partial, yes };

// Only fixed text can reach an argument error. Never echo service-supplied
// keys, schema descriptions, enum members or values from the proposal.
constexpr auto argument_error = "Arguments violate the input schema";
struct Validation {
    Match match;
    const char *reason = nullptr;
};

Validation check(const J &value, const J &schema, bool alternatives, size_t &visits) {
    if (++visits > 65536) reject("complexity", "Argument validation limit reached");
    if (schema.is_boolean()) return {schema.get<bool>() ? Match::yes : Match::no};
    if (!schema.is_object()) reject("schema", "Expected a parameter schema");
    bool partial = false;
    const char *failure = nullptr;
    auto require = [&](bool pass, const char *reason = argument_error) {
        if (pass) return;
        // A failed alternative is ordinary data. Legacy callers still fail immediately.
        if (!alternatives) reject("arguments", argument_error);
        if (!failure) failure = reason;
    };
    auto child = [&](const J &item, const J &rule, const char *reason = argument_error) {
        const auto result = check(item, rule, alternatives, visits);
        require(result.match != Match::no, result.reason ? result.reason : reason);
        partial |= result.match == Match::partial;
    };
    static const Terms supported = {"type",
                                    "properties",
                                    "additionalProperties",
                                    "required",
                                    "items",
                                    "minItems",
                                    "maxItems",
                                    "minimum",
                                    "maximum",
                                    "exclusiveMinimum",
                                    "exclusiveMaximum",
                                    "minLength",
                                    "maxLength",
                                    "minProperties",
                                    "maxProperties",
                                    "enum",
                                    "const",
                                    "title",
                                    "description",
                                    "$schema",
                                    "$comment",
                                    "default",
                                    "examples",
                                    "x-mcp-header",
                                    "deprecated",
                                    "readOnly",
                                    "writeOnly"};
    for (auto it = schema.begin(); it != schema.end(); ++it)
        if (!supported.count(it.key()) &&
            !(alternatives && (it.key() == "oneOf" || it.key() == "anyOf")))
            partial = true;
    if (schema.contains("type")) {
        const auto &type = schema.at("type");
        constexpr auto wrong_type = "An argument has the wrong type";
        if (type.is_array()) {
            bool matched = false;
            for (const auto &name : type)
                if (matches_type(value, name.get<S>())) matched = true;
            require(matched, wrong_type);
        } else
            require(matches_type(value, type.get<S>()), wrong_type);
    }
    if (schema.contains("const"))
        require(value == schema.at("const"), "An argument differs from its required constant");
    if (schema.contains("enum")) {
        const auto &entries = list(schema, "enum", 4096);
        require(std::find(entries.begin(), entries.end(), value) != entries.end(),
                "An argument is outside the allowed enum");
    }
    auto length_check = [&](size_t n, const char *min_key, const char *max_key) {
        if (schema.contains(min_key) &&
            (!schema.at(min_key).is_number_integer() || schema.at(min_key) < 0))
            reject("schema", "Invalid size bound");
        if (schema.contains(max_key) &&
            (!schema.at(max_key).is_number_integer() || schema.at(max_key) < 0))
            reject("schema", "Invalid size bound");
        if (schema.contains(min_key)) require(schema.at(min_key) <= n, "Below a minimum size");
        if (schema.contains(max_key)) require(schema.at(max_key) >= n, "Above a maximum size");
    };
    if (value.is_object()) {
        length_check(value.size(), "minProperties", "maxProperties");
        for (const auto &key : list(schema, "required", 4096))
            require(value.contains(key.get<S>()), "A required argument is missing");
        const auto props = schema.find("properties");
        if (props != schema.end() && !props->is_object()) reject("schema", "Invalid property schema");
        for (auto it = value.begin(); it != value.end(); ++it) {
            if (props != schema.end() && props->contains(it.key())) child(*it, props->at(it.key()));
            // A pattern may own this key. Its applicability remains unknown.
            else if (schema.contains("additionalProperties") &&
                     !(alternatives && schema.contains("patternProperties")))
                child(*it, schema.at("additionalProperties"), "An extra argument is not allowed");
        }
    }
    if (value.is_array()) {
        length_check(value.size(), "minItems", "maxItems");
        if (schema.contains("items")) {
            // Leave the prefix partial. Only its tail is governed by items.
            const size_t first = alternatives ? list(schema, "prefixItems", 4096).size() : 0;
            for (size_t i = first; i < value.size(); ++i)
                child(value[i], schema.at("items"));
        }
    }
    if (value.is_string()) {
        size_t n = 0;
        for (unsigned char c : value.get_ref<const S &>())
            if ((c & 0xc0) != 0x80) ++n;
        length_check(n, "minLength", "maxLength");
    }
    if (value.is_number()) {
        for (auto name : {"minimum", "maximum", "exclusiveMinimum", "exclusiveMaximum"})
            if (schema.contains(name) && !schema.at(name).is_number())
                reject("schema", "Invalid numeric bound");
        constexpr auto out_of_range = "A number is outside its allowed range";
        if (schema.contains("minimum")) require(value >= schema.at("minimum"), out_of_range);
        if (schema.contains("maximum")) require(value <= schema.at("maximum"), out_of_range);
        if (schema.contains("exclusiveMinimum"))
            require(value > schema.at("exclusiveMinimum"), out_of_range);
        if (schema.contains("exclusiveMaximum"))
            require(value < schema.at("exclusiveMaximum"), out_of_range);
    }
    if (alternatives) {
        for (bool exclusive : {false, true}) {
            const auto key = exclusive ? "oneOf" : "anyOf";
            if (!schema.contains(key)) continue;
            const auto &choices = list(schema, key, 4096);
            if (choices.empty()) reject("schema", "Expected nonempty alternatives");
            size_t definite = 0;
            bool possible = false;
            // All choices share the visit budget. A later schema error must still surface.
            for (const auto &choice : choices) {
                const auto result = check(value, choice, true, visits);
                definite += result.match == Match::yes;
                possible |= result.match == Match::partial;
            }
            require(definite || possible,
                    exclusive ? "No oneOf alternative matched. Match exactly one"
                              : "No anyOf alternative matched. Match at least one");
            if (exclusive)
                require(definite <= 1, "Multiple oneOf alternatives matched. Match exactly one");
            partial |= possible && (exclusive || !definite);
        }
    }
    if (failure) return {Match::no, failure};
    return {partial ? Match::partial : Match::yes};
}

J arguments(const J &raw) {
    if (raw.is_object()) return raw;
    if (raw.is_string()) {
        const auto &s = raw.get_ref<const S &>();
        auto object = parse(s.data(), s.size());
        if (object.is_object()) return object;
    }
    reject("arguments", "Expected an arguments object");
}

J validate(const J &j) {
    auto name = field(j, "name");
    const J *match = nullptr;
    for (const auto &t : list(j, "tools", 4096))
        if (field(t, "name") == name && t.value("enabled", true)) {
            if (match) reject("collision", "Ambiguous tool name");
            match = &t;
        }
    if (!match || name.empty()) reject("unavailable", "Tool is absent from the working set");
    if (!match->contains("inputSchema") || !valid_schema(match->at("inputSchema")))
        reject("schema", "Missing or unsupported input schema");
    const auto &schema = match->at("inputSchema");
    auto args = arguments(j.at("arguments"));
    size_t visits = 0;
    const auto result = check(args, schema, j.value("validate_alternatives", false), visits);
    if (result.match == Match::no) reject("arguments", result.reason ? result.reason : argument_error);
    (void)headers_for(schema, &args);
    return {{"name", name}, {"arguments", std::move(args)}, {"partial", result.match == Match::partial}};
}

S safe_name(const S &s) {
    S name;
    for (unsigned char c : s) {
        if ((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-' ||
            c == '_')
            name += char(c);
        else if (name.empty() || name.back() != '_')
            name += '_';
        if (name.size() >= 64) break;
    }
    if (name.empty() || name == "_") name = "tool";
    return name;
}

S unique_name(const S &base, Terms &used, std::map<S, size_t> &next) {
    if (used.insert(base).second) return base;
    auto &count = next[base];
    for (;;) {
        const S suffix = "_" + std::to_string(++count + 1);
        S candidate = base.substr(0, 64 - suffix.size()) + suffix;
        if (used.insert(candidate).second) return candidate;
    }
}

// A stable, bounded read set gives a model useful options even when a short
// natural-language question has no lexical overlap with the tool names.
// A hint never enables a service, authorizes a call or starts discovery.
struct ToolHints {
    // "The web" can be the object of a refusal, or modify an unrelated
    // object (web app, web editor, webcam). Match only the former. Earlier
    // offline and search rules are checked independently and cannot be relaxed.
    static bool excludes_web(const vey_tools_detail::TurnControls::CueWindow &window) {
        using Controls = vey_tools_detail::TurnControls;
        using Text = Controls::Text;
        if (!window.has({"web", "网页", "網頁", "ウェブ"})) return false;
        const Text text = window.text;
        if (Controls::any(text, {"不要浏览网页", "别浏览网页", "不要访问网页", "别访问网页",
                                 "不要用网页搜索", "不要使用网页搜索", "不要瀏覽網頁", "別瀏覽網頁",
                                 "ウェブを使わず", "ウェブを使わないで", "ウェブ検索はしないで",
                                 "webを使わず", "webを使わないで", "web検索はしないで"})) return true;
        const auto ends = [](Text tail) {
            return tail.empty() || Text(".,;:!?)]}").find(tail.front()) != Text::npos ||
                Controls::starts(tail, {"。", "，", "！", "？", "、", "；", "：", "—", "…",
                                        " for ", " on ", " to ", " when ", " while ", " or ", " and ",
                                        " in ", " this ", " please", " today", " here", " again"});
        };
        for (Text cue : {"do not use the web", "don't use the web", "do not access the web", "don't access the web",
                         "do not use web", "don't use web", "without using the web", "without the web",
                         "without using web", "without web", "no web browsing"}) {
            for (size_t at = 0; (at = text.find(cue, at)) != Text::npos; at += cue.size()) {
                if (at && Text("abcdefghijklmnopqrstuvwxyz0123456789_").find(text[at-1]) != Text::npos) continue;
                auto tail = text.substr(at + cue.size());
                if (tail == " " || ends(tail)) return true;
                for (Text action : {" search", " browsing", " access"})
                    if (tail.substr(0, action.size()) == action && ends(tail.substr(action.size()))) return true;
            }
        }
        return false;
    }

    enum class Network { unchanged, no_web, offline };
    // A follow-up can decline another lookup without changing the next
    // turn's menu. Match a denial immediately before 再, but not a choice
    // such as 要不要再联网 or a reference to a button.
    static Network followup(const vey_tools_detail::TurnControls::CueWindow &window) {
        using Controls = vey_tools_detail::TurnControls;
        using Text = Controls::Text;
        const auto text = window.text;
        for (Text action : {"再联网", "再上网", "再搜索", "再搜了", "再查网页"}) {
            if (!window.contains(action)) continue;
            for (size_t at = 0; (at = text.find(action, at)) != Text::npos; at += action.size()) {
                const auto before = text.substr(0, at), tail = text.substr(at + action.size());
                if (Controls::ends(before, {"要不要", "用不用", "需不需要"}) ||
                    Controls::starts(tail, {"按钮", "开关", "选项", "标签", "功能", "吗", "了吗", "么", "了么"}))
                    continue;
                for (Text denial : {"别", "不要", "不用", "请勿", "不必", "无需", "不需要", "不许"}) {
                    if (!Controls::ends(before, {denial})) continue;
                    if (Controls::ends(before.substr(0, at - denial.size()), {"是否", "是不是", "如果", "假如", "关于"}))
                        break;
                    return action == "再联网" || action == "再上网" ? Network::offline : Network::no_web;
                }
            }
        }
        return Network::unchanged;
    }

    static Network network_scope(const vey_tools_detail::TurnControls::CueWindow &window) {
        using Controls = vey_tools_detail::TurnControls;
        using Text = Controls::Text;
        const auto text = window.text;
        const auto instruction = [&](Controls::Words cues) {
            for (Text cue : cues) {
                if (!window.contains(cue)) continue;
                for (size_t at = 0; (at = text.find(cue, at)) != Text::npos; at += cue.size())
                    if (!Controls::starts(text.substr(at + cue.size()),
                                          {" button", " option", " label", " toggle", "ボタン", "ですか", "のですか"}))
                        return true;
            }
            return false;
        };
        if (window.has({"stay offline", "offline only", "without going online", "do not go online",
                        "no external calls", "no network requests", "keep this offline",
                        "不要联网", "请勿联网", "别联网", "禁止联网", "不联网回答", "仅限离线", "只在本机",
                        "不准联网", "仅限本地", "不要访问外部", "不要访问互联网", "不要访问网络",
                        "不用联网", "无需联网", "不必联网", "不要上网", "别上网", "不用上网", "不许联网",
                        "don't go online", "don’t go online", "do not use network services",
                        "ネットを使わず", "インターネットを使わず", "ネットに繋がず",
                        "完全离线", "仅用本地", "只用本地", "不访问网络", "不要使用网络", "只用我提供的",
                        "do not use the internet", "no external tools", "オフラインで", "ネットに接続せず", "通信しないで"}) ||
            instruction({"don't go back online", "do not go back online", "no need to go back online",
                         "no need to go online again", "ネットを使わないで", "ネットは使わないで",
                         "ネットに接続しないで", "ネットには接続しないで", "ネットにつながないで"}))
            return Network::offline;
        const auto repeat = followup(window);
        if (repeat != Network::unchanged) return repeat;
        if (window.has({"do not search", "do not browse", "don't search", "don't browse",
                        "without searching", "without browsing", "no web search",
                        "不必搜索", "别搜索", "不要搜索",
                        "不要查网页", "不需要搜索", "禁止搜索", "不许搜索", "别查网页",
                        "don’t browse", "don’t search", "no online search", "ウェブ検索しない",
                        "不用搜索", "不要检索网页", "検索しないで", "検索せず", "ネット検索不要"}) ||
            instruction({"no need to search again", "no need to search the web again", "no need to browse again",
                         "no more web searches", "no further web searches", "もう検索は不要", "もうネット検索は不要",
                         "もう検索をしないで", "もう検索しなくていい"}) || excludes_web(window))
            return Network::no_web;
        return Network::unchanged;
    }

    bool inventory = false, no_tools = false, offline = false, no_web = false;
    bool no_memory = false, no_record = false, current_only = false;
    ToolHints() = default;
    explicit ToolHints(const S &raw, std::string_view surrounding = {}) {
        const auto q = vey_tools_detail::TurnControls::directives(raw);
        using Controls = vey_tools_detail::TurnControls;
        const Controls::CueWindow window(q);
        auto has = [&](Controls::Words words) { return window.has(words); };
        inventory = has({"what tools", "which tools", "list your tools", "tools do you", "your capabilities",
                         "what can you do", "what can you help me with", "what can i ask you to do",
                         "can you browse", "can you search", "your available tools",
                         "哪些工具", "什么工具", "有工具", "可用工具", "能做什么", "能做些什么", "能帮我做什么", "能帮我做些什么", "能干什么",
                         "能用什么", "你能做哪些", "你会些什么", "能联网",
                         "可以联网", "有什么能力", "哪些能力", "能搜", "使えるツール", "使えますか", "何ができ",
                         "どんなツール", "利用できるツール", "何を頼め", "どんなことができ", "検索でき"});
        no_tools = has({"without using tools", "without tools", "no tool calls", "do not call tools",
                        "do not use tools", "don't use tools", "don't call tools", "no tools please",
                        "do not use any tools", "don't use any tools", "do not call any tools", "no tools,",
                        "do not invoke tools", "without any tools", "don’t use tools", "don’t call tools",
                        "别调用任何工具", "不要用任何工具", "不使用工具", "不要用工具",
                        "不要使用工具", "不用工具", "禁止调用工具", "不调用任何工具", "不要调用工具",
                        "不要调用任何工具", "别用工具", "别调用工具", "ツールを使わず", "ツールは使わない",
                        "ツールを使用しない", "ツールを使わない"});
        const Controls controls(window);
        // A previous instruction may add exclusions. It can never remove
        // a restriction detected in the user's latest message.
        current_only = controls.current_only;
        no_memory = no_tools || controls.no_memory;
        no_record = no_tools || controls.no_record;
        if (no_tools || current_only) {
            offline = no_web = true;
            return;
        }
        auto network = network_scope(window);
        if (network != Network::unchanged) {
            // A span can begin in a quoted label or split a yes/no question.
            // Recheck positive matches with the bounded overlap on both sides.
            const auto extra = surrounding.empty() ? S{} : Controls::directives(lower(S(surrounding)));
            const auto &context = surrounding.empty() ? q : extra;
            const auto masked = Controls::attributed(context, true);
            if (!masked.empty() || !surrounding.empty())
                network = network_scope(Controls::CueWindow(masked.empty() ? context : masked));
        }
        offline = network == Network::offline;
        no_web = network != Network::unchanged;
    }
    bool permitted(const S &source, const S &name) const {
        if (no_tools) return false;
        if (current_only)
            return source.empty() && (name == "calculate" || name == "local_time"
                || name == "time_now" || name == "current_time");
        if (no_memory && (name == "memory_search" || (!source.empty() &&
            vey_tools_detail::TurnControls::any(lower(name), {"memory", "memories", "recall", "saved_notes"}))))
            return false;
        if (no_record && !source.empty() && vey_tools_detail::TurnControls::any(
                lower(name), {"memory_write", "write_memory", "save_memory", "save_note", "store_memory",
                              "append_note", "create_note", "update_memory", "remember_fact"}))
            return false;
        if (offline)
            return source.empty() && (name == "calculate" || name == "local_time" || name == "time_now" || name == "current_time" ||
                name == "calendar_list" || name == "document_find" || name == "memory_search");
        return !no_web || (name != "web_search" && name != "page_read");
    }
    static bool core(const S &name) {
        return name == "calculate" || name == "local_time" || name == "time_now" || name == "current_time" ||
               name == "web_search" || name == "page_read";
    }
};

J select_tools(const J &j) {
    const auto entry = j.find("query");
    if (entry != j.end() && !entry->is_string()) reject("type", "Expected a string field");
    const auto query = entry == j.end() ? S{} : lower(clip(entry->get_ref<const S &>(), 4096));
    const bool configured = j.value("configured", false);
    const auto q = configured ? Terms{} : terms(query);
    const auto &tools = list(j, "tools", 4096);
    const size_t limit = bounded(j, "limit", configured ? 128 : 8, 0, 256);
    // Match the original pair. Normalized names may collide and never
    // convey the identity or authority of the underlying method.
    std::set<std::pair<S,S>> disabled;
    if (configured) {
        for (const auto &entry : list(j, "disabled_tools", 4096)) {
            if (!entry.is_object()) reject("disabled_tools", "Expected a tool identity");
            const auto source = field(entry, "source");
            const auto name = field(entry, "name");
            if (name.empty() || name.size() > 512 || source.size() > 256)
                reject("disabled_tools", "Invalid tool identity");
            disabled.emplace(source,name);
        }
    }
    const auto fill = j.value("fill", false);
    std::optional<vey_tools_detail::BuiltinIntents> intent;
    const bool dynamic = configured || j.value("dynamic", false);
    ToolHints hints;
    using Controls = vey_tools_detail::TurnControls;
    S earlier;
    if (dynamic && j.contains("prior_user")) {
        const auto &prior = j.at("prior_user");
        if (!prior.is_string() || prior.get_ref<const S &>().size() > 4096)
            reject("prior_user", "Expected a bounded user instruction");
        earlier = Controls::directives(lower(prior.get_ref<const S &>()));
        auto unquoted = Controls::attributed(earlier);
        if (!unquoted.empty()) earlier = std::move(unquoted);
    }
    if (dynamic) {
        // Rank the short prefix. Check opt-outs once across the entire typed
        // request in bounded, overlapping spans. Never concatenate unrelated
        // head and tail fragments into a directive. Match UTF-8 bytes exactly.
        const auto &raw = j.contains("query") ? j.at("query").get_ref<const S &>() : query;
        constexpr size_t step = 16384, overlap = 128;
        if (raw.size() <= query.size()) hints = ToolHints(query);
        else for (size_t start = 0; start < raw.size(); start += step) {
            const size_t before = std::min(overlap, start);
            const auto context = std::string_view(raw).substr(start - before, before + step + 2 * overlap);
            const ToolHints next(lower(raw.substr(start, step + overlap)), context);
            hints.inventory |= next.inventory;
            hints.no_tools |= next.no_tools;
            hints.offline |= next.offline;
            hints.no_web |= next.no_web;
            hints.no_memory |= next.no_memory;
            hints.no_record |= next.no_record;
            hints.current_only |= next.current_only;
            if (hints.no_tools && hints.current_only) break;
        }
    }
    if (!earlier.empty() && Controls::follows(earlier, query)) {
        const Controls scope(earlier);
        hints.no_memory |= scope.no_memory;
        hints.no_record |= scope.no_record || scope.no_memory;
    }
    if (!configured && (dynamic || j.value("builtin_intents", false))) intent.emplace(query);
    struct Entry {
        size_t index;
        S name;
        int score;
        bool pinned;
        bool reserved;
    };
    J skipped = J::array(), chosen = J::array(), bindings = J::object();
    std::vector<Entry> entries;
    std::set<std::pair<S, S>> seen;
    Terms used;
    std::map<S, size_t> next;
    size_t eligible = 0;
    for (size_t i = 0; i < tools.size(); ++i) {
        const auto &t = tools[i];
        try {
            if (!t.is_object()) reject("definition", "Expected a tool definition");
            if (!t.value("enabled", true)) continue;
            const S source = field(t, "source"), name = field(t, "name");
            if (configured && (disabled.count({source,name}) || !hints.permitted(source,name))) continue;
            const auto desc = field(t, "description");
            if (name.empty() || name.size() > 512 || source.size() > 256 ||
                !t.contains("inputSchema") || !valid_schema(t.at("inputSchema")))
                reject("definition", "Invalid tool definition");
            (void)headers_for(t.at("inputSchema"));
            if (configured) {
                // The host has already chosen a set. The current wording can
                // narrow it, but never add, rank, defer or promote a function.
                if (!seen.emplace(source,name).second) reject("duplicate", "Duplicate tool definition");
                const auto key = unique_name(safe_name(source.empty() ? name : source + "__" + name), used, next);
                entries.push_back({i,key,0,false,false});
                ++eligible;
                continue;
            }
            const bool pinned = t.value("pinned", false);
            const auto words = terms(lower(name));
            const auto description = terms(lower(clip(desc, 2048)));
            int score = query.find(lower(name)) == S::npos ? 0 : 20;
            for (auto &word : words)
                if (q.count(word)) score += 5;
            for (auto &word : description)
                if (q.count(word)) ++score;
            for (auto &keyword : list(t, "keywords", 64)) {
                const S k = lower(clip(keyword.get<S>(), 256));
                if (k.empty()) continue;
                if (q.count(k) || (k.size() >= 3 && query.find(k) != S::npos)) score += 6;
            }
            if (dynamic && !hints.permitted(source, name)) continue;
            if (intent && source.empty()) score = intent->score(name, score);
            const bool builtin = source.empty();
            const bool reader = ToolHints::core(name) || name == "memory_search" || name == "document_find";
            bool reserved = false;
            if (dynamic && builtin) {
                if (reader) score = std::max(score, 8);
                if (hints.inventory) score = std::max(score, 1);
                // A large remote list cannot displace the small trusted read set
                // by repeating input keywords. Preserve an explicit local request.
                reserved = reader || hints.inventory || pinned || score >= 64;
            }
            if (!seen.emplace(source, name).second) reject("duplicate", "Duplicate tool definition");
            const auto key =
                unique_name(safe_name(source.empty() ? name : source + "__" + name), used, next);
            ++eligible;
            if (query.empty() || fill || pinned || score > 0)
                entries.push_back({i, key, score, pinned, reserved});
        } catch (const Error &e) {
            skipped.push_back({{"index", i}, {"code", e.code}});
        } catch (const J::exception &) {
            skipped.push_back({{"index", i}, {"code", "definition"}});
        }
    }
    if (configured && eligible > limit)
        reject("configured_limit", "The configured tool set exceeds the provider limit");
    if (!configured) {
        std::stable_sort(entries.begin(), entries.end(), [](const Entry &a, const Entry &b) {
            if (a.reserved != b.reserved) return a.reserved;
            if (a.pinned != b.pinned) return a.pinned;
            return a.score > b.score;
        });
    }
    if (dynamic) {
        // The legacy path ranks for admission. Both paths serialize deterministically.
        // Tool activations, disabled entries and permission scopes still take precedence.
        if (entries.size() > limit) entries.resize(limit);
        std::sort(entries.begin(), entries.end(), [](const Entry &a, const Entry &b) {
            const bool ac = ToolHints::core(a.name), bc = ToolHints::core(b.name);
            if (ac != bc) return ac;
            return a.name < b.name;
        });
    }
    for (const auto &e : entries) {
        if (chosen.size() >= limit) break;
        auto &item = tools[e.index];
        const auto name = field(item, "name");
        auto description = field(item, "description");
        if (description.empty()) description = name;
        // Describe only the grammar implemented by the built-in expression
        // evaluator. Hosts with their own numeric schema retain their contract.
        if (dynamic && field(item, "source").empty() && name == "calculate" &&
            description == "Evaluate a numeric expression and return its value.")
            description = "Arithmetic with + - * / ^, parentheses, abs, sqrt, ceil, floor, round, min, max, pi and e. "
                          "Postfix % divides by 100. Use ceil for whole packages. No remainder, dates or code.";
        if (dynamic && field(item, "source").empty() && name == "memory_search" &&
            description == "Retrieve relevant saved notes from the permitted workspace.")
            description = "Look up permitted personal notes. Search one short, distinctive name or topic at a time. "
                          "If a necessary fact or a later correction is missing, try a different relevant term. "
                          "Check who and when each match concerns. A partial match cannot establish the rest.";
        chosen.push_back({{"name", e.name},
                          {"description", clip(description, 1024)},
                          {"inputSchema", item.at("inputSchema")}});
        bindings[e.name] = {{"source", field(item, "source")}, {"name", name}, {"index", e.index}};
    }
    const auto deferred = eligible - chosen.size();
    J result = {{"tools", std::move(chosen)},
                {"bindings", std::move(bindings)},
                {"skipped", std::move(skipped)},
                {"deferred", deferred}};
    if (dynamic) result["hints"] = {{"inventory", hints.inventory}, {"no_tools", hints.no_tools},
                                   {"offline", hints.offline}, {"no_web", hints.no_web},
                                   {"no_memory", hints.no_memory}, {"no_record", hints.no_record},
                                   {"current_only", hints.current_only}};
    return result;
}

J catalog() {
    J tools = J::array();
    auto add = [&](const char *name, const char *summary, std::initializer_list<const char *> params,
                   std::initializer_list<const char *> keys) {
        J properties = J::object(), required = J::array(), keywords = J::array();
        for (auto *key : params) {
            properties[key] = {{"type", "string"}, {"minLength", 1}, {"maxLength", 8192}};
            required.push_back(key);
        }
        for (auto *key : keys)
            keywords.push_back(key);
        tools.push_back({{"name", name},
                         {"description", summary},
                         {"keywords", keywords},
                         {"inputSchema",
                          {{"type", "object"},
                           {"properties", properties},
                           {"required", required},
                           {"additionalProperties", false}}}});
    };
    add("web_search", "Search the web for current sources and return titles, URLs and snippets.",
        {"query"},
        {"search", "online", "web", "latest", "news", "搜索", "联网", "最新", "新闻", "検索",
         "ニュース"});
    add("page_read", "Read the main text of a public HTTPS page. Supply the exact URL.", {"url"},
        {"website", "page", "https", "read", "页面", "网页", "链接", "リンク", "ページ"});
    add("calendar_list",
        "List calendar events in a time interval. Supply ISO 8601 start and end timestamps.",
        {"start", "end"},
        {"calendar", "schedule", "events", "日历", "日程", "安排", "予定", "カレンダー"});
    add("memory_search", "Retrieve relevant saved notes from the permitted workspace.", {"query"},
        {"memory", "remember", "previous", "之前", "记忆", "记得", "以前", "記憶"});
    add("document_find", "Find matching passages in documents shared with this conversation.",
        {"query"}, {"file", "attachment", "document", "pdf", "文件", "附件", "文档", "資料", "文書"});
    add("calculate", "Evaluate a numeric expression and return its value.", {"expression"},
        {"calculate", "math", "计算", "算一下", "計算"});
    add("image_generate", "Generate an image from a description when explicitly requested.", {"prompt"},
        {"image", "draw", "picture", "绘图", "画图", "生成图片", "画像", "描いて"});
    add("video_generate", "Generate a video from a description when explicitly requested.", {"prompt"},
        {"video", "movie", "视频", "動画"});
    add("speech_synthesize", "Convert supplied text to speech.", {"text"},
        {"speech", "tts", "read aloud", "朗读", "语音", "読み上げ", "音声"});
    return {{"tools", tools}};
}

// Numeric expressions are parsed directly. No subprocesses or script runtime.
class Calculator {
    const S &source;
    size_t cursor = 0;
    static double finite(double x) {
        if (!std::isfinite(x)) reject("domain", "Result is outside the numeric domain");
        return x;
    }
    void spaces() {
        while (cursor < source.size() && (source[cursor] == ' ' || source[cursor] == '\t' ||
                                          source[cursor] == '\n' || source[cursor] == '\r'))
            ++cursor;
    }
    bool eat(char c) {
        spaces();
        if (cursor >= source.size() || source[cursor] != c) return false;
        ++cursor;
        return true;
    }
    void limit(int depth) {
        if (depth > 48) reject("complexity", "Expression is nested too deeply");
    }
    double number() {
        spaces();
        size_t start = cursor, digits = 0;
        auto consume = [&] {
            while (cursor < source.size() && source[cursor] >= '0' && source[cursor] <= '9') {
                ++cursor;
                ++digits;
            }
        };
        consume();
        if (cursor < source.size() && source[cursor] == '.') {
            ++cursor;
            consume();
        }
        if (!digits) reject("expression", "Expected a number");
        if (cursor < source.size() && (source[cursor] == 'e' || source[cursor] == 'E')) {
            ++cursor;
            if (cursor < source.size() && (source[cursor] == '-' || source[cursor] == '+')) ++cursor;
            const auto before = cursor;
            consume();
            if (cursor == before) reject("expression", "Incomplete exponent");
        }
        std::istringstream input(source.substr(start, cursor - start));
        input.imbue(std::locale::classic());
        double x;
        if (!(input >> x)) reject("number", "Invalid numeric value");
        return finite(x);
    }
    double primary(int depth) {
        limit(depth);
        if (eat('(')) {
            auto x = sum(depth + 1);
            if (!eat(')')) reject("expression", "Missing closing parenthesis");
            return x;
        }
        spaces();
        auto start = cursor;
        while (cursor < source.size() && source[cursor] >= 'a' && source[cursor] <= 'z')
            ++cursor;
        if (cursor == start) return number();
        auto name = source.substr(start, cursor - start);
        if (name == "pi") return 3.14159265358979323846;
        if (name == "e") return 2.71828182845904523536;
        const bool reduction = name == "min" || name == "max";
        if ((!reduction && name != "sqrt" && name != "abs" && name != "ceil" &&
             name != "floor" && name != "round") || !eat('('))
            reject("expression", "Unknown function");
        auto x = sum(depth + 1);
        if (reduction) {
            unsigned count = 1;
            while (eat(',')) {
                if (++count > 16) reject("complexity", "Too many function arguments");
                auto y = sum(depth + 1);
                x = name == "min" ? std::min(x, y) : std::max(x, y);
            }
            if (count < 2) reject("expression", "Expected at least two arguments");
        }
        if (!eat(')')) reject("expression", "Missing closing parenthesis");
        if (reduction) return x;
        if (name == "ceil") return std::ceil(x);
        if (name == "floor") return std::floor(x);
        if (name == "round") return std::round(x);
        if (name == "sqrt") return finite(std::sqrt(x));
        return std::fabs(x);
    }
    double power(int depth) {
        limit(depth);
        if (eat('+')) return power(depth + 1);
        if (eat('-')) return -power(depth + 1);
        double x = primary(depth);
        if (eat('%')) x /= 100;
        if (eat('^')) return finite(std::pow(x, power(depth + 1)));
        return x;
    }
    double product(int depth) {
        double x = power(depth);
        for (;;) {
            if (eat('*'))
                x = finite(x * power(depth));
            else if (eat('/')) {
                const auto y = power(depth);
                if (y == 0) reject("division_by_zero", "Division by zero");
                x = finite(x / y);
            } else
                return x;
        }
    }
    double sum(int depth) {
        double x = product(depth);
        for (;;) {
            if (eat('+'))
                x = finite(x + product(depth));
            else if (eat('-'))
                x = finite(x - product(depth));
            else
                return x;
        }
    }

  public:
    static constexpr size_t maximum_bytes = 8192;
    explicit Calculator(const S &expression) : source(expression) {}
    J evaluate() {
        if (source.size() > maximum_bytes) reject("expression", "Expression too long");
        double x = sum(0);
        spaces();
        if (cursor != source.size()) reject("expression", "Unexpected expression token");
        if (x == 0) x = 0;
        std::ostringstream out;
        out.imbue(std::locale::classic());
        out.precision(15);
        out << x;
        return {{"value", x}, {"text", out.str()}};
    }
};

S entity(const S &name) {
    static const std::map<S, S> basic = {{"amp", "&"},    {"lt", "<"},   {"gt", ">"},    {"quot", "\""},
                                         {"apos", "'"},   {"nbsp", " "}, {"ndash", "–"}, {"mdash", "—"},
                                         {"hellip", "…"}, {"copy", "©"}};
    auto found = basic.find(name);
    if (found != basic.end()) return found->second;
    if (name.size() < 2 || name.front() != '#') return {};
    bool hex = name[1] == 'x' || name[1] == 'X';
    uint32_t code = 0;
    for (size_t i = hex ? 2 : 1; i < name.size(); ++i) {
        const auto c = name[i];
        if (c >= '0' && c <= '9')
            code = code * (hex ? 16 : 10) + (c - '0');
        else if (hex && c >= 'a' && c <= 'f')
            code = code * 16 + (c - 'a' + 10);
        else if (hex && c >= 'A' && c <= 'F')
            code = code * 16 + (c - 'A' + 10);
        else
            return {};
        if (code > 0x10ffff) return {};
    }
    if (code < 32 || (code >= 0xd800 && code <= 0xdfff)) return {};
    if (code < 128) return S(1, char(code));
    S out;
    if (code < 2048)
        out += char(0xc0 | (code >> 6));
    else {
        if (code < 65536)
            out += char(0xe0 | (code >> 12));
        else {
            out += char(0xf0 | (code >> 18));
            out += char(0x80 | ((code >> 12) & 63));
        }
        out += char(0x80 | ((code >> 6) & 63));
    }
    out += char(0x80 | (code & 63));
    return out;
}

bool html_space(char c) {
    return c == ' ' || c == '\t' || c == '\n' || c == '\f' || c == '\r';
}

struct TagEnd {
    size_t next = S::npos;
    bool self_closing = false;
};

// A quote starts a quoted value only after an equals sign. A stray
// duplicate quote, or an apostrophe in a bare value, cannot consume later
// tags. A real quoted value may contain either angle bracket.
TagEnd tag_end(const S &html, size_t start) {
    enum class State { before_name, name, after_name, before_value, bare };
    State state = State::before_name;
    bool slash = false;
    for (size_t p = start; p < html.size(); ++p) {
        const char c = html[p];
        if (c == '>') return {p + 1, slash};
        slash = false;
        if (html_space(c)) {
            if (state == State::name) state = State::after_name;
            if (state == State::bare) state = State::before_name;
        } else if (state == State::before_value) {
            if (c == '"' || c == '\'') {
                p = html.find(c, p + 1);
                if (p == S::npos) return {};
                state = State::before_name;
            } else {
                state = State::bare;
            }
        } else if (state != State::bare) {
            if (c == '/') {
                slash = true;
                state = State::before_name;
            } else if (c == '=' && state != State::before_name) {
                state = State::before_value;
            } else {
                state = State::name;
            }
        }
    }
    return {};
}

// Compare only possible end tags. Treating a comparison operator or a
// fragment in a script or stylesheet as markup can hide the rest of a page.
size_t raw_end(const S &html, size_t start, const S &name) {
    for (size_t p = start; (p = html.find("</", p)) != S::npos; p += 2) {
        const size_t end = p + 2 + name.size();
        if (end >= html.size()) break;
        if ((html[end] == '>' || html[end] == '/' || html_space(html[end])) &&
            lower(html.substr(p + 2, name.size())) == name)
            return tag_end(html, end).next;
    }
    return S::npos;
}

// Extract bounded plain text without running scripts or building a DOM.
J readable(const S &html, size_t limit) {
    S out, skip;
    size_t depth = 0;
    bool spacing = false, line = false;
    size_t i = 0;
    while (i < html.size() && out.size() <= limit) {
        if (html.compare(i, 4, "<!--") == 0) {
            auto end = html.find("-->", i + 4);
            if (end == S::npos) break;
            i = end + 3;
            continue;
        }
        if (html[i] == '<' && i + 1 < html.size()) {
            size_t p = i + 1;
            bool closing = html[p] == '/';
            if (closing) ++p;
            auto start = p;
            while (p < html.size() &&
                   ((html[p] >= 'a' && html[p] <= 'z') || (html[p] >= 'A' && html[p] <= 'Z') ||
                    (html[p] >= '0' && html[p] <= '9') || html[p] == '-' || html[p] == ':' ||
                    html[p] == '!'))
                ++p;
            if (p > start) {
                S name = lower(html.substr(start, std::min<size_t>(80, p - start)));
                const auto end = tag_end(html, p);
                if (end.next == S::npos) break;
                if (!closing && (name == "script" || name == "style")) {
                    const auto after = raw_end(html, end.next, name);
                    if (after == S::npos) break;
                    i = after;
                    continue;
                }
                i = end.next;
                if (!closing && name == "svg" && end.self_closing) continue;
                if (!skip.empty()) {
                    if (name == skip) {
                        if (!closing) ++depth;
                        else if (--depth == 0) skip.clear();
                    }
                    continue;
                }
                if (!closing && one_of(name, {"head", "noscript", "template", "svg", "nav", "footer"})) {
                    skip = name;
                    depth = 1;
                }
                if (one_of(name,
                           {"address", "article", "aside",   "blockquote", "br", "div", "h1",   "h2",
                            "h3",      "h4",      "h5",      "h6",         "hr", "li",  "main", "ol",
                            "p",       "pre",     "section", "table",      "tr", "ul"}))
                    line = true;
                if (name == "td" || name == "th") spacing = true;
                continue;
            }
        }
        if (!skip.empty()) {
            ++i;
            continue;
        }
        if (static_cast<unsigned char>(html[i]) <= 32) {
            spacing = true;
            ++i;
            continue;
        }
        if (!out.empty() && (spacing || line)) out += line ? '\n' : ' ';
        spacing = line = false;
        if (html[i] == '&') {
            size_t p = i + 1;
            while (p < html.size() && p - i <= 16 && html[p] != ';' && html[p] != '<' && html[p] != ' ')
                ++p;
            if (p < html.size() && html[p] == ';') {
                auto decoded = entity(html.substr(i + 1, p - i - 1));
                if (!decoded.empty()) {
                    out += decoded;
                    i = p + 1;
                    continue;
                }
            }
        }
        // Copy complete UTF-8 scalars before applying a byte limit.
        out += html[i++];
        while (i < html.size() && (static_cast<unsigned char>(html[i]) & 0xc0) == 0x80)
            out += html[i++];
    }
    return {{"text", clip(out, limit)}, {"truncated", out.size() > limit || i < html.size() || !skip.empty()}};
}

// Only source offsets and the bounded query vocabulary survive the scan.
// A result is always a contiguous range of the original UTF-8 document.
struct Passage {
    size_t begin, end;
    size_t size() const { return end - begin; }
};

std::vector<Passage> literal_matches(const S &text, const S &query, size_t count, size_t width) {
    // A bounded prefix table keeps even a repeated heading linear. No
    // normalized copy of the whole document is needed.
    std::vector<size_t> prefix(query.size());
    for (size_t i = 1, j = 0; i < query.size(); ++i) {
        while (j && query[j] != query[i]) j = prefix[j - 1];
        if (query[j] == query[i]) ++j;
        prefix[i] = j;
    }
    auto identifier = [](char c) {
        return (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_';
    };
    std::vector<Passage> whole, embedded;
    for (size_t i = 0, j = 0; i < text.size(); ++i) {
        const char c = text[i] >= 'A' && text[i] <= 'Z' ? char(text[i] + 32) : text[i];
        while (j && query[j] != c) j = prefix[j - 1];
        if (query[j] == c) ++j;
        if (j != query.size()) continue;
        const size_t pos = i + 1 - j;
        j = prefix[j - 1];
        const bool inside = (pos && identifier(text[pos - 1]) && identifier(query.front())) ||
                            (i + 1 < text.size() && identifier(text[i + 1]) && identifier(query.back()));
        auto &hits = inside ? embedded : whole;
        // Group nearby occurrences while leaving room for text on both
        // sides. Separate groups share a boundary between their matches.
        if (!hits.empty() && i + 1 - hits.back().begin <= width / 2)
            hits.back().end = i + 1;
        else if (hits.size() < count && (hits.empty() || pos >= hits.back().end))
            hits.push_back({pos, i + 1});
        else if (!inside && hits.size() == count)
            break;
    }
    // A complete identifier takes precedence over a prefix of a longer
    // one. Preserve substring search when only embedded occurrences exist.
    return whole.empty() ? std::move(embedded) : std::move(whole);
}

std::vector<Passage> term_matches(const S &text, const Terms &words, const std::vector<Passage> &taken,
                                  size_t count, size_t width) {
    struct Hit {
        Passage range;
        size_t score;
    };
    // Keep the tightest span for each distinct term count. When literal
    // hits exist, a secondary passage must contain every query term.
    auto better = [](const Hit &a, const Hit &b) {
        if (a.score != b.score) return a.score > b.score;
        return a.score > 1 && a.range.size() < b.range.size();
    };
    std::vector<Hit> best;
    std::map<const S *, size_t> latest;
    std::deque<std::pair<const S *, size_t>> active;
    size_t current = 0;
    visit_terms(text, [&](const S &word, size_t start) {
        auto it = words.find(word);
        if (it == words.end() || word.size() > width) return;
        const auto end = start + word.size();
        while (current < taken.size() && taken[current].end <= start) {
            active.clear();
            latest.clear();
            ++current;
        }
        if (current < taken.size() && taken[current].begin < end) return;
        // Only query words in the current byte window can affect ranking.
        latest[&*it] = start;
        active.emplace_back(&*it, start);
        while (!active.empty()) {
            const auto [key, pos] = active.front();
            auto last = latest.find(key);
            if (last->second == pos) {
                if (end - pos <= width) break;
                latest.erase(last);
            }
            active.pop_front();
        }
        if (!taken.empty() && latest.size() < words.size()) return;
        Hit next{{active.front().second, end}, latest.size()};
        if (best.size() == count && !better(next, best.back())) return;
        auto nearby = [&](const Hit &hit) { return next.range.begin < hit.range.end + width / 2; };
        for (const auto &hit : best)
            if (nearby(hit) && !better(next, hit)) return;
        best.erase(std::remove_if(best.begin(), best.end(), nearby), best.end());
        auto place = std::find_if(best.begin(), best.end(), [&](Hit h) { return better(next, h); });
        best.insert(place, next);
        if (best.size() > count) best.pop_back();
    });
    std::vector<Passage> found;
    for (const auto &hit : best) found.push_back(hit.range);
    return found;
}

// The JSON reader already validated UTF-8. At most ten matched spans need
// offsets. Scan once to their last boundary without a full UTF-16 buffer.
J editor_ranges(const S &text, const std::vector<Passage> &taken, const std::vector<Passage> &matches) {
    std::map<size_t, size_t> units;
    for (const auto *list : {&taken, &matches}) {
        for (const auto &span : *list) {
            units.emplace(span.begin, 0);
            units.emplace(span.end, 0);
        }
    }
    size_t byte = 0, offset = 0;
    for (auto &point : units) {
        while (byte < point.first) {
            const auto c = static_cast<unsigned char>(text[byte++]);
            if ((c & 0xc0) != 0x80) offset += c >= 0xf0 ? 2 : 1;
        }
        point.second = offset;
    }
    J ranges = J::array();
    for (size_t i = 0; i < taken.size(); ++i) {
        J row{{"start", units.at(taken[i].begin)}, {"end", units.at(taken[i].end)}};
        if (!matches.empty()) {
            row["match_start"] = units.at(matches.at(i).begin);
            row["match_end"] = units.at(matches.at(i).end);
        }
        ranges.push_back(std::move(row));
    }
    return {{"ranges", std::move(ranges)}};
}

J anchored_passages(const J &args, size_t limit, bool ranges_only, bool include_match) {
    const auto string_field = [&](const char *key) -> const S & {
        static const S empty;
        const auto it = args.find(key);
        if (it == args.end()) return empty;
        if (!it->is_string()) reject("type", "Expected a string field");
        return it->get_ref<const S &>();
    };
    const auto &raw = string_field("query");
    if (raw.empty()) reject("query", "A search query is required");
    const auto query = lower(clip(raw, 1024));
    const auto &text = string_field("text");
    const size_t count = bounded(args, "limit", 3, 1, 10);
    const auto room = [&](size_t used, size_t slots) {
        // Charge the two line feeds between adjacent passages.
        const size_t each = (limit + (used ? 0 : 2) - used) / slots;
        return std::min<size_t>(1024, each > 2 ? each - 2 : 0);
    };
    std::vector<Passage> taken, matches;
    J passages = J::array();
    S out;
    size_t spent = 0;
    auto middle = [&](size_t i) {
        return i < text.size() && (static_cast<unsigned char>(text[i]) & 0xc0) == 0x80;
    };
    auto emit = [&](Passage match, size_t budget, size_t right) {
        size_t left = 0;
        for (const auto used : taken) {
            if (used.end <= match.begin)
                left = std::max(left, used.end);
            else if (used.begin >= match.end)
                right = std::min(right, used.begin);
            else
                return;
        }
        const auto width = std::min(budget, right - left);
        if (match.size() > width) return;
        const auto before = std::min(match.begin - left, (width - match.size()) / 2);
        auto start = std::min(match.begin - before, right - width);
        while (middle(start)) ++start;
        auto end = std::min(start + width, right);
        while (middle(end)) --end;
        if (!ranges_only) {
            auto snippet = text.substr(start, end - start);
            if (!out.empty()) out += "\n\n";
            out += snippet;
            passages.push_back({{"offset", start}, {"text", std::move(snippet)}});
        }
        spent += end - start + (taken.empty() ? 0 : 2);
        taken.push_back({start, end});
        if (include_match) matches.push_back(match);
    };

    if (raw.size() <= room(0, 1)) {
        const auto slots = std::min(count, (limit + 2) / (std::max<size_t>(128, raw.size()) + 2));
        const auto hits = literal_matches(text, query, slots, room(0, slots));
        for (size_t i = 0; i < hits.size(); ++i) {
            size_t right = text.size();
            if (i + 1 < hits.size()) right = (hits[i].end + hits[i + 1].begin) / 2;
            emit(hits[i], room(spent, hits.size() - i), right);
        }
    }
    const auto covered = spent - (taken.empty() ? 0 : 2 * (taken.size() - 1));
    if (covered < text.size() && taken.size() < count && room(spent, 1)) {
        const auto words = terms(query);
        if (!words.empty() && (taken.empty() || words.size() > 1)) {
            const auto hits = term_matches(text, words, taken, count - taken.size(), room(spent, 1));
            for (auto hit : hits) emit(hit, room(spent, 1), text.size());
        }
    }
    if (ranges_only) return editor_ranges(text, taken, matches);
    return {{"text", std::move(out)}, {"passages", std::move(passages)}};
}

J find_text(const J &args, size_t limit) {
    const auto query = lower(clip(field(args, "query"), 1024));
    if (query.empty()) reject("query", "A search query is required");
    const auto text = field(args, "text");
    const auto words = terms(query);
    struct Hit {
        size_t offset, score;
        S snippet;
    };
    std::vector<Hit> hits;
    const size_t cap = std::max<size_t>(128, std::min<size_t>(1024, limit));
    const size_t count = bounded(args, "limit", 3, 1, 10);
    for (size_t offset = 0; offset < text.size();) {
        size_t end = offset + std::min(cap, text.size() - offset);
        if (end < text.size()) {
            for (auto split = end; split > offset + cap / 2; --split)
                if (text[split - 1] == '\n') {
                    end = split;
                    break;
                }
        }
        auto excerpt = clip(text.substr(offset, end - offset + 1), end - offset);
        if (excerpt.empty()) break;
        auto normalized = lower(excerpt);
        size_t matches = normalized.find(query) != S::npos ? 10 + words.size() : 0;
        for (auto &word : terms(normalized))
            matches += words.count(word);
        if (matches && (hits.size() < count || matches > hits.back().score)) {
            hits.push_back({offset, matches, excerpt});
            std::stable_sort(hits.begin(), hits.end(),
                             [](const Hit &a, const Hit &b) { return a.score > b.score; });
            if (hits.size() > count) hits.pop_back();
        }
        if (offset + excerpt.size() >= text.size()) break;
        offset += excerpt.size() - std::min<size_t>(64, excerpt.size() / 4);
        while (offset < text.size() && (static_cast<unsigned char>(text[offset]) & 0xc0) == 0x80)
            ++offset;
    }
    J passages = J::array();
    S out;
    for (auto &hit : hits) {
        if (out.size() + 2 >= limit) break;
        if (!out.empty()) out += "\n\n";
        auto passage = clip(hit.snippet, limit - out.size());
        passages.push_back({{"offset", hit.offset}, {"text", passage}});
        out += passage;
    }
    return {{"text", out}, {"passages", passages}};
}

J local(const J &j) {
    auto name = field(j, "name");
    const auto &args = j.at("arguments");
    if (!args.is_object()) reject("arguments", "Expected a local argument object");
    const size_t limit = bounded(j, "max_bytes", 16384, 128, 1048576);
    if (name == "calculate") {
        const auto expression = field(args, "expression");
        try {
            return Calculator(expression).evaluate();
        } catch (const Error &e) {
            // Only a host can request guidance. Never quote or rewrite the expression.
            const auto option = j.find("calculation_hint");
            if (option == j.end() || !option->is_boolean() || !option->get<bool>() ||
                !args.contains("expression"))
                throw;
            const char *hint = nullptr;
            if (!std::strcmp(e.code, "division_by_zero"))
                hint = "No numeric result. The divisor is zero. Check the denominator. "
                       "If it really is zero, the quotient is undefined.";
            else if (!std::strcmp(e.code, "domain"))
                hint = "No finite real result. Check negative sqrt inputs, exponents and overflow.";
            else if (!std::strcmp(e.code, "complexity"))
                hint = "No numeric result. Reduce nesting. Each min or max accepts 2 to 16 arguments.";
            else if (!std::strcmp(e.code, "number"))
                hint = "No numeric result. Use a finite decimal or scientific notation within range.";
            else if (expression.size() > Calculator::maximum_bytes)
                hint = "No numeric result. Simplify the expression to fit 8192 UTF-8 bytes.";
            else if (!std::strcmp(e.code, "expression"))
                hint = "No numeric result. Use 12345.6 without grouping or units, + - * / ^ ( ), "
                       "postfix % (5%=0.05), abs, sqrt, ceil, floor, round. Commas separate min/max arguments.";
            else
                throw;
            return {{"ok", false}, {"error", {{"code", e.code}, {"message", e.message}, {"hint", hint}}}};
        }
    }
    if (name == "page_read") return readable(field(args, "html"), limit);
    if (name == "document_find") {
        const bool anchored = j.value("anchor_matches", false);
        const bool ranges = j.value("ranges_only", false);
        if (ranges && !anchored) reject("option", "Range-only results require anchored passages");
        const bool match = j.value("include_match", false);
        if (match && !ranges) reject("option", "Match positions require range-only results");
        return anchored ? anchored_passages(args, limit, ranges, match) : find_text(args, limit);
    }
    reject("local_tool", "Unknown local tool");
}

J process(const J &j) {
    const auto op = field(j, "op");
    if (op == "select") return select_tools(j);
    if (op == "validate") return validate(j);
    if (op == "rpc") return rpc(j);
    if (op == "reply") return reply(j);
    if (op == "catalog") return catalog();
    if (op == "local") return local(j);
    reject("operation", "Unknown tool operation");
}

struct Pending {
    S id, name, text;
    J payload;
    bool complete = false, released = false;
};
} // namespace

struct vey_tool_stream {
    bool incremental = false, closed = false;
    size_t max_bytes = 0, total = 0;
    int max_calls = 0;
    std::map<int, Pending> entries;
    Terms issued;

    J push(const J &event) {
        if (closed) reject("closed", "Stream is closed");
        const auto type = field(event, "event");
        J ready = J::array();
        auto release = [&](Pending &p) {
            if (p.released) return;
            if (!p.complete) {
                if (p.id.empty() || p.name.empty()) reject("incomplete", "Missing tool identity");
                p.payload = arguments(p.text);
                p.complete = true;
                p.text.clear();
            }
            if (!issued.insert(p.id).second) reject("duplicate_call", "Repeated tool ID");
            ready.push_back({{"id", p.id}, {"name", p.name}, {"arguments", std::move(p.payload)}});
            p.released = true;
        };
        if (type == "cancel") {
            entries.clear();
            closed = true;
        } else if (type == "finish") {
            for (auto &entry : entries)
                release(entry.second);
            closed = true;
        } else if (type == "delta" || type == "complete") {
            const int index = bounded(event, "index", 0, 0, max_calls - 1);
            auto &p = entries[index];
            if (p.complete || p.released) reject("sealed", "Tool call already finalized");
            auto assign = [&](S &target, const char *key) {
                const auto incoming = field(event, key);
                if (incoming.empty()) return;
                if (incoming.size() > 512 || (!target.empty() && target != incoming))
                    reject("identity", "Tool call identity changed");
                target = incoming;
            };
            assign(p.id, "id");
            assign(p.name, "name");
            if (event.contains("arguments")) {
                const auto &raw = event.at("arguments");
                if (type == "delta") {
                    const auto &fragment = raw.get_ref<const S &>();
                    if (fragment.size() > max_bytes - p.text.size() ||
                        fragment.size() > input_limit - total)
                        reject("argument_size", "Tool argument limit reached");
                    p.text += fragment;
                    total += fragment.size();
                } else {
                    S final = raw.is_string() ? raw.get<S>() : raw.dump();
                    if (final.size() > max_bytes || final.size() > input_limit - total + p.text.size())
                        reject("argument_size", "Tool argument limit reached");
                    total = total - p.text.size() + final.size();
                    p.text = std::move(final);
                }
            }
            if (type == "complete") {
                if (p.id.empty() || p.name.empty()) reject("incomplete", "Missing tool identity");
                p.payload = arguments(p.text);
                p.complete = true;
                p.text.clear();
                if (incremental) release(p);
            }
        } else
            reject("event", "Unknown stream event");
        return {{"ready", std::move(ready)}, {"closed", closed}};
    }
};

extern "C" char *vey_tools(const char *request_json) {
    return invoke([&] { return process(request(request_json)); });
}

extern "C" void vey_tools_free(char *reply) {
    std::free(reply);
}

extern "C" vey_tool_stream *vey_tool_stream_open(const char *options_json) {
    try {
        auto options = request(options_json);
        auto stream = std::make_unique<vey_tool_stream>();
        stream->incremental = options.value("incremental", false);
        stream->max_bytes = bounded(options, "max_bytes", 262144, 2, 1048576);
        stream->max_calls = bounded(options, "max_calls", 64, 1, 128);
        return stream.release();
    } catch (...) {
        return nullptr;
    }
}

extern "C" char *vey_tool_stream_push(vey_tool_stream *stream, const char *event_json) {
    return invoke([&] {
        if (!stream) reject("stream", "Missing stream");
        try {
            return stream->push(request(event_json));
        } catch (...) {
            stream->closed = true;
            stream->entries.clear();
            throw;
        }
    });
}

extern "C" void vey_tool_stream_close(vey_tool_stream *stream) {
    delete stream;
}
