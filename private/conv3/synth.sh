#!/usr/bin/env bash
# Usage: synth.sh <rtl_dir> [log]  -- iverilog compile + yosys synth check
export PATH=~/tools/oss-cad-suite/bin:$PATH
RTL=$1
LOG=${2:-/tmp/synth_conv3.log}
iverilog -g2012 -o /tmp/conv3_c.vvp $RTL/*.v || { echo "IVERILOG FAIL"; exit 1; }
yosys -q -p "read_verilog -sv $(ls $RTL/*.v | tr '\n' ' '); synth -top converter_top; stat" > $LOG 2>&1 && echo "SYNTH OK" || { echo "SYNTH FAIL"; tail -20 $LOG; }
grep -iE "warning|latch" $LOG | head -20
grep -E "Number of cells|cells$" $LOG | tail -3
