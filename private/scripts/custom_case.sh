#!/usr/bin/env bash
# Usage: custom_case.sh NAME [--fen "FEN"] OPS...
# Prints golden outcome, then PASS/FAIL of the reference RTL and the explore_01 model RTL.
SP=/mnt/c/Users/atharva/Machina/spaces/space_e78d992ba34aa7913fad2b9fd4ce200fdc238689843f3f6c5525fe4cbc7eb6f6
export PATH=~/tools/oss-cad-suite/bin:$PATH
cd $SP/private/grader
bash ../scripts/pyc.sh custom_case.py /tmp/cc_vec.txt "$@" || exit 1
for d in reference:private/reference/rtl model_explore_01:runs/explore_01/workspace/rtl; do
  n=${d%%:*}; p=$SP/${d#*:}
  [ -f /tmp/cc_$n ] || iverilog -g2012 -o /tmp/cc_$n tb_grader.sv $p/*.v || { echo "$n COMPILE_FAIL"; continue; }
  vvp -n /tmp/cc_$n +VEC=/tmp/cc_vec.txt +OUT=/tmp/cc_res_$n.txt > /dev/null
  echo "[$n] $(head -1 /tmp/cc_res_$n.txt)"
done
