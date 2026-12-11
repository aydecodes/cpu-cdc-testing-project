#!/usr/bin/env bash
# dbg.sh <rtl> <test> <seed> <t0> <t1>
export PATH=~/tools/oss-cad-suite/bin:$PATH
C=/mnt/c/Users/atharva/Machina/spaces/space_e78d992ba34aa7913fad2b9fd4ce200fdc238689843f3f6c5525fe4cbc7eb6f6/private/conv3
iverilog -g2012 -o /tmp/c3dbg.vvp -s grader_tb -s dbg $C/grader/tb_conv3.sv $C/dev/dbg.sv $C/$1/*.v 2>&1 | head
vvp -n /tmp/c3dbg.vvp +SEED=$3 +TEST=$2 +T0=$4 +T1=$5 > $C/dev/dbg.log 2>&1
grep -E "DBG|ERROR" $C/dev/dbg.log | head -${N:-80}
