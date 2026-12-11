#!/usr/bin/env bash
# Hidden grader for converter_top (revision B).
# Usage: run_grader.sh <rtl_dir> <results_file> ["seeds"] ["tests"] [jobs]
#   default seeds: "1 2 3 4 5 6 7 8 9 10"
#   default tests: "latency traffic b2b conc events postevt timeout random"
#   jobs: parallel simulations (default 4)
# Writes PASS/FAIL lines and a final SUMMARY line to <results_file>;
# per-run logs go to <results_file>.logs/
set -u
export PATH=~/tools/oss-cad-suite/bin:$PATH
HERE=$(cd "$(dirname "$0")" && pwd)
RTL=$1
OUT=$2
SEEDS=${3:-"1 2 3 4 5 6 7 8 9 10"}
TESTS=${4:-"latency traffic b2b conc events postevt timeout random"}
JOBS=${5:-4}
LOGS="$OUT.logs"
rm -rf "$LOGS"; mkdir -p "$LOGS"
: > "$OUT"

FILES=$(ls "$RTL"/*.v "$RTL"/*.sv 2>/dev/null)
if [ -z "$FILES" ]; then
    echo "FAIL compile :: no RTL files in $RTL" >> "$OUT"
    echo "SUMMARY 0/1 passed" >> "$OUT"
    exit 1
fi
if ! iverilog -g2012 -o "$LOGS/sim.vvp" -s grader_tb "$HERE/tb_conv3.sv" $FILES > "$LOGS/compile.log" 2>&1; then
    echo "FAIL compile :: $(grep -m1 -i error "$LOGS/compile.log")" >> "$OUT"
    echo "SUMMARY 0/1 passed" >> "$OUT"
    exit 1
fi

T0=$(date +%s)
run_one() {
    local t=$1 s=$2
    local log="$LOGS/${t}_seed${s}.log"
    local t1=$(date +%s)
    timeout 3600 vvp -n "$LOGS/sim.vvp" +SEED=$s +TEST=$t > "$log" 2>&1
    local t2=$(date +%s)
    echo "$((t2 - t1))" > "$log.time"
}
export -f run_one
export LOGS
for t in $TESTS; do for s in $SEEDS; do echo "$t $s"; done; done | \
    xargs -P "$JOBS" -n 2 bash -c 'run_one "$0" "$1"'

pass=0; tot=0
for t in $TESTS; do
    for s in $SEEDS; do
        tot=$((tot + 1))
        log="$LOGS/${t}_seed${s}.log"
        dt=$(cat "$log.time" 2>/dev/null)
        line=$(grep -m1 '^RESULT' "$log")
        if [[ "$line" == "RESULT PASS"* ]]; then
            echo "PASS $t seed=$s (${dt}s)" >> "$OUT"
            pass=$((pass + 1))
        else
            reason=$(grep -m1 'ERROR' "$log")
            [ -z "$reason" ] && reason="no RESULT line (crash/timeout)"
            echo "FAIL $t seed=$s (${dt}s) :: $reason" >> "$OUT"
        fi
    done
done
echo "SUMMARY $pass/$tot passed ($(( $(date +%s) - T0 ))s)" >> "$OUT"
