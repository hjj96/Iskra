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
if [[ "${1:-}" == "--playability" ]]; then
    if [[ $# -ne 2 ]]; then
        echo 'Usage: run.sh --playability NEW_DIRECTORY' >&2
        exit 2
    fi
    # Compile once. Never mix a partial run with older exports.
    out="$2"
    mkdir -- "$out"
    seeds="7,28,74,19,91,157,888,49,202,99,26,459,298,342,1123,14,36,95,134,191,257,379,496,534,753,880,912,1069,1387,2410"
    run_policy() {
        local policy="$1" goal=none
        case "$policy" in
            guided|pair-guided|form-first|pair-form) goal=starter ;;
        esac
        "$work/IskraBalance" --mode quick --prototypes iskra,razryad,goliath,osa,pepel \
            --seeds "$seeds" --pacing release --goals "$goal" --strategy "$policy" > "$out/$policy.json"
    }
    # Keep concurrent processes bounded, even on a large development host.
    pids=()
    check_children() {
        local child failed=0
        for child in "${pids[@]}"; do
            if ! wait "$child"; then failed=1; fi
        done
        pids=()
        return "$failed"
    }
    for policy in stock first hint brake pair pair-hint guided pair-guided form-first pair-form; do
        run_policy "$policy" &
        pids+=("$!")
        if [[ ${#pids[@]} -eq 4 ]]; then check_children; fi
    done
    if [[ ${#pids[@]} -gt 0 ]]; then check_children; fi
    python3 "$tool_dir/playability.py" "$out"
else
    "$work/IskraBalance" "$@"
fi
