#!/usr/bin/env bash
# Usage: bash run.sh <tag> [gen_vectors args...]
set -e
ROOT=/mnt/c/Users/atharva/Machina/spaces/space_e78d992ba34aa7913fad2b9fd4ce200fdc238689843f3f6c5525fe4cbc7eb6f6/private
export PATH=~/tools/oss-cad-suite/bin:$PATH
TAG=$1; shift
cd $ROOT/grader
bash ../scripts/pyc.sh gen_vectors.py /tmp/vec_$TAG.txt "$@"
iverilog -g2012 -o /tmp/sim_$TAG $ROOT/grader/tb_grader.sv $ROOT/reference/rtl/*.v
start=$(date +%s)
vvp -n /tmp/sim_$TAG +VEC=/tmp/vec_$TAG.txt +OUT=/tmp/res_$TAG.txt > /tmp/log_$TAG.txt
end=$(date +%s)
echo "sim time: $((end-start)) s"
grep -c '^PASS' /tmp/res_$TAG.txt || true
grep '^FAIL' /tmp/res_$TAG.txt | head -20 || true
tail -1 /tmp/res_$TAG.txt
