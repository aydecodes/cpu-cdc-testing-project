#!/bin/bash
# Gate-level check: synthesize converter_top with Yosys (synth -top
# converter_top), then run the system testbench on the synthesized netlist
# (Yosys simcells.v models) to rule out RTL / synthesis mismatches.
#   usage: tb/run_gate.sh [seed]
export PATH=$HOME/tools/oss-cad-suite/bin:$PATH
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/build/gate"
mkdir -p "$OUT"
SEED=${1:-5}
SIMCELLS="$(dirname "$(which yosys)")/../share/yosys/simcells.v"

yosys -q -l "$OUT/synth.log" -p "read_verilog $(ls "$ROOT"/rtl/*.v | tr '\n' ' '); synth -top converter_top; write_verilog -noattr $OUT/netlist.v" || exit 1
iverilog -g2012 -Wno-timescale -o "$OUT/tb_gate.vvp" "$OUT/netlist.v" "$SIMCELLS" \
    "$ROOT/tb/tb_models.sv" "$ROOT/tb/tb_converter.sv" || exit 1
cd "$OUT" || exit 1
fail=0
for t in directed latency fast hotspot; do
    vvp -n tb_gate.vvp +TEST=$t +SEED=$SEED +N=60 > "gate_$t.log" 2>&1
    res=$(grep -E "^TEST (PASSED|FAILED)" "gate_$t.log" | tail -1)
    [ -z "$res" ] && res="TEST FAILED (gate $t: no result)"
    echo "gate-level: $res"
    echo "$res" | grep -q PASSED || fail=1
done
exit $fail
