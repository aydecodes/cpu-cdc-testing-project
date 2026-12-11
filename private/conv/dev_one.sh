#!/usr/bin/env bash
# dev helper: dev_one.sh <rtl_dir> <test> <seed>
export PATH=~/tools/oss-cad-suite/bin:$PATH
C=/mnt/c/Users/atharva/Machina/spaces/space_e78d992ba34aa7913fad2b9fd4ce200fdc238689843f3f6c5525fe4cbc7eb6f6/private/conv
mkdir -p /tmp/convdev
iverilog -g2012 -Wall -o /tmp/convdev/sim.vvp -s grader_tb $C/grader/tb_conv.sv $1/*.v 2>&1 | grep -v "timescale" | head -40
time vvp -n /tmp/convdev/sim.vvp +SEED=$3 +TEST=$2 | grep -v "^INFO clk" | head -60
