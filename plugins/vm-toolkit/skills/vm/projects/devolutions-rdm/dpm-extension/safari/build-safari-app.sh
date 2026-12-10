#!/bin/bash
# Wraps a Safari build of the DPM extension (dist/safari) in a small signed container app, the only way Safari takes a
# web extension that stays installed. Same shape as DPM/src/DPM.macOS.SafariExtension.Swift/build.sh (swiftc, no Xcode
# project), under dev bundle ids so it never collides with DPM's own net.devolutions.authenticator.extension.
#
#   build-safari-app.sh <dist/safari folder> [<output folder>]
#     → <output folder>/DPM Safari Dev.app (default ./build beside this script), signed with the Mac's Apple Development
#       cert. dpm-vm safari builds into its VM folder.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EXT="${1:?usage: build-safari-app.sh <dist/safari folder> [<output folder>]}"
[ -f "$EXT/manifest.json" ] || { echo "no manifest.json in $EXT (pnpm safari-vite first)" >&2; exit 1; }

APP_ID=net.devolutions.dpm.safaridev
NAME="DPM Safari Dev"
OUT="${2:-$HERE/build}"
APP="$OUT/$NAME.app"
APPEX="$APP/Contents/PlugIns/DPMSafariDevExtension.appex"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
IDENTITY="$(security find-identity -v -p codesigning | grep -m1 -o '"Apple Development[^"]*"' | tr -d '"')"
[ -n "$IDENTITY" ] || { echo "no Apple Development identity in the keychain" >&2; exit 1; }
# A new bundle version per build, so Safari takes each build as an update.
VERSION="$(date +%y%m%d.%H%M%S)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APPEX/Contents/MacOS" "$APPEX/Contents/Resources"

xcrun swiftc -sdk "$SDK" -target arm64-apple-macos13.0 -O -module-name DPMSafariDevExtension -emit-executable \
  -Xlinker -e -Xlinker _NSExtensionMain -framework SafariServices \
  -o "$APPEX/Contents/MacOS/DPMSafariDevExtension" "$HERE/src/Handler.swift"
xcrun swiftc -sdk "$SDK" -target arm64-apple-macos13.0 -O -module-name DPMSafariDev -emit-executable \
  -framework AppKit -framework SafariServices -o "$APP/Contents/MacOS/DPMSafariDev" "$HERE/src/App.swift"

ditto "$EXT" "$APPEX/Contents/Resources"

plist() { # $1 file, then key/type/value triples
  local f="$1"; shift
  /usr/libexec/PlistBuddy -c "Clear dict" "$f" >/dev/null 2>&1 || true
  while [ $# -gt 0 ]; do /usr/libexec/PlistBuddy -c "Add :$1 $2 $3" "$f" >/dev/null; shift 3; done
}
echo '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict/></plist>' | tee "$APPEX/Contents/Info.plist" > "$APP/Contents/Info.plist"
plist "$APPEX/Contents/Info.plist" \
  CFBundleIdentifier string "$APP_ID.extension" CFBundleName string "$NAME Extension" \
  CFBundleDisplayName string "$NAME" CFBundleExecutable string DPMSafariDevExtension \
  CFBundlePackageType string 'XPC!' CFBundleShortVersionString string 1.0 CFBundleVersion string "$VERSION" \
  LSMinimumSystemVersion string 13.0 NSExtension dict "" \
  NSExtension:NSExtensionPointIdentifier string com.apple.Safari.web-extension \
  NSExtension:NSExtensionPrincipalClass string DPMSafariDevExtension.SafariWebExtensionHandler
plist "$APP/Contents/Info.plist" \
  CFBundleIdentifier string "$APP_ID" CFBundleName string "$NAME" CFBundleExecutable string DPMSafariDev \
  CFBundlePackageType string APPL CFBundleShortVersionString string 1.0 CFBundleVersion string "$VERSION" \
  LSMinimumSystemVersion string 13.0 LSUIElement bool true

cat > "$OUT/sandbox.entitlements" <<'PL'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>com.apple.security.app-sandbox</key><true/>
  <key>com.apple.security.files.user-selected.read-only</key><true/>
</dict></plist>
PL
codesign --force --sign "$IDENTITY" --entitlements "$OUT/sandbox.entitlements" --timestamp=none "$APPEX"
codesign --force --sign "$IDENTITY" --entitlements "$OUT/sandbox.entitlements" --timestamp=none "$APP"
codesign --verify --deep --strict "$APP" && echo "OK: $APP (version $VERSION, extension from $EXT)"
