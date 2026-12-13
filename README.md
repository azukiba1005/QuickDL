# QuickDL

Parabolic（`yt-dlp` GUI）に着想を得た、個人用の超ミニマル＆プロ仕様な macOS ネイティブ動画・音声ダウンローダーです。
macOS 標準の **Liquid Glass UI**（`.glassEffect()` / `GlassEffectContainer`）を採用し、普段は URL ペースト＋`Enter` またはブラウザ拡張のワンクリックで **MP4 / 4K優先** ダウンロードが即座に開始されます。

---

## 必要環境

- **macOS 26.0 以降** / Xcode 26 以降（Swift 6.0）
- **yt-dlp** および **ffmpeg**（`/opt/homebrew/bin` または `/usr/local/bin` から自動検出、未検出時はアプリ内で案内・手動パス指定可能）

```bash
brew install yt-dlp ffmpeg
```

---

## ビルドと起動

`QuickDL.xcodeproj` を Xcode で開いてビルド・実行（`⌘R`）してください。

```bash
open QuickDL.xcodeproj
```

> `project.yml` を編集して構成を再生成する場合は `xcodegen generate` を実行します。

---

## アプリ名・URLスキームの変更方法

後からアプリ名や URL スキームを変更したい場合は、`Config/AppBranding.xcconfig` の値を書き換えてリビルドするだけで、ウィンドウタイトル・メニューバー・`Info.plist`・URLスキーム受信設定のすべてに自動反映されます（ブラウザ拡張側は拡張機能の設定画面から URL スキーム名を変更できます）。

```ini
APP_DISPLAY_NAME = QuickDL
APP_BUNDLE_ID = com.personal.quickdl
APP_URL_SCHEME = quickdl
```

---

## ブラウザ拡張機能の導入手順（`extension/`）

事前に `./extension/package.sh` により各ブラウザ最適化版が `extension/dist/` に出力されています（`extension/` 直下の共通マニフェストでも動作します）。

### Chrome / Arc / Brave / Edge（Manifest V3）
1. `chrome://extensions` を開き、右上の「**デベロッパー モード**」を ON にします。
2. 「**パッケージ化されていない拡張機能を読み込む**」をクリックし、`extension/dist/chrome`（または `extension`）フォルダを選択します。
3. ツールバーにピン留めしてアイコンをワンクリックするか、ページ／動画リンク上で右クリック →「**QuickDLで即ダウンロード**」を選択すると、Mac アプリ側で即座にダウンロードが開始されます。

### Firefox（Manifest V3）
1. `about:debugging#/runtime/this-firefox` を開きます。
2. 「**一時的なアドオンを読み込む…**」をクリックし、`extension/dist/firefox/manifest.json`（または `extension/dist/quickdl-firefox.zip`）を選択します。

---

## 独自URLスキーム仕様

- **動画即ダウンロード（デフォルト: MP4 / 4K優先）**:
  `quickdl://download?url=<encoded_url>`
- **音声即ダウンロード（設定中の M4A / MP3 または format 指定）**:
  `quickdl://download?url=<encoded_url>&mode=audio`
  `quickdl://download?url=<encoded_url>&format=mp3`
- **プレイリスト個別選択シートを開く**:
  `quickdl://playlist?url=<encoded_url>`
