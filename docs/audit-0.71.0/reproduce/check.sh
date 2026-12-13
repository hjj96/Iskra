#!/usr/bin/env bash
# Run from any directory in a checkout of the audit branch. Use a new folder for output.
set -euo pipefail
tools="$(cd "$(dirname "$0")" && pwd)"
export G="$(cd "$tools/../../.." && pwd)"
work="$(mktemp -d "${TMPDIR:-/tmp}/iskra-review.XXXXXX")"
echo "Результаты сохраняются в $work"
cd "$work"
mkdir run
for src in instrument.py targeted.py chassis.py stuck.py diag.py; do python3 "$tools/$src"; done
python3 "$tools/compare.py"
swiftc -O -gnone -whole-module-optimization -parse-as-library -module-name IskraCore \
    -emit-module -emit-module-path run/IskraCore.swiftmodule -c "$G"/ios/Sources/IskraCore/*.swift -o run/IskraCore.o
swiftc -I run "$tools/count.swift" run/IskraCore.o -o run/count
run/count
for n in Block Diag Probe Target Frame; do
    swiftc -O -gnone -parse-as-library -I run "$G"/ios/IskraIOS/LiveMixedHeroFit.swift "$n.swift" run/IskraCore.o -o "run/$n"
done
run/Block --mode campaign --prototypes goliath --seeds 1 | tail -3
run/Diag --mode quick --seeds 7 | tail -6
seeds=7,28,74,1,2,3,4,5,6,8
run/Probe --mode quick --seeds "$seeds" >quick.json
run/Probe --mode campaign --seeds "$seeds" >camp.json
run/Target --mode quick --seeds "$seeds" --prototypes iskra,razryad,goliath,osa,pepel >targeted.json
run/Frame --mode quick --seeds "$seeds" --prototypes iskra,razryad,goliath,osa,pepel >frames.json
python3 "$tools/metrics.py"
