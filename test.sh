#!/bin/zsh
set -eu
cd "$(dirname "$0")"
cache="${GUILAN_MODULE_CACHE:-$PWD/.build/cache}"
mkdir -p "$cache" .build
build="$PWD/.build"
flags=(-D GUILAN_FIXTURE -module-cache-path "$cache" -target arm64-apple-macos14.0 -swift-version 5)
if [[ "${GUILAN_OPTIMIZE:-0}" == "1" ]]; then flags+=(-O -whole-module-optimization); fi
swiftc "${flags[@]}" Shared/*.swift Sources/{NativePair,Store}.swift Tests/{PairCheck,Compatibility}.swift -o "$build/PairCheck"
"$build/PairCheck"
clang -fobjc-arc -mmacosx-version-min=14.0 -c Tests/Input.m -o "$build/Input.o"
setopt extendedglob
swiftc "${flags[@]}" -import-objc-header Tests/Input.h -framework CoreServices -framework FinderSync Shared/*.swift Sources/*.swift~Sources/main.swift FinderExtension/*.swift Tests/{Interface,Interaction,Languages}.swift "$build/Input.o" -o "$build/IslandCheck"
"$build/IslandCheck"
swiftc "${flags[@]}" Shared/*.swift Sources/{NativePair,Store}.swift Tests/Collection.swift -o "$build/CollectionCheck"
"$build/CollectionCheck"
