#!/usr/bin/env bash
# Usage: synth_check.sh <rtl_dir> <out_log>
export PATH=~/tools/oss-cad-suite/bin:$PATH
RTL=$1; OUT=$2; TOP=${3:-chess_engine}
FILES=$(ls $RTL/*.v $RTL/*.sv 2>/dev/null | tr '\n' ' ')
timeout 1200 yosys -p "read_verilog -sv $FILES; synth -top $TOP; stat" > $OUT 2>&1
echo "EXIT=$?"
grep -E "Number of cells|ERROR|Error" $OUT | tail -3
