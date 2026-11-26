#!/bin/bash
# Simulate with Cadence Xcelium (xrun) and collect waveform + coverage.
# Run from the repository root (the folder that has rtl/ and tb/):
#
#     bash scripts/run_sim.sh <run_name> [extra +options]
#     bash scripts/run_sim.sh R1                       default run, coverage ON
#     bash scripts/run_sim.sh R2 +RANDOM_ONLY +N_RANDOM=30
#
# Extra options: +QUIET (shorter log)  +SERIAL (one write at a time)
#                +RANDOM_ONLY (skip directed tests)  +N_RANDOM=80
# Environment switches (bash: export NAME=value):
#     SIM=ncverilog   use the older ncverilog command instead of xrun
#     COV=0           run without coverage
#     SEED=7          random seed
#     DRY=1           only print the command

NAME=$1
shift 1
SIMTOOL=${SIM:-xrun}
COVON=${COV:-1}
FILES="tb/axi_if.sv tb/axi_pkg.sv tb/axi_assertions.sv rtl/axi_slave_v2.sv tb/tb_top.sv"
MOD=axi_slave_v2

mkdir -p runs
rm -rf waves.shm

if [ "$SIMTOOL" = "ncverilog" ]; then
  COVOPT=""; [ "$COVON" = "1" ] && COVOPT="+nccoverage+all"
  CMD="ncverilog +sv +access+rwc +nctimescale+1ns/1ps +nctop+tb_top +incdir+tb $FILES +define+SHM_WAVES $COVOPT -l runs/$NAME.log $*"
else
  COVOPT=""; [ "$COVON" = "1" ] && COVOPT="-coverage all -covdut $MOD -covtest $NAME -covoverwrite"
  SEEDOPT=""; [ -n "$SEED" ] && SEEDOPT="-svseed $SEED"
  CMD="xrun -sv -access +rwc -timescale 1ns/1ps -top tb_top -incdir tb $FILES +define+SHM_WAVES $COVOPT $SEEDOPT -l runs/$NAME.log $*"
fi
echo "$CMD"
if [ "$DRY" = "1" ]; then exit 0; fi
$CMD

if [ -d waves.shm ]; then rm -rf runs/$NAME.shm; mv waves.shm runs/$NAME.shm; fi
echo
echo "================ summary of $NAME ================"
grep -E "RESULT|scoreboard mismatches|assertion failures|deadlock|\*E,|\*F," runs/$NAME.log
