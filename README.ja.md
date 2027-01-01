# Vey

[English](README.en.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md)

Vey は iPhone、iPad、Mac、Windows、Android に対応した AI チャットアプリです。使うモデルとツールを自分で選び、会話を端末に保存できます。Vey のアカウントは不要です。

[GitHub から入手](https://github.com/wxen/Vey/releases) · [Gitee から入手](https://gitee.com/wxever/app/releases) · [変更履歴](CHANGELOG.md) · [対応環境](docs/platforms.md)

<p align="center">
  <img src="docs/screenshots/mac-ja-home.png" width="49%" alt="Mac のライトモードで新しいチャットを開いた画面">
  <img src="docs/screenshots/ipad-ja-160.png" width="49%" alt="第10世代 iPad の会話画面とサイドバー">
</p>

左は Mac、右は iPad（第10世代）の実機画面です。Android の実機例では、[計算を使った会話](docs/screenshots/android-ja-chat.png)と[利用可能なツール](docs/screenshots/android-ja-tools.png)を確認できます。会話例には模擬モデルを使っています。

## Vey 1.8.0 プレビュー版

[パッケージの選択とチェックサムの確認](docs/release-1.8.0.md) · [GitHub](https://github.com/wxen/Vey/releases) · [Gitee](https://gitee.com/wxever/app/releases)

送信前に[添付ファイルの一部だけを選択](docs/attachments.md)できます。文書の後半にある決定を端末で検索し、日付や条件を含めてから送信内容を確認できます。

直近の回答に[ウェブ資料](docs/reply-sources.md)が表示されたら、検索結果だけに含まれたリンクと、本文を取得したページを確認できます。モデルに渡した他の公開資料は別の欄に表示します。

[表を開く](docs/reply-appearance.md#work-with-a-reply-table)と、端末上で行を絞り込んだり、料金や日付で並べ替えたりできます。コピーと読み上げには元の順序を使います。

[保存済みの通常のチャット](docs/message-actions.md#return-to-an-unfinished-message)を切り替えても、アプリを終了するまでは書きかけの文章をそのまま続けられます。外部ツールの実行を求める前に、Vey は[引数の組み合わせ](docs/chat-runtime.md#correct-a-tool-call)を確認し、必要に応じてモデルに修正を促します。

「外観」の[本文の強調](docs/reply-appearance.md)は標準、控えめ、見出しのみの 3 段階です。初期設定は控えめです。入れ子のリストは親項目ごとにまとまり、コピーや書き出しでは原文を維持します。

回答の[見出し](tests/apple-markdown/README.md)に続く本文を通常の太さで表示し、金額や計算式の記号を保ちます。Apple 端末では、[修正した文章と再試行の結果](docs/voice.md#recover-a-dictation)を見比べてから下書きに追加できます。Android と Windows では、同じ読み上げボタンをもう一度押すか、チャット上部の停止ボタンを押して読み上げを止められます。

[端末の読み上げ](docs/voice.md#reading-formatted-replies)ではリンクの表示名を読み、数式やコードをそのまま残します。コピーした内容は元の Markdown のままです。項目 3 と 7 を抜き出した回答でも、表示と読み上げの両方で元の番号を保ちます。

Apple 端末ではメッセージの操作から[テキストを選択](docs/message-actions.md)を開き、段落やリスト、表をまたいで選択できます。元の Markdown への切り替えにも対応しています。会話や書き出し形式を変更すると、以前の読み込み結果は破棄されます。

## Vey 1.9.0 · 開発ビルド 24

長い返信の途中にある言葉から[以前のメッセージを検索](docs/history-search.md)できます。端末内で検索し、該当箇所の前後を表示します。

Apple デバイスでは、テキストファイルの送信時に[このチャットでの修正を今回の回答にだけ含める](docs/note-scope.md#include-a-correction-with-one-text-file)ことができます。修正した内容はメッセージ本文とは別に渡されます。Android と Windows では、[添付時に選ばれたメモを確認](docs/note-scope.md#review-a-correction-while-sending-a-text-file)し、必要な場合に今回だけ修正を追加できます。

Android と Windows では、続けて質問するときにプロジェクト名を省いても、モデルが[回答中に許可されたメモを検索](docs/note-scope.md#let-the-model-search-during-a-reply)できます。初回の照合だけを使うには、ツールで「チャットで保存メモを検索」をオフにします。

ビルド 24 より後のソースでは、Apple 端末でも[設定 → ツールを管理](docs/note-scope.md#choose-when-apple-devices-can-search-notes)から「チャットで保存メモを検索」を個別にオフにできます。「保存したメモ」をオンのままにすると、初回の照合は続きます。

ビルド 24 より後のソースでは、同じメッセージ内で[複数の検索が同じメモを返した場合](docs/note-scope.md#multiple-searches-for-the-same-note)、本文の重複を減らせます。次のメッセージでは改めて検索します。

ページを一度読んだモデルが次のメッセージで同じページを二度求めた場合、DeepSeek の残りの回数内で[一度読み直す](docs/web-routing.md#a-pair-immediately-after-a-successful-read)ことができます。読み直しに料金がかかることがあり、Android と Windows ではモデルへのリクエストも一回増える場合があります。

最初の文章が届くまで時間がかかるときは、追加のデータを受け取った時点で[ステータス表示](docs/chat-diagnostics.md#a-response-can-start-before-text-appears)が変わります。残り時間の推測は表示しません。

質問を入力してから添付ファイルを開き、[質問から探す](docs/attachments.md#find-a-passage-from-your-question)を選びます。端末上で最大 3 か所の候補を表示します。日付や例外を確認してから「選択した部分だけ添付」を押してください。すでに抜粋を選んでいる場合は、その範囲だけを検索します。

Apple 版の通常のチャットでは、[長い添付ファイルのプレビュー](docs/attachments.md#what-the-model-knows-about-a-long-attachment)に続きがあることを、入力に余裕があればモデルに伝えます。検索に伴い有料のリクエストが増える場合があります。同じファイルの検索結果が収まらないときは、重複する箇所をまとめられます。

回答の下にあるメモの一覧から、[今のチャットだけで内容を訂正](docs/note-scope.md)できます。ほかのチャットでは元のメモを引き続き使えます。訂正を使った回答から元の内容を確認し、元に戻せます。

同時に提案された同じ[ウェブ検索やページ取得](docs/web-routing.md#when-the-model-checks-the-same-source-again)では、結果を共有できます。モデルが結果を見た後で再度依頼すれば、残りの回数の範囲で最新の情報を取得します。Android と Windows では、対応する文章の整形が完了したときに[読んでいる位置や選択範囲](docs/reply-appearance.md#reading-while-the-answer-settles)を保ちます。

## 前のプレビュー版 · Vey 1.7.0

音声入力で聞き取りにくい箇所があれば、録音を聞き直して再試行できます。回答の表示が途中で止まっても、続きは順番どおりに届きます。通常のチャットでも、モデルが引用した資料をリンクから開けます。

[ダウンロードと SHA-256 の確認](docs/release-1.7.0.md) · [録音と再試行](docs/voice.md) · [検索とウェブページの読み取り](docs/web-routing.md)

Android の両 APK には開発用署名が付いています。標準版ではシステムの音声入力を使います。Whisper 版は端末で文字起こしをやり直せます。Play 版とは署名が異なるため、上書きできません。元のデータは残しておいてください。Windows のポータブル ZIP は未署名で、WebView2 が必要です。Apple 版はご自身の署名チームでソースからビルドできます。

- iPhone、iPad、Mac の[音声入力の録音](docs/voice.md#recover-a-dictation)は端末に保存されます。聞き直し、言語を変えて再試行し、確認したテキストを下書きに戻せます。削除するまで残すか、保存期間を指定できます。対応する Nova-3 でリアルタイム表示をオンにすると、話している間に音声を送ります。
- 余白をタップしても下書きは消えません。長押し中にキーボードの高さを維持するか、なめらかに閉じるかを選べます。録音状態は指の上に表示されます。
- Android の[オフライン版](platforms/android/whisper/README.md)では、通常のチャットで音声入力すると録音を端末に保存してから文字に起こします。「直前の録音」で再生や再試行ができます。システムの音声入力で取得するのはテキストのみです。[Windows](platforms/windows/README.md) では保存した録音とインストール済みの音声パックで再試行できます。
- 通常のチャットで[引用元のページへのリンク](docs/web-routing.md#following-a-cited-record)を示せます。DeepSeek の検索で該当する結果がない場合と、結果がすべて利用できない場合を区別します。
- DeepSeek Flash が出力枠をすべて推論に使った場合、Vey は[上限と変更方法](docs/chat-diagnostics.md#no-text-after-reasoning)を案内できます。再送するかどうかは自分で決められます。
- 回答に含まれたメモの一覧から「このチャットでは使わない」を選べます。元に戻すには、同じ一覧かノートブックで「このチャットで許可」を選びます。[適用範囲](docs/note-scope.md)

<details>
<summary>各プラットフォームの変更点</summary>

- Apple デバイスでは、カレンダーの読み取りを許可する前に[開始・終了時刻と UTC オフセット](docs/chat-runtime.md#calendar-time-ranges-on-apple-devices)を確認できます。診断をオンにすると、[詳細](docs/chat-diagnostics.md#automatic-memory-on-apple-devices)で自動メモリの保存、見送り、重複、応答の中断を区別できます。
- 同じ話題について複数のメモがある場合は、[タイトルを本文に追加](docs/note-scope.md#include-a-title-in-the-body)して出典を明示できます。保存前に取り消すことができ、後からタイトルを変えても本文は変わりません。
- Android と Windows でも[端末で直接ウェブページを読み取れます](docs/web-routing.md#read-on-this-device)。新規設定で対象のモデルに直接接続する場合、チャットに公開 HTTPS リンクを貼り付けるだけで利用できます。既存の設定では「ツール → ウェブページの読み取り → この端末で直接読み取る」を選びます。
- Android と Windows で対象のモデルに直接接続し、検索サービスが未設定の場合は「ツール」から [Tavily のキーなし検索を有効にする](docs/web-routing.md#try-search-without-a-key) を選べます。試用には上限があり、検索時に検索語が Tavily に送られます。検索だけをオフにして端末での読み取りを続けられます。
- Android と Windows では「ツール → [ページ取得に失敗したら検索結果から回答](docs/web-routing.md#answer-from-search-results-if-reading-fails)」が初期設定でオンです。対象のチャットの最初の質問で読み取りサービスのタイムアウトや名前解決に失敗した場合、同じモデルが抜粋を使って回答できます。モデルへのリクエストが 1 回追加で課金される場合があります。検索結果の抜粋だけを取得したことが回答の先頭に表示されます。同じ端末でチャットを開き直しても、この表示は残ります。
- Android と Windows でモデル、キー、プロキシを変更したら、「保存して使う」で新しい接続先を選択できます。既存の履歴を変更後の送信先に初めて渡す際には確認が必要です。
- Android と Windows では「メモリ」で「このモデルでメモの自動利用を許可」をオンにすると、同じモデルと経路での確認を減らせます。初期設定はオフで、他のサービスへの許可にはなりません。
- [回答の詳細](docs/chat-diagnostics.md)で、提示されたツール数、モデルが提案した呼び出し回数、実際に開始した回数を確認できます。ウェブツールを使った場合は、検索で結果が得られた回数とページの本文を取得した回数も別々に表示します。Android と Windows でも定型文で「応答をテスト」できます。料金がかかる場合があります。
- Android と Windows の[リクエスト詳細](docs/chat-diagnostics.md#locate-a-delay-in-a-completed-reply)で、最初のリクエストの準備、ツール呼び出しの提案、最終回答の冒頭の受信までの時間を確認できます。送信前の確認が終わった時点から計測し、開いているチャットにのみ表示します。
- Apple 版の内蔵リーダーは[公開 PDF からテキストを抽出](docs/web-routing.md)し、一部しか読めなかった場合はその旨を表示します。メモを編集する際は、先に別の変更が保存されていないか確認します。

</details>

<details>
<summary>以前のバージョン</summary>

## 1.6.1 の更新内容

- iPhone で返信後に入力欄をタップすると会話の表示が止まることがある問題を修正しました。Apple 版は受信間隔に合わせて本文を表示し、Markdown 表で数値の範囲や掛け算の記号を保持します。
- Apple 版の「設定 → サービス」にある「応答をテスト」で、モデルが回答を生成できるか確認できます。送信するのは短い例文だけで、会話履歴は含みません。料金が発生する場合があります。
- 対応する Messages 接続では[プロンプトキャッシュ](docs/chat-diagnostics.md)を選択できます。自動では内蔵の指示とツール定義を再利用できます。チャットの内容を含めるには明示的な設定が必要です。
- 調査結果をまとめる際、個別の報告に載らなかった資料でも、最終回答のモデルに届いた原文の抜粋は引用できます。残りの入力枠が足りずページを開けない場合は、アクティビティに理由が表示されます。

## 1.6 のその他の機能

- **そのまま質問。** 対応モデルは通常の会話で[ウェブ検索とページの確認](docs/web-routing.md)、計算を組み合わせられます。入力欄の「ツール」で設定を変更できます。リサーチモードへの切り替えは不要です。
- **長い作業の上限を設定。** [継続思考](docs/sustained-turns.md)では時間、出力、ツールの実行回数を個別に指定できます。答えが出た時点で終了できます。入力の余裕が少なくなると、公開ページの出典を残して本文を短くし、回答に移れます。
- **利用量を確認。** サービスから報告されたキャッシュの読み取り、書き込み、通常の入力を分けて表示します。料金とキャッシュの扱いはサービスによって異なります。[モデルごとの上限と切り替え](docs/context-windows.md)は、アプリの入力上限とは別に設定できます。
- **途中から再開。** Apple 版はアプリを閉じるまで、通常の会話ごとにテキストの下書きを保持します。Windows と Android では過去のメッセージを読み込んでも閲覧位置が保たれます。Android で表示処理が停止した場合は、リクエストを再送せずに画面を開き直せます。

</details>

[音声とライブ機能](docs/voice.md) · [リサーチの計画](docs/research-plans.md) · [文書の参照](tests/document-references/README.md) · [キャンバス](tests/apple-canvas/README.md) · [Sub2API](docs/provider-sign-in.md)

## 最初のチャット

1. **設定 → サービス** で API 形式を選びます。OpenAI Responses、Chat Completions、Anthropic Messages、Gemini、DeepSeek などに対応しています。
2. 信頼できる API のベース URL、モデル ID、ご自身のキーを入力します。チャット製品の契約に API 利用が含まれない場合があります。公開版には利用枠、開発者のキー、推論サーバーは付属しません。
3. プロキシ欄を空にすると、端末の通常の通信経路を使います。サービスごとに HTTPS プロキシを指定することもできます。接続を確認してモデルを選びます。
4. メッセージを送ります。別の案を試すときは途中で会話を分岐できます。一時チャットは履歴やメモリに残りません。

会話のデータベースは端末に保存されます。オンラインサービスには、送信する指示と必要な文脈が渡ります。リサーチでは複数回のリクエストが発生し、通常の回答より料金がかかる場合があります。設定の前に[プライバシーに関する説明](PRIVACY.ja.md)をご確認ください。

## 設定できること

- 思考の深さを自動から最高まで選べます。複数の段階で同じ設定値や指示を使うことがあります。[モデルに送る設定の確認方法](docs/chat-diagnostics.md#check-what-the-effort-slider-changes)をご覧ください。
- 設定済みで利用できるツールは通常の会話に含まれます。機能ごとの無効化や、元の名前による MCP メソッドの除外が可能です。ストリーミング中の先行実行は初期設定で無効です。
- サービスごとに経路、上限、通信量を確認できます。プロキシ認証に失敗した場合の直接再接続は明示的に設定します。
- 言語、配色、文字やガラス素材を変更できます。標準アイコンは手書きの v です。対応する OS では折りと花のアイコンも選べます。
- [公式カタログ](https://github.com/wxen/vey-plugins)、[Gitee ミラー](https://gitee.com/wxever/vey-plugins)、または互換リポジトリからコネクターを追加できます。Sub2API にはご自身のゲートウェイが必要です。

Apple 版では端末上の文書解析、文字認識、近くの端末との共有、キャンバス、任意の音声とメディアサービスも利用できます。Windows と Android は C++ の共通処理系と同梱の WebView UI を使います。詳しくは[プラットフォーム別の機能](docs/platforms.md)をご覧ください。

[エージェント設定](docs/agent-controls.md)ではメモリ、MCP の絞り込み、進捗表示を説明します。[実行の仕組み](docs/chat-runtime.md)では経路、キャッシュの利用量、ツール呼び出しの終了条件を扱います。[モバイル版の調査](docs/mobile-client-review.md)では OS との連携と検証項目を紹介します。

暗号化ファイルと別のキーで[選択した内容を他の端末に移行](docs/transfer.md)できます。Apple 版では[他のアプリからファイルやリンクを受け取り](docs/apple-sharing.md)、確認してから下書きに追加できます。[ブラインド比較](docs/paired-clients.md)には以前の検証結果とその限界を記載しています。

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
