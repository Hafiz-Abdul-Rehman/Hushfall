#!/bin/bash
# build.sh cap|desk|wall <build folder>
set -e; D="$(cd "$(dirname "$0")" && pwd)"; R="$(dirname "$(dirname "$D")")"; B="$2/$1"; mkdir -p "$B/src"; T="-O -swift-version 5 -target arm64-apple-macos14.0"
case $1 in
cap) python3 "$D/capture/patch.py" "$R/Sources" "$B/src"; cp "$D/capture/film.swift" "$D/capture/main.swift" "$B/src/";;
desk) cp "$D"/desk/*.swift "$B/src/"; grep -q SeededRNG "$B/src/rng.swift" 2>/dev/null || printf 'import Foundation\nstruct SeededRNG { var s: UInt64; init(_ s: UInt64) { self.s = s &* 0x9E3779B97F4A7C15 | 1 }; mutating func unit() -> CGFloat { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return CGFloat(s >> 11) / CGFloat(1 << 53) }; mutating func range(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * unit() } }\n' > "$B/src/rng.swift";;
wall) cp "$D/wallpaper.swift" "$B/src/main.swift";;
esac
swiftc $T "$B"/src/*.swift -o "$B/$1" 2>&1 | grep -E "error" | head -30 || true
