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

    // A noun such as "travel" can occur between the possessive and
    // "notes". Stop at a clause boundary rather than joining two requests.
    static bool namedNotes(Text q) {
        for (Text cue : {"without using ", "without consulting ", "without reading ", "without relying on ",
                         "without drawing on ", "don't use ", "never use ", "do not use ", "do not consult ",
                         "don't consult ", "do not read ", "do not pull from ", "don't pull from "}) {
            auto at = q.find(cue);
            if (at == Text::npos) continue;
            Text part = q.substr(at + cue.size(), 84);
            part = part.substr(0, part.find_first_of(",;.!?"));
            if (any(part, {"my ", "our ", "saved ", "your ", "personal "}) &&
                any(part, {" notes", " notebook", " memories", "records from", "saved context"}))
                return true;
        }
        for (Text cue : {"不要从","别从","請勿從","请勿从","不要去翻","不查以前","不用查","别翻","不要翻","别用","不要用","不要参考","不要查阅","不要引用","不用我","不要使用"}) {
            auto at = q.find(cue);
            if (at == Text::npos) continue;
            Text part = q.substr(at, 84);
            for (Text end : {"，","。","！","？","；",",",";","!","?"}) part = part.substr(0,part.find(end));
            if (any(part,{"笔记","记忆","活动记录","旧记录","以前的记录","聊天记录","備忘錄","筆記","个人记录"}))
                return true;
        }
        return any(q, {"メモから情報を足さない","メモの内容は使わない","記録から補わない","ノートを参照せず",
                       "ノートを使わず","ノートは使わない","記録を使わず","記録は使わない","メモを見ずに"});
    }

    // Only a bounded, adjacent user instruction can protect the immediately
    // following supplied text. Nothing is inherited from an assistant or file.
    static bool follows(Text prior, Text typed) {
        if (prior.empty() || prior.size() > 4096 || typed.empty()) return false;
        const auto at = typed.find_first_not_of(" \t\r\n");
        if (at == Text::npos) return false;
        const auto start = typed.substr(at);
        for (Text change : {"new topic","new question","different topic","换个话题","另一件事","新问题","話題を変え","別の話"})
            if (start.substr(0, change.size()) == change) return false;
        if (any(prior, {"in my next message", "in the next message", "i'll paste next",
                        "i'll send next","下一条消息","下一条发","接下来我会贴","我接下来发",
                        "次のメッセージ","次に送る","次に貼る"})) return true;
        if (!any(prior, {"following sentence","following paragraph","following text","text below",
                        "next sentence","下面这句","下面一段","下面这段","接下来这句","下面的原文",
                        "下面的句子","下面的文字","下の文","次の文","次の文章","以下の文章","以下の文"})) return false;
        if (any(prior, {"「","“","『","\"","`","原文：","原句："})) return false;
        for (Text open : {"「","“","『","\"","```","原文：","原句：","原文:","原句:","here it is:","text:","以下です。"})
            if (start.substr(0,open.size())==open) return true;
        return false;
    }

    explicit TurnControls(Text raw) {
        if (!any(raw, {"note","memor","remember","recall","history","previous","prior","only",
                       "save","store","this message","记","錄","录","憶","前文","历史","之前","本条",
                       "这条","这段","本次","提供","資料","本轮","当前消息","上下文","存档","仅用","只用",
                       "メモ","ノート","保存","記憶","覚え","記録","履歴","メッセージ","今回","この発言","record","筆記","備忘錄"})) return;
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
        no_memory = current_only || namedNotes(s) || any(s, {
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
