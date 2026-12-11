#!/usr/bin/env bash
# Runs the grader on the reference and on every variant under mutants/.
# Results: results/<name>.txt (+ .logs/), latency aggregate: results/latency_reference.txt
C=/mnt/c/Users/atharva/Machina/spaces/space_e78d992ba34aa7913fad2b9fd4ce200fdc238689843f3f6c5525fe4cbc7eb6f6/private/conv
SEEDS=${1:-"1 2 3 4 5 6 7 8"}
mkdir -p $C/results
bash $C/grader/run_grader.sh $C/reference/rtl $C/results/reference.txt "$SEEDS"
tail -1 $C/results/reference.txt | sed 's/^/reference: /'
for m in $(ls $C/mutants); do
  bash $C/grader/run_grader.sh $C/mutants/$m $C/results/$m.txt "1 2 3 4 5"
  echo "$m: $(tail -1 $C/results/$m.txt)"
done
# latency aggregate over the reference latency runs
grep -h "^LAT" $C/results/reference.txt.logs/latency_seed*.log | \
  awk '{k=$2" "$3" "$4; split($5,a,"="); if (!(k in m) || a[2]>m[k]) m[k]=a[2]} END {for (k in m) print k, "max=" m[k]}' | sort \
  > $C/results/latency_reference.txt
cat $C/results/latency_reference.txt
