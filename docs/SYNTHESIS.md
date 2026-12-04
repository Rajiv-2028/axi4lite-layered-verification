# Synthesis (Cadence Genus 21.14, SCL180)


| Term | Meaning |
|---|---|
| Synthesis | Turning the RTL code into real logic gates for a chip |
| Library SCL180 | The set of standard cells (180 nm technology), slow corner |
| Area | Silicon size. 64,883 um2, 1131 cells, 86.5% flip-flops (the 16 x 32 register file is 512 of the 647 flip-flops) |
| Slack | Required time minus arrival time. 0 or more means the timing is met |
| Critical path | The slowest path between two flip-flops. It limits the clock speed |
| Power | 3.53 mW at 10 ns, mostly flip-flop internal power. About 9x higher at 2 ns because the clock is 5x faster |

**Timing sweep:** we reduced the clock period from 10 ns until timing failed. Slack: 10 ns 5522 ps, 8 ns 3286, 6 ns 1359, 5 ns 579, 4 ns 171, 3 ns 11, 2.5 ns 0, 2 ns 0, 1.5 ns -237 (fails). **Fastest period that meets timing: 2.0 ns (500 MHz).**

**Critical paths:** at 2.0 ns: `awaddr_q_reg[31]` to the address decode to `regs_reg[0][22]` (the write path). At 10 ns: `s_rvalid_reg` to `s_rdata_reg[22]` (the read data mux).

## Schematics (Cadence Genus 21.1, SCL180)

![whole design](images/genus_whole_design.png)
*The whole design in module view. Most of it is the 16 x 32-bit register file: 512 of the 647 flip-flops.*

![critical path](images/genus_critical_path.png)
*Critical path at a relaxed clock (10 ns): `s_rvalid_reg` to `s_rdata_reg[22]`: a flip-flop, a chain of NAND/NOR/AOI gates (the read-data mux) and the capturing flip-flop.*

![netlist zoom](images/genus_netlist_zoom.png)
*A zoom into the mapped netlist: standard cells of the register file and read-data mux.*

![inputs and control logic](images/genus_inputs_control_logic.png)
*The input side: `s_awvalid`, `s_wvalid` and `s_bready` feeding the control flops through AOI/NOR gates.*

![outputs](images/genus_outputs.png)
*The output side: `s_bresp`, `s_bvalid`, `s_wready`, `s_awready` and `s_rdata[31:0]`.*

### Logic feeding each control flop

| Flop | Picture |
|---|---|
| `aw_pend_reg` | ![](images/genus_cone_aw_pend.png) |
| `w_pend_reg` | ![](images/genus_cone_w_pend.png) |
| `s_bvalid_reg` | ![](images/genus_cone_bvalid.png) |
| `ar_pend_reg` | ![](images/genus_cone_ar_pend.png) |
| `s_rvalid_reg` | ![](images/genus_cone_rvalid.png) |
