#!/usr/bin/env bash
# Usage: bash seeds.sh N seed1 seed2 ...   (runs gen_vectors --random N --no-cases per seed)
ROOT=/mnt/c/Users/atharva/Machina/spaces/space_e78d992ba34aa7913fad2b9fd4ce200fdc238689843f3f6c5525fe4cbc7eb6f6/private
export PATH=~/tools/oss-cad-suite/bin:$PATH
N=$1; shift
iverilog -g2012 -o /tmp/sim_seeds $ROOT/grader/tb_grader.sv $ROOT/reference/rtl/*.v || exit 1
cd $ROOT/grader
for s in "$@"; do
  if bash ../scripts/pyc.sh gen_vectors.py /tmp/vec_s$s.txt --seed $s --random $N --no-cases > /tmp/gen_s$s.log 2>&1; then
    st=$(date +%s)
    vvp -n /tmp/sim_seeds +VEC=/tmp/vec_s$s.txt +OUT=/tmp/res_s$s.txt > /dev/null
    en=$(date +%s)
    echo "seed $s: $(tail -1 /tmp/res_s$s.txt) ops=$(grep -c -E '^(M|I|L|R) ' /tmp/vec_s$s.txt) time=$((en-st))s"
    grep '^FAIL' /tmp/res_s$s.txt | head -5
  else
    echo "seed $s: GENERATOR CRASH: $(tail -1 /tmp/gen_s$s.log)"
  fi
done
