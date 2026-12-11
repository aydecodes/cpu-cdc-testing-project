#!/usr/bin/env bash
ROOT=/mnt/c/Users/atharva/Machina/spaces/space_e78d992ba34aa7913fad2b9fd4ce200fdc238689843f3f6c5525fe4cbc7eb6f6/private
export PATH=~/tools/oss-cad-suite/bin:$PATH
cd $ROOT
s=$(date +%s)
yosys -q -p "read_verilog -sv reference/rtl/*.v; synth -top chess_engine; tee -o /tmp/stat.txt stat" > /tmp/ys.log 2>&1
echo "rc=$?"
e=$(date +%s)
echo "synth time: $((e-s)) s"
grep -i -E 'warn|error' /tmp/ys.log | head
grep -E 'cells|DFF|\$_' /tmp/stat.txt | head -40
