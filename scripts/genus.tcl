# Genus synthesis of ONE design at ONE clock period.
# Run from the project folder:
#     mkdir -p reports runs
#     env DESIGN=axi_slave_v2 PERIOD=10 genus -f scripts/genus.tcl -log runs/genus_v2_10.log
# Genus stays open at the end: type  gui_show  for the schematic, then  exit.
# DESIGN = module name (axi_slave_v2). PERIOD = clock period in ns.

set DESIGN [expr {[info exists ::env(DESIGN)] ? $::env(DESIGN) : "axi_slave_v2"}]
set PERIOD [expr {[info exists ::env(PERIOD)] ? $::env(PERIOD) : 10.0}]
set OUT    reports/${DESIGN}_T${PERIOD}
file mkdir $OUT

# ---- 1. library + RTL locations (this is the only place you ever change) ----
set LIBDIR /home/install/SCL180/SCLPDK_V3.0_KIT/scl180/stdcell/fs120/6M1L/liberty/lib_flow_ss
set LIBFILE tsl18fs120_scl_ss.lib
set_db init_lib_search_path $LIBDIR
set_db library              $LIBFILE
set_db init_hdl_search_path ./rtl

# ---- 2. read + elaborate ----
read_hdl -sv ${DESIGN}.sv
elaborate $DESIGN

# ---- 3. constraints: one clock, 20% input/output delay ----
set sdc [open $OUT/constraints.sdc w]
puts $sdc "create_clock -name aclk -period $PERIOD \[get_ports aclk\]"
puts $sdc "set_input_delay  -clock aclk [expr {$PERIOD*0.2}] \[remove_from_collection \[all_inputs\] \[get_ports aclk\]\]"
puts $sdc "set_output_delay -clock aclk [expr {$PERIOD*0.2}] \[all_outputs\]"
close $sdc
read_sdc $OUT/constraints.sdc

# ---- 4. synthesize ----
syn_generic
syn_map
syn_opt

# ---- 5. reports ----
report_area   > $OUT/area.rpt
report_gates  > $OUT/gates.rpt
report_timing > $OUT/timing.rpt
report_power  > $OUT/power.rpt
report_qor    > $OUT/qor.rpt
write_hdl     > $OUT/${DESIGN}_netlist.v
write_sdc     > $OUT/${DESIGN}_out.sdc
puts "DONE. Reports are in $OUT"
