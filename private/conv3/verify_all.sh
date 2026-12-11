#!/usr/bin/env bash
# Runs the grader on the reference (12 seeds) and on every variant under mutants/ (5 seeds).
C=/mnt/c/Users/atharva/Machina/spaces/space_e78d992ba34aa7913fad2b9fd4ce200fdc238689843f3f6c5525fe4cbc7eb6f6/private/conv3
RSEEDS=${1:-"1 2 3 4 5 6 7 8 9 10 11 12"}
MSEEDS=${2:-"1 2 3 4 5"}
mkdir -p $C/results
bash $C/grader/run_grader.sh $C/reference/rtl $C/results/reference.txt "$RSEEDS" "" 10
echo "reference: $(tail -1 $C/results/reference.txt)"
for m in $(ls $C/mutants); do
  bash $C/grader/run_grader.sh $C/mutants/$m $C/results/$m.txt "$MSEEDS" "" 10
  echo "$m: $(tail -1 $C/results/$m.txt)"
done
grep -h "^MARGIN" $C/results/reference.txt.logs/*.log > $C/results/margins_reference.txt
