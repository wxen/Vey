// SPDX-License-Identifier: MIT
#pragma once

#include <cstdint>
#include <cstring>
#include <initializer_list>
#include <string>
#include <string_view>
#include <vector>

namespace vey_tools_detail {

// An optional local hint for the host's own catalog. It never validates a
// request, determines permissions or changes an external server's binding.
struct BuiltinIntents {
    bool image = false;
    bool video = false;
    bool web = false;
    bool page = false;

    using Text = std::string_view;
    using Group = std::initializer_list<Text>;

    static bool ascii_word(char c) {
        return (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_';
    }

    // A single bounded look-up table avoids scanning an entire long prompt
    // for each phrase. Entries are one-based byte offsets, with zero for end.
    // A bucket match must also pass the complete text and boundary checks.
    struct Index {
        static constexpr size_t buckets = 2048;
        Text input;
        std::vector<std::uint16_t> offsets;

        static size_t slot(const char *data) {
            std::uint32_t head;
            std::memcpy(&head, data, sizeof(head));
            head ^= head >> 16;
            return (head * std::uint32_t{2654435761u}) >> 21;
        }

        explicit Index(Text s) : input(s) {
            // Short inputs use a direct scan and require no allocation here.
            if (s.size() < 128 || s.size() > 4096) return;
            offsets.resize(buckets + s.size());
            for (size_t i = 0; i + 4 <= s.size(); ++i) {
                const size_t h = slot(s.data() + i);
                offsets[buckets + i] = offsets[h];
                offsets[h] = static_cast<std::uint16_t>(i + 1);
            }
        }

        // Keep word boundaries for English, and literal phrases for Chinese
        // and Japanese. Input is already clipped and lowercased by the caller.
        bool boundary(size_t at, Text word) const {
            const auto after = at + word.size();
            return (!ascii_word(word.front()) || at == 0 || !ascii_word(input[at - 1])) &&
                   (!ascii_word(word.back()) || after == input.size() || !ascii_word(input[after]));
        }

        bool any(Group values) const {
            for (auto word : values) {
                if (word.empty() || word.size() > input.size()) continue;
                if (!offsets.empty() && word.size() >= 4) {
                    size_t position = offsets[slot(word.data())];
                    while (position != 0) {
                        const size_t i = position - 1;
                        if (input.size() - i >= word.size() && boundary(i, word) &&
                            input.compare(i, word.size(), word) == 0)
                            return true;
                        position = offsets[buckets + i];
                    }
                } else {
                    for (size_t from = 0; from < input.size();) {
                        const size_t i = input.find(word, from);
                        if (i == Text::npos) break;
                        if (boundary(i, word)) return true;
                        from = i + 1;
                    }
                }
            }
            return false;
        }
    };

    // A URL can contain e.g. /video/make. Never treat its path as an action.
    static bool remove_links(std::string &s) {
        bool found = false;
        size_t from = 0;
        for (;;) {
            auto begin = s.find("https://", from);
            if (begin == Text::npos) return found;
            auto end = begin + 8;
            while (end < s.size()) {
                unsigned char c = static_cast<unsigned char>(s[end]);
                if (c <= 32 || c >= 127 || c == '"' || c == '<' || c == '>') break;
                ++end;
            }
            if (end > begin + 8) found = true;
            for (auto i = begin; i < end; ++i)
                s[i] = ' ';
            from = end;
        }
    }

    explicit BuiltinIntents(const std::string &query) {
        if (query.empty()) return;
        std::string s = query;
        const bool link = remove_links(s);
        for (char &c : s)
            if (c == '\r' || c == '\n' || c == '\t' || c == '-') c = ' ';
        // Collapse word separators once. This keeps a wrapped or hyphenated
        // English instruction equivalent to its single-line spelling.
        size_t length = 0;
        for (char c : s) {
            if (c != ' ' || (length && s[length - 1] != ' ')) s[length++] = c;
        }
        s.resize(length);
        const Index index(s);
        auto has = [&](Group words) { return index.any(words); };

        if (has({"no tools", "without any tools", "do not use tools", "don't use tools",
                 "不用任何工具", "不要用工具", "不调用工具", "ツールは使わず", "ツールなし"}))
            return;
        // Prefer the requested action over the subject being discussed.
        const bool offline = has({
            "skip the web", "skip web", "do not go on the web", "no lookup needed",
            "without looking", "without an internet", "no need to look", "from memory", "no need to browse",
            "no web", "no browsing", "without browsing", "offline only", "do not search",
            "don't search", "do not browse", "don't browse", "without searching", "no internet",
            "no lookup", "no online", "no external", "do not look up", "don't look up",
            "no need to search", "don't go online", "don’t search", "do not go online",
            "no links needed", "without going online", "please stay offline", "skip searching",
            "do not visit", "do not open",
            "别查网页", "不要联网", "不必联网", "不联网", "无需联网", "不要搜索",
            "不要上网", "不用上网", "不要访问", "禁止联网", "不许联网",
            "别联网", "不用搜索", "别上网", "别搜", "不查资料", "只看本地",
            "仅用本地", "検索不要", "不用查", "不要查", "不查网", "仅根据",
            "不需要联网", "别点开", "不要打开",
            "オフライン", "検索せず", "検索しない", "ネットは使わ", "検索も",
            "検索はしな", "ネットに接続せず", "検索なし",
            "ネット検索は不要", "検索しなく", "調べなく", "調べ物は",
            "調べず", "開かず", "リンクは開か"});
        const bool search_help = has({
            "how to search", "how do i search", "search tips", "search box", "search button",
            "search bar", "search query", "search terms", "search syntax", "how would i search",
            "how should i search", "search myself", "search for myself", "a query i can",
            "terms to use", "search keywords", "example query", "which keywords", "how does search",
            "explain search", "how can i search", "example search", "how to look up",
            "how do i look up", "search phrases", "a search phrase", "a query for", "good keywords",
            "search operators", "searching myself", "write a query", "the search feature",
            "the search function", "what should i search",
            "搜索功能", "如何搜索", "怎样搜索", "搜索技巧", "检索式",
            "搜索词", "搜索框", "搜索栏", "搜索按钮", "怎么搜", "搜索建议",
            "怎么查", "教我搜索", "自己搜索", "搜索引擎的", "搜索引擎是",
            "搜索时", "検索方法", "検索語", "自己查", "如何查", "怎样查",
            "搜什么", "搜哪些词", "关键词组合", "怎么才能搜", "查找方法",
            "搜索方式", "検索機能",
            "検索の仕方", "検索するには", "検索キーワード", "検索のコツ",
            "自分で検索", "どう検索", "探し方", "検索したい", "検索する時",
            "検索ワード", "検索するとき", "どうやって検索", "調べ方",
            "検索の方法", "検索する方法", "どうすれば検索", "検索するなら"});
        const bool local = has({
            "my notes", "my files", "our documents", "my calendar", "my emails", "local files",
            "saved notes", "this conversation", "our chat", "attached document", "my inbox",
            "saved documents", "my documents", "my pdf", "my library", "my history", "my contacts",
            "我的日历", "我的日程", "我的笔记", "本地文件", "这段对话",
            "聊天记录", "知识库", "予定表", "添付文書", "日程表", "我刚发",
            "这篇文章里", "以前的对话", "我的文件", "我的资料", "本地笔记",
            "カレンダー", "自分のメモ", "ローカル", "この会話", "上の文章",
            "自分の予定", "添付した"});
        const bool online = has({
            "search the web", "on the web", "look online", "online for", "online sources",
            "find online", "check online", "web search", "search online", "search the internet",
            "browse the internet", "check the web", "from the web", "web for", "reliable sources",
            "search engine results", "look it up", "current information", "look on the internet",
            "official website", "official site", "official documentation", "official sources",
            "public sources", "public web", "browse online", "verified sources", "check official",
            "check public", "find credible", "published sources", "reliable sites",
            "official notice", "official schedule",
            "联网", "上网", "网上", "网络搜索", "网搜", "官方网站", "官网",
            "公开资料", "全网", "公開資料", "公式情報", "公開情報", "在线查",
            "打开网页搜索", "公开网站", "公开来源", "官方渠道", "公式発表",
            "一次資料",
            "ウェブ", "ネットで", "ネット上", "公式サイト", "公式ページ",
            "インターネット", "ネットから", "ネットを", "ネット検索",
            "公式の案内", "公式の情報", "信頼できるサイト"});
        const bool dated = has({
            "right now", "current", "currently", "today", "tomorrow", "this week", "next week",
            "this month", "this year", "tonight", "recently", "newest", "still open", "next month",
            "upcoming", "yesterday", "this coming", "at the moment", "next saturday", "next sunday",
            "this saturday", "this sunday", "as of now", "this season", "at present",
            "at this time", "last week", "just announced", "weekend",
            "今天", "明天", "目前", "当前", "这周", "本周", "近期", "今年",
            "本月", "这个月", "周末", "現在", "今月", "今週", "週末", "開催中",
            "今日", "明日", "来週", "直近", "最近", "下周", "下个月", "近来",
            "下月", "昨天", "当下", "这两天", "现在", "这星期", "这几天", "将来",
            "这礼拜", "本年度", "届时", "来月", "本日", "先週",
            "今度の", "新しい", "最新の"});
        const bool facts = has({
            "what", "when", "which", "who", "where", "is there", "are there", "does", "is the",
            "open", "schedule", "hours", "price", "cost", "availability", "how much", "how many",
            "running", "available", "forecast", "find", "tell me", "confirm", "check", "status",
            "list", "any", "tickets", "opening", "closing", "entry", "rates", "deadlines",
            "local time", "visitors", "number of", "tide", "fee", "events", "exhibitions", "date",
            "fares", "showtimes", "on sale", "public holidays",
            "几", "多少", "价格", "哪些", "哪天", "在哪", "什么", "是否", "开放",
            "开门", "休馆", "可以去", "营业", "核实", "核对", "场次", "天气",
            "信息", "展期", "截止", "票", "情况", "開館", "開園", "開催", "料金",
            "運行", "時刻", "休館", "何時", "確認", "会期", "入場", "天気",
            "利用", "状況", "何时", "能不能去", "能否", "日期", "安排", "活动",
            "有哪", "有没有", "公告", "末班", "查证", "時間", "何日", "日程",
            "主催", "休業", "情報", "会場", "開放",
            "いつ", "どれ", "どこ", "教えて", "知りたい", "何が", "催し",
            "イベント", "休み", "開いて", "開き", "行ける", "見られ"});
        const bool lookup = (dated && facts) || has({
            "search", "browse", "look up", "news", "sources", "check if", "find the official",
            "public website", "verify online", "find out", "verify the", "look for", "find recent",
            "source links", "current price", "current status", "latest", "up to date",
            "weather forecast", "weather today", "weather tomorrow", "today's headlines",
            "today’s headlines", "available now", "as of today", "currently open",
            "opening hours", "look this up", "look them up", "look around online", "websites",
            "look into", "find me", "check for any", "dig up", "last entry", "visitor hours",
            "official hours", "hours of operation", "operating hours", "public opening",
            "ticket prices", "what time does", "can you check", "could you check",
            "link the source", "cite the source", "with links", "links to", "the most recent",
            "current version", "recent developments",
            "查一下", "查一查", "查下", "帮我查", "搜一下", "搜一搜", "帮我搜",
            "查查", "搜搜", "网查", "搜索", "检索", "最新", "新闻", "实时",
            "今天的天气", "今日天气", "天气预报", "今天气温", "明天天气",
            "查证", "公开信息", "查资料", "现在的", "现行", "近期发布",
            "开放时间", "营业时间", "汇率", "票价", "検索", "営業時間",
            "帮我找", "帮忙查", "帮忙找", "找一下", "找找看", "核对一下",
            "从网上", "搜集资料", "查阅", "考证", "参考来源", "注明出处",
            "来源链接", "附上链接", "附链接", "开放吗", "营业吗", "开馆时间",
            "入场时间", "开门时间", "閉館時間", "開館時間", "休館日",
            "情報源", "出典", "調査",
            "調べて", "探して", "調べられ", "調べたい", "ニュース", "直近の",
            "今の", "現在の", "今日の天気", "リサーチ", "見つけて",
            "確認して"});
        const bool read = has({
            "read this page", "read the page", "open the link", "this link", "the link above",
            "linked article", "this url", "this website", "provided link", "url above",
            "read the article", "given url", "web page above", "summarize this page",
            "open this page",
            "打开链接", "这个网页", "这个网址", "上面的链接", "读取页面",
            "链接内容", "这个链接", "该链接", "打开这个页面", "上面的网站",
            "读取网页",
            "このリンク", "上のリンク", "リンク先", "このページ",
            "このサイト", "記事を読", "このurl", "リンクを読", "リンクを開",
            "このウェブページ"});
        // Quoted instructions are often translation or editing subjects.
        // In these requests, the verbs inside the quotation belong to the text.
        const bool rewriting = has({
            "translate", "rephrase", "rewrite the following", "proofread",
            "翻译", "翻成", "改写成", "润色这", "翻訳",
            "訳して", "言い換え", "書き換え"});
        if (rewriting && !online && !read && !link) return;
        const bool terminology = has({"search engine", "web browser", "web crawler", "vs",
            "what is the difference", "what's the difference", "mean by", "without looking it up",
            "搜索引擎是什么", "浏览器是什么", "是什么意思", "搜索入口", "检索按钮", "搜索按钮",
            "リンクをコピー", "リンクの貼り方", "どう違う", "という意味", "検索の意味"});
        if (!offline && !search_help && !(terminology && !link)) {
            page = link || read || has({"page_read"});
            web = has({"web_search"}) || ((!local || online) && (lookup || online));
            // A supplied URL alone needs a reader. Do not turn a recency word in
            // the same question into a second trip to a search provider.
            if (page && !online &&
                !has({
                    "web_search", "search", "other sources",
                    "搜索", "另查", "搜一下", "検索",
                    "他の情報源"}))
                web = false;
        }

        const bool hypothetical = has({
            "if i", "if you were", "would it be possible", "what does", "do you support",
            "what can you do", "are you able to", "tell me how", "how would", "how can i",
            "how do you", "what happens", "what tools", "what formats", "which tools",
            "is it possible", "can i specify", "what if", "if we were", "if someone",
            "is there a way to", "what would", "can you explain", "can you describe",
            "can this app", "are you capable", "could you explain", "how could", "do you know how",
            "do you have a tool", "can i choose", "how many images",
            "了解一下", "什么功能", "了解功能", "有哪些功能", "能否支持",
            "有没有办法", "如果我", "怎么操作", "教我", "帮我写", "应该怎么",
            "想知道", "有什么区别", "能做什么", "有什么建议", "怎么用",
            "手順", "如何操作", "我打算", "纯文字", "先讨论", "只讨论", "先聊",
            "先别", "我自己来", "我自己做", "我自己拍", "拍摄我自己",
            "只想了解", "能不能生成图片", "可以生成图片吗", "能生成图片吗",
            "没让你画", "不需要出图", "不要出图", "不必出图", "别出图",
            "という機能", "生成もせず", "生成しない", "もし", "相談したい",
            "アドバイス", "どうしたら", "書いてくれる", "仮に", "としたら",
            "仕組み", "機能について", "作り方", "作れますかだけ", "まだ作ら",
            "まだ描か", "自分で作", "自分で撮", "考えて", "どうすれば"});
        // Product questions and requests for prose can mention a medium
        // without asking to create it. A text task can still need the web.
        const bool text_only = hypothetical || has({
            "text only", "just text", "just the wording", "in words only", "prompt only",
            "image prompt", "video prompt", "draft a brief", "only text", "only words",
            "just write", "write a description", "rewrite", "describe", "write a caption",
            "write an outline", "outline a plan", "draft an outline", "storyboard", "copy for", "critique", "no images or video", "how do i",
            "how to", "explain", "what is", "what's the difference", "why does",
            "image recognition", "draw conclusions", "draw a conclusion", "image processing",
            "image size", "video codec", "video compression", "compress a video", "video script",
            "script for", "caption for", "troubleshoot", "debug", "translate", "prompt for",
            "prompt about", "a prompt", "a script", "brief only", "only a description",
            "write a short description", "write me", "write the", "write three", "plan a",
            "concepts for", "brainstorm", "advice", "ideas for", "my own", "pseudocode", "alt text",
            "image format", "background removal", "write some", "do not generate",
            "don’t generate", "don't generate", "don't create", "do not create",
            "nothing to generate", "no files", "plain text", "only need the text", "just the text",
            "criticism", "feedback on", "what do you think",
            "只用文字", "用文字描述", "只要文字", "仅文字", "只写",
            "只需要文字", "只给文字", "提示词", "提示语", "描述这", "写一段",
            "帮忙写", "改写", "用文字写", "仅需文本", "提示文", "修改建议",
            "文案", "脚本", "怎么做", "怎样", "如何", "解释", "配文",
            "只给我文字", "仅提供文字", "点评", "评价一下", "分析这",
            "识别这", "翻译", "支持生成", "只需描述", "説明文", "添削", "台本",
            "方法", "解説", "翻訳", "感想", "帮我把这段", "写几句", "给我写",
            "只想要文字", "旁白", "字幕", "分镜", "解说词", "解说稿",
            "介绍一下", "说明一下", "帮我想", "陪我想", "取个名字",
            "起个标题", "给点建议", "说说", "不生成", "无需生成",
            "不需要生成", "怎么写", "構成案",
            "文章だけ", "文章にまとめ", "文章で説明", "文字だけ",
            "テキストのみ", "テキストだけ", "書き方", "プロンプト", "やり方",
            "教えて", "違い", "可能ですか", "アドバイス", "描かなくて",
            "どういう", "直して", "文章を", "言葉で", "書き直",
            "キャプション", "説明して", "言い換え", "セリフ", "ナレーション",
            "文だけ", "案だけ", "アイデア"});
        const bool writing = has({
            "suggest titles", "titles for", "titles to", "a title for", "find a title", "suggest a name",
            "come up with", "brainstorm", "just a caption", "caption this", "a description for",
            "no need to make", "no need to generate", "no need to create", "do not render",
            "no generation", "describe how", "image description", "as a prompt", "write only",
            "起名", "取名", "写标题", "配标题", "想个标题", "列出思路", "不出图", "请别制作",
            "不实际制作", "不需要制作", "自己拍", "拟个", "帮我拟", "不要实际", "请勿生成",
            "描かず", "描かない", "作らず", "生成せず", "制作せず", "下書き", "タイトルを",
            "依頼文", "文面", "手紙を", "提案して", "だけ考えて", "文字で", "説明だけ"});
        if (text_only || rewriting || writing) return;

        bool still = has({
            "image", "images", "picture", "pictures", "illustration", "poster", "painting",
            "watercolor", "watercolour", "portrait", "a still", "one still", "photo", "photograph",
            "sketch", "artwork", "wallpaper", "icon", "postcard", "drawing", "thumbnail",
            "cover art", "book cover", "graphic", "visual", "banner", "post card", "snapshot",
            "art print", "illustrate", "new cover", "square cover", "digital art", "piece of art",
            "sticker", "sign", "still frame", "flyer", "landscape art", "line art", "a cover",
            "matching cover", "cover for", "one frame", "one static", "printable", "book jacket",
            "title card", "mural", "still life", "cartoon", "independent still", "illustrated card",
            "静态图", "静帧", "静止画", "配图", "风景图", "海报", "插画",
            "风景画", "水墨画", "绘画", "插图", "封面", "壁纸", "头像", "图标",
            "明信片", "图片", "照片", "图像", "一张画", "一张图", "做张", "做幅",
            "横版", "竖版", "宣传画", "宣传图", "画报", "静态版", "平面图",
            "效果图", "示意图", "头图", "单图", "背景图", "小图", "一幅", "画像",
            "水彩", "風景画", "一枚絵", "挿絵", "扉絵", "写真", "表紙", "壁紙",
            "油絵", "絵葉書", "静物", "宣传单", "一张静", "竖图", "横图", "卡片",
            "平面版", "静止的", "绘本", "宣传页", "图案", "宣传插页", "首图",
            "扉页", "另画", "1枚", "一枚目", "絵画", "静止版",
            "イラスト", "絵を", "の絵", "一枚の", "切り絵", "ポスター",
            "ポストカード", "アイコン", "イメージ画", "静止した絵", "一枚で",
            "スケッチ", "絵はがき", "サムネ", "絵に", "絵も", "絵が",
            "一枚お願い", "一枚と", "カバー", "スチル", "一枚もの", "コマ絵",
            "ジャケット", "一枚ほしい"});
        if (has({"logo"}) && !has({"no logo", "without a logo", "without logos"})) still = true;
        bool motion = has({
            "video", "videos", "animation", "animated", "animate", "clip", "movie", "silent loop",
            "short loop", "second loop", "looping", "motion graphic", "moving version", "reel",
            "short film", "soundless loop", "looped", "motion piece", "motion version",
            "loop where", "loop of", "little film", "micro film", "moving picture", "gif",
            "silent shot", "short shot", "moving shot", "silent sequence", "moving scene",
            "moving sequence", "soundless shot", "loop silently", "loop without", "mini film",
            "stop motion", "time lapse", "quiet loop", "short mute", "repeating loop",
            "moving copy", "moving one", "silent version", "broadcast bumper", "silent teaser",
            "filmed", "motion study",
            "视频", "短片", "动画", "动图", "动态版", "片段", "片头", "动效",
            "无声片", "动态图", "秒钟的", "会动的", "动起来", "动态的",
            "循环短", "循环动", "循环播放", "镜头", "動画", "映像", "短編",
            "小片", "静音片", "短动", "小段", "无声版", "动的版本", "短循环",
            "短影", "影像", "情景短剧", "循环片", "数秒", "一場面",
            "短いアニメ", "アニメーション", "アニメを", "アニメで",
            "アニメに", "無音の", "音なしの", "ビデオ", "ムービー",
            "クリップ", "ループ", "動く絵", "動く版", "動きのある",
            "動かして", "アニメも", "アニメの", "動きも", "無音で"});
        if (has({"loop"}) && (still || has({
            "silent", "seconds", "second", "soundless", "motion"})))
            motion = true;
        const bool duration = has({"second", "seconds", "秒", "びょう", "sec"});
        if (duration && has({
            "silent", "soundless", "sequence", "motion", "footage", "shot", "long",
            "静音", "无声", "动起来", "小片", "無音",
            "動か", "音なし", "動き"}))
            motion = true;
        const bool drawing =
            has({
                "draw", "paint", "illustrate", "sketch", "illustrated",
                "绘制", "绘一", "画个", "画一", "画张", "画幅", "帮我画", "出图",
                "作画", "画给", "帮忙画", "画下", "画两", "作图", "出张图",
                "描画",
                "描き", "描け", "描く", "描い"});
        const bool create = drawing || has({
            "make", "create", "generate", "design", "render", "produce", "animate", "i want",
            "i need", "i would like", "i'd love", "i'd like", "i’d love", "i’d like",
            "i would love", "give me", "could i have", "can i have", "can i get", "could i get",
            "deliver", "put together", "turn this", "i'm looking for", "i’m looking for",
            "i'd prefer", "i’d prefer", "can you give", "provide", "paint me", "please",
            "prepare", "build", "could you do", "do a", "send", "want a", "need a", "can you do",
            "can you put", "can you turn", "bring to life", "hand me", "set up",
            "制作", "生成", "请做", "做张", "做段", "做幅", "整张", "做套",
            "做出", "做成", "做下", "来段", "来幅", "做点", "给出", "帮忙",
            "做两", "发我", "能给", "需要一", "能做", "可否做", "我想", "给一",
            "一张", "一段", "做一", "做个", "帮我做", "设计", "画出", "来一",
            "来张", "来个", "出一", "给我", "想要", "我要", "请画", "创作",
            "输出", "作成", "出个", "呈现", "想看", "我需要", "麻烦", "帮我来",
            "来份", "给张", "一幅", "请给", "画一", "希望",
            "作って", "作れ", "作り", "作る", "出して", "描い", "つくって",
            "欲しい", "ほしい", "頼み", "くれる", "お願い", "ください",
            "にして", "もらえ", "つくり", "仕上げて", "頼む", "頼め", "下さい",
            "見たい", "用意し", "依頼し"});
        // A source photo used to make a clip does not imply that the user
        // also requested a new standalone picture.
        const bool separate = has({
            "separate", "independent", "as well", "also", "and a", "and an", "and one", "two files",
            "另做", "另外", "再给", "各一", "再来", "分别", "两份", "也要", "分开",
            "別々", "別ファイル", "それぞれ", "両方", "もう一つ", "それと"});
        if (drawing && (!motion || separate)) still = true;
        if (has({"profile pic", "a pic", "a print", "profile picture", "a badge", "key art",
                 "flat design", "a graphic", "a postcard", "头像图", "印刷版", "宣传照",
                 "アイコン用", "表紙用", "一枚ものの絵"}))
            still = true;
        if (has({
            "make it move", "animate this", "animate the", "animate my", "animate a",
            "这张图做成", "把图片变成",
            "この画像を動画", "写真を動か"}))
            still = false;
        if (!create || (web && !drawing &&
                        !has({
                            "create", "generate", "make", "design",
                            "生成", "制作", "设计", "做一", "做个", "创作", "作成",
                            "作って", "描いて"}))) {
            still = false;
            motion = false;
        }
        const bool no_still = has({
            "no additional picture", "no extra image", "without a separate image",
            "不用另外出图", "不必另外出图", "不另出图", "不用另画", "不另画", "不用单独出图",
            "no need for a picture", "no need for an image", "not a photograph",
            "no still", "no artwork", "no image", "without an image", "no picture", "no poster",
            "no photo", "no illustration", "no thumbnail", "no separate still",
            "do not make an image", "don't make an image", "not a poster", "no cover",
            "without a still", "no static", "no drawing", "no separate image", "not a still",
            "not an image", "not a picture", "skip the picture", "skip the image", "only a video",
            "video only", "clip only", "just a video", "no separate artwork", "no stills",
            "without an illustration", "not a drawing", "not a photo", "only the movie",
            "no standalone", "no new image",
            "不要图", "不用图", "不要静", "不要画", "无需配图", "不要照片",
            "不用生成图片", "不需要图片", "别画", "不画", "不要配图",
            "只要视频", "只做视频", "只要动画", "动画就好", "只做短片",
            "图片不用", "静态图不用", "不做静态", "别再画", "不用出图",
            "别做图", "不必画", "不做图", "不再画", "静帧不要", "只有视频",
            "画像は不要", "画像はいら", "静止画は不要", "静止画なし",
            "静止画にはしなく", "静止画は作ら", "絵は不要", "絵はいら",
            "静止画はいら", "画像なし", "動画だけ", "動画のみ",
            "静止画にしなく", "絵はなし", "画像はなし", "絵は要りません",
            "画像は要ら", "静止画は要ら", "写真は不要", "絵は作ら"});
        const bool no_motion =
            has({
                "not a moving", "no need for video", "no need for a clip", "no need for animation",
            "no video", "no animation", "no clip", "without video", "without animation",
                "not a video", "not a clip", "skip the animation", "skip the video", "not animated",
                "still only", "image only", "only a still", "just a still", "no motion",
                "no moving", "no film", "no animated", "no movies", "without moving",
                "do not animate", "don't animate", "not a movie", "no loop", "not moving",
                "no need for a video", "no need to animate",
                "不要视频", "不需要视频", "无需视频", "别做视频", "不用视频",
                "不做视频", "不要短片", "不要做视频", "不要做成视频",
                "别做动画", "别生成视频", "不要动画", "不需要动画",
                "不要动图", "只要图片", "只要静", "不用做成视频",
                "不用做视频", "不需要做视频", "别做成视频", "别加动画",
                "无需动画", "不要做动画", "视频不要", "不用动", "不要片头",
                "不用短片", "不需要短片", "视频就不用", "不必做视频",
                "不要做成动图",
                "動画は不要", "動画はいら", "動画にはしなく", "動画は作ら",
                "動画にしない", "動画にはせず", "動画なし", "映像は不要",
                "アニメーションは不要", "画像だけ", "静止画のみ",
                "静止画だけ", "動かさない", "動画はなし", "動かさなく",
                "映像はいら", "動画にはしない", "映像はなし", "動画は要り",
                "動画は要ら", "動画にする必要は"});
        image = !no_still && (still || (drawing && no_motion) || has({"image_generate"}));
        video = !no_motion && (motion || has({"video_generate"}));
    }

    int score(Text name, int fallback) const {
        bool offer;
        if (name == "image_generate")
            offer = image;
        else if (name == "video_generate")
            offer = video;
        else if (name == "web_search")
            offer = web;
        else if (name == "page_read")
            offer = page;
        else
            return fallback;
        return offer ? 64 + fallback : 0;
    }
};

} // namespace vey_tools_detail
