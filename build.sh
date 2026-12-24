#!/bin/zsh
set -eu
umask 022
cd "$(dirname "$0")"
cache="${ISLAND_MODULE_CACHE:-$PWD/.build/cache}"
mkdir -p "$cache" .build
build="$PWD/.build"
stage="$(mktemp -d "${TMPDIR:-/private/tmp}/IncognitoIsland-build.XXXXXXXX")"
trap 'rm -rf -- "$stage"' EXIT

# Finder localizes the app name when its on-disk name matches the base display name.
name="$(plutil -extract CFBundleDisplayName raw -o - Resources/Info.plist)"
extensionName="$(plutil -extract CFBundleDisplayName raw -o - FinderExtension/Info.plist)"
launchName="$(plutil -extract CFBundleDisplayName raw -o - Launcher/Info.plist)"
version="$(plutil -extract CFBundleShortVersionString raw -o - Resources/Info.plist)"
bundle="$stage/$name.app"
ext="$bundle/Contents/PlugIns/$extensionName.appex"
launcher="$bundle/Contents/Helpers/$launchName.app"
mkdir -p "$stage/Island.iconset"
for package in "$bundle" "$ext" "$launcher"; do
    mkdir -p "$package/Contents/MacOS" "$package/Contents/Resources"
done
install -m 0644 Resources/Info.plist "$bundle/Contents/Info.plist"
install -m 0644 FinderExtension/Info.plist "$ext/Contents/Info.plist"
install -m 0644 Launcher/Info.plist "$launcher/Contents/Info.plist"
plutil -lint "$bundle/Contents/Info.plist" "$ext/Contents/Info.plist" "$launcher/Contents/Info.plist" FinderExtension/Entitlements.plist
swiftc -module-cache-path "$cache" Resources/Icon.swift -o "$stage/MakeIcon"
"$stage/MakeIcon" "$stage/Island.iconset" "$bundle/Contents/Resources/IncognitoIsland.icns"
cp "$bundle/Contents/Resources/IncognitoIsland.icns" "$launcher/Contents/Resources/IncognitoIsland.icns"
args=(-module-cache-path "$cache" -target arm64-apple-macos14.0 -swift-version 5 -O -whole-module-optimization -file-prefix-map "$PWD=." -debug-prefix-map "$PWD=." -framework FinderSync)
swiftc "${args[@]}" -application-extension -parse-as-library -module-name IslandFinderMenu \
    Shared/*.swift FinderExtension/*.swift -Xlinker -e -Xlinker _NSExtensionMain -o "$ext/Contents/MacOS/$extensionName"
swiftc "${args[@]}" -module-name IncognitoIsland Shared/*.swift Sources/*.swift -framework CoreServices -o "$bundle/Contents/MacOS/$name"
swiftc "${args[@]}" -module-name StartIncognitoIsland Shared/*.swift Launcher/main.swift -o "$launcher/Contents/MacOS/$launchName"

# Each target gets its own localized bundle identity. Normalize permissions
# for shared Applications folders even when a checkout uses a private umask.
for lang in Localization/*.lproj; do
    plutil -lint -s "$lang/"*.strings
    for package in "$bundle" "$ext" "$launcher"; do
        dest="$package/Contents/Resources/${lang:t}"
        mkdir -p "$dest"
        install -m 0644 "$lang/Localizable.strings" "$dest/"
        if [[ "$package" == "$bundle" ]]; then
            info=InfoPlist
            install -m 0644 "$lang/ServicesMenu.strings" "$dest/"
        elif [[ "$package" == "$ext" ]]; then
            info=FinderInfo
        else
            info=LauncherInfo
        fi
        install -m 0644 "$lang/$info.strings" "$dest/InfoPlist.strings"
    done
done
codesign --force --sign - --options runtime --timestamp=none "$launcher"
codesign --force --sign - --options runtime --entitlements FinderExtension/Entitlements.plist --timestamp=none "$ext"
codesign --force --sign - --options runtime --timestamp=none "$bundle"
codesign --verify --deep --strict -vv "$bundle"

archive="$stage/IncognitoIsland-$version-arm64.zip"
ditto -c -k --norsrc --noextattr --keepParent "$bundle" "$archive"
mkdir "$stage/roundtrip"
ditto -x -k --norsrc --noextattr "$archive" "$stage/roundtrip"
verified="$stage/roundtrip/$name.app"
codesign --verify --deep --strict -vv "$verified"
diff -qr "$verified/Contents" "$bundle/Contents"
# Probe each target under every preferred language, in a separate process so
# Foundation caches cannot select a previously tested language. Leave the
# signed app untouched. The main interface still defaults to English.
swiftc -module-cache-path "$cache" -target arm64-apple-macos14.0 -swift-version 5 Shared/*.swift Tests/BundleCheck.swift -o "$stage/BundleCheck"
probe="$stage/Probe.app/Contents"
mkdir -p "$probe/MacOS"
cp "$stage/BundleCheck" "$probe/MacOS/BundleCheck"
for unit in "$verified" "$verified/Contents/Helpers/$launchName.app" "$verified/Contents/PlugIns/$extensionName.appex"; do
    cp "$unit/Contents/Info.plist" "$probe/Info.plist"
    plutil -replace CFBundleExecutable -string BundleCheck "$probe/Info.plist"
    cp -R "$unit/Contents/Resources" "$probe/Resources"
    for catalog in Localization/*.lproj; do
        language="${catalog:t:r}"
        "$probe/MacOS/BundleCheck" "$language" "$unit" -AppleLanguages "(\"$language\")"
    done
    rm -r -- "$probe/Resources"
done
install -m 0644 "$archive" "$build/${archive:t}"
echo "$build/${archive:t}"
