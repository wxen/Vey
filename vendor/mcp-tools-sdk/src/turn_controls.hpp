// SPDX-License-Identifier: MIT
#pragma once

#include <algorithm>
#include <initializer_list>
#include <string>
#include <string_view>
#include <utility>

namespace vey_tools_detail {

// These cues can only narrow a single turn. They cannot grant access, change
// stored preferences or implement deletion. Input must be typed user text.
struct TurnControls {
    bool no_memory = false;
    bool no_record = false;
    bool current_only = false;

    using Text = std::string_view;
    static bool any(Text q, std::initializer_list<Text> terms) {
        for (auto term : terms)
            if (q.find(term) != Text::npos) return true;
        return false;
    }

    static std::string directives(Text raw) {
        std::string s;
        s.reserve(raw.size());
        for (size_t i = 0; i < raw.size(); ++i) {
            char c = raw[i];
            if (c == '\r' || c == '\t' || c == '\n') c = ' ';
            if (c == ' ' && !s.empty() && s.back() == ' ') continue;
            if (raw.substr(i, 3) == "’") { c = '\''; i += 2; }
            s += c;
        }
        // Treat code spans as data for these local recall cues. An unclosed
        // delimiter does not erase a later opt-out.
        for (Text delimiter : {"\x60\x60\x60", "\x60"}) {
            size_t at = 0;
            while ((at = s.find(delimiter, at)) != std::string::npos) {
                const auto end = s.find(delimiter, at + delimiter.size());
                if (end == std::string::npos) break;
                std::fill(s.begin() + at, s.begin() + end + delimiter.size(), ' ');
                at = end + delimiter.size();
            }
        }
        // Do not mistake words to be translated for a personal setting. An
        // unbalanced quotation never hides the remainder of the request.
        if (any(s, {"translate", "rephrase", "rewrite", "proofread", "what does", "翻译", "译成",
                    "翻成", "改写", "是什么意思", "翻訳", "訳して", "言い換え", "という意味"})) {
            const std::pair<Text,Text> delimiters[] = {
                {"“","”"}, {"「","」"}, {"『","』"}, {"«","»"}, {"\"","\""}, {"\x60","\x60"}
            };
            for (const auto &[open, close] : delimiters) {
                size_t at = 0;
                while ((at = s.find(open, at)) != std::string::npos) {
                    auto end = s.find(close, at + open.size());
                    if (end == std::string::npos) break;
                    end += close.size();
                    std::fill(s.begin() + at, s.begin() + end, ' ');
                    at = end;
                }
            }
        }
        return s;
    }

    explicit TurnControls(Text raw) {
        if (!any(raw, {"note","memor","remember","recall","history","previous","prior","only",
                       "save","store","this message","记","錄","录","憶","前文","历史","之前","本条",
                       "这条","这段","本次","提供","資料","本轮","当前消息","上下文","存档","仅用","只用",
                       "メモ","保存","記憶","覚え","記録","履歴","メッセージ","今回","この発言"})) return;
        const auto s = raw;
        current_only = any(s, {
            "use only this message", "use this message only", "only this user message",
            "only use this message", "use only my current message", "use only the current message",
            "use only what i wrote in this message", "only what i wrote here",
            "ignore previous messages", "ignore the previous conversation", "ignore prior context",
            "without previous context", "ignore earlier messages", "ignore the chat history",
            "只根据这条消息", "只按这条消息", "仅依据本条", "只用这条消息", "仅用这条消息",
            "仅根据本条", "只看这条消息", "只看本条", "只用我这条消息", "只用当前消息",
            "只用我这次提供", "只用我提供的内容", "这次只看这段", "忽略所有前文", "忽略前文",
            "不要参考前文", "别参考前文", "不用前面的对话", "不要参考之前的对话",
            "このメッセージだけ", "今回のメッセージだけ", "今回のメッセージに書いたことだけ",
            "今回の入力だけ", "この発言だけ", "以前の履歴を使わず"
        });
        no_memory = current_only || any(s, {
            "without memory", "without saved notes", "without using memory", "without using my notes",
            "no saved notes", "ignore saved notes", "ignore my saved notes", "ignore my notes",
            "ignore memory", "disable memory", "skip memory", "no memory for this",
            "不用记忆", "不要用记忆", "不要使用记忆", "不使用记忆", "禁用记忆", "不要读取记忆",
            "别用记忆", "别查记忆", "不要查记忆", "不查记忆", "不要参考记忆", "忽略记忆",
            "不要调用记忆", "不要检索记忆", "不要使用保存的笔记", "不要使用我保存的笔记", "不要用我保存的笔记", "不要用已保存的笔记",
            "不要用我之前的笔记", "不要用我的记忆", "别用我的笔记", "别引用笔记", "不用以前的笔记",
            "不要使用我的笔记", "不要查笔记", "别查笔记", "不要翻笔记", "别用笔记",
            "别翻以前的记录", "不要读我的笔记", "不要用我的笔记", "不要参考我的笔记",
            "别用之前的记忆", "不要引用其他对话", "不要参考历史记忆", "不要使用跨会话记忆",
            "不用保存的笔记", "不使用已保存的笔记", "不要使用已保存的笔记",
            "記憶を使わ", "過去の記憶は使わ", "メモは使わ", "メモを使わ", "メモを参照しない",
            "メモを参照せず", "メモリを使わ", "メモリは使わ", "メモリをオフ"
        });
        no_record = current_only || any(s, {
            "don't remember this", "do not remember this", "don't save this", "do not save this",
            "don't memorize this", "do not memorize this", "don't store this", "do not store this",
            "don't add this to memory", "do not add this to memory", "keep this out of memory",
            "no need to remember this", "不要记住", "别记住", "不用记住", "不需要记住", "不必记住",
            "不要保存这", "别保存这", "不要存入记忆", "别存入记忆", "不要写入记忆", "别写入记忆",
            "不要加入记忆", "不要记录这", "不要记下来", "别记下来", "不要记下这", "不存进记忆", "不要记这条", "别记住这条", "别存这条", "这次不要存档",
            "覚えないで", "覚えなくて", "保存しないで", "記録しないで", "記憶しないで", "記憶に残さないで",
            "メモリに追加しない", "メモに残さない"
        });
        for (Text prefix : {"don't ", "do not ", "never "}) {
            size_t at = 0;
            while ((at = s.find(prefix, at)) != std::string::npos) {
                at += prefix.size();
                auto rest = Text(s).substr(at, 46);
                auto stop = rest.find_first_of(".,!?;");
                rest = rest.substr(0, stop);
                if (any(rest, {"use ", "read ", "access ", "consult ", "search ", "refer to ",
                               "rely on ", "look at ", "look up ", "pull from "}) &&
                    any(rest, {"memory","memories","saved notes","my notes","saved context","previous chats"}))
                    no_memory = true;
            }
        }
        if (!no_record && any(s, {"记忆","記憶"})) {
            for (Text prefix : {"不要把", "别把", "请勿将", "不要将"}) {
                const auto offset=s.find(prefix);
                if (offset!=Text::npos && any(Text(s).substr(offset,75),
                        {"存入记忆","加入记忆","记入记忆","写入记忆","保存到记忆","保存为记忆"}))
                    no_record=true;
            }
        }
    }
};
} // namespace vey_tools_detail
