#!/usr/bin/env bash
# dev helper: run dev_all.sh on every variant under mutants/ for a seed
C=/mnt/c/Users/atharva/Machina/spaces/space_e78d992ba34aa7913fad2b9fd4ce200fdc238689843f3f6c5525fe4cbc7eb6f6/private/conv
for m in ${2:-v_slow_slots m_deadlock m_3slots m_rsp_bypass m_byteorder m_early_wack m_slow_latency}; do
  echo "=== $m"
  bash $C/dev_all.sh $C/mutants/$m $1 2>&1 | grep -E "RESULT|ERROR|error" | head -14
done
