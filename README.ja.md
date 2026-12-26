# Vey

[English](README.en.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md)

Vey は会話を端末に保存する AI チャットアプリです。iPhone、iPad、Mac、Windows、Android に対応しています。使うモデルやツールを自分で選べます。Vey のアカウントは不要です。

<p align="center">
  <img src="docs/screenshots/android-ja-home.png" width="30%" alt="Vey で会話を始める">
  <img src="docs/screenshots/android-ja-calculator.png" width="30%" alt="ローカルデモでの計算結果">
  <img src="docs/screenshots/android-ja-appearance.png" width="30%" alt="言語、テーマ、文字サイズと間隔の設定">
</p>

Android 実機で撮影しました。会話には模擬サービスを使用し、計算には実際の電卓ツールを使用しています。 [Windows 画面のローカルプレビュー](docs/screenshots/windows-ja-home.png) · [以前の iPad シミュレーター](docs/screenshots/ipad-ja-home.jpg) · [以前の iPhone アイコン設定](docs/screenshots/iphone-ja-appearance.jpg) · [Mac](docs/screenshots/mac-ja-home.png) · [画像送信の確認](docs/screenshots/android-ja-consent.png)

## 1.5.0 プレビュー

通常のチャットで質問すると、モデルは利用可能なツールを組み合わせて回答できます。入力欄の「ツール」から一覧を確認し、個別にオフにできます。外部サービスが必要な機能は設定後に表示されます。一覧を開いてもモデルやコネクタへのリクエストは発生しません。

「思考の深さ」から、Apple デバイスでは「継続思考」、Android と Windows では「長時間の思考」を選んで長い回答の上限を設定できます。回答が完了すればその時点で終了します。端末ごとの機能や継続時の料金については[ツールと上限の説明](docs/sustained-turns.md)をご覧ください。

ホーム画面の見出しは文字のみにしました。標準のアクセント色は黒で、ダークモードでは白に変わります。「外観」から他の色も選べます。アプリアイコンとその選択肢は変わりません。

## Android 1.4.2

モデルを接続する前に「オフラインデモを試す」で、2 つの文章の長さを比べられます。`/total` でその会話の合計文字数を確認できます。デモは端末内のルールで動作します。計算機では `18 × 24` などの計算ができます。

「設定 → プライバシーポリシー」から、3 言語の全文をオフラインで読めます。AI の回答の下にある旗を押すと、[問題を報告](PRIVACY.ja.md)できます。確認した後に空のフォームが開き、会話が自動で添付されることはありません。[Google Play 向けのビルドと検証](platforms/android/PLAY.md)もご覧ください。

## 1.4.1 プレビュー

Apple デバイスでは下書きがあっても「＋ → リアルタイム音声」から通話画面を開けます。読み上げ中は同じボタンで停止でき、音声サービスの応答待ちもキャンセルできます。[音声と入力](docs/voice.md)で自動読み上げも選択できます。

画像と動画を同時に依頼する[9 件のテスト](tests/media-routing/README.md)で、両方の正しい許可要求に到達した件数が 1 件から 7 件に増えました。検証ではメディアを生成していません。[文書検索の比較](tests/document-benefit/README.md)と[採用を見送った圧縮実験](tests/document-references/README.md)も公開しています。

Apple 版では[通常の返信から HTML をキャンバスで開く](tests/apple-canvas/README.md)ことや、[自分の Sub2API ゲートウェイのキー管理を開く](docs/provider-sign-in.md)こともできます。

## 1.4 開発版

[モデルごとのコンテキスト上限](docs/context-windows.md)と最大 1,048,576 トークンの入力予算を設定できます。切り替えを有効にすると、履歴が収まらない場合に優先順で候補を提示します。確認した場合に限り、今回の応答で使用します。

[使用するツールと継続思考の上限](docs/sustained-turns.md)を設定できます。回答が完成するとすぐに終了します。応答の再開には追加料金がかかる場合があります。

[検索とページ取得に別々のサービスを選択](docs/web-routing.md)できます。Exa と Tavily は検索とリンクの読み込みに対応し、一時チャットでは Brave Search も利用できます。開発版の通常チャットではモードを切り替えずに公開資料を検索できます。公式 DeepSeek API のみを設定した場合は、同じアカウントでメッセージごとに有料検索と有料ページ取得を各 2 回まで実行できます。それぞれ個別に無効にできます。公開版に有料 API キーは含まれません。

[履歴を残すと正答は増えるか](tests/context-benefit/README.md)を架空の会話 18 件で比較しました。DeepSeek Flash は短い履歴で 6 件、長い履歴への切り替え後は 18 件正解しました。手動で全履歴を渡した場合も 18 件でした。Qwen3 0.6B はどの条件でも正解が 2 件でした。

## 1.3.1 の新機能

調査を始める前に、分析ごとの出力上限、推論設定、予定リクエスト数を確認できます。Apple デバイスでは、ライブラリの文書を最大 8 件まで選択し、その後のライブラリ検索も選んだ文書だけに限定できます。[調査計画の使い方](docs/research-plans.md) · [統合指示の比較](tests/research-attribution/README.md)

## 1.3 の新機能

複数のプラグインカタログを併用できます。専用キーで[端末内のテキストモデルに接続](docs/local-chat.md)できます。ローカルチャットとその分岐からオンラインのモデルに切り替える場合は、新しいチャットを開始してください。待機中にメモを変更または無効化すると、次の送信前に再確認します。[日中両言語の検索テスト](tests/apple-recall/localized/followup/README.md)と[処理中の変更テスト](tests/apple-evidence/README.md)もご覧ください。

[第 2 回の意思決定テスト](docs/decision-replication.md) · [6 問の並列調査・逐次調査・単一回答の比較](tests/research-schedules/README.md)

## 1.2 の新機能

リサーチでは1〜3件の調査項目を設定し、実際に渡した抜粋を確認できます。回答に含めたメモリを開き、内容を修正したり無効にしたりできます。推論のスライダーには対応モデルのリクエスト設定が表示されます。[アイコンを変更できる条件](docs/icons.md)、[3言語の検索テスト](docs/recall-precision.md)、[クライアントの匿名比較](docs/initiative-trial.md)には、結果と課題を掲載しています。

## 最初のチャット

1. **設定 → サービス** で API 形式を選びます。OpenAI Responses、Chat Completions、Anthropic Messages、Gemini、DeepSeek などに対応しています。
2. 信頼できる API のベース URL、モデル ID、ご自身のキーを入力します。チャット製品の契約に API 利用が含まれない場合があります。公開版には利用枠、開発者のキー、推論サーバーは付属しません。
3. プロキシ欄を空にすると、端末の通常の通信経路を使います。サービスごとに HTTPS プロキシを指定することもできます。接続を確認してモデルを選びます。
4. メッセージを送ります。別の案を試すときは途中で会話を分岐できます。一時チャットは履歴やメモリに残りません。

会話のデータベースは端末に保存されます。オンラインサービスには、送信する指示と必要な文脈が渡ります。リサーチでは複数回のリクエストが発生し、通常の回答より料金がかかる場合があります。設定の前に[プライバシーに関する説明](PRIVACY.ja.md)をご確認ください。

## 設定できること

- 自動から最大まで思考の深さを選択できます。対応モデルでは標準パラメーターを使い、必要に応じて指示を補います。
- メモリ、ツールサーバー、リサーチを選択できます。質問に合わせてツールを絞り、ストリーミング中の先行実行は初期設定で無効にしています。
- サービスごとに経路、上限、通信量を確認できます。プロキシ認証に失敗した場合の直接再接続は明示的に設定します。
- 言語、配色、文字やガラス素材を変更できます。標準アイコンは手書きの v です。対応する OS では折りと花のアイコンも選べます。
- [公式カタログ](https://github.com/wxen/vey-plugins)、[Gitee ミラー](https://gitee.com/wxever/vey-plugins)、または互換リポジトリからコネクターを追加できます。Sub2API にはご自身のゲートウェイが必要です。

Apple 版では端末上の文書解析、文字認識、近くの端末との共有、キャンバス、任意の音声とメディアサービスも利用できます。Windows と Android は C++ の共通処理系と同梱の WebView UI を使います。詳しくは[プラットフォーム別の機能](docs/platforms.md)をご覧ください。

[エージェント設定](docs/agent-controls.md)では Apple 版のメモ検索、MCP のキーワード指定、進捗表示について説明します。[調査モードの比較](docs/research-quality.md)では所要時間、入力の量、回答の質を個別に検証しています。

暗号化ファイルと別のキーで[選択した内容を他の端末に移行](docs/transfer.md)できます。Apple 版では[他のアプリからファイルやリンクを受け取り](docs/apple-sharing.md)、確認してから下書きに追加できます。[ブラインド比較](docs/paired-clients.md)に最新の結果と限界を記載しています。

必要に応じて [Whisper と Pipecat のローカル音声サービス](examples/local-voice/README.md)を自分のコンピュータで実行できます。[音声認識の測定結果](examples/local-voice/measurements/README.md)には両モデルの処理時間、メモリ使用量、誤り率を掲載しています。macOS のローカル認識では簡体字への変換も選べます。[変換前後の測定結果](examples/local-voice/measurements/zh-hans/README.md)を掲載しています。

Apple Silicon Mac では別途ダウンロードする[ローカルテキストサービス](examples/local-text/README.md)で Qwen3 0.6B を使えます。専用キーが必要です。[メモリ検索と実際の応答の比較](examples/local-text/measurements/README.md)もご確認ください。

## ビルド

Xcode で [Vey.xcodeproj](Vey.xcodeproj) を開き、iPhone と iPad では Vey、Mac では VeyMac を選びます。実機ではご自身の署名チームを指定します。公開版のビルドに非公開のプリセットは不要です。SDK のリビジョンは [vendor](vendor/sources.json) に記録しています。[Windows](platforms/windows/README.md) と [Android](platforms/android/README.md) の手順もご用意しています。

```sh
python3 scripts/vendor_sdks.py --check
scripts/test-store.sh
platforms/shared/tests/build.sh
```

[設計](docs/architecture.md) · [検証](docs/verification.md) · [クライアント調査](docs/client-research.md) · [SDK の管理](docs/maintenance.md) · [サポート](SUPPORT.md) · [セキュリティ](SECURITY.md)

## ライセンス

ソースコードは [MIT ライセンス](LICENSE) で公開しています。[第三者の権利](THIRD_PARTY.md)は各ライセンスに従います。Vey の名称、アイコン、描画コードは[権利を留保します](brand/NOTICE.md)。
