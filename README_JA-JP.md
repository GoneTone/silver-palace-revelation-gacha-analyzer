![撃幕分析 for 白銀の城](docs/images/play-store/feature-graphic-ja.png)

# 白銀の城撃幕分析ツール Silver Palace Revelation Gacha Analyzer

[English](README.md) | [繁體中文](README_ZH-HANT.md) | [简体中文](README_ZH-HANS.md) | 日本語

[![Crowdin](https://badges.crowdin.net/silver-palace-revelation-gacha-analyzer/localized.svg)](https://crowdin.com/project/silver-palace-revelation-gacha-analyzer)

白銀の城の撃幕履歴を分析するためのソフトウェアで、Windows と Android に対応しています。起動するだけで各種データがひと目で分かり、もう手計算は不要です。

Windows 版の仕組みは、「データ更新」を押すと、お使いのコンピューター上だけで動作するローカルのキャプチャプログラムを起動し、Windows のシステムプロキシを一時的にそのプログラムへ向けます。初回は、お使いのコンピューターにだけ存在するルート証明書を生成し、現在のユーザーの証明書ストアにインストールします（Windows の確認画面が表示されるので「はい」を押してください）。システム管理者権限は不要です。キャプチャプログラムが復号するのは白銀の城の抽選ドメイン（`*-gacha.silverpalacegame.com`）への通信だけで、ゲームで撃幕履歴を開いたときに送られるリクエストから、撃幕履歴の照会に必要なパラメーターを取り出します。これらのパラメーターは公式の撃幕履歴 API に使用されます。その他の通信は復号せずそのまま転送します。そのため、更新を押した後にゲーム内で撃幕履歴を開いて初めてキャプチャできます。すべてのカードプールをキャプチャするか、「完了して取得開始」またはキャンセルを押すと、直ちにキャプチャを停止してシステムプロキシを元に戻します。

Android 版の仕組みは、「データ更新」を押すと、スマートフォン上でローカルの転送プロキシを起動し、root またはシステム標準の「ワイヤレス デバッグ」を使って、スマートフォンのシステムプロキシを一時的にそのプロキシへ向けます。このプロキシがブロックするのは白銀の城の抽選ドメイン（`*-gacha.silverpalacegame.com`）への通信だけで、その他の通信は復号せずそのまま転送します。通信がブロックされると、ゲームに「ウェブページへのアクセス不可」というエラーページが表示され、そこに撃幕履歴の照会用 URL が含まれています。アプリはゲーム画面上のこの URL を読み取るだけで、変更せずにそのまま使って照会パラメーターを取得します。キャプチャが終わると直ちにシステムプロキシを元に戻して接続を切断し、ワイヤレス デバッグを本アプリがオンにした場合はオフに戻します。

初めて「データ更新」を押すと、あなたの完全な撃幕履歴を読み込みます。これには少し時間がかかる場合があります。完了するとデータはお使いのデバイス内に保存されるため、次回ソフトウェアを起動する際にデータの読み込みを待つ必要がなくなります。その後、新しいデータを取得したいときは「データ更新」を押すだけです。ソフトウェアは以前に取得した照会パラメーターを記憶しており、使えるならそのまま再利用し、毎回取得し直す必要はありません。照会パラメーターが失効している場合は、ゲームで撃幕履歴をもう一度開いて再取得するようお願いします。

ご安心ください。本ソフトウェアはいかなるゲームファイルも改ざんせず、ゲームのメモリーを読み取ったり改ざんしたりすることもなく、ゲーム自体の動作にも影響を与えません。Windows 版はキャプチャ中に白銀の城の抽選ドメインへの通信だけを復号して照会パラメーターを取得し（その他すべての通信は復号せずそのまま転送します）、Android 版は白銀の城の抽選ドメインへの通信をブロックし、ゲームのエラーページに表示される URL を読み取るだけで、通信を復号することは一切ありません。そのため、アカウントが BAN される心配はありません。もし BAN された場合は、別の原因ではないかをご検討ください。私たちのせいにしないでください。

## 多言語対応

本ソフトウェアを各国語へ翻訳するご協力をお願いします。

<https://crowdin.com/project/silver-palace-revelation-gacha-analyzer>

## ソフトウェアのダウンロード

<a href="https://play.google.com/store/apps/details?id=tw.reh.silverpalace.gacha"><img src="https://play.google.com/intl/en_us/badges/static/images/badges/ja_badge_web_generic.png" alt="Google Play で手に入れよう" height="80"></a> <a href="https://github.com/GoneTone/silver-palace-revelation-gacha-analyzer/releases/latest"><img src="docs/images/ja-JP/download-windows.svg" alt="Windows 版をダウンロード" height="80"></a>

Windows 版はインストールや実行時にウイルス対策ソフトによってブロックされることがあります。これは、本ソフトウェアがローカルのルート証明書を自ら生成してインストールし、更新を押した際にシステムプロキシを一時的に変更して、白銀の城の抽選ドメインへの HTTPS 通信を復号するためです。こうした挙動（ルート証明書のインストール、システムプロキシの変更、HTTPS 通信の復号）はマルウェアと似ているため、特に誤検知されやすくなっています。しかし本ソフトウェアが復号するのは白銀の城の抽選ドメインだけで、キャプチャが終わるとすぐにプロキシを元に戻し、証明書はお使いのコンピューターに留まり、オープンソースなのでソースコードをご自身で確認できます。正常に実行できない場合は、ウイルス対策ソフトを無効にしてから実行してみてください。本ソフトウェアは無害であることを保証します。

<sub>Google Play および Google Play ロゴは Google LLC の商標です。</sub>

### 他のゲームに対応したバージョンもあります

- 鳴潮：<https://github.com/GoneTone/wuthering-waves-convene-gacha-analyzer>
- 原神：<https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer>
- 今後さらに多くのゲームに対応するかもしれません...

## 使い方

### Windows

1. 白銀の城を起動します（まだ撃幕履歴は開かないでください）。
2. 本ソフトウェアを開いて「データ更新」を押します。ソフトウェアがローカルのキャプチャプログラムを起動し、システムプロキシを一時的に変更します（初回は Windows がルート証明書のインストールの確認画面を表示するので「はい」を押してください）。
3. ゲームに戻って撃幕履歴を開き、「撃幕タイプ」のプルダウンの各項目を一度ずつ切り替えます。キャプチャできたカードプールにはソフトウェアの画面でチェックが付きます。
4. すべてのカードプールにチェックが付くと、ソフトウェアが自動でキャプチャを停止し、システムプロキシを元に戻してデータの取得を開始します。ゲームに表示されないカードプールがある場合（例：Debut Performance は 50 回引くとゲームに表示されなくなります）は、「完了して取得開始」を押してください。その後再び更新したいときは手順 2 を繰り返すだけで、以前取得してまだ有効な照会パラメーターはそのまま再利用されます。

### Android

1. 初めて「データ更新」を押すと、root 化された端末は root をそのまま使います。それ以外の端末では、システム標準の「ワイヤレス デバッグ」の設定をアプリが案内します。画面の案内に従って一度ペア設定してください（Android 11 以降、Wi‑Fi への接続、通知の許可が必要です）。以降はアプリがワイヤレス デバッグを自動でオン／オフします（一部の端末ではアプリがこの権限を取得できないため、ご自身でオン／オフするよう案内します）。Android 8 以降が必要で、Android 10 以前の端末は root 化されている必要があります。初回はアプリが「ゲーム内表示」をオンにするよう案内します。オンにするとキャプチャ中にゲーム画面上に「取得しました」などが表示されます。スキップした場合はスマホの振動で確認できます。
2. 「データ更新」を押したらゲームに切り替えて撃幕履歴を開き、「撃幕タイプ」のプルダウンで各カードプールを順番に切り替えます。ゲーム内に「ウェブページへのアクセス不可」と表示されますが、正常です。切り替えるたびに「取得しました」の表示かスマホの振動を待ってから、次へ切り替えてください。
3. すべてのカードプールを取得したら、アプリに戻ると自動でデータの取得を開始します。ゲームに表示されないカードプールがある場合（例：Debut Performance は 50 回引くとゲームに表示されなくなります）は、アプリに戻って「完了して取得開始」を押してください。

## 機能と特長

- Windows と Android に対応
- 照会パラメーターを自動取得し、URL を手動で貼り付ける必要はありません。Windows 版はシステムプロキシとローカルのルート証明書を使い、白銀の城の抽選ドメインへの通信だけを復号します。Android 版は root またはワイヤレス デバッグでシステムプロキシを一時的に設定し、白銀の城の抽選ドメインへの通信だけをブロックして、ゲームのエラーページに表示される URL を読み取ります
- グローバルサーバーに対応（中国サーバーには現在未対応）
- すべてのカードプールを網羅：期間限定演目、期間限定モノローグ、常設演目、常設モノローグ、Debut Performance
- 複数アカウント（UID）管理：エイリアスのカスタマイズ、ドラッグでの並べ替え、ワンクリック切り替え
- 新旧データを自動でマージし、過去の記録を上書きしません。公式の履歴が古くなって消えても、記録は失われません
- 総取得数および ★5 / ★4 / ★3 の件数と割合の統計
- ★5 と ★4 それぞれの天井プログレスバー。天井まで残り何回かを表示
- ★5 / ★4 の平均排出回数の統計（カードプールごとおよび全体）
- カードプールごとの ★5 タイムライン
- 期間限定カードプールの UP 統計：天井カウントは前回の UP から数え、前回の ★5（すり抜け含む）からの回数と UP の平均排出回数も表示。レアリティ分布では UP と非 UP の件数と割合も表示します（期間限定カードプールのみ）。各カードプールページ、総合データページ、シェア画像のいずれにも表示されます
- ★5 一覧：これまでに引いたすべての重複しない ★5 を横並びで表示し、それぞれに累計回数のバッジを付け、クリックで詳細を表示。各カードプールページ、総合データページ、シェア画像のいずれにも表示されます
- カードプールごとの最高レアリティ件数を比較する棒グラフ
- レアリティ分布の円グラフ
- タイプ分布の円グラフ
- 履歴テーブル：複数列ソート、キーワード検索（名前による）、レアリティとアイテムタイプでの絞り込み、ページネーション
- アイテムアイコンの自動取得（出典：[sp.csxylic.com](https://sp.csxylic.com/)、非公式ファンサイト）：キャラクターとモーティヴのいずれにもアイコンがあり、テーブル、タイムライン、★5 一覧に対応するアイコンを表示します
- アイテムをクリックして詳細を表示：キャラクターは称号、属性、身分、ロール、紹介、各衣装の立ち絵を表示。モーティヴは対応する身分、メインステータス、ストーリー、初期と解明のイラストを表示します。画像はコピーや保存ができ（Android 版では直接共有も可能）、シルバーパレス Wiki へワンクリックで移動できます
- ワンクリックでシェア画像を生成（ダーク / ライトテーマ、UID をすべて表示するか先頭 3 桁のみ残してマスクするかを選択可能）。クリップボードへのコピーや PNG ファイルとしての保存ができ、Android 版ではシステムの共有機能で直接共有することもできます
- アカウントデータを JSON でエクスポート / インポート
- クラウド同期：ご自身の Google アカウントを連携すると、撃幕履歴が自動的に Google ドライブへバックアップされ、複数のデバイス間で同期されます。アカウント削除時にクラウドからも削除するよう選択できます
- ダーク / ライトテーマの切り替え
- 多言語対応（[翻訳にご協力ください](https://crowdin.com/project/silver-palace-revelation-gacha-analyzer)）
- 設定で画面上の UID マスク（先頭 3 桁のみ表示）を有効にでき、プライバシーを保護します
- 起動時に自動で新バージョンをチェック。設定ページから手動で実行することもできます（Android 版は Google Play で更新）
- すべてのデータは既定でローカルに留まり、アップロードされません。クラウド同期は任意機能で、有効にした場合もご自身の Google ドライブにのみバックアップされます
- Android 版には AdMob のネイティブ広告が表示されます（同意が必要な地域では事前に同意を求めます）。Windows 版に広告はありません

## スクリーンショット

### Windows

![総合データページ](docs/images/ja-JP/windows/1.png)
![期間限定演目ページ](docs/images/ja-JP/windows/2.png)
![期間限定モノローグページ](docs/images/ja-JP/windows/3.png)
![アイテム詳細の表示](docs/images/ja-JP/windows/4.png)
![シェア画像の生成設定](docs/images/ja-JP/windows/5.png)
![シェア画像](docs/images/ja-JP/windows/6.png)
![ゲームで撃幕履歴が開かれるのを待機](docs/images/ja-JP/windows/7.png)
![設定ページ](docs/images/ja-JP/windows/8.png)

### Android スマートフォン

<p>
<img src="docs/images/play-store/screenshots/ja/phone/1.png" alt="総合データページ" width="24%">
<img src="docs/images/play-store/screenshots/ja/phone/2.png" alt="期間限定演目ページ" width="24%">
<img src="docs/images/play-store/screenshots/ja/phone/3.png" alt="★5 タイムラインと ★5 一覧" width="24%">
<img src="docs/images/play-store/screenshots/ja/phone/4.png" alt="期間限定モノローグページ" width="24%">
<img src="docs/images/play-store/screenshots/ja/phone/5.png" alt="アイテム詳細の表示" width="24%">
<img src="docs/images/play-store/screenshots/ja/phone/6.png" alt="シェア画像の生成設定" width="24%">
<img src="docs/images/play-store/screenshots/ja/phone/7.png" alt="ゲームで撃幕履歴が開かれるのを待機" width="24%">
<img src="docs/images/play-store/screenshots/ja/phone/8.png" alt="設定ページ" width="24%">
</p>

### Android タブレット

<p>
<img src="docs/images/play-store/screenshots/ja/tablet-10/1.png" alt="総合データページ" width="49%">
<img src="docs/images/play-store/screenshots/ja/tablet-10/2.png" alt="期間限定演目ページ" width="49%">
<img src="docs/images/play-store/screenshots/ja/tablet-10/3.png" alt="★5 タイムラインと ★5 一覧" width="49%">
<img src="docs/images/play-store/screenshots/ja/tablet-10/4.png" alt="期間限定モノローグページ" width="49%">
<img src="docs/images/play-store/screenshots/ja/tablet-10/5.png" alt="アイテム詳細の表示" width="49%">
<img src="docs/images/play-store/screenshots/ja/tablet-10/6.png" alt="シェア画像の生成設定" width="49%">
<img src="docs/images/play-store/screenshots/ja/tablet-10/7.png" alt="ゲームで撃幕履歴が開かれるのを待機" width="49%">
<img src="docs/images/play-store/screenshots/ja/tablet-10/8.png" alt="設定ページ" width="49%">
</p>

## 開発

### 前提条件

- Windows 版は Windows 上でビルドします。Android 版には別途 [Android Studio](https://developer.android.com/studio)（Android SDK）が必要です
- [Flutter SDK](https://docs.flutter.dev/install)（バージョンは `.fvmrc` を参照、[FVM](https://fvm.app/) でのインストールを推奨）
- [Rust toolchain](https://rustup.rs/)（stable）
- `flutter doctor` を実行し、不足しているツールを指示に従って補ってください

### ソースコードの取得と依存関係のインストール

```bash
git clone https://github.com/GoneTone/silver-palace-revelation-gacha-analyzer.git
cd silver-palace-revelation-gacha-analyzer
flutter pub get
```

Rust は `flutter run` / `flutter build` の際に `rust_builder/` の cargokit によって自動でコンパイルされるため、手動で `cargo build` する必要はありません（ただし事前に Rust toolchain のインストールが必要です）。

### 開発モードでの実行

```bash
flutter run -d windows        # Windows
flutter run -d <device id>    # Android の実機またはエミュレーター（ID は flutter devices で確認）
```

### クラウド同期の認証情報（任意）

クラウド同期（Google ドライブへのバックアップ）には Google OAuth 認証情報が必要です。未設定でも他の機能には一切影響せず、設定ページのクラウド同期欄に未設定の案内が表示されるだけです。

自分のビルドで有効にするには：

1. [Google Cloud Console](https://console.cloud.google.com/) でプロジェクトを作成し、**Google Drive API** を有効化、OAuth 同意画面を設定（スコープ：`.../auth/drive.appdata` と `email`）し、「**デスクトップ アプリ**」タイプの OAuth クライアントを作成します。
2. プロジェクトルートに `secrets/cloud_sync_defines.json` を作成します（git 管理外）：

   ```json
   {
     "CLOUD_SYNC_CLIENT_ID": "あなたの client id",
     "CLOUD_SYNC_CLIENT_SECRET": "あなたの client secret"
   }
   ```

3. 実行時にこのファイルを渡します（JetBrains IDE では同梱の「main.dart (cloud sync + ads)」実行構成が使えます（後述の `secrets/ads_defines.json` も渡すため、両方のファイルが必要です）。`build_release.ps1` はパッケージ時に自動検出します）：

   ```bash
   flutter run -d windows --dart-define-from-file=secrets/cloud_sync_defines.json
   ```

4. Android でも同じ `secrets/cloud_sync_defines.json` を使いますが、**同じ** Google Cloud プロジェクトに「**Android**」タイプの OAuth クライアントを追加で作成してください。パッケージ名は `tw.reh.silverpalace.gacha`、SHA-1 には APK に署名する鍵のフィンガープリントを指定します（開発用の debug 鍵は `keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android` で確認できます）。このクライアントの ID を設定ファイルに入れる必要はありません。Google がパッケージ名と署名で照合します。デスクトップ用クライアントと同じプロジェクトでないと、スマホと PC で別々の同期ファイルを読み書きすることになります。

   ```bash
   flutter run -d <デバイス ID> --dart-define-from-file=secrets/cloud_sync_defines.json
   ```

### 広告 ID（任意、Android）

Android のネイティブ広告の AdMob ID もビルド時に注入し、ソースコードには書きません。自分のビルドで本番広告を配信するには、プロジェクトルートに `secrets/ads_defines.json` を作成し（git 管理外）、クラウド同期の設定ファイルと一緒に渡します：

```json
{
  "ADMOB_APP_ID": "ca-app-pub-xxxxxxxxxxxxxxxx~yyyyyyyyyy",
  "ADMOB_NATIVE_UNIT_ID": "ca-app-pub-xxxxxxxxxxxxxxxx/wwwwwwwwww"
}
```

```bash
flutter run -d <device id> --dart-define-from-file=secrets/cloud_sync_defines.json --dart-define-from-file=secrets/ads_defines.json
```

このファイルがない場合や release 以外のビルドでは、Google 公式のテスト広告 ID を使い、テスト広告のみ表示されます。

### Rust ↔ Dart ブリッジコードの生成

`rust/src/api/` 内の Rust 関数を変更した後、ブリッジコードを再生成します。初回利用前に codegen ツールをインストールしてください：

```bash
cargo install flutter_rust_bridge_codegen --version 2.12.0
```

以降は API を変更するたびに実行します：

```bash
flutter_rust_bridge_codegen generate
```

生成されたファイルは `lib/src/rust/` に配置されます。

### 本番版のビルド

Windows：

```bash
flutter build windows --release
```

出力：`build\windows\x64\runner\Release\`

Android：

```bash
flutter build apk --release        # 直接インストール用の APK
flutter build appbundle --release  # Google Play アップロード用の AAB
```

出力：`build/app/outputs/flutter-apk/app-release.apk`、`build/app/outputs/bundle/release/app-release.aab`

自分の鍵で署名するには、`android/key.properties`（git 管理外）に `storeFile`、`storePassword`、`keyAlias`、`keyPassword` を記入します。このファイルがない場合は debug 鍵で署名されます。

### テストの実行

```bash
flutter test
cargo test --manifest-path rust/Cargo.toml
```
