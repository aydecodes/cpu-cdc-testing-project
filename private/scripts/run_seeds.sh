#!/usr/bin/env bash
# Run grader on an RTL dir for several seeds. Usage: run_seeds.sh <rtl_dir> <seed>...
set -u
SP=/mnt/c/Users/atharva/Machina/spaces/space_e78d992ba34aa7913fad2b9fd4ce200fdc238689843f3f6c5525fe4cbc7eb6f6
export PATH=~/tools/oss-cad-suite/bin:$PATH
RTL=$1; shift
cd $SP/private/grader
iverilog -g2012 -o /tmp/sim_seeds tb_grader.sv $RTL/*.v $(ls $RTL/*.sv 2>/dev/null) || { echo COMPILE_FAIL; exit 1; }
for s in "$@"; do
  bash ../scripts/pyc.sh gen_vectors.py /tmp/vec_$s.txt --seed $s --random 60 > /tmp/gen_$s.log 2>&1 || { echo "seed $s GEN_FAIL"; tail -3 /tmp/gen_$s.log; continue; }
  vvp -n /tmp/sim_seeds +VEC=/tmp/vec_$s.txt +OUT=/tmp/res_$s.txt > /dev/null
  echo "seed $s: $(tail -1 /tmp/res_$s.txt)"
done
