#!/usr/bin/env bash
# dev helper: dev_all.sh <rtl_dir> <seed> -> runs each test, prints RESULT/ERROR/INFO lines
export PATH=~/tools/oss-cad-suite/bin:$PATH
C=/mnt/c/Users/atharva/Machina/spaces/space_e78d992ba34aa7913fad2b9fd4ce200fdc238689843f3f6c5525fe4cbc7eb6f6/private/conv
mkdir -p /tmp/convdev
iverilog -g2012 -o /tmp/convdev/simall.vvp -s grader_tb $C/grader/tb_conv.sv $1/*.v || exit 1
for t in latency conc_p1_read hammer_p1 mixed b2b random; do
  s=$(date +%s.%N)
  vvp -n /tmp/convdev/simall.vvp +SEED=$2 +TEST=$t > /tmp/convdev/$t.log 2>&1
  e=$(date +%s.%N)
  grep -E "^(RESULT|INFO ops|INFO random)|ERROR" /tmp/convdev/$t.log | head -8
  echo "   time: $(echo "$e - $s" | bc)"
done
