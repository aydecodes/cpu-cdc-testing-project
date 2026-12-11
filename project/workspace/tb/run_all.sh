#!/bin/bash
# Full regression: async FIFO unit test, system tests over many seeds
# (random clock frequencies within +-1% and random phases per seed),
# and Yosys synthesis of converter_top.
#   usage: tb/run_all.sh [quick]
export PATH=$HOME/tools/oss-cad-suite/bin:$PATH
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$ROOT/build"
LOGS="$BUILD/logs"
mkdir -p "$LOGS"
cd "$BUILD" || exit 1

QUICK=0; [ "$1" = "quick" ] && QUICK=1
if [ $QUICK = 1 ]; then SEEDS="1 2"; else SEEDS="1 2 3 4 5 6 7 8"; fi

echo "== compile"
iverilog -g2012 -Wall -Wno-timescale -o tb_converter.vvp \
    "$ROOT"/rtl/*.v "$ROOT/tb/tb_models.sv" "$ROOT/tb/tb_converter.sv" || exit 1
iverilog -g2012 -Wall -Wno-timescale -o tb_async_fifo.vvp \
    "$ROOT"/rtl/cvt_reset_sync.v "$ROOT"/rtl/cvt_async_fifo.v "$ROOT/tb/tb_async_fifo.sv" || exit 1

pass=0; fail=0
run() {   # run <logname> <vvp> <args...>
    local name=$1; shift
    vvp -n "$@" > "$LOGS/$name.log" 2>&1
    local res
    res=$(grep -E "^TEST (PASSED|FAILED)" "$LOGS/$name.log" | tail -1)
    if echo "$res" | grep -q PASSED; then pass=$((pass+1)); else fail=$((fail+1)); res="TEST FAILED ($name) ${res}"; fi
    local extra
    extra=$(grep -E "periph-rsp latency|queue-head latency|ops_active:" "$LOGS/$name.log" | sed 's/^ */    /')
    echo "$res"
    [ -n "$extra" ] && echo "$extra"
}

echo "== async FIFO unit test"
for s in $SEEDS 11 12 13 14 15 16 17 18; do run fifo_$s tb_async_fifo.vvp +SEED=$s; done

echo "== system tests"
for s in $SEEDS; do
    run directed_$s   tb_converter.vvp +TEST=directed +SEED=$s
    run latency_$s    tb_converter.vvp +TEST=latency  +SEED=$s +N=300
    run stress_$s     tb_converter.vvp +TEST=stress   +SEED=$s +N=150 +STALL=$(( (s * 17) % 70 ))
    run private_$s    tb_converter.vvp +TEST=private  +SEED=$s +N=150 +STALL=$(( (s * 29) % 70 ))
    run hotspot_$s    tb_converter.vvp +TEST=hotspot  +SEED=$s +N=150 +STALL=$(( (s * 11) % 70 ))
    run fast_$s       tb_converter.vvp +TEST=fast     +SEED=$s +N=400
    run slow_$s       tb_converter.vvp +TEST=slow     +SEED=$s +N=25  +STALL=$(( (s * 7) % 50 ))
done
run latency_nom tb_converter.vvp +TEST=latency +SEED=99 +N=300 +NOM
run stress_nom  tb_converter.vvp +TEST=stress  +SEED=99 +N=150 +NOM
# worst latency corner: conv_clk 1% fast, CPU clocks 1% slow
for s in 1 2 3; do
    run latency_corner_$s tb_converter.vvp +TEST=latency +SEED=$s +N=400 +CORNER
done
run stress_corner tb_converter.vvp +TEST=stress +SEED=4 +N=150 +CORNER
# the design must not depend on the peripheral latencies (spec: 2 / 200)
run stress_lat0_1   tb_converter.vvp +TEST=stress  +SEED=21 +N=150 +P0LAT=0 +P1LAT=1
run hotspot_lat7_30 tb_converter.vvp +TEST=hotspot +SEED=22 +N=150 +P0LAT=7 +P1LAT=30 +STALL=50
run fast_lat1       tb_converter.vvp +TEST=fast    +SEED=23 +N=400 +P0LAT=1

echo "== synthesis (yosys synth -top converter_top)"
yosys -q -l "$LOGS/synth.log" -p "read_verilog $(ls "$ROOT"/rtl/*.v | tr '\n' ' '); synth -top converter_top; stat" > /dev/null 2>&1
if [ $? -eq 0 ] && ! grep -qiE "^(ERROR|Warning)" "$LOGS/synth.log"; then
    echo "SYNTH PASSED ($(grep -E '^ +[0-9]+ cells$' "$LOGS/synth.log" | tail -1 | awk '{print $1}') cells)"
    pass=$((pass+1))
else
    echo "SYNTH FAILED (see $LOGS/synth.log)"; fail=$((fail+1))
fi

echo "== summary: $pass passed, $fail failed"
[ $fail -eq 0 ]
