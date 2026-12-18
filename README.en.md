# QuickDL

[日本語](README.md) | **English**

A minimal yet pro-grade **native macOS video & audio downloader** inspired by Parabolic (`yt-dlp` GUI), crafted for personal daily workflows.  
Built with Swift 6 for **macOS 14 Sonoma and later**, featuring native **macOS 26 Liquid Glass UI** with seamless Material fallback on macOS 14–15. Standalone `yt-dlp` and `ffmpeg` binaries are automatically downloaded and verified on first launch—no Homebrew or Python required. QuickDL starts **MP4 / 4K-priority** downloads instantaneously with **Paste URL + `Enter`** or a **single click in the companion browser extension**, including automatic Cookie bridging without Keychain prompts.

---

## Table of Contents

- [Key Features](#key-features)
- [Requirements](#requirements)
- [Setup & Build](#setup--build)
- [Usage Guide](#usage-guide)
- [Browser Extension Setup & Usage](#browser-extension-setup--usage)
- [Custom URL Scheme Reference](#custom-url-scheme-reference)
- [Configuration, Data Storage & Rebranding](#configuration-data-storage--rebranding)
- [Project Structure](#project-structure)
- [Troubleshooting](#troubleshooting)

---

## Key Features

### 1. Frictionless One-Action Downloads
- **Paste URL + `Enter`**: Instantly enqueues downloads using the versatile default profile (**Video / MP4 / 4K-priority / QuickTime-compatible**), alongside a 1-click **Audio-only (`M4A` / `MP3`)** button.
- **Drag & Drop**: Drag URLs or links directly from your browser onto the main window to start downloading immediately.
- **Smart Clipboard Auto-Detection**: Automatically detects copied media URLs and displays a non-intrusive action banner for 1-click video or audio downloads (toggleable anytime from the toolbar).
- **Menu Bar Resident Mode**: Keep QuickDL running quietly in the background even after closing the main window. Paste URLs, trigger quick downloads, and monitor active progress right from the menu bar popover.

### 2. Pro-Grade Advanced Options
- **Container Formats**:
  - **Video**: `MP4`, `MKV`, `WEBM`
  - **Audio-Only**: `M4A`, `MP3`, `WAV`, `FLAC`
- **Resolution & Video Codec Control**:
  - Max Resolution: `4K (2160p)`, `1440p (WQHD)`, `1080p (FHD)`, `720p (HD)`, `Best (Uncapped)`
  - Codec Preference: `QuickTime-Compatible (H.264/AAC)`, `H.264 (avc1)`, `HEVC (H.265)`, `AV1`, `VP9`, `Resolution-First (VP9/AV1 included)`
- **Time-Range Clipping (`--download-sections`)**: Download only a specific segment by entering start/end timestamps (e.g., `00:01:00` – `00:02:30`), with an optional frame-accurate cut toggle (`--force-keyframes-at-cuts`).
- **Metadata & Subtitles**: Embed cover art (thumbnails), embed chapter markers, and download subtitles (`Japanese`, `English`, `Japanese + English`, or `All`) either as standalone `.srt` files or embedded directly inside the video container.

### 3. Interactive Playlist Selector
- Automatically detects pure playlist URLs and opens a selection sheet (can also be triggered manually from Advanced Options or the browser extension).
- Search/filter entries by title or uploader, toggle individual videos with checkboxes, choose the output format/resolution, and batch-enqueue with one click.

### 4. Concurrent Queue Management & Persistent History
- **Parallel Queue**: Configure `1–8` concurrent downloads (default: `3`) with real-time percentage, transfer speed, and ETA indicators. Supports pause, resume, cancel, retry, Finder reveal, direct playback, and expandable `yt-dlp` execution logs on error.
- **Searchable History & 1-Click Re-download**: Completed downloads are automatically recorded. Filter by media type or search across titles, uploaders, URLs, and formats—and re-download any item with its original options in one click.

### 5. Zero-Prompt Extension Cookie Bridge, Auto Tool Setup & Self-Updater
- **Automatic Extension Cookie Sync**: The companion Manifest V3 extension securely bridges logged-in site cookies over `127.0.0.1:49275` and caches/merges them per domain (`0600` permissions)—enabling members-only and login-required downloads across **Vivaldi, Floorp, Chrome, Firefox, Arc, Brave, and Edge** without macOS Keychain prompts or browser confirmation dialogs (`--cookies-from-browser` including Vivaldi and Floorp is also supported).
- **First-Launch Tool Auto-Installer & In-App Self-Updater**: Automatically fetches standalone `yt-dlp` and `ffmpeg` binaries on first run if missing, and checks GitHub Releases for one-click `.dmg` self-updates.

---

## Requirements

| Component | Requirement |
| :--- | :--- |
| **OS** | macOS 14.0 (Sonoma) or later (native Liquid Glass on macOS 26+) |
| **Toolchain** | Xcode 26.0 or later (Swift 6.0, only when building from source) |
| **Backend CLI Tools** | `yt-dlp` and `ffmpeg` (**auto-installed on first launch**, or auto-detected from Homebrew) |
| **Optional Tool** | `xcodegen` (only required if editing `project.yml` to regenerate the Xcode project) |

---

## Setup & Build

### 1. Backend Dependencies (`yt-dlp` & `ffmpeg`)

If `yt-dlp` or `ffmpeg` is not found on first launch, QuickDL automatically downloads and verifies standalone binaries into `~/Library/Application Support/com.personal.quickdl/bin/` (no Python or Homebrew required). You can also update them anytime in one click under **Settings (`設定`) > Tools (`ツール`)**.

Existing Homebrew installations (`/opt/homebrew/bin` or `/usr/local/bin`) are also detected automatically:

```bash
brew install yt-dlp ffmpeg
```

### 2. Build the Mac App or Package a Distributable DMG

Open `QuickDL.xcodeproj` in Xcode and press **Build & Run (`⌘R`)**, or build a signed `.dmg` with the bundled browser extensions in one command:

```bash
# Open in Xcode
open QuickDL.xcodeproj

# Build distributable DMG (dist/QuickDL-<VERSION>.dmg)
bash scripts/package_dmg.sh
```

- **First-Launch Tip**: Launch the Mac app **at least once** before using the browser extension so macOS Launch Services registers the `quickdl://` URL scheme.
- **Regenerating the Xcode Project**: If you modify `project.yml`, run:
  ```bash
  xcodegen generate
  ```
- **Running Unit Tests**: Press `⌘U` in Xcode to run `QuickDLTests` (covers command generation, output parsing, and URL scheme routing).

---

## Usage Guide

> *Note: The in-app UI labels are currently localized in Japanese; key labels are noted in parentheses below for convenience.*

### Quick Download
1. Paste a video URL into the top input bar and press `Enter` (starts an **MP4 / 4K-priority** download by default).
2. For audio-only downloads, click the quick audio button next to the input bar to save in your preferred quick audio format (`M4A` or `MP3`, with embedded cover art and chapters).
3. Once completed, click the folder icon on a row to **Reveal in Finder** or the play icon to **Open in Default Player**.

### Using Advanced Options (`詳細オプション`)
Expand the **Advanced Options (`詳細オプション`)** panel below the URL bar to customize:
- Container format (`MP4` / `MKV` / `WEBM` / `M4A` / `MP3` / `WAV` / `FLAC`)
- Maximum resolution and video codec preference
- Time-range clipping (e.g., `00:01:00` to `00:02:30`; leave either side empty to clip from the beginning or until the end)
- Thumbnail embedding, chapter markers, and subtitle download/embedding options

*(While the Advanced Options panel is expanded, pressing `Enter` in the URL field applies your expanded options.)*

### Browser Cookie Authentication (`設定 > Cookie`)
Open **Settings (`設定`, `⌘,`) > Cookie** and choose the browser where you are signed in:

- **Chrome / Arc / Brave / Edge**:  
  On first use, macOS Keychain may prompt for access to `* Safe Storage`. Click **Allow** (or **Always Allow**).
- **Safari**:  
  Due to macOS privacy protections, grant **Full Disk Access** to `QuickDL.app` (or `Xcode.app` while running from Xcode) under **System Settings > Privacy & Security > Full Disk Access**.
- **Firefox / `cookies.txt`**:  
  Firefox cookies are read automatically from your default profile, or you can select any exported Netscape-format `cookies.txt` file.

---

## Browser Extension Setup & Usage

The companion WebExtension lives in `extension/`.  
Pre-built packages for Chromium and Firefox are already included under `extension/dist/`. If you modify any extension source files, re-package them with:

```bash
./extension/package.sh
```

### Chrome / Arc / Brave / Edge (Manifest V3)
1. Navigate to `chrome://extensions`.
2. Toggle **Developer mode** ON in the top-right corner.
3. Click **Load unpacked** and select the `extension/dist/chrome` (or `extension`) directory.
4. Pin the QuickDL icon to your browser toolbar for 1-click access.

### Firefox (Manifest V3)
1. Navigate to `about:debugging#/runtime/this-firefox`.
2. Click **Load Temporary Add-on…** and select `extension/dist/firefox/manifest.json` (or `extension/dist/quickdl-firefox.zip`).

### Using & Customizing the Extension
- **Toolbar Icon Click**:
  - By default, clicking the toolbar icon triggers an **instant MP4 / 4K-priority download** in QuickDL without interrupting your current tab, flashing a green `✓` badge on the icon.
  - Open the extension's **Options** page to choose between three toolbar behaviors:
    1. **Instant Video Download (`MP4 / 4K-priority`)** — *Default*
    2. **Instant Audio Download (`M4A / MP3`)**
    3. **Show Popup Menu** (choose Video, Audio, or Playlist Selector each time)
- **Right-Click Context Menu**:
  - Right-click anywhere on a page, media link, or highlighted URL text to access:
    - Instant Video Download (`QuickDLで即ダウンロード`)
    - Instant Audio Download (`QuickDLで音声ダウンロード (M4A/MP3)`)
    - Select Playlist Videos (`QuickDLでプレイリスト動画を選択…`)

---

## Custom URL Scheme Reference

QuickDL registers a custom URL scheme (default: `quickdl://`), making it easy to trigger downloads not only from the browser extension, but also from **Raycast, Alfred, Apple Shortcuts, or shell scripts**.

### Endpoints

| Action | URL Pattern |
| :--- | :--- |
| **Instant Video Download** (Default: MP4 / 4K-priority) | `quickdl://download?url=<encoded_url>` |
| **Instant Audio Download** (Uses configured quick audio format) | `quickdl://download?url=<encoded_url>&mode=audio` |
| **Download with Explicit Format & Resolution** | `quickdl://download?url=<encoded_url>&format=mkv&resolution=1080` |
| **Download with Explicit Audio Format** | `quickdl://download?url=<encoded_url>&format=mp3` |
| **Open Playlist Selection Sheet** | `quickdl://playlist?url=<encoded_url>` |
| **Background Wakeup for Local Bridge** | `quickdl://wakeup` |

### Query Parameters

| Parameter | Accepted Values | Description |
| :--- | :--- | :--- |
| `url` | `https://...` *(required)* | Target media or playlist URL (percent-encoding recommended) |
| `mode` | `video`, `audio` | Media mode (`format` takes precedence if both are specified) |
| `format` | `mp4`, `mkv`, `webm`, `m4a`, `mp3`, `wav`, `flac` | Explicit output container format |
| `resolution` | `2160`, `1440`, `1080`, `720`, `best` | Maximum video height cap |
| `playlist` | `select`, `1`, `true` | Forces opening the playlist selection sheet even on `/download` |

Example CLI invocation:
```bash
open "quickdl://download?url=https%3A%2F%2Fwww.youtube.com%2Fwatch%3Fv%3DdQw4w9WgXcQ&format=mp4&resolution=2160"
```

---

## Configuration, Data Storage & Rebranding

### Application Data Directory
App settings (`settings.json`) and download history (`history.json`) are stored locally as JSON files in:

```text
~/Library/Application Support/com.personal.quickdl/
```

### Filename Templates
Under **Settings (`設定`) > General (`一般`)**, you can customize the `yt-dlp` output filename template (default: `%(title)s.%(ext)s`) or pick from built-in presets:
- `%(title)s.%(ext)s` — Title only (Default)
- `%(uploader)s - %(title)s.%(ext)s` — Uploader - Title
- `%(upload_date)s_%(title)s.%(ext)s` — Upload Date_Title
- `%(title)s [%(id)s].%(ext)s` — Title with Video ID

### Rebranding (Changing App Name, Bundle ID, or URL Scheme)
All branding identifiers are centralized in `Config/AppBranding.xcconfig`. Edit these values and rebuild in Xcode to automatically update the window title, menu bar label, `Info.plist`, and registered URL scheme across the entire app:

```ini
APP_DISPLAY_NAME = QuickDL
APP_BUNDLE_ID = com.personal.quickdl
APP_URL_SCHEME = quickdl
APP_GITHUB_REPO = azukiba1005/QuickDL
APP_VERSION = 0.1.0
APP_BUILD_NUMBER = 1
```

> If you change `APP_URL_SCHEME`, remember to update the **URL Scheme Name** field in the browser extension's Options page as well (you can verify connectivity using the **Test Connection** button).

---

## Project Structure

```text
.
├── Config/
│   └── AppBranding.xcconfig       # Centralized app name, Bundle ID, version, and URL scheme
├── QuickDL/
│   ├── App/                       # App entry point, AppState, and global constants
│   ├── Models/                    # Data models for tasks, settings, history, options, and playlists
│   ├── Services/                  # yt-dlp runner, output parser, queue manager, cookie resolver, URL router
│   ├── Views/                     # Liquid Glass SwiftUI views (Main window, Menu bar, Settings, History)
│   └── Resources/                 # Info.plist, Entitlements, and Assets.xcassets
├── QuickDLTests/                  # Unit tests for command building, output parsing, and URL routing
├── extension/                     # Companion Chrome / Firefox WebExtension (Manifest V3)
│   ├── manifests/                 # Browser-specific Manifest V3 files
│   ├── package.sh                 # Build & ZIP packaging script outputting to extension/dist/
│   └── dist/                      # Ready-to-load unpacked & zipped extensions (chrome / firefox)
├── project.yml                    # XcodeGen project specification
└── QuickDL.xcodeproj              # Xcode project
```

---

## Troubleshooting

- **`yt-dlp` or `ffmpeg` is shown as "Not Detected" (`未検出`)**
  - Run `brew install yt-dlp ffmpeg` in Terminal, then click **Re-detect Binaries (`バイナリを再検出`)** under **Settings > Tools (`設定 > ツール`)**. If installed outside `/opt/homebrew/bin` or `/usr/local/bin`, click **Browse… (`参照…`)** to select the executable manually.
- **Downloads fail after an upstream website change**
  - Updating `yt-dlp` resolves most extractor issues:
    ```bash
    brew upgrade yt-dlp
    ```
  - Click the **Detailed Log (`詳細ログ`)** link on any failed queue item to inspect and copy the full `yt-dlp` output.
- **Selected 4K, but the downloaded MP4 is 1080p**
  - The default codec mode (**QuickTime-Compatible H.264/AAC**) prioritizes H.264 streams for native QuickTime Player compatibility—and many platforms cap H.264 streams at 1080p. To prioritize 4K resolution, expand **Advanced Options (`詳細オプション`)** and switch **Video Codec (`映像コーデック`)** to **Resolution-First (`解像度最優先 (VP9/AV1含む)`)**, `VP9`, or `AV1`.
- **Clicking the browser extension does not trigger the Mac app**
  1. Make sure you have launched `QuickDL.app` at least once so macOS registers the URL scheme.
  2. Open the extension's Options page, confirm the URL scheme matches `quickdl` (or your custom `APP_URL_SCHEME`), and click the **Test Connection (`連携テストを実行`)** button.

---

## Disclaimer

This software is developed for personal use and educational purposes. Please respect the Terms of Service of target websites and comply with applicable copyright laws in your jurisdiction when downloading media.
