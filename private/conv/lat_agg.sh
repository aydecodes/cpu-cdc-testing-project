#!/usr/bin/env bash
# Aggregate max latency per CPU/peripheral/op over all reference latency logs
C=/mnt/c/Users/atharva/Machina/spaces/space_e78d992ba34aa7913fad2b9fd4ce200fdc238689843f3f6c5525fe4cbc7eb6f6/private/conv
grep -h "^LAT" $C/results/reference*.txt.logs/latency_seed*.log | \
  awk '{k=$2" "$3" "$4; split($5,a,"="); split($6,b,"="); if (!(k in m) || a[2]+0>m[k]+0) m[k]=a[2]; if (!(k in n) || b[2]+0<n[k]+0) n[k]=b[2]} END {for (k in m) print k, "max=" m[k], "min=" n[k]}' | sort
ls $C/results/reference*.txt.logs/latency_seed*.log | wc -l
