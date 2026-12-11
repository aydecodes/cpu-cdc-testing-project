#!/usr/bin/env bash
# Usage: open_waves.sh <vcd> <gtkw>   — opens GTKWave via WSLg (detached)
export PATH=~/tools/oss-cad-suite/bin:$PATH
nohup gtkwave "$1" "$2" > /tmp/gtkwave_$$.log 2>&1 &
sleep 3
echo "launched pid $!"; tail -3 /tmp/gtkwave_$$.log
