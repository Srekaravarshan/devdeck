#!/bin/zsh
# Builds build/DevDeckBuild.app (release), shown as "DevDeck Build" so it is never confused with the installed app.
# Usage: scripts/build-app.sh [--install]   (--install copies it to /Applications/DevDeck.app, named plain "DevDeck")
# Signing: uses the code-signing certificate named $DEVDECK_SIGN_IDENTITY (default "DevDeck Local") when it's in
# your keychain, so every build keeps one identity and macOS keeps its Documents and Keychain permissions.
# Without it the app is signed ad hoc, and macOS asks for those again after every install (README › Signing).
set -euo pipefail
cd "${0:A:h}/.."
swift build -c release
BIN="$(swift build -c release --show-bin-path)/DevDeck"
APP=build/DevDeckBuild.app
rm -rf "$APP" build/DevDeck.app   # build/DevDeck.app: the old build name
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/DevDeck"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"   # redraw with: swift scripts/make-icon.swift Resources/AppIcon.png
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>DevDeck Build</string>
  <key>CFBundleDisplayName</key><string>DevDeck Build</string>
  <key>CFBundleIdentifier</key><string>local.devdeck</string>
  <key>CFBundleExecutable</key><string>DevDeck</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
</dict></plist>
PLIST
IDENTITY="${DEVDECK_SIGN_IDENTITY:-DevDeck Local}"
sign() {
  if security find-identity -p codesigning | grep -qF "\"$IDENTITY\""; then
    codesign --force --sign "$IDENTITY" "$1"
  else
    echo "No \"$IDENTITY\" signing certificate: signing ad hoc (macOS will ask for permissions again)."
    codesign --force --sign - "$1"
  fi
}
sign "$APP"
# Keep the build copy out of Spotlight, Launchpad and Open With, so only /Applications/DevDeck.app shows up.
# Opening the build copy by hand registers it again; the next build unregisters it.
touch build/.metadata_never_index
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$PWD/$APP" >/dev/null 2>&1 || true
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$PWD/build/DevDeck.app" >/dev/null 2>&1 || true
echo "Built $APP"
if [[ "${1:-}" == "--install" ]]; then
  DEST=/Applications/DevDeck.app
  rm -rf "$DEST"
  cp -R "$APP" "$DEST"
  /usr/libexec/PlistBuddy -c "Set :CFBundleName DevDeck" -c "Set :CFBundleDisplayName DevDeck" "$DEST/Contents/Info.plist"
  sign "$DEST"
  touch "$DEST"   # refresh the Finder/Dock icon
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST" >/dev/null 2>&1 || true
  echo "Installed $DEST"
fi
