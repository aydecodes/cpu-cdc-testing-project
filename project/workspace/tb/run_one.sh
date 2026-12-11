#!/bin/bash
# Build (if needed) and run one system test.
#   usage: tb/run_one.sh <test> <seed> [extra plusargs...]
set -e
export PATH=$HOME/tools/oss-cad-suite/bin:$PATH
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$ROOT/build"
mkdir -p "$BUILD"
if [ ! -f "$BUILD/tb_converter.vvp" ] || [ -n "$(find "$ROOT/rtl" "$ROOT/tb" -newer "$BUILD/tb_converter.vvp" -name '*.*v' 2>/dev/null)" ]; then
    iverilog -g2012 -Wall -Wno-timescale -o "$BUILD/tb_converter.vvp" \
        "$ROOT"/rtl/*.v "$ROOT/tb/tb_models.sv" "$ROOT/tb/tb_converter.sv"
fi
TEST=$1; SEED=$2; shift 2
cd "$BUILD"
vvp -n tb_converter.vvp +TEST=$TEST +SEED=$SEED "$@"
