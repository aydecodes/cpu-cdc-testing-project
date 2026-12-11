#!/usr/bin/env bash
# dev_one.sh <rtl_dir_name_under_conv3> <test> <seed> [extra plusargs]
export PATH=~/tools/oss-cad-suite/bin:$PATH
C=/mnt/c/Users/atharva/Machina/spaces/space_e78d992ba34aa7913fad2b9fd4ce200fdc238689843f3f6c5525fe4cbc7eb6f6/private/conv3
N=$(echo $1 | tr / _)
iverilog -g2012 -o /tmp/c3_$N.vvp -s grader_tb $C/grader/tb_conv3.sv $C/$1/*.v 2>&1 | head -30
mkdir -p $C/dev
time timeout ${TMO:-600} vvp -n /tmp/c3_$N.vvp +SEED=$3 +TEST=$2 $4 > $C/dev/${N}_$2_$3.log 2>&1
head -${HEADN:-40} $C/dev/${N}_$2_$3.log
echo ...
tail -5 $C/dev/${N}_$2_$3.log
