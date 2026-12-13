#!/usr/bin/env bash
# Compile just the toolkit and the same battle engine used by the app.
set -euo pipefail

tool_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ios_dir="$(cd -- "$tool_dir/../.." && pwd)"
work="$(mktemp -d "${TMPDIR:-/tmp}/iskra-balance.XXXXXX")"
trap 'rm -rf -- "$work"' EXIT
compiler="${SWIFTC:-swiftc}"

"$compiler" -O -gnone -whole-module-optimization -parse-as-library \
    -module-name IskraCore -emit-module -emit-module-path "$work/IskraCore.swiftmodule" \
    -c "$ios_dir"/Sources/IskraCore/*.swift -o "$work/IskraCore.o"
"$compiler" -O -gnone -parse-as-library -I "$work" \
    "$tool_dir/BalanceProbe.swift" "$work/IskraCore.o" -o "$work/IskraBalance"
rm -f -- "$work"/IskraCore.*
"$work/IskraBalance" "$@"
