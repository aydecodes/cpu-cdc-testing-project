#!/usr/bin/env bash
# Usage: bash cyc.sh vecfile...   (vector files already generated)
ROOT=/mnt/c/Users/atharva/Machina/spaces/space_e78d992ba34aa7913fad2b9fd4ce200fdc238689843f3f6c5525fe4cbc7eb6f6/private
export PATH=~/tools/oss-cad-suite/bin:$PATH
iverilog -g2012 -o /tmp/sim_cyc $ROOT/grader/tb_grader.sv $ROOT/reference/tb/cyc_mon.v $ROOT/reference/rtl/*.v || exit 1
for v in "$@"; do
  echo "$v: $(vvp -n /tmp/sim_cyc +VEC=$v +OUT=/tmp/res_cyc.txt | grep CYCLES) $(tail -1 /tmp/res_cyc.txt)"
done
