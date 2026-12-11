#!/usr/bin/env bash
# Yosys synthesis of the reference: synth_ref.sh [rtl_dir] [log]
export PATH=~/tools/oss-cad-suite/bin:$PATH
C=/mnt/c/Users/atharva/Machina/spaces/space_e78d992ba34aa7913fad2b9fd4ce200fdc238689843f3f6c5525fe4cbc7eb6f6/private/conv
RTL=${1:-$C/reference/rtl}
LOG=${2:-$C/results/synth_reference.log}
mkdir -p $(dirname $LOG)
S=$(date +%s)
timeout 1800 yosys -p "read_verilog -sv $(ls $RTL/*.v | tr '\n' ' '); synth -top converter_top; stat" > $LOG 2>&1
echo "EXIT=$? time=$(( $(date +%s) - S ))s"
grep -E "cells|ERROR|Warning" $LOG | tail -6
