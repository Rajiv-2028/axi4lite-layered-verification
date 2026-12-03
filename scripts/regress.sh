#!/bin/bash
# Multi-seed regression: runs the design with several seeds and prints a PASS/FAIL table.
#   bash scripts/regress.sh            # seeds 1..5
#   bash scripts/regress.sh 10         # seeds 1..10
# Needs xrun. Coverage is off here (fast); use run_sim.sh for the coverage run.
N=${1:-5}
mkdir -p runs
printf "%-6s %-8s %s\n" seed result "summary line"
pass=0
for s in $(seq 1 $N); do
  SEED=$s COV=0 bash scripts/run_sim.sh REG_s$s +QUIET > /dev/null 2>&1
  line=$(grep -m1 -E "RESULT" runs/REG_s$s.log)
  if echo "$line" | grep -q PASS; then r=PASS; pass=$((pass+1)); else r=FAIL; fi
  printf "%-6s %-8s %s\n" $s $r "$line"
done
echo "passed $pass of $N seeds"
