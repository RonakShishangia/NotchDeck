#!/usr/bin/env bash
# Builds NotchDeck.app (and, for releases, a signed, notarized .dmg).
#
#   ./build.sh                  Local build, ad-hoc or Apple Development signed  → build/NotchDeck.app
#   ./build.sh --run            …then quit any running copy and launch the new one
#   ./build.sh --install        …then copy it to /Applications (best for "Launch at login")
#   ./build.sh --release        Developer ID signed + hardened runtime → build/NotchDeck-<version>.dmg,
#                               notarized and stapled
#   ./build.sh --release --no-notarize   Same, but skip notarization (for testing the pipeline)
#   ./build.sh --preview        Ad-hoc signed, NOT notarized → build/NotchDeck-<version>.dmg, for preview
#                               releases before a Developer ID exists. macOS asks users to confirm opening it.
#
# Release environment:
#   DEVELOPER_ID     Signing identity, e.g. "Developer ID Application: Your Name (TEAMID)".
#                    Auto-detected from the keychain when unset.
#   NOTARY_PROFILE   notarytool keychain profile, created once with:
#                    xcrun notarytool store-credentials <profile> --apple-id <id> --team-id <TEAMID>
#   or, for CI, an App Store Connect API key:
#   NOTARY_KEY_PATH, NOTARY_KEY_ID, NOTARY_ISSUER
#   BUILD_NUMBER     Overrides the build number (defaults to the git commit count, else a timestamp).
#   MARKETING_VERSION  Overrides the version shown to users and in the DMG name (defaults to VERSION),
#                    e.g. 1.0.0-preview.1.
#
# Releases also need SUFeedURL and SUPublicEDKey set in Resources/Info.plist (README › Release › In-app updates).
# Sparkle.framework is embedded in Contents/Frameworks and signed inside-out before the app.
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="NotchDeck"
BUILD_DIR="build"
APP="$BUILD_DIR/$APP_NAME.app"
ENTITLEMENTS="Resources/NotchDeck.entitlements"
VERSION="${MARKETING_VERSION:-$(tr -d '[:space:]' < VERSION)}"
BUILD_NUMBER="${BUILD_NUMBER:-$(git rev-list --count HEAD 2>/dev/null || date +%Y%m%d%H%M)}"

RELEASE=false
PREVIEW=false
NOTARIZE=true
INSTALL=false
RUN=false
for arg in "$@"; do
  case "$arg" in
    --release) RELEASE=true ;;
    --preview) PREVIEW=true ;;
    --no-notarize) NOTARIZE=false ;;
    --install) INSTALL=true ;;
    --run) RUN=true ;;
    -h|--help) sed -n '2,28p' "$0"; exit 0 ;;
    *) echo "Unknown option: $arg (see --help)" >&2; exit 1 ;;
  esac
done

step() { printf '\033[1m› %s\033[0m\n' "$1"; }
fail() { printf '\033[31m✗ %s\033[0m\n' "$1" >&2; exit 1; }

PACKAGE=false
if $RELEASE || $PREVIEW; then PACKAGE=true; fi
if $RELEASE && $PREVIEW; then fail "Use --release or --preview, not both."; fi

# --- Release preflight: Sparkle must point at a real feed and key ----------------------------
if $PACKAGE; then
  FEED_URL="$(/usr/libexec/PlistBuddy -c 'Print :SUFeedURL' Resources/Info.plist 2>/dev/null || true)"
  ED_KEY="$(/usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' Resources/Info.plist 2>/dev/null || true)"
  [[ "$FEED_URL" == https://* && "$FEED_URL" != *OWNER* ]] \
    || fail "SUFeedURL in Resources/Info.plist is still a placeholder: set it to your appcast URL (README › Release)."
  [ "$(printf '%s' "$ED_KEY" | base64 --decode 2>/dev/null | wc -c | tr -d ' ')" = 32 ] \
    || fail "SUPublicEDKey in Resources/Info.plist isn't a public key from generate_keys (README › Release)."
fi

# --- Compile ---------------------------------------------------------------------------------
step "Compiling $APP_NAME $VERSION ($BUILD_NUMBER), release configuration"
swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"

# --- Icon ------------------------------------------------------------------------------------
mkdir -p "$BUILD_DIR"
if [ ! -f "$BUILD_DIR/AppIcon.icns" ]; then
  step "Rendering app icon"
  swift Scripts/make-icon.swift "$BUILD_DIR/icon_1024.png"
  ICONSET="$BUILD_DIR/AppIcon.iconset"
  rm -rf "$ICONSET" && mkdir -p "$ICONSET"
  for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$BUILD_DIR/icon_1024.png" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" "$BUILD_DIR/icon_1024.png" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$BUILD_DIR/AppIcon.icns"
fi

# --- Assemble the bundle ---------------------------------------------------------------------
step "Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN_DIR/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"
# The Claude Code hook. It uses system libraries only.
cp "$BIN_DIR/notchdeck-hook" "$APP/Contents/MacOS/notchdeck-hook"
# Sparkle (in-app updates). ditto keeps the framework's symlinks; headers and modules aren't needed at run time.
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
ditto "$BIN_DIR/Sparkle.framework" "$SPARKLE"
rm -rf "$SPARKLE"/{Headers,Modules,PrivateHeaders} "$SPARKLE"/Versions/*/{Headers,Modules,PrivateHeaders}
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/PrivacyInfo.xcprivacy "$APP/Contents/Resources/PrivacyInfo.xcprivacy"
# Translations. macOS picks the folder that matches the app's language.
cp -R Resources/*.lproj "$APP/Contents/Resources/"
cp "$BUILD_DIR/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist" >/dev/null

# --- Sign ------------------------------------------------------------------------------------
# Always hardened runtime + entitlements, so local builds behave like releases. The one exception is
# ad-hoc builds, which can't use library validation (below).
if $RELEASE; then
  IDENTITY="${DEVELOPER_ID:-$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 "Developer ID Application" | sed -E 's/.*"(.*)"/\1/' || true)}"
  [ -n "$IDENTITY" ] || fail "No Developer ID Application identity found. Install one or set DEVELOPER_ID."
  TIMESTAMP="--timestamp"
elif $PREVIEW; then
  IDENTITY="-" # an Apple Development signature wouldn't open on other Macs either
  TIMESTAMP="--timestamp=none"
else
  IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 "Apple Development" | sed -E 's/.*"(.*)"/\1/' || true)"
  IDENTITY="${IDENTITY:--}"
  TIMESTAMP="--timestamp=none"
fi
step "Signing with: $([ "$IDENTITY" = "-" ] && echo "ad hoc" || echo "$IDENTITY")"
APP_ENTITLEMENTS="$ENTITLEMENTS"
if [ "$IDENTITY" = "-" ]; then
  # An ad-hoc signature has no Team ID, so library validation would refuse to load the embedded
  # Sparkle.framework. Ad-hoc builds only: turn it off. Developer ID and Apple Development builds keep it.
  APP_ENTITLEMENTS="$BUILD_DIR/adhoc.entitlements"
  cp "$ENTITLEMENTS" "$APP_ENTITLEMENTS"
  /usr/libexec/PlistBuddy -c "Add :com.apple.security.cs.disable-library-validation bool true" "$APP_ENTITLEMENTS"
fi
sign() { codesign --force --options runtime $TIMESTAMP --sign "$IDENTITY" "$@"; }
# Inside-out: Sparkle's helpers, then the framework, then the app. Never --deep, which would drop
# the Downloader service's own sandbox entitlements.
for xpc in "$SPARKLE"/Versions/B/XPCServices/*.xpc; do
  sign --preserve-metadata=entitlements "$xpc"
done
sign "$SPARKLE/Versions/B/Autoupdate"
sign "$SPARKLE/Versions/B/Updater.app"
sign "$SPARKLE"
sign --identifier app.notchdeck.NotchDeck.hook "$APP/Contents/MacOS/notchdeck-hook"
sign --entitlements "$APP_ENTITLEMENTS" "$APP"
codesign --verify --deep --strict --verbose=1 "$APP" 2>&1 | sed 's/^/  /'

# --- Release or preview: DMG; releases are also signed, notarized and stapled -------------------
if $PACKAGE; then
  DMG="$BUILD_DIR/$APP_NAME-$VERSION.dmg"
  step "Creating $DMG"
  STAGING="$(mktemp -d)"
  trap 'rm -rf "$STAGING"' EXIT
  cp -R "$APP" "$STAGING/"
  ln -s /Applications "$STAGING/Applications"
  rm -f "$DMG"
  hdiutil create -volname "$APP_NAME" -srcfolder "$STAGING" -ov -format UDZO "$DMG" >/dev/null
  if $RELEASE; then
    codesign --force --timestamp --sign "$IDENTITY" "$DMG"
  fi

  if $RELEASE && $NOTARIZE; then
    if [ -n "${NOTARY_PROFILE:-}" ]; then
      NOTARY_AUTH=(--keychain-profile "$NOTARY_PROFILE")
    elif [ -n "${NOTARY_KEY_PATH:-}" ] && [ -n "${NOTARY_KEY_ID:-}" ] && [ -n "${NOTARY_ISSUER:-}" ]; then
      NOTARY_AUTH=(--key "$NOTARY_KEY_PATH" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER")
    else
      fail "Set NOTARY_PROFILE or NOTARY_KEY_PATH/NOTARY_KEY_ID/NOTARY_ISSUER (see --help), or pass --no-notarize."
    fi
    step "Notarizing (this can take a few minutes)"
    xcrun notarytool submit "$DMG" "${NOTARY_AUTH[@]}" --wait
    step "Stapling the notarization ticket"
    xcrun stapler staple "$DMG"
    spctl --assess --type open --context context:primary-signature --verbose "$DMG" 2>&1 | sed 's/^/  /'
  fi
  shasum -a 256 "$DMG" | sed 's/^/  sha256 /'
fi

if $INSTALL; then
  step "Installing to /Applications"
  rm -rf "/Applications/$APP_NAME.app"
  cp -R "$APP" "/Applications/$APP_NAME.app"
  APP="/Applications/$APP_NAME.app"
fi

if $RUN; then
  pkill -x "$APP_NAME" 2>/dev/null || true
  sleep 0.5
  open "$APP"
fi

printf '\033[32m✓ %s %s (%s)\033[0m\n' "$APP_NAME" "$VERSION" "$BUILD_NUMBER"
