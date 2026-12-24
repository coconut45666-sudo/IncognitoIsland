#!/bin/zsh
set -eu
cd "$(dirname "$0")"
cache="${GUILAN_MODULE_CACHE:-$PWD/.build/cache}"
mkdir -p "$cache" .build
build="$PWD/.build"
mkdir -p "$build/Renders"
swiftc -D GUILAN_FIXTURE -module-cache-path "$cache" -target arm64-apple-macos14.0 -swift-version 5 Shared/*.swift Sources/{Access,Geometry,Motion,NativePair,Store,IslandModel,Artwork,Board,Thumbnails,Cell,IslandView}.swift Tests/{Render,MotionPreview}.swift -o "$build/Render"
"$build/Render" "$build/Renders"
