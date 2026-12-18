#!/bin/bash
# QuickDL for macOS — 配布用 .dmg パッケージ作成スクリプト
#
# 使い方:
#   # 1. ローカル配布・確認用 (ad-hoc 署名, 公証なし):
#   bash scripts/package_dmg.sh
#
#   # 2. Developer ID 署名 + Apple 公証 (一般配布用):
#   CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
#   NOTARY_PROFILE="QuickDLNotary" \
#   bash scripts/package_dmg.sh
#
#   # 3. スタンドアロンバイナリ (yt-dlp / ffmpeg) を事前同梱する場合:
#   BUNDLE_BIN_DIR="/path/to/macos-bins" \
#   bash scripts/package_dmg.sh
#
# 環境変数:
#   VERSION            表示バージョン (省略時は Config/AppBranding.xcconfig の APP_VERSION)
#   ARCHS              対象アーキテクチャ (既定: 実行環境の uname -m / Universal は "arm64 x86_64")
#   CODESIGN_IDENTITY  署名 ID (既定: "-" = ad-hoc)
#   NOTARY_PROFILE     xcrun notarytool のキーチェーンプロファイル名 (省略時は公証スキップ)
#   BUNDLE_BIN_DIR     Contents/Resources/bin/ に事前同梱するバイナリ群のディレクトリ
#   OUT_DIR            DMG の出力先 (既定: ./dist)

set -euo pipefail

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  sed -n '2,23p' "$0" | sed 's/^# \{0,1\}//'
  exit 0
fi

cd "$(dirname "$0")/.."
REPO_ROOT="$(pwd)"
XCCONFIG_FILE="$REPO_ROOT/Config/AppBranding.xcconfig"

read_xcconfig() {
  local key="$1"
  awk -F'=' -v k="$key" '
    $0 !~ /^[[:space:]]*\/\// && index($0, "=") > 0 {
      lhs = $1
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", lhs)
      if (lhs == k) {
        val = substr($0, index($0, "=") + 1)
        sub(/[[:space:]]*\/\/.*$/, "", val)
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", val)
        print val
        exit
      }
    }
  ' "$XCCONFIG_FILE"
}

APP_NAME="$(read_xcconfig "APP_DISPLAY_NAME")"
APP_NAME="${APP_NAME:-QuickDL}"
DEFAULT_VERSION="$(read_xcconfig "APP_VERSION")"
DEFAULT_VERSION="${DEFAULT_VERSION:-0.1.0}"

VERSION="${VERSION:-$DEFAULT_VERSION}"
ARCHS="${ARCHS:-$(uname -m)}"
CODESIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
NOTARY_PROFILE="${NOTARY_PROFILE:-}"
BUNDLE_BIN_DIR="${BUNDLE_BIN_DIR:-}"
DERIVED="${DERIVED:-$HOME/Library/Developer/${APP_NAME}BuildRelease}"
OUT_DIR="${OUT_DIR:-$REPO_ROOT/dist}"

WORK_DIR="$(mktemp -d "/tmp/quickdl_dmg.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT

echo "==> [1/6] Building companion browser extension packages"
zsh "$REPO_ROOT/extension/package.sh"

echo "==> [2/6] Generating Xcode project (${APP_NAME} v${VERSION}, archs: ${ARCHS})"
xattr -cr QuickDL QuickDLTests extension Config project.yml 2>/dev/null || true
xcodegen generate

echo "==> [3/6] Building Release configuration (clean build)"
xcodebuild -project "${REPO_ROOT}/QuickDL.xcodeproj" \
  -scheme QuickDL \
  -configuration Release \
  -derivedDataPath "$DERIVED" \
  ARCHS="$ARCHS" \
  ONLY_ACTIVE_ARCH=NO \
  MARKETING_VERSION="$VERSION" \
  CODE_SIGN_IDENTITY="-" \
  CODE_SIGNING_ALLOWED=NO \
  clean build -quiet

BUILT_APP="$DERIVED/Build/Products/Release/${APP_NAME}.app"
if [[ ! -d "$BUILT_APP" ]]; then
  echo "Error: Built app not found at $BUILT_APP" >&2
  exit 1
fi

STAGED_APP="$WORK_DIR/dmg_root/${APP_NAME}.app"
mkdir -p "$WORK_DIR/dmg_root"
ditto "$BUILT_APP" "$STAGED_APP"
xattr -cr "$STAGED_APP"

echo "==> [4/6] Bundling companion browser extension & optional CLI tools"
EXT_DEST="$STAGED_APP/Contents/Resources/Extension"
mkdir -p "$EXT_DEST"
cp -R "$REPO_ROOT/extension/dist/chrome" "$EXT_DEST/chrome"
cp -R "$REPO_ROOT/extension/dist/firefox" "$EXT_DEST/firefox"
cp "$REPO_ROOT/extension/dist/"*.zip "$EXT_DEST/"

if [[ -n "$BUNDLE_BIN_DIR" ]]; then
  if [[ ! -d "$BUNDLE_BIN_DIR" ]]; then
    echo "Error: BUNDLE_BIN_DIR does not exist: $BUNDLE_BIN_DIR" >&2
    exit 1
  fi
  echo "    Bundling external CLI binaries from $BUNDLE_BIN_DIR"
  BIN_DEST="$STAGED_APP/Contents/Resources/bin"
  mkdir -p "$BIN_DEST"
  for item in "$BUNDLE_BIN_DIR"/*; do
    [[ -e "$item" ]] || continue
    base="$(basename "$item")"
    [[ "$base" == ".gitkeep" ]] && continue
    cp -L "$item" "$BIN_DEST/$base"
    chmod 0755 "$BIN_DEST/$base"
    xattr -dr com.apple.quarantine "$BIN_DEST/$base" 2>/dev/null || true
  done
fi

echo "==> [5/6] Signing app bundle (identity: $CODESIGN_IDENTITY)"
APP_ENT="$REPO_ROOT/QuickDL/Resources/QuickDL.entitlements"

sign_target() {
  local target="$1"
  shift
  if [[ "$CODESIGN_IDENTITY" == "-" ]]; then
    codesign --force --sign - "$@" "$target"
  else
    codesign --force --sign "$CODESIGN_IDENTITY" --options runtime --timestamp "$@" "$target"
  fi
}

# 1. 同梱された Mach-O バイナリ・dylib を内側から順に署名
for subdir in "Contents/Resources/bin" "Contents/Frameworks"; do
  if [[ -d "$STAGED_APP/$subdir" ]]; then
    while IFS= read -r -d '' binfile; do
      if file "$binfile" | grep -q "Mach-O"; then
        sign_target "$binfile"
      fi
    done < <(find "$STAGED_APP/$subdir" -type f -print0)
  fi
done

# 2. アプリ本体を署名して厳密検証
if [[ -f "$APP_ENT" ]]; then
  sign_target "$STAGED_APP" --entitlements "$APP_ENT"
else
  sign_target "$STAGED_APP"
fi

codesign --verify --deep --strict --verbose=2 "$STAGED_APP"
echo "    Signature verified OK."

echo "==> [6/6] Creating compressed UDZO DMG"
ln -s /Applications "$WORK_DIR/dmg_root/Applications"

mkdir -p "$OUT_DIR"
DMG_NAME="${APP_NAME}-${VERSION}.dmg"
DMG_PATH="$OUT_DIR/$DMG_NAME"
rm -f "$DMG_PATH"

hdiutil create \
  -volname "$APP_NAME" \
  -srcfolder "$WORK_DIR/dmg_root" \
  -ov \
  -format UDZO \
  -imagekey zlib-level=9 \
  "$DMG_PATH" >/dev/null

if [[ "$CODESIGN_IDENTITY" != "-" ]]; then
  codesign --force --sign "$CODESIGN_IDENTITY" --timestamp "$DMG_PATH"
fi

if [[ -n "$NOTARY_PROFILE" ]]; then
  if [[ "$CODESIGN_IDENTITY" == "-" ]]; then
    echo "Error: NOTARY_PROFILE requires a Developer ID CODESIGN_IDENTITY." >&2
    exit 1
  fi
  echo "==> Submitting to Apple Notary Service (profile: $NOTARY_PROFILE)"
  xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG_PATH"
  xcrun stapler validate "$DMG_PATH"
  spctl -a -t open --context context:primary-signature -v "$DMG_PATH"
fi

SHA="$(shasum -a 256 "$DMG_PATH" | awk '{print $1}')"
SIZE="$(du -h "$DMG_PATH" | awk '{print $1}')"
echo ""
echo "Done!"
echo "  DMG:     $DMG_PATH ($SIZE)"
echo "  SHA-256: $SHA"
