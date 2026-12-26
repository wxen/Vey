# Vey

[English](README.en.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md)

Vey 是一款以本机存储为基础的 AI 对话客户端，支持 iPhone、iPad、Mac、Windows 和 Android。你可以选择模型服务，决定哪些工具可以参与对话，并把会话保存在设备上。无需注册 Vey 账号。

<p align="center">
  <img src="docs/screenshots/android-zh-home.png" width="30%" alt="在 Vey 中开始对话">
  <img src="docs/screenshots/android-zh-calculator.png" width="30%" alt="本地演示对话中的计算器结果">
  <img src="docs/screenshots/android-zh-appearance.png" width="30%" alt="调整语言、主题、字号和间距">
</p>

以上画面截自安卓真机。示例对话使用模拟服务，计算由实际的本地工具完成。 [Windows 本地渲染预览](docs/screenshots/windows-zh-home.png) · [此前的 iPad 模拟器画面](docs/screenshots/ipad-zh-home.jpg) · [此前的 iPhone 图标选择](docs/screenshots/iphone-zh-appearance.jpg) · [Mac](docs/screenshots/mac-zh-home.png) · [图片发送确认](docs/screenshots/android-zh-consent.png)

## 1.5.0 预览版

在普通对话里直接提问，模型可以组合使用当前可用的工具。点输入框旁的「工具」可查看清单并单独关闭某项能力。需要外部服务的工具在配置好后才会出现。打开清单不会向模型或连接器发送请求。

从「思考深度 → 持续思考」可为长任务设置预算。回答完成就会停止。[工具与预算说明](docs/sustained-turns.md)介绍了各端支持的能力和续接费用。

首页保留文字问候，默认强调色为黑色，深色模式下自动变为白色。仍可在「外观」里自选配色。系统应用图标和可切换的图标方案保持不变。

## Android 1.4.2

不接入模型也能从欢迎页「体验离线演示」。输入两段文字即可比较长度，发送 `/total` 可统计本次对话的总字符数。演示使用本机规则。独立的计算器能直接计算 `18 × 24` 这样的算式。

在「设置 → 隐私政策」中可以离线阅读三种语言的完整政策。点击 AI 回复下方的旗帜可[举报不当内容](PRIVACY.zh-CN.md)。确认后才会打开空白表单，不会自动附带对话。另见 [Google Play 构建与验证](platforms/android/PLAY.md)。

## 1.4.1 预览版

在 Apple 设备上，输入草稿后仍可从「＋ → 实时语音」进入通话页。朗读中的消息会显示停止按钮，在等待网络语音返回时也能取消。[语音与输入](docs/voice.md)里还有可选的自动朗读。

一条消息可以同时请求图片和视频。在 [9 道成对任务](tests/media-routing/README.md)中，能同时提出两项正确授权请求的题目从 1 道增加到 7 道。测试没有执行媒体任务。另见[文档检索对照](tests/document-benefit/README.md)和[未通过的压缩实验](tests/document-references/README.md)。

在 Apple 客户端可以直接从[普通回复打开 HTML 画布](tests/apple-canvas/README.md)，也可以前往[自己的 Sub2API 网关管理密钥](docs/provider-sign-in.md)。

## 1.4 开发版

[为每个模型单独设置上下文窗口](docs/context-windows.md)，全局输入预算最高 1,048,576 个令牌。开启长上下文路由后，当前模型放不下时，Vey 会按优先级提出能容纳本轮内容的备选模型，确认后仅本轮生效。

[选择对话工具和持续思考预算](docs/sustained-turns.md)。模型完成回答就会停止。服务商可能对续接请求另行计费。

[分别选择搜索引擎和网页读取服务](docs/web-routing.md)。Exa 和 Tavily 都支持搜索与读取指定链接，临时对话还可选 Brave Search。开发分支的普通聊天可按需检索公开资料，无需切换模式。若仅配置官方 DeepSeek API，每条消息可通过该账号付费搜索最多两次、读取网页最多两次。两项都可单独关闭。公开版不附带付费密钥。

[多保留历史能改善回答吗？](tests/context-benefit/README.md) 在 18 道模拟对话题中，DeepSeek Flash 在短窗口下答对 6 道，经确认切换到长窗口后答对 18 道，与手动提供完整历史相同。Qwen3 0.6B 在三个条件下都只答对 2 道。

## 1.3.1 新功能

研究前可以核对每项分析的输出上限、思考参数和计划请求数。在 Apple 设备上，还可以为研究计划选择最多 8 份知识库文档，后续查库也只使用这些文档。[研究计划说明](docs/research-plans.md) · [汇总措辞测试](tests/research-attribution/README.md)

## 1.3 新功能

现在可以并用多个插件目录。用独立密钥[接入这台设备上的文字模型](docs/local-chat.md)，本机对话和分支不会自动切换到联网模型。要回到联网服务，请新开对话。等待期间修改或撤回笔记，Vey 会在继续请求前复核。详见[中日文检索测试](tests/apple-recall/localized/followup/README.md)和[请求中的笔记变更](tests/apple-evidence/README.md)。

[第二轮决策盲评](docs/decision-replication.md) · [6 个任务实测并行、串行和单次回答](tests/research-schedules/README.md)

## 1.2 新功能

研究模式可以设置一至三个问题，并回看实际发送的资料摘录。点开回答下方的记忆，可直接更正或停用。思考滑块支持预览兼容模型的接口参数。另见[图标切换条件](docs/icons.md)、[三语检索实验](docs/recall-precision.md)和[最新客户端盲评](docs/initiative-trial.md)，包括失分题和测试范围。

## 开始第一段对话

1. 打开 **设置 → 服务**，选择接口格式。已支持 OpenAI Responses、Chat Completions、Anthropic Messages、Gemini 和 DeepSeek 等格式。
2. 填写可信的 API 根地址、模型 ID 和自己的密钥。聊天产品的订阅不一定包含 API 权限。公开版不附赠额度，也不预置开发者密钥或推理服务器。
3. 代理留空时使用设备原有的网络路径，也可以为某个服务单独填写 HTTPS 代理。检查连接后，在对话中选择模型。
4. 发送消息。想换个思路时，可以从之前的消息创建分支。临时对话不会写入本机会话历史或跨会话记忆。

会话数据库保存在本机。使用网络服务时，你选择发送的提示词和相关上下文会交给对应的服务商。研究模式可能发出多次请求，费用可能高于单次回答。配置服务前请阅读[隐私说明](PRIVACY.zh-CN.md)。

## 可调整的能力

- 从自动到最高档选择思考深度。已识别的模型优先使用原生参数，必要时辅以提示词。
- 按需开启记忆、工具服务和研究模式。客户端根据问题选择工具，流式增量调用默认关闭。
- 查看各项服务的代理、限额与用量。只有明确启用，代理认证失败时才允许直连重试。
- 调整语言、颜色、文字和玻璃材质。默认图标为手写 v，系统支持时可切换成双片 V 或花形。
- 从[官方插件库](https://github.com/wxen/vey-plugins)、[Gitee 镜像](https://gitee.com/wxever/vey-plugins)或兼容仓库安装声明式连接器。使用 Sub2API 需要自己的网关。

Apple 客户端还提供本地文档解析、图片文字识别、附近设备共享、画布和可选的实时语音与媒体服务。Windows 与 Android 使用共用的 C++ 调度模块，界面资源随应用一起安装。[平台清单](docs/platforms.md)说明了各端的具体差异和系统要求。

[代理与工具设置](docs/agent-controls.md)介绍 Apple 端的笔记检索、MCP 关键词筛选和进展说明。[研究模式对照实验](docs/research-quality.md)分别记录了耗时、上下文用量和答案质量。

你可以用加密文件和独立密钥[在设备间迁移副本](docs/transfer.md)。Apple 设备可以[接收其他应用分享的文件与链接](docs/apple-sharing.md)，核对后再添加到草稿。[客户端盲评报告](docs/paired-clients.md)列出了最新的逐题结果和局限。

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
