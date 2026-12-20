# QuickDL

[日本語](README.md) | **English**

A minimal yet pro-grade **native macOS video & audio downloader** inspired by Parabolic (`yt-dlp` GUI).

- **Zero-Setup All-in-One Experience**: Standalone `yt-dlp` and `ffmpeg` binaries are automatically downloaded and verified on first launch—no Homebrew or Python installation required.
- **Instant High-Quality Downloads**: **Paste URL + `Enter`** or **single-click the companion browser extension** to start **Video (`MP4` / 4K-priority)** or **Audio (`M4A` / `MP3`)** downloads right away.
- **Zero-Prompt Cookie Bridging**: Securely syncs logged-in site cookies from your browser extension via a local loopback bridge (`127.0.0.1:49275`), enabling members-only and age-restricted downloads without macOS Keychain prompts or browser confirmation popups.
- **Native macOS Design**: Supports **macOS 14 Sonoma and later**, featuring native **Liquid Glass UI** on macOS 26+ with seamless Material fallback on macOS 14–15.

---

## Table of Contents

- [Installation (3 Quick Steps)](#installation-3-quick-steps)
- [Key Features](#key-features)
- [Usage Guide](#usage-guide)
- [Troubleshooting](#troubleshooting)
- [Automation & Custom URL Scheme Reference](#automation--custom-url-scheme-reference)
- [Data Storage & Filename Templates](#data-storage--filename-templates)
- [For Developers (Building from Source, DMG Packaging & Structure)](#for-developers-building-from-source-dmg-packaging--structure)
- [Disclaimer](#disclaimer)

---

## Installation (3 Quick Steps)

**System Requirements**: macOS 14.0 (Sonoma) or later (Apple Silicon & Intel)

> *Note: In-app UI labels are currently localized in Japanese; key labels are noted in parentheses below for convenience.*

### Step 1. Install the Mac App
1. Download the latest **`QuickDL-<VERSION>.dmg`** from [GitHub Releases](https://github.com/azukiba1005/QuickDL/releases/latest) and open it.
2. Drag **`QuickDL.app`** into your **`Applications`** folder.

> **If macOS warns that the developer cannot be verified on first launch:**  
> **Right-click `QuickDL.app` in `Applications` → click "Open"** (or click **Open Anyway** under **System Settings > Privacy & Security**). Alternatively, clear the quarantine attribute in Terminal:
> ```bash
> xattr -cr /Applications/QuickDL.app
> ```

### Step 2. Launch Once (Automatic Tool Setup)
Open `QuickDL.app` once:
- If `yt-dlp` or `ffmpeg` is not yet installed, QuickDL automatically downloads and verifies official standalone binaries into its managed app support directory (existing Homebrew installations are also detected automatically).
- Launching the app starts the local browser bridge (`127.0.0.1:49275`) and registers the `quickdl://` URL scheme with macOS.

### Step 3. Install the Companion Browser Extension (Recommended)
Installing the bundled browser extension enables 1-click downloads from any video page and automatically syncs logged-in cookies.

1. In QuickDL, open **Settings (`設定`, `⌘,`) > Cookie**.
2. Click **Export Browser Extension Folder… (`ブラウザ拡張フォルダを書き出す…`)** and choose a destination (such as `Downloads`) to export the **`QuickDL-Extension`** folder.
3. Load the extension into your browser:

#### Chrome / Vivaldi / Arc / Brave / Edge
1. Navigate to `chrome://extensions` (works in Vivaldi and other Chromium browsers as well).
2. Turn **Developer mode** **ON** in the top-right corner.
3. Click **Load unpacked** in the top-left corner and select the exported **`QuickDL-Extension/chrome`** folder.
4. Pin the QuickDL icon to your toolbar for 1-click access.

#### Firefox / Floorp
1. Navigate to `about:debugging#/runtime/this-firefox`.
2. Click **Load Temporary Add-on…** and select **`QuickDL-Extension/firefox/manifest.json`** (or **`quickdl-firefox.zip`**).

---

## Key Features

### 1. Frictionless One-Action Downloads
- **Paste URL + `Enter`**: Immediately enqueues downloads using the versatile default profile (**Video / MP4 / 4K-priority / QuickTime-compatible**).
- **1-Click Audio Extraction**: Click the audio button next to the URL bar to save **Audio-only (`M4A` / `MP3`)** with embedded cover art and chapter markers.
- **Drag & Drop / Smart Clipboard Detection**: Drop URLs or links directly onto the window, or let QuickDL detect copied media URLs and display a non-intrusive 1-click download banner (toggleable anytime from the toolbar).
- **Menu Bar Resident Mode**: Close the main window while keeping QuickDL active in the menu bar to submit URLs and check live progress from a compact popover.

### 2. Zero-Prompt Extension Cookie Bridge
- **Automatic Cookie Sync Across Major Browsers**: The companion Manifest V3 extension securely transfers logged-in cookies for the active site (YouTube, Niconico, X, etc.) over `127.0.0.1:49275`, merging and caching them per domain with strict `0600` permissions.
- **No Keychain or Confirmation Popups**: Download members-only, age-restricted, and login-gated videos seamlessly across **Vivaldi, Floorp, Chrome, Firefox, Arc, Brave, and Edge** without macOS Keychain password prompts or browser "Open QuickDL?" dialogs (if the app is closed, `quickdl://wakeup` wakes it automatically).

### 3. Pro-Grade Advanced Options
- **Container Formats**:
  - **Video**: `MP4`, `MKV`, `WEBM`
  - **Audio-Only**: `M4A`, `MP3`, `WAV`, `FLAC`
- **Resolution Cap & Video Codec Priority**:
  - Max Resolution: `4K (2160p)`, `1440p (WQHD)`, `1080p (FHD)`, `720p (HD)`, `Best (Uncapped)`
  - Codec Priority: `QuickTime-Compatible (H.264/AAC)`, `H.264 Fixed`, `HEVC (H.265)`, `AV1`, `VP9`, `Resolution-First (VP9/AV1 included)`
- **Time-Range Clipping (`--download-sections`)**: Save only a specific segment by specifying start/end timestamps (e.g., `00:01:00` – `00:02:30`), with an optional frame-accurate cut mode (`--force-keyframes-at-cuts`).
- **Metadata & Subtitles**: Embed thumbnails (cover art), embed chapter markers, and fetch subtitles (`Japanese`, `English`, `Japanese + English`, or `All`) either as `.srt` files or embedded directly inside the video container.

### 4. Interactive Playlist Selector
- Automatically detects pure playlist URLs and opens an interactive selection sheet (also accessible anytime via Advanced Options or the browser extension).
- Filter videos by title or uploader, toggle individual entries with checkboxes, pick your target format/resolution, and enqueue them all at once.

### 5. Parallel Queue Management & 1-Click History Re-download
- **Concurrent Queue**: Run `1–8` simultaneous downloads (default: `3`) with real-time percentage, speed, and ETA indicators. Supports pause, resume, cancel, retry, Finder reveal, direct playback, and full `yt-dlp` execution log inspection on errors.
- **Searchable History**: Automatically logs completed tasks. Search by title, uploader, URL, or format, and re-download any past item **with its exact original options** in a single click.

### 6. Managed Binary Updates, Self-Updater & Native Help
- **1-Click `yt-dlp` Updates**: Keep up with upstream video site changes by updating `yt-dlp` and `ffmpeg` in one click under **Settings (`設定`) > Tools (`ツール`)**.
- **Built-In Self-Updater**: Automatically checks GitHub Releases on launch (or manually) to download and install new `.dmg` releases from inside the app.
- **In-App Native Help Window (`⌘?`)**: Open **Help > QuickDL Help** or click the `?` toolbar button for a searchable 2-pane guide with direct actions for exporting the browser extension, copying URL scheme templates, and updating `yt-dlp` / `ffmpeg`.
- **Full Native Menu Bar & Keyboard Shortcuts**: Complete macOS menu bar localization (`ja` / `en`) with rich keyboard shortcuts for instant clipboard video/audio downloads (`⇧⌘V` / `⌥⌘V`), URL bar focus (`⌘N` / `⌘L`), batch queue pause/resume/retry/clear (`⌥⌘P` / `⌥⌘R` / `⇧⌘K`), and quick switching for concurrency limits, audio formats, and Cookie sources.

---

## Usage Guide

### Downloading in the Mac App
1. **Quick Download**: Paste a video URL into the top bar and press `Enter` (**MP4 / 4K-priority**), or click the audio button beside it for quick audio extraction.
2. **Advanced Options (`詳細オプション`)**: Expand **Advanced Options (`詳細オプション`)** below the input bar to customize format, codec, clipping timestamps, and subtitles. *(While expanded, pressing `Enter` in the URL field applies the expanded options.)*
3. **Open Completed Files**: Click the folder icon on any completed item to **Reveal in Finder**, or the play icon to **Open in Default Player**.

### Downloading from the Browser Extension
- **Toolbar Icon Click**:
  - By default, clicking the toolbar icon starts an **instant MP4 / 4K-priority download** without interrupting playback and flashes a green `✓` badge.
  - Right-click the extension icon and open **Options** to choose from three click behaviors:
    1. **Instant Video Download (`MP4 / 4K-priority`)** — *Default*
    2. **Instant Audio Download (`M4A / MP3`)**
    3. **Show Popup Menu** (choose Video, Audio, or Playlist Selector each time)
      - *In Popup mode, you can also click **Sync This Site's Cookies Only (`このサイトのCookieだけ同期`)** to cache your login session in QuickDL without starting a download.*
- **Right-Click Context Menu**:
  - Right-click anywhere on a page, media link, or selected URL text to trigger:
    - Instant Video Download (`QuickDLで即ダウンロード`)
    - Instant Audio Download (`QuickDLで音声ダウンロード (M4A/MP3)`)
    - Select Playlist Videos (`QuickDLでプレイリスト動画を選択…`)

### Members-Only & Login-Required Videos (Cookie Settings)
By default, **Settings (`設定`) > Cookie > Source (`読み込み元`)** is set to **Auto-Sync from Browser Extension (`ブラウザ拡張から自動同期（推奨）`)**. Cookies synced when dispatching from the extension are cached per domain and automatically reused even when you paste URLs directly into the Mac app later.

If you prefer reading cookies directly from a local browser profile (`--cookies-from-browser`) without the extension, switch the source under **Settings (`設定`) > Cookie**:
- **Chrome / Vivaldi / Arc / Brave / Edge**: Allow macOS Keychain (`* Safe Storage`) access when prompted on first run.
- **Firefox / Floorp**: Automatically reads cookies from your local profile without Keychain prompts.
- **Safari**: Grant **Full Disk Access** to `QuickDL.app` under **System Settings > Privacy & Security > Full Disk Access**.
- **Custom `cookies.txt`**: Select any Netscape-format `cookies.txt` file directly.

### Updating QuickDL and `yt-dlp`
- **Update QuickDL**: Go to **Settings (`設定`) > General (`一般`) > Check for Updates… (`アップデートを確認…`)**.
- **Update `yt-dlp` / `ffmpeg`**: Go to **Settings (`設定`) > Tools (`ツール`) > Update Managed Binaries (`アプリ管理バイナリを最新版に更新`)**.

---

## Troubleshooting

- **Downloads suddenly fail due to upstream video site changes**
  - Open **Settings (`設定`) > Tools (`ツール`)** and click **Update Managed Binaries (`アプリ管理バイナリを最新版に更新`)** (or run `brew upgrade yt-dlp` if using Homebrew).
  - Click **Detailed Log (`詳細ログ`)** on any failed row to inspect or copy the full `yt-dlp` error output.
- **`yt-dlp` or `ffmpeg` is shown as "Not Detected" (`未検出`)**
  - Open **Settings (`設定`) > Tools (`ツール`)** and click **Fetch Latest Managed Binaries (`アプリ管理バイナリを最新版で取得`)**. For custom installations, click **Browse… (`参照…`)** or **Re-detect Binaries (`バイナリを再検出`)**.
- **Selected 4K, but the saved MP4 is 1080p**
  - The default codec mode (**QuickTime-Compatible H.264/AAC**) prioritizes H.264 streams for out-of-the-box QuickTime Player compatibility—and platforms like YouTube often cap H.264 at 1080p.
  - To prioritize 4K resolution, expand **Advanced Options (`詳細オプション`)** and change **Video Codec (`映像コーデック`)** to **Resolution-First (`解像度最優先 (VP9/AV1含む)`)**, `VP9`, or `AV1`.
- **Clicking the browser extension does not trigger QuickDL or apply cookies**
  1. Ensure `QuickDL.app` has been launched at least once.
  2. Under **Settings (`設定`) > Cookie**, check that the local bridge indicator (`127.0.0.1:49275`) is green (click **Restart (`再起動`)** if stopped) and the source is set to **Auto-Sync from Browser Extension (`ブラウザ拡張から自動同期（推奨）`)**.
  3. Open the extension's **Options** page, confirm **Auto-send Cookies (`Cookieを自動送信する（推奨）`)** is enabled and the URL scheme is `quickdl`, then click **Test App Connection (`アプリ接続テスト`)**.

---

## Automation & Custom URL Scheme Reference

QuickDL registers a custom URL scheme (default: `quickdl://`), allowing external launchers like **Raycast, Alfred, Apple Shortcuts, and shell scripts** to enqueue downloads directly.

### Endpoints

| Action | URL Pattern |
| :--- | :--- |
| **Instant Video Download** (Default: MP4 / 4K-priority) | `quickdl://download?url=<encoded_url>` |
| **Instant Audio Download** (Configured quick audio format) | `quickdl://download?url=<encoded_url>&mode=audio` |
| **Download with Explicit Format & Resolution** | `quickdl://download?url=<encoded_url>&format=mkv&resolution=1080` |
| **Download with Explicit Audio Format** | `quickdl://download?url=<encoded_url>&format=mp3` |
| **Open Playlist Selection Sheet** | `quickdl://playlist?url=<encoded_url>` |
| **Background Wakeup & Local Bridge Startup** | `quickdl://wakeup` |

### Query Parameters

| Parameter | Accepted Values | Description |
| :--- | :--- | :--- |
| `url` | `https://...` *(required)* | Target video or playlist URL (percent-encoding recommended) |
| `mode` | `video`, `audio` | Media type (`format` takes precedence if both are provided) |
| `format` | `mp4`, `mkv`, `webm`, `m4a`, `mp3`, `wav`, `flac` | Explicit output container format |
| `resolution` | `2160`, `1440`, `1080`, `720`, `best` | Maximum video height cap |
| `playlist` | `select`, `1`, `true` | Forces opening the playlist selection sheet even on `/download` |

Example CLI invocation:
```bash
open "quickdl://download?url=https%3A%2F%2Fwww.youtube.com%2Fwatch%3Fv%3DdQw4w9WgXcQ&format=mp4&resolution=2160"
```

---

## Data Storage & Filename Templates

### Application Data Directory
Settings, history, managed CLI binaries, and cached extension cookies are stored under:

```text
~/Library/Application Support/com.personal.quickdl/
├── settings.json    # User preferences
├── history.json     # Download history records
├── bin/             # Managed standalone yt-dlp & ffmpeg binaries
└── Cookies/         # Domain-merged browser extension cookies (0700 / 0600 permissions)
```

### Filename Templates
Under **Settings (`設定`) > General (`一般`)**, you can customize the `yt-dlp` output template (default: `%(title)s.%(ext)s`) or pick a preset:
- `%(title)s.%(ext)s` — Title only (Default)
- `%(uploader)s - %(title)s.%(ext)s` — Uploader - Title
- `%(upload_date)s_%(title)s.%(ext)s` — Upload Date_Title
- `%(title)s [%(id)s].%(ext)s` — Title with Video ID

---

## For Developers (Building from Source, DMG Packaging & Structure)

### Build Requirements

| Component | Requirement |
| :--- | :--- |
| **OS** | macOS 14.0 (Sonoma) or later |
| **Toolchain** | Xcode 26.0 or later (Swift 6.0) |
| **Optional Tool** | `xcodegen` (when regenerating `.xcodeproj` from `project.yml` or running `package_dmg.sh`) |

### Building & Testing in Xcode
```bash
# Open in Xcode to Build & Run (⌘R) or run Unit Tests (⌘U)
open QuickDL.xcodeproj

# Regenerate QuickDL.xcodeproj after editing project.yml
xcodegen generate

# Rebuild unpacked & zipped browser extension packages (extension/dist/)
./extension/package.sh
```

### Packaging a Distributable DMG
`scripts/package_dmg.sh` builds the browser extensions, compiles a clean Release build, bundles the extensions inside the `.app`, signs & verifies the bundle, and creates a compressed `.dmg` at `dist/QuickDL-<VERSION>.dmg`:

```bash
# Local / ad-hoc signed DMG build
bash scripts/package_dmg.sh

# Universal Binary + Developer ID signing + Apple Notarization
ARCHS="arm64 x86_64" \
CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
NOTARY_PROFILE="QuickDLNotary" \
bash scripts/package_dmg.sh
```

### Rebranding (App Name, Bundle ID & URL Scheme)
All branding identifiers are centralized in `Config/AppBranding.xcconfig`. Edit these values and rebuild to update the window title, menu bar label, `Info.plist`, registered URL scheme, and GitHub Releases update repository across the app:

```ini
APP_DISPLAY_NAME = QuickDL
APP_BUNDLE_ID = com.personal.quickdl
APP_URL_SCHEME = quickdl
APP_GITHUB_REPO = azukiba1005/QuickDL
APP_VERSION = 1.0.0
APP_BUILD_NUMBER = 5
```

> If you customize `APP_URL_SCHEME`, update the **URL Scheme Name (`MacアプリのURLスキーム名`)** in the browser extension's Options page to match.

### Project Structure

```text
.
├── Config/
│   └── AppBranding.xcconfig       # Centralized app name, Bundle ID, URL scheme, and version
├── QuickDL/
│   ├── App/                       # App entry point, AppState, and global constants
│   ├── Models/                    # Data models for tasks, settings, history, options, and cookies
│   ├── Services/                  # yt-dlp runner, parser, queue, local extension bridge, auto binary installer
│   │   └── Update/                # GitHub Releases update checker & in-app DMG self-updater
│   ├── Views/                     # Liquid Glass SwiftUI views (with macOS 14 Material compatibility)
│   └── Resources/                 # Info.plist, Entitlements, and Assets.xcassets
├── QuickDLTests/                  # Swift Testing / XCTest unit test suite
├── extension/                     # Companion Chrome / Vivaldi / Firefox / Floorp extension (Manifest V3)
│   ├── manifests/                 # Browser-specific Manifest V3 definitions
│   ├── package.sh                 # Packaging script outputting unpacked & ZIP builds to extension/dist/
│   └── dist/                      # Ready-to-load extension builds (chrome / firefox / zip)
├── scripts/
│   └── package_dmg.sh             # Release build, extension bundling, code-signing & DMG packaging script
├── project.yml                    # XcodeGen project specification
└── QuickDL.xcodeproj              # Xcode project
```

---

## Disclaimer

This software is developed for personal use and educational purposes. Please respect the Terms of Service of target websites and comply with applicable copyright laws in your jurisdiction when downloading media.
