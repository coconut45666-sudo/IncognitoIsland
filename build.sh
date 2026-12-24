#!/bin/zsh
set -eu
umask 022
cd "$(dirname "$0")"
cache="${GUILAN_MODULE_CACHE:-$PWD/.build/cache}"
mkdir -p "$cache" .build
build="$PWD/.build"
stage="$(mktemp -d "${TMPDIR:-/private/tmp}/GuiLan-build.XXXXXXXX")"
trap 'rm -rf -- "$stage"' EXIT
bundle="$stage/GuiLan.app"
ext="$bundle/Contents/PlugIns/GuiLanFinderMenu.appex"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" "$ext/Contents/MacOS" "$stage/GuiLan.iconset"
install -m 0644 Resources/Info.plist "$bundle/Contents/Info.plist"
install -m 0644 FinderExtension/Info.plist "$ext/Contents/Info.plist"
plutil -lint "$bundle/Contents/Info.plist" "$ext/Contents/Info.plist" FinderExtension/Entitlements.plist
swiftc -module-cache-path "$cache" Resources/Icon.swift -o "$stage/MakeIcon"
"$stage/MakeIcon" "$stage/GuiLan.iconset" "$bundle/Contents/Resources/GuiLan.icns"
args=(-module-cache-path "$cache" -target arm64-apple-macos14.0 -swift-version 5 -O -whole-module-optimization -file-prefix-map "$PWD=." -debug-prefix-map "$PWD=." -framework FinderSync)
swiftc "${args[@]}" -application-extension -parse-as-library -module-name GuiLanFinderMenu \
    Shared/*.swift FinderExtension/*.swift -Xlinker -e -Xlinker _NSExtensionMain -o "$ext/Contents/MacOS/GuiLanFinderMenu"
swiftc "${args[@]}" -module-name GuiLan Shared/*.swift Sources/*.swift -framework CoreServices -o "$bundle/Contents/MacOS/GuiLan"
launcher="$bundle/Contents/Helpers/Start GuiLan.app"
mkdir -p "$launcher/Contents/MacOS" "$launcher/Contents/Resources"
plutil -lint Launcher/Info.plist
install -m 0644 Launcher/Info.plist "$launcher/Contents/Info.plist"
cp "$bundle/Contents/Resources/GuiLan.icns" "$launcher/Contents/Resources/GuiLan.icns"
swiftc "${args[@]}" -module-name StartGuiLan Shared/*.swift Launcher/main.swift -o "$launcher/Contents/MacOS/StartGuiLan"
# Explicit modes keep resource files readable in shared Applications folders
# even when a private checkout uses a restrictive umask.
for package in "$bundle" "$ext" "$launcher"; do
    for lang in Localization/*.lproj; do
        dest="$package/Contents/Resources/${lang:t}"
        mkdir -p "$dest"
        plutil -lint -s "$lang/Localizable.strings" "$lang/ServicesMenu.strings"
        install -m 0644 "$lang/Localizable.strings" "$dest/"
        if [[ "$package" == "$bundle" ]]; then install -m 0644 "$lang/ServicesMenu.strings" "$dest/"; fi
    done
done
codesign --force --sign - --options runtime --timestamp=none "$launcher"
codesign --force --sign - --options runtime --entitlements FinderExtension/Entitlements.plist --timestamp=none "$ext"
codesign --force --sign - --options runtime --timestamp=none "$bundle"
codesign --verify --deep --strict -vv "$bundle"
# Distribute a clean ZIP without local resource forks or extended attributes.
archive="$stage/GuiLan-3.3-arm64.zip"
ditto -c -k --norsrc --noextattr --keepParent "$bundle" "$archive"
mkdir "$stage/roundtrip"
ditto -x -k --norsrc --noextattr "$archive" "$stage/roundtrip"
codesign --verify --deep --strict -vv "$stage/roundtrip/GuiLan.app"
diff -qr "$stage/roundtrip/GuiLan.app/Contents" "$bundle/Contents"
# Check the shipped catalogs in a separate process under a non-English system
# preference. Never launch, re-sign or modify the app extracted for verification.
swiftc -module-cache-path "$cache" -target arm64-apple-macos14.0 -swift-version 5 Shared/*.swift Tests/BundleCheck.swift -o "$stage/BundleCheck"
verified="$stage/roundtrip/GuiLan.app"
probe="$stage/Probe.app/Contents"
mkdir -p "$probe/MacOS"
cp "$stage/BundleCheck" "$probe/MacOS/BundleCheck"
for unit in "$verified" "$verified/Contents/Helpers/Start GuiLan.app" "$verified/Contents/PlugIns/GuiLanFinderMenu.appex"; do
    cp "$unit/Contents/Info.plist" "$probe/Info.plist"
    plutil -replace CFBundleExecutable -string BundleCheck "$probe/Info.plist"
    cp -R "$unit/Contents/Resources" "$probe/Resources"
    "$probe/MacOS/BundleCheck" -AppleLanguages '(zh-Hans)'
    rm -r -- "$probe/Resources"
done
install -m 0644 "$archive" "$build/GuiLan-3.3-arm64.zip"
echo "$build/GuiLan-3.3-arm64.zip"
