# Vey

[English](README.en.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md)

Vey 是一款本地优先的 AI 对话应用，支持 iPhone、iPad、Mac、Windows 和 Android。接入你自己的模型和工具，直接开口提问。会话保存在设备上，无需注册 Vey 账号。

[GitHub 下载](https://github.com/wxen/Vey/releases) · [Gitee 下载](https://gitee.com/wxever/app/releases) · [更新日志](CHANGELOG.md) · [平台支持](docs/platforms.md)

<p align="center">
  <img src="docs/screenshots/mac-zh-home.png" width="49%" alt="Mac 浅色外观下的新对话">
  <img src="docs/screenshots/ipad-zh-160.png" width="49%" alt="第十代 iPad 上的对话和侧边栏">
</p>

左侧为 Mac 真机，右侧为第十代 iPad 真机。Android 实机示例展示[本地计算对话](docs/screenshots/android-zh-chat.png)和[当前可用工具](docs/screenshots/android-zh-tools.png)。示例对话使用模拟模型。

## Vey 1.8.0 预览版

[选择安装包和核对校验值](docs/release-1.8.0.md) · [GitHub](https://github.com/wxen/Vey/releases) · [Gitee](https://gitee.com/wxever/app/releases)

发送前可以[只附上文件中的一段](docs/attachments.md)。在本机查到文档后半段的决定，把日期和限制条件一起选中，核对后再发送。

在最新一条符合条件的回复下打开[网页资料](docs/reply-sources.md)，可以区分哪些链接只出现在搜索结果里，哪些返回了正文。模型收到但没有列出网址的其他公开资料会单独显示。

点[查看表格](docs/reply-appearance.md#work-with-a-reply-table)，在本机筛选行、比较报价或按日期排序。复制和朗读保留原始顺序。

切换[已保存的普通对话](docs/message-actions.md#return-to-an-unfinished-message)后，回来可以接着写。未发送的文字只暂存到应用退出。调用远程工具前，Vey 还会先核对[二选一等参数要求](docs/chat-runtime.md#correct-a-tool-call)，让模型有机会先改正参数。

在“外观”里调整[正文强调](docs/reply-appearance.md)，可选标准、轻柔和仅标题，默认轻柔。分层清单会把子项排在对应的父项下，复制和导出仍保留原文。

回答里的[标题](tests/apple-markdown/README.md)只影响当前行。正文恢复常规字重，算式和金额保留原有符号。Apple 端可以[对照手改文字与重试结果](docs/voice.md#recover-a-dictation)，选好再放进草稿。Android 和 Windows 端可以原位再按一次朗读按钮停止播放，向上翻看旧消息时也能从聊天顶部停止。

[本机朗读](docs/voice.md#reading-formatted-replies)会读出链接标题，保留算式和代码，复制时仍提供原始 Markdown。回复里单独提到第 3 项和第 7 项时，显示和朗读都会保留这两个序号。

Apple 设备上，可以从消息菜单打开[选择文字](docs/message-actions.md)，跨段落、列表和表格连续选择，或切换到 Markdown 原文。切换会话或导出格式后，旧的读取结果会失效。

## Vey 1.9.0 · 开发构建 24

记得长回答中间的一句话，也能在本机[找到原消息](docs/history-search.md)，直接看匹配处的前后文。

在 Apple 设备上，发送文字附件时可以[只为本次回答带上对话中的更正](docs/note-scope.md#include-a-correction-with-one-text-file)。更正内容与消息正文分开。在安卓和 Windows 上，可以[核对随附件选中的其他记忆](docs/note-scope.md#review-a-correction-while-sending-a-text-file)，还没选中更正时可手动补上。

在安卓和 Windows 上，追问时没再提项目名，模型也可以[在回答过程中检索获准的笔记](docs/note-scope.md#let-the-model-search-during-a-reply)。如果只想保留首轮匹配，可在「工具」里关闭「对话中检索笔记」。

在构建 24 之后的源码中，Apple 设备也能在[设置 → 管理工具](docs/note-scope.md#choose-when-apple-devices-can-search-notes)里单独关闭「对话中检索笔记」。保留「已保存的笔记」即可继续使用首轮匹配。

构建 24 之后的源码支持在同一条消息内[减少重复的笔记正文](docs/note-scope.md#multiple-searches-for-the-same-note)。每次查询照常执行，下一条消息会重新查找。

模型读过一个网页，下一条消息又同时两次要求重读时，Vey 可以在本轮 DeepSeek 额度内[重新读取一次](docs/web-routing.md#a-pair-immediately-after-a-successful-read)。重读可能计费，安卓和 Windows 还可能增加一次模型请求。

等待较久时，[状态行](docs/chat-diagnostics.md#a-response-can-start-before-text-appears)会在确实收到后续数据后更新。它只说明发生了什么，不估算还要等多久。

先写下问题，再点开附件选[用问题定位](docs/attachments.md#find-a-passage-from-your-question)。Vey 会在本机找出最多三处相关段落。核对日期和例外条款后，点「仅附上选中内容」。如果之前已截取片段，定位范围就限于这段文字。

Apple 端在普通对话里会尽量告诉模型[附件预览是否省略了后文](docs/attachments.md#what-the-model-knows-about-a-long-attachment)。模型查找文档可能增加计费请求。同一份附件的多次查找结果放不下时，可以合并重叠原文。

在回复下方打开记忆，选择[「仅在此对话更正」](docs/note-scope.md)，其他对话仍可使用原记忆。在后来用到这条更正的回复下，也能查看原文并恢复。

同一批中完全相同的自动[搜索或读页](docs/web-routing.md#when-the-model-checks-the-same-source-again)可以共用一份结果。模型看完后再次请求时，只要额度允许，仍会重新获取资料。安卓和 Windows 在回复排版完成时，也会尽量[保留当前阅读位置和选中的文字](docs/reply-appearance.md#reading-while-the-answer-settles)。

## 上一预览版 · Vey 1.7.0

听写漏了一个词，可以回听原音再试。回复中途停顿，后续文字也能按顺序接上。普通对话里，模型可以把引用直接连到原始来源。

[选择安装包并核对 SHA-256](docs/release-1.7.0.md) · [录音和重试](docs/voice.md) · [搜索和网页读取](docs/web-routing.md)

两份 Android APK 都使用开发签名。标准版使用系统听写，Whisper 版支持本机转写和重试。Play 版签名不同，无法直接覆盖安装，请保留原有数据。Windows 便携 ZIP 未签名，运行需要 WebView2。Apple 端可用自己的签名团队从源码构建。

- iPhone、iPad 和 Mac 的[听写录音](docs/voice.md#recover-a-dictation)默认保存在本机。没听清或转写出错时，可以回听、换语言重试，再把确认过的文字放回草稿。你可以手动删除或自定保留时间。支持的 Nova-3 服务可选边说边显示文字，开启后会实时发送音频。
- 轻点空白处可以收起键盘，草稿保留。长按说话时可选择保持原高度或平滑收起。录音提示会避开按住输入框的手指。
- Android [离线转写版](platforms/android/whisper/README.md)会在普通对话中先保存录音，再在本机转写。点「最近录音」可以回听和重试。系统听写只返回文字。[Windows](platforms/windows/README.md) 可保存录音，并用已安装的语音包重试。
- 普通聊天可以[附上所引原始资料的链接](docs/web-routing.md#following-a-cited-record)。DeepSeek 搜索没有匹配结果、返回了条目但全部不可用，这两种情况会分别说明。
- 如果 DeepSeek Flash 用完了输出额度却没有返回正文，Vey 可根据服务报告[说明原因和调整方法](docs/chat-diagnostics.md#no-text-after-reasoning)。是否重发由你决定。
- 打开回复附带的笔记，点「此对话不使用」。想恢复时，在原处或笔记本点「允许在此对话使用」。[了解生效范围](docs/note-scope.md)

<details>
<summary>各平台的更多改动</summary>

- 在 Apple 设备上，允许读取日历前可以先看[开始、结束时间和 UTC 偏移](docs/chat-runtime.md#calendar-time-ranges-on-apple-devices)。开启诊断后，可在[详细信息](docs/chat-diagnostics.md#automatic-memory-on-apple-devices)里区分自动记忆已保存、主动跳过、重复或没有完整返回。
- 同一件事有不同版本时，可以[把标题复制到笔记正文](docs/note-scope.md#include-a-title-in-the-body)，让模型看到来源。保存前可以检查或撤销，之后改名不会改写正文。
- Android 和 Windows 也能[本机直接读页](docs/web-routing.md#read-on-this-device)。新配置使用符合条件的直连模型时，在普通对话里粘贴公开 HTTPS 文章链接即可，无需专用读页密钥。已有安装可在「工具 → 读取网页 → 本机直接读页」启用。
- Android 和 Windows 上使用符合条件的直连模型、尚未配置搜索服务时，可在「工具」里[启用 Tavily 免密搜索](docs/web-routing.md#try-search-without-a-key)。试用有额度限制，查询词会在搜索时发给 Tavily。关闭搜索后仍可保留本机读页。
- Android 和 Windows 默认开启「工具 → [读页失败时根据搜索结果作答](docs/web-routing.md#answer-from-search-results-if-reading-fails)」。符合条件的新对话首问中，若托管读页服务超时或域名解析失败，原模型可以根据已有摘要收尾，可能额外计费一次。回复开头会标明只取得了搜索摘要。在本机重新打开这条对话时，提示仍然可见。
- 在 Android 或 Windows 修改模型、密钥或代理后，可点「保存并使用」选定新线路，恢复可用工具。旧对话首次发给变更后的接收方时，仍会请你核对历史记录。
- Android 和 Windows 可在「记忆」中开启「允许此模型自动使用笔记」，减少同一模型和线路的重复确认。这项选择默认关闭，不会同时授权其他服务。
- [回复详情](docs/chat-diagnostics.md)分别显示模型可用的工具数、提出的调用次数和实际启动次数。联网后还可以分开看有多少次搜索返回了结果、有多少次读页取得了正文。Android 和 Windows 也能用一句固定样例「测试回复」，服务商可能计费。
- Android 和 Windows 的[请求详情](docs/chat-diagnostics.md#locate-a-delay-in-a-completed-reply)可以对照首次模型请求、工具提议和最终回复首段文字到达的时间。计时从发送前检查完成后开始，只在当前打开的对话中显示。
- Apple 内置读页工具可以[提取公开 PDF 的文字](docs/web-routing.md)，并标明是否只读到部分内容。编辑笔记时会先核对有没有更新的版本。

</details>

<details>
<summary>以前的版本</summary>

## 1.6.1 更新

- 修复 iPhone 回复后再次点输入框时，列表可能卡住的问题。Apple 端按到包节奏显示文字，Markdown 表格保留数字区间和乘法符号。
- 在 Apple 端打开「设置 → 服务」，点「测试回复」可以验证当前模型能否生成回答。测试只发送一句样例，不附聊天历史，服务商可能计费。
- 兼容的 Messages 接口可以设置[提示缓存](docs/chat-diagnostics.md)。自动模式可复用内置指令和工具定义，缓存对话内容需要单独开启。
- 汇总研究结果时，主模型可以引用实际收到的原始摘录，即使子报告漏掉了其中一份。剩余上下文不足以读页时，活动记录会说明原因。

## 1.6 的其他功能

- **直接提问。** 支持工具调用的模型可以在普通对话里组合[搜索和读网页](docs/web-routing.md)、计算等能力。点击输入框旁的「工具」就能查看或调整，不用先进入研究模式。
- **给长任务留出预算。** [持续思考](docs/sustained-turns.md)可以分别限制时长、输出和工具轮次。模型有答案就能提前结束。上下文紧张时，Vey 可以缩短公开网页的正文，保留来源并让模型收尾。
- **核对用量。** 消息详情分开展示服务商报告的缓存读取、新写入和普通输入。价格和缓存策略由服务商决定。[模型窗口和长上下文路由](docs/context-windows.md)与应用的输入预算可以分别设置。
- **回来接着看。** Apple 端会在应用关闭前为普通对话分别保留纯文字草稿。Windows 和 Android 加载更早的消息时会保持阅读位置。Android 渲染进程中断后可以重新打开对话，不会自动重发请求。

</details>

[语音和实时交流](docs/voice.md) · [研究计划](docs/research-plans.md) · [文档引用](tests/document-references/README.md) · [画布](tests/apple-canvas/README.md) · [Sub2API](docs/provider-sign-in.md)

## 开始第一段对话

1. 打开 **设置 → 服务**，选择接口格式。已支持 OpenAI Responses、Chat Completions、Anthropic Messages、Gemini 和 DeepSeek 等格式。
2. 填写可信的 API 根地址、模型 ID 和自己的密钥。聊天产品的订阅不一定包含 API 权限。公开版不附赠额度，也不预置开发者密钥或推理服务器。
3. 代理留空时使用设备原有的网络路径，也可以为某个服务单独填写 HTTPS 代理。检查连接后，在对话中选择模型。
4. 发送消息。想换个思路时，可以从之前的消息创建分支。临时对话不会写入本机会话历史或跨会话记忆。

会话数据库保存在本机。使用网络服务时，你选择发送的提示词和相关上下文会交给对应的服务商。研究模式可能发出多次请求，费用可能高于单次回答。配置服务前请阅读[隐私说明](PRIVACY.zh-CN.md)。

## 可调整的能力

- 从自动到最高档选择思考深度。不同档位可能共用同一参数或提示词。可以[核对所选模型的实际设置](docs/chat-diagnostics.md#check-what-the-effort-slider-changes)。
- 默认挂载已启用且可用的工具。可以单独关闭某项能力，或按原名排除 MCP 方法。流式增量执行默认关闭。
- 查看各项服务的代理、限额与用量。只有明确启用，代理认证失败时才允许直连重试。
- 调整语言、颜色、文字和玻璃材质。默认图标为手写 v，系统支持时可切换成双片 V 或花形。
- 从[官方插件库](https://github.com/wxen/vey-plugins)、[Gitee 镜像](https://gitee.com/wxever/vey-plugins)或兼容仓库安装声明式连接器。使用 Sub2API 需要自己的网关。

Apple 客户端还提供本地文档解析、图片文字识别、附近设备共享、画布和可选的实时语音与媒体服务。Windows 与 Android 使用共用的 C++ 调度模块，界面资源随应用一起安装。[平台清单](docs/platforms.md)说明了各端的具体差异和系统要求。

[代理与工具设置](docs/agent-controls.md)介绍记忆、MCP 筛选和进展说明。[运行机制](docs/chat-runtime.md)介绍路由、缓存用量以及工具循环何时结束。[移动端调研](docs/mobile-client-review.md)记录系统适配和待验证的细节。

你可以用加密文件和独立密钥[在设备间迁移副本](docs/transfer.md)。Apple 设备可以[接收其他应用分享的文件与链接](docs/apple-sharing.md)，核对后再添加到草稿。[客户端盲评报告](docs/paired-clients.md)记录了此前的逐题结果和适用范围。

可选的 [Whisper 与 Pipecat 本地语音组件](examples/local-voice/README.md)可单独运行在自己的电脑上。[语音识别对照](examples/local-voice/measurements/README.md)列出了两档模型的实测延迟、占用与错误率。macOS 本机服务还可选简体中文显示。可查看[转换前后的识别对照](examples/local-voice/measurements/zh-hans/README.md)。

可选的[本机文字服务](examples/local-text/README.md)可在一台 Apple Silicon Mac 上运行 Qwen3 0.6B，需另行下载和设置独立密钥。请先看[笔记检索与实际作答结果](examples/local-text/measurements/README.md)，了解小模型的能力边界。

## 构建

用 Xcode 打开 [Vey.xcodeproj](Vey.xcodeproj)。iPhone 与 iPad 选择 Vey，Mac 选择 VeyMac。真机构建请指定自己的签名团队。公开版构建不依赖任何私有预设。SDK 源码版本锁定在 [vendor](vendor/sources.json)。其他平台请参考 [Windows 构建说明](platforms/windows/README.md)和 [Android 构建说明](platforms/android/README.md)。

```sh
python3 scripts/vendor_sdks.py --check
scripts/test-store.sh
platforms/shared/tests/build.sh
```

[架构设计](docs/architecture.md) · [验证记录](docs/verification.md) · [客户端调研](docs/client-research.md) · [SDK 维护](docs/maintenance.md) · [使用帮助](SUPPORT.md) · [安全报告](SECURITY.md)

## 许可

源代码采用 [MIT 许可证](LICENSE)，第三方内容保留[原有许可](THIRD_PARTY.md)。Vey 商标、应用图标及其绘制代码[另行保留权利](brand/NOTICE.md)。
