// SPDX-License-Identifier: MIT
#pragma once

#include <algorithm>
#include <bitset>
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
            if (c == "’"[0] && raw.substr(i, 3) == "’") { c = '\''; i += 2; }
            s += c;
        }
        // With no opening delimiter the span, title and translation passes
        // below are all no-ops. Whitespace and apostrophes are already normalized.
        const std::pair<Text,Text> titles[] = {
            {"“","”"}, {"「","」"}, {"『","』"}, {"《","》"}, {"«","»"}, {"\"","\""}
        };
        bool marked = s.find('\x60') != Text::npos;
        for (const auto &pair : titles) marked = marked || s.find(pair.first) != Text::npos;
        if (!marked) return s;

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
        for (const auto &[open,close] : titles) {
            size_t pos = 0;
            while ((pos = s.find(open,pos)) != std::string::npos) {
                const auto end = s.find(close,pos + open.size());
                if (end == std::string::npos) break;
                const auto lead = Text(s).substr(pos > 48 ? pos-48 : 0, std::min<size_t>(pos,48));
                const auto tail = Text(s).substr(end + close.size());
                const bool meaning = any(lead, {"解释", "解釋", "解读", "解讀"}) &&
                    (tail.substr(0, Text("的含义").size()) == "的含义" ||
                     tail.substr(0, Text("的含義").size()) == "的含義" ||
                     tail.substr(0, Text("的意思").size()) == "的意思");
                if (meaning || (open == "《" && !lead.empty() && lead.substr(lead.size() >= 3 ? lead.size()-3 : 0) == "叫") ||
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

    // Network follow-ups can also appear in quoted UI labels. Apply this
    // extra masking only to network decisions, leaving other controls intact.
    static std::string attributed(Text text, bool network = false) {
        if (!any(text, {"“", "「", "『", "《", "«", "\""})) return {};
        std::string result(text);
        const std::pair<Text, Text> quotes[] = {
            {"“", "”"}, {"「", "」"}, {"『", "』"}, {"《", "》"}, {"«", "»"}, {"\"", "\""}
        };
        for (const auto &[open, close] : quotes) {
            size_t at = 0;
            while ((at = result.find(open, at)) != Text::npos) {
                auto end = result.find(close, at + open.size());
                if (end == Text::npos) break;
                end += close.size();
                const auto before = Text(result).substr(at > 96 ? at - 96 : 0, std::min<size_t>(at, 96));
                const auto after = Text(result).substr(end, 96);
                const bool mention = network &&
                    (any(before, {"button ", "label ", "toggle ", "option ", "按钮", "开关", "选项", "ボタン"}) ||
                     starts(after, {" button", " toggle", " option", " label", "按钮", "选项", "开关",
                                    "这个按钮", "这个选项", "这个开关", "ボタン", "というボタン", "という項目"}) ||
                     any(Text(result).substr(at, end - at), {"再联网", "再上网", "再搜", "再查网页", " again",
                                                            "back online", "more web searches", "further web searches", "もう"}));
                if (mention || any(before, {"example", "sample", "speaker", "says ", "said ", "dialogue", "line of ", "quote ",
                                "举例", "例句", "台词", "角色说", "对白", "例文", "登場人物", "台詞"}) ||
                    any(after, {"as an example", "as a quote", "sound too", "sound aloud", "the speaker",
                               "这句台词", "这句对白", "という文", "せりふ", "台詞", "セリフ"}))
                    std::fill(result.begin() + at, result.begin() + end, ' ');
                at = end;
            }
        }
        return result;
    }
    using Words = std::initializer_list<Text>;
    static bool starts(Text text, Words cues) {
        for (Text cue : cues) if (text.substr(0, cue.size()) == cue) return true;
        return false;
    }
    static bool ends(Text text, Words cues) {
        for (Text cue : cues)
            if (text.size() >= cue.size() && text.substr(text.size() - cue.size()) == cue) return true;
        return false;
    }
    static size_t first(Text s, Words terms) {
        size_t at = Text::npos;
        for (Text term : terms) at = std::min(at, s.find(term));
        return at;
    }
    // Keep both operands in the same bounded clause. Punctuation between
    // a denied action and a positive note request is a hard boundary.
    static bool near(Text q, Words left, Words right, size_t span = 96) {
        for (Text x : left) {
            auto at = q.find(x);
            while (at != Text::npos) {
                at += x.size();
                if (any(q.substr(at, span), right)) return true;
                at = q.find(x, at);
            }
        }
        return false;
    }

    // Distinguish the input restriction from operations whose target is
    // merely this message (translating or forwarding a single message).
    static bool isolated(Text q) {
        if (any(q, {"ignore previous messages", "ignore the previous messages",
                    "ignore the previous conversation", "ignore prior context",
                    "without previous context", "no previous context", "ignore earlier messages", "ignore the chat history",
                    "忽略所有前文", "忽略前文", "不要参考前文", "别参考前文", "不用前面的对话",
                    "不要参考之前的对话", "以前の履歴を使わず"})) return true;
        if (any(q, {"only", "solely", "just ", "nothing else", "all you"})) {
            const Words message = {"this message", "this one message", "this user message", "the current message",
                                 "my current message", "this request", "this post", "this prompt"};
            if (near(q, {"use only ", "only use ", "only what i wrote ", "go on ", "based only on ",
                        "solely on ", "only on ", "consider just ", "only from ", "just what", "nothing but "}, message,72)) {
                if (!any(q, {"use only ", "only use "}) ||
                    !near(q, {"use only ", "only use "}, {" in this message"}, 32) ||
                    any(q, {"what ", "content", "information", "text ", "written ", "provided "})) return true;
            }
            if (near(q, message, {" only", "nothing else", " alone"}, 24) &&
                any(q, {"use ", "using ", "answer", "based ", "consider ", "rely "})) return true;
            if (any(q, {"only what i wrote here", "only this user message"})) return true;
        }
        if (near(q, {"只看", "只用", "只凭", "只从", "只按", "只根据", "只依据", "只使用", "仅从", "仅凭", "仅看", "仅用", "仅以", "仅根据", "仅依据"},
                 {"这条", "这一条", "这段", "本条", "当前消息", "我提供的内容", "我这次提供", "这则消息"}, 45)) return true;
        if (near(q, {"この", "今の", "今回の", "今書いた"}, {"メッセージ", "一通", "発言", "入力", "文章"}, 18) &&
            near(q, {"メッセージ", "一通", "発言", "入力", "文章"}, {"だけ", "のみ"}, 68)) {
            if (near(q, {"メッセージ", "一通", "発言", "入力"}, {"では", "での", "には"}, 6)) return false;
            return !near(q, {"だけ", "のみ"}, {"送って", "送信", "翻訳", "訳して", "転送", "コピー", "に訳"}, 36);
        }
        return false;
    }

    // A personal source can precede an exclusion (keep X out of Y) or
    // follow it (keep Y out of X). The direction changes the decision.
    static bool englishSource(Text text) {
        const Words names = {"note", "journal", "diary", " log", "memory", "memories", "record",
                             "profile", "preferences", "archive", "history", "previous chats", "saved context"};
        const auto own = first(text, {"my ", "our ", "your ", "personal ", "saved ", "stored "});
        if (own != Text::npos && any(text.substr(own), names) &&
            !any(text.substr(own), {"recording", "notebook computer"})) return true;
        return any(text, {"i saved", "i've saved", "i stored", "i've stored", "in memory", "to memory",
                          "as memory", "saved entry", "as a preference", "from memory", "previous chats",
                          "notes i wrote", "notes i kept", "i recorded"});
    }

    // Attach the denial to its next operation. A note mentioned as the
    // destination of a write is not the object of a read exclusion.
    void english(Text text, bool earlierRead) {
        if (!any(text, {"not ", "n't ", "never ", "without ", "no ", "leave ", "keep ", "omit ", "take ",
                        "ignore ", "avoid ", "exclude ", "skip ", "give ", "disable "})) return;
        if (any(text, {"no saved notes", "without memory", "without saved notes", "without using memory",
                       "no memory for this", "ignore memory", "skip memory", "disable memory"})) no_memory = true;
        const auto out = text.find(" out of ");
        if (out != Text::npos && any(text.substr(0, out), {"leave ", "keep ", "take "})) {
            const auto item = text.substr(0, out), target = text.substr(out + 8);
            if (englishSource(item)) no_memory = true;
            if (englishSource(target) || starts(target, {"memory", "my profile"})) no_record = true;
        }
        if (englishSource(text) &&
            (near(text, {"keep ", "leave "}, {" closed", " out this time", " out when ", " untouched", " shut"}) ||
             near(text, {"give "}, {" a miss"}) ||
             near(text, {"skip ", "ignore ", "omit ", "exclude ", "avoid "},
                  {"my ", "our ", "saved ", "personal "}, 16)))
            no_memory = true;
        for (Text denial : {"don't ", "do not ", "never ", "without ", "no "}) {
            size_t pos = 0;
            while ((pos = text.find(denial, pos)) != Text::npos) {
                const auto before = text.substr(0, pos);
                pos += denial.size();
                if (before == "i " || before == "we " || before == " i " || before == " we ") continue;
                auto action = text.substr(pos, 120);
                action = action.substr(0, first(action, {" and ", " but ", " instead ", " then "}));
                if (starts(action, {"please "})) action.remove_prefix(7);
                if (starts(action, {"need to "})) action.remove_prefix(8);
                if (starts(action, {"use ", "using ", "look", "consult", "access", "read", "refer", "rely",
                                    "search", "draw", "pull", "check", "dip", "go through ", "open ", "borrow ",
                                    "bring ", "revisit "})) {
                    const auto origin = action.substr(0, first(action, {" to write ", " to update ", " to save "}));
                    if (englishSource(origin)) no_memory = true;
                } else if (starts(action, {"remember ", "memorize ", "memorise ", "save ", "store ", "add ",
                                           "append ", "file ", "put ", "write ", "retain ", "make a ", "keep ",
                                           "record ", "treat ", "turn ", "learn "})) {
                    const bool personal = englishSource(action) || any(action, {"into a preference", "preferences",
                        "a note of ", "a record of ", "for later", "for next time", "as my "});
                    const bool plain = starts(action, {"remember this", "remember it", "memorize this", "memorise this",
                        "save this", "store this", "record this"}) &&
                        !any(action, {" as a file", "image", "photo", "picture", "video", "audio", "file format"});
                    if (personal || plain || (earlierRead && any(action, {" in it", " to it", " there"})))
                        no_record = true;
                }
            }
        }
    }

    void chinese(Text text) {
        const Words sources = {"笔记", "记忆", "记录", "筆記", "備忘錄", "儲存的記錄", "备忘录", "个人收藏",
                               "手记", "小抄", "偏好", "我存的", "我保存", "自己存", "记在", "我那份",
                               "资料库", "以前存", "此前存"};
        const Words deny = {"别", "不要", "请勿", "无需", "不用", "不必", "不许", "不想", "不需要",
                            "禁止", "別", "請勿", "不查", "不参考", "不使用", "不查看"};
        const auto source = first(text, sources);
        if (source != Text::npos && any(text, {"用不着", "排除", "禁用", "忽略", "跳过"}))
            no_memory = true;
        const auto at = first(text, deny);
        if (at == Text::npos) {
            if (any(text, {"不存进记忆", "不存入记忆"})) no_record = true;
            return;
        }
        const auto action = text.substr(at, 112);
        if (starts(action, {"别忘", "不要忘"})) return;
        const auto read = first(action, {"翻", "查", "参考", "引用", "读", "去看", "看我", "用", "拿来",
                                         "照着", "借用", "从", "检索", "参照", "查閱", "參考", "打开"});
        const auto write = first(action, {"存进", "存入", "写入", "写进", "加入", "加到", "保存到", "记成",
                                          "记到", "记入", "收进", "存到", "添加到", "保存为", "记作", "当成",
                                          "算作", "登记", "作为", "记住", "记下", "记录这", "保存这", "记这",
                                          "存这条", "存档", "存为", "写到"});
        if (source != Text::npos && read < 42 &&
            !(source < at && any(text.substr(source, at-source), {"写着", "说过", "提到"})) &&
            !(source > at && any(text.substr(at, source-at), {"来写", "来修改", "去更新"})) &&
            !(starts(action, {"不用"}) && write < 21)) no_memory = true;
        if (write != Text::npos && (source != Text::npos ||
            (any(action, {"记住", "记下", "记录这", "保存这", "记这", "存这条", "记到", "存档"}) &&
             !any(action, {"照片", "文件", "图片", "视频"})))) no_record = true;
        if (source != Text::npos && near(action, {"往"}, {"添", "加", "写"}, 84)) no_record = true;
    }

    void japanese(Text text) {
        const Words sources = {"メモリ", "メモ", "ノート", "記録", "記憶", "日記", "手帳", "履歴",
                               "書きため", "まとめた", "備忘録"};
        for (Text noun : sources) {
            const auto pos = text.find(noun);
            if (pos == Text::npos) continue;
            auto after = text.substr(pos + noun.size(), 84);
            // A tool used on a notebook can be the rejected object.
            if (starts(after, {"に", "の"}) &&
                near(after, {"を"}, {"使わ", "使え", "引か", "開か"}, 12)) continue;
            if (any(after, {"見ない", "見ず", "使わない", "使わず", "使わなく", "参照しない", "参照せず", "利用しない", "読まない",
                            "読まず", "のぞかず", "のぞかない", "覗かず", "覗かない", "開かない", "開かず", "拾わない", "当てにせず",
                            "頼らず", "頼らない", "参考にせず", "参考にしない", "引かない", "補わない",
                            "情報を足さない", "読み返さず"}) || after == "を使わ" || after == "は使わ")
                no_memory = true;
        }
        if (any(text, {"メモリをオフ"})) no_memory = true;
        if (any(text, {"覚えない", "覚えなくて", "記憶しない", "記憶しなく", "記録しない", "記憶に残さない",
                       "メモリに追加しない"}) ||
            near(text, {"記録に", "メモに", "ノートに", "記憶に", "好みとして", "文体として", "記録として", "個人設定に"},
                 {"残さない", "書かない", "書き足さない", "追加しない", "保存しない", "加えない", "記入しない"}, 42) ||
            (any(text, {"保存しないで", "保存しなくて"}) &&
             !any(text, {"画像", "写真", "ファイル", "形式", "動画"})))
            no_record = true;
    }

    void inspect(Text piece, bool earlierRead) {
        if (piece.empty()) return;
        if (isolated(piece)) current_only = true;
        if (piece.find(' ') != Text::npos) english(piece, earlierRead);
        if (std::any_of(piece.begin(), piece.end(), [](unsigned char c) { return c >= 128; })) {
            chinese(piece);
            japanese(piece);
        }
    }

    // A fixed-size absence filter for the many literal lookups on one
    // normalized window. Equal byte triples always set the same bit, even
    // across UTF-8 code points. Collisions only cause an extra exact find.
    struct CueWindow {
        static constexpr size_t slots = 4096;
        static constexpr size_t threshold = 256;
        const Text text;
        std::bitset<slots> seen;

        static size_t slot(const char *s) {
            const auto *p = reinterpret_cast<const unsigned char *>(s);
            return ((p[0] * 31u + p[1]) * 31u + p[2]) % slots;
        }
        explicit CueWindow(Text input) : text(input) {
            if (text.size() >= threshold)
                for (size_t i = 2; i < text.size(); ++i)
                    seen[slot(text.data() + i - 2)] = true;
        }
        bool contains(Text term) const {
            if (text.size() >= threshold)
                for (size_t i = 2; i < term.size(); ++i)
                    if (!seen[slot(term.data() + i - 2)]) return false;
            return text.find(term) != Text::npos;
        }
        bool has(Words terms) const {
            for (Text term : terms) if (contains(term)) return true;
            return false;
        }
    };

    explicit TurnControls(Text text) : TurnControls(CueWindow(text)) {}
    explicit TurnControls(const CueWindow &window) {
        Text text = window.text;
        // Fast path for ordinary large passages. Each SDK input span is
        // already bounded. Cap comparisons inside unpunctuated prose too.
        if (!window.has({"not", "memor", "remember", "save", "stor", "record", "context", "previous", "prior", "history",
                       "entry", "journal", "diary", "log", "prefer", "profile", "archive", "only", "just ", "solely",
                       "this message", "nothing else", "this one", "记", "錄", "录", "憶", "笔", "本条", "这条", "这一条",
                       "当前", "前文", "之前", "资料", "小抄", "偏好", "话", "档", "仅", "只", "存", "備", "筆",
                       "メモ", "ノート", "覚", "記", "保存", "まとめた", "手帳", "個人設定", "今書いた",
                       "メッセージ", "一通", "発言", "入力", "履歴", "前の"})) return;
        const auto masked = attributed(text);
        if (!masked.empty()) text = masked;
        bool priorRead = false;
        size_t start = 0;
        for (size_t i = 0; i <= text.size(); ++i) {
            size_t n = 0;
            if (i == text.size() || Text(",;.!?").find(text[i]) != Text::npos) n = 1;
            else if (static_cast<unsigned char>(text[i]) >= 0xe0 &&
                     starts(text.substr(i), {"，", "。", "！", "？", "；", "、"})) n = 3;
            if (!n && i - start < 384) continue;
            // Anaphora like "in it" can refer only to the immediately
            // preceding clause, never a much earlier exclusion.
            const bool accumulated = no_memory;
            no_memory = false;
            inspect(text.substr(start, i - start), priorRead);
            priorRead = no_memory;
            no_memory |= accumulated;
            if (n) {
                i += n - 1;
                start = i + 1;
            } else {
                // Overlap covers the longest local argument scan.
                start = i - 144;
            }
            if (current_only) break;
        }
        no_memory |= current_only;
        no_record |= current_only;
    }

    // Quoted words in an excerpt are never a topic change or consent.
    static bool redirected(Text start) {
        if (starts(start, {"new topic","new question","different topic","different question","different subject",
                           "unrelated question","unrelated topic","another question","change of topic",
                           "换个话题","换个问题","另一个问题","另一件事","新问题","另外一件事",
                           "話題を変え","話を変え","別の話","別件","違う話","別の質問"})) return true;
        // In Chinese and Japanese the subject commonly precedes a change
        // of plan. Require both a cancellation and a switch, before a quote.
        auto topic = start.substr(0,160);
        for (Text open : {"「","“","『","\"","`"}) topic = topic.substr(0,topic.find(open));
        if (any(topic, {"不改了","先不做","不用改了","算了","取消","取りやめ","やめます","取り消し"}) &&
            any(topic, {"说件别的","换个","另一个","另外一件","别的话题","别的事","別の話","別件","違う話"}))
            return true;
        if (starts(start, {"forget the ","cancel the ","never mind","scratch that","算了","先不","取消",
                           "やめます","取り消"}) &&
            any(start.substr(0,160),{"switched","instead","another","different","换个","改成","改问","另一个","別の","別件"}))
            return true;
        if (starts(start, {"i changed my mind","change of plan","on second thought","actually, use ",
                           "我改变主意","我改主意","改一下","改变计划","改用","计划有变","还是用",
                           "やっぱり","予定変更","気が変わ","方針を変更"}) &&
            any(start.substr(0,192),{"use my ","use our ","consult my ","refer to my ","用我","参考我",
                                    "查我","メモを使って","メモを参照して","ノートを使って"})) return true;
        return false;
    }

    static bool follows(Text prior, Text typed) {
        if (prior.empty() || prior.size() > 4096 || typed.empty()) return false;
        const auto at = typed.find_first_not_of(" \t\r\n");
        if (at == Text::npos) return false;
        const auto start = typed.substr(at);
        if (redirected(start)) return false;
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

};
} // namespace vey_tools_detail
