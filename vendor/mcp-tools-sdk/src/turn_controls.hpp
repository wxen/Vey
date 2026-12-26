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
        // A name or quoted example is data. Strip the balanced title only,
        // preserving instructions outside it, including surrounding denials.
        const std::pair<Text,Text> titles[] = {
            {"“","”"}, {"「","」"}, {"『","』"}, {"《","》"}, {"«","»"}, {"\"","\""}
        };
        for (const auto &[open,close] : titles) {
            size_t pos = 0;
            while ((pos = s.find(open,pos)) != std::string::npos) {
                const auto end = s.find(close,pos + open.size());
                if (end == std::string::npos) break;
                const auto lead = Text(s).substr(pos > 48 ? pos-48 : 0, std::min<size_t>(pos,48));
                if ((open == "《" && !lead.empty() && lead.substr(lead.size() >= 3 ? lead.size()-3 : 0) == "叫") ||
                    any(lead,{"called ", "titled ", "title is ", "named ", "title of ", "书名","标题",
                              "題名","タイトル","という題","作品名","叫做","名为","名字叫"}))
                    std::fill(s.begin()+pos, s.begin()+end+close.size(), ' ');
                pos = end + close.size();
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

    // Look for a denial and a personal source in the same short clause.
    // Repeated clauses are scanned independently. Do not cross a comma to
    // attach a positive source request to a different denied operation.
    template<typename Predicate>
    static bool clause(Text text, std::initializer_list<Text> cues, Predicate match) {
        for (Text cue : cues) {
            size_t at = 0;
            while ((at = text.find(cue,at)) != Text::npos) {
                at += cue.size();
                auto part = text.substr(at, 96);
                part = part.substr(0,part.find_first_of(",;.!?"));
                for (Text end : {"，","。","！","？","；","、"}) part = part.substr(0,part.find(end));
                if (match(part)) return true;
            }
        }
        return false;
    }
    static bool personalSource(Text part) {
        return any(part, {"my ", "our ", "saved ", "your ", "personal ", "i saved", "i stored"}) &&
               any(part, {" note", "notebook", " memories", "records from", "saved context",
                          "entry i saved", "entry i stored", "saved entry"});
    }
    static bool storedSource(Text part) {
        return any(part, {"笔记","记忆","活动记录","旧记录","以前的记录","聊天记录","備忘錄","筆記",
                          "个人记录","备忘录","个人收藏","私人记录","儲存的記錄"});
    }
    static bool namedNotes(Text q) {
        if (clause(q,{"without using ", "without consulting ", "without reading ", "without relying on ",
                      "without drawing on ", "without looking at ", "without referring to ", "without checking ",
                      "don't use ", "never use ", "do not use ", "do not consult ", "don't consult ",
                      "do not read ", "don't read ", "do not pull from ", "don't pull from ", "leave out ",
                      "exclude ", "ignore ", "skip "},personalSource)) return true;
        if (clause(q,{"leave ", "keep "},[](Text part) {
                return personalSource(part) && any(part,{" out of "," out this time"," out when "});
            })) return true;
        if (clause(q,{"不要从","别从","請勿從","请勿从","不要去翻","不查以前","不用查","别翻","不要翻",
                      "别用","不要用","不要参考","别参考","不要查阅","不要引用","不用我","不要使用",
                      "不参考","请排除","请勿使用","不要查","不要查看","别查","不要读","别读","别看",
                      "別用","不要參考","請勿使用","不要查閱","排除掉","不查看"},storedSource)) return true;
        return any(q, {"メモから情報を足さない","メモの内容は使わない","記録から補わない","ノートを参照せず",
                       "ノートを使わず","ノートは使わない","記録を使わず","記録は使わない","メモを見ずに",
                       "メモは参照しない","メモは参照せず","メモも参照しない","メモを見ないで","メモは見ない",
                       "メモは使わず","ノートを参照しない","ノートを使わない"});
    }
    static bool storageOptOut(Text q) {
        if (clause(q, {"don't add ", "do not add ", "don't save ", "do not save ",
                       "don't write ", "do not write ", "don't store ", "do not store ",
                       "don't append ", "do not append "},[](Text part) {
                return personalSource(part) || any(part,{"to memory","in memory","as memory"});
            })) return true;
        if (clause(q,{"不要写进","别写进","不要写入","别写入","别加到","不要加到","别存入","不要存入",
                      "别存进","不要存进","不要保存到","别保存到","不用存到","不要添加到"},storedSource)) return true;
        return any(q, {"メモに書き足さない","メモに書かない","ノートに書かない","メモに保存しない",
                       "メモに加えない","do not remember it","don't remember it","never remember this"});
    }

    // Just one complete adjacent exchange can narrow memory. A clear topic
    // change ends the handoff. Quoted lines, including a quoted change of
    // topic or apparent permission, are never interpreted as such a switch.
    static bool starts(Text text, std::initializer_list<Text> cues) {
        for (Text cue : cues) if (text.substr(0,cue.size()) == cue) return true;
        return false;
    }
    static bool follows(Text prior, Text typed) {
        if (prior.empty() || prior.size() > 4096 || typed.empty()) return false;
        const auto at = typed.find_first_not_of(" \t\r\n");
        if (at == Text::npos) return false;
        const auto start = typed.substr(at);
        if (starts(start, {"new topic","new question","different topic","different question","different subject",
                           "unrelated question","unrelated topic","another question","change of topic",
                           "换个话题","换个问题","另一个问题","另一件事","新问题","另外一件事",
                           "話題を変え","話を変え","別の話","別件","違う話","別の質問"})) return false;
        // In Chinese and Japanese the subject commonly precedes a change
        // of plan. Require both a cancellation and a switch, before a quote.
        auto topic = start.substr(0,160);
        for (Text open : {"「","“","『","\"","`"}) topic = topic.substr(0,topic.find(open));
        if (any(topic, {"不改了","先不做","不用改了","算了","取消","取りやめ","やめます","取り消し"}) &&
            any(topic, {"说件别的","换个","另一个","另外一件","别的话题","别的事","別の話","別件","違う話"}))
            return false;
        if (starts(start, {"forget the ","cancel the ","never mind","scratch that","算了","先不","取消",
                           "やめます","取り消"}) &&
            any(start.substr(0,160),{"switched","instead","another","different","换个","改成","改问","另一个","別の","別件"}))
            return false;
        if (starts(start, {"i changed my mind","change of plan","on second thought","actually, use ",
                           "我改变主意","我改主意","改一下","改变计划","改用","计划有变","还是用",
                           "やっぱり","予定変更","気が変わ","方針を変更"}) &&
            any(start.substr(0,192),{"use my ","use our ","consult my ","refer to my ","用我","参考我",
                                    "查我","メモを使って","メモを参照して","ノートを使って"})) return false;
        if (any(prior, {"in my next message", "in the next message", "i'll paste next", "my next message will",
                        "edit my next message", "edit the next message", "i'll send next", "i will paste next",
                        "下一条消息","下一条发","下一条我发","下一条我会","下一条要贴","接下来我会贴","我接下来发",
                        "次のメッセージ","次に送る","次に貼る","次の投稿で","次の投稿に"})) return true;
        if (any(prior, {"下一条","下条我"}) &&
            any(prior, {"贴给你","修改","帮我改","润色","校对","翻译","改写","缩短","发给你"})) return true;
        if (!any(prior, {"following sentence","following paragraph","following text","text below",
                        "next sentence","下面这句","下面一段","下面这段","接下来这句","下面的原文",
                        "下面的句子","下面的文字","下の文","次の文","次の文章","以下の文章","以下の文",
                        "このあとに続く段落","次の段落"})) return false;
        if (any(prior, {"「","“","『","\"","`","原文：","原句："})) return false;
        if (starts(start, {"「","“","『","\"","```","原文：","原句：","原文:","原句:","here it is:","text:","以下です。"}))
            return true;
        const auto lead = start.substr(0,128);
        return any(lead, {"「","“","『","\"","原文：","原句："}) &&
               any(lead, {"this sentence","this text","this paragraph","this line","this passage",
                          "这句","这段","这行","原文","この文","この段落","この文章"});
    }

    explicit TurnControls(Text raw) {
        if (!any(raw, {"note","memor","remember","recall","history","previous","prior","only",
                       "save","store","this message","记","錄","录","憶","前文","历史","之前","本条",
                       "这条","这段","本次","提供","資料","本轮","当前消息","上下文","存档","仅用","只用",
                       "メモ","ノート","保存","記憶","覚え","記録","履歴","メッセージ","今回","この発言","record","筆記","備忘錄","备忘录","收藏","存入","存进"})) return;
        const auto s = raw;
        current_only = any(s, {
            "use only this message", "use this message only", "only this user message",
            "only use this message", "only use what i wrote in this message", "use only my current message", "use only the current message",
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
        no_record = current_only || storageOptOut(s) || any(s, {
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
                        {"存入记忆","存进记忆","加入记忆","记入记忆","写入记忆","保存到记忆","保存为记忆"}))
                    no_record=true;
            }
        }
    }
};
} // namespace vey_tools_detail
