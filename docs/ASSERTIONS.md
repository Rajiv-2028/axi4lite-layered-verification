# Assertions (file: `tb/axi_assertions.sv`)

**What an assertion is:** a rule written as code. The simulator checks it on every clock edge. If it is false at any edge, the run prints an error and the PASS line is not given.

**Who is being checked:** AXI has two sides. The master side (our driver) drives AWVALID, WVALID, ARVALID, BREADY, RREADY. The slave side (our DUT) drives AWREADY, WREADY, ARREADY, BVALID, RVALID and the responses. An assertion on a master-side signal checks that **our driver is legal**. An assertion on a slave-side signal checks **our DUT**.

**Words you need:** `|->` means "if the left side is true now, the right side must be true now". `|=>` means "if the left is true now, the right must be true on the next clock". `$stable(x)` means x did not change since the last clock. `$rose(x)` means x went from 0 to 1 at this clock. `$isunknown(x)` means x has an X or Z bit. `disable iff (!aresetn)` turns the rule off while reset is active. `##[1:64]` means "within 1 to 64 clocks".

**Counters used by the rules (lines 15-26):** `aw_cnt, w_cnt, b_cnt, ar_cnt, r_cnt` count completed handshakes on each channel. A write response is allowed only if `aw_cnt > b_cnt` and `w_cnt > b_cnt`, meaning there is an address and a data item that have not been answered yet.

## Group 1: Hold rule, 5 assertions (lines 66-80)
The AXI rule: once VALID is high, it must stay high and the payload must not change until READY.

```
property p_hold(valid, ready, payload);
  (valid && !ready) |=> (valid && $stable(payload));
endproperty
```
One property, used 5 times:

| # | Name | Line | Channel | Who it checks | Fails when |
|---|---|---|---|---|---|
| 1 | `a_aw_stable` | 71 | AW | our driver | AWADDR changes or AWVALID drops while AWREADY is 0 |
| 2 | `a_w_stable` | 73 | W | our driver | WDATA or WSTRB change or WVALID drops before WREADY |
| 3 | `a_ar_stable` | 75 | AR | our driver | ARADDR changes or ARVALID drops before ARREADY |
| 4 | `a_b_stable` | 77 | B | **our DUT** | BVALID drops or BRESP changes before BREADY (this is what heavy backpressure tests) |
| 5 | `a_r_stable` | 79 | R | **our DUT** | RVALID drops, or RDATA or RRESP changes, before RREADY |

Why it matters: if a sender could withdraw or change its data, the receiver could latch the wrong thing. It is the most important rule in AXI.
How we exercise it: `scn_backpressure` (READY high only 15% of cycles) and random READY levels of 15% and 50%.

## Group 2: Channel dependency, 2 assertions (lines 84-88)
| # | Name | Line | Rule | Fails when |
|---|---|---|---|---|
| 6 | `a_b_after_aw_w` | 84 | If BVALID is 1, then `aw_cnt > b_cnt` and `w_cnt > b_cnt` | The slave gives a write response before it got both the address and the data, or gives a second response for one write |
| 7 | `a_r_after_ar` | 87 | If RVALID is 1, then `ar_cnt > r_cnt` | The slave gives read data before a read address was accepted, or gives two data beats for one address |

Why it matters: the spec says the slave must wait for the address and data (write) or the address (read) before it answers.

## Group 3: Reset, 3 assertions (lines 91-97)
| # | Name | Line | Rule | Fails when |
|---|---|---|---|---|
| 8 | `a_rst_slave` | 91 | While `aresetn` is 0, then on the next clock BVALID and RVALID are 0 | The slave still shows a response during reset |
| 9 | `a_rst_master` | 93 | While `aresetn` is 0, then next clock AWVALID, WVALID, ARVALID are 0 | Our driver keeps a request alive through reset |
| 10 | `a_rst_release` | 96 | At the clock where `aresetn` rises, BVALID and RVALID are 0 | A stale response survives reset |

How we exercise it: `scn_reset` pulls reset low in the middle of traffic. Note that `disable iff` does not apply to rules 8 and 9 in the usual way, because they are written to start when reset is low.

## Group 4: No EXOKAY, 2 assertions (lines 100-103)
| # | Name | Line | Rule |
|---|---|---|---|
| 11 | `a_no_exokay_b` | 100 | When BVALID is 1, BRESP is not `01` |
| 12 | `a_no_exokay_r` | 102 | When RVALID is 1, RRESP is not `01` |

Why: EXOKAY is for exclusive access, which AXI4-Lite does not support.

## Group 5: No X or Z values, 4 assertions (lines 106-113)
| # | Name | Line | Rule | Catches |
|---|---|---|---|---|
| 13 | `a_no_x_ctrl` | 106 | AWREADY, WREADY, ARREADY, BVALID, RVALID are never X/Z | An uninitialised register in the slave |
| 14 | `a_no_x_b` | 108 | BRESP is not X/Z while BVALID is 1 | Unset response |
| 15 | `a_no_x_m` | 110 | AWVALID, WVALID, ARVALID, BREADY, RREADY are never X/Z | Our driver forgot to initialise a pin |
| 16 | `a_no_x_r` | 112 | RDATA and RRESP are not X/Z while RVALID is 1 | Reading a register that was never reset |

Why: X values in simulation can hide bugs, and they do not exist in real hardware. A valid output must always be 0 or 1.

## Group 6: Our slave's own promises, 6 assertions (lines 123-137)
These are **not AXI rules**. They are promises our design makes. They are labelled `a_dut_*` so nobody mixes them up.

| # | Name | Line | Rule | Fails when |
|---|---|---|---|---|
| 17 | `a_dut_one_wr` | 123 | While BVALID is 1, AWREADY and WREADY are both 0 | The slave would accept a second write before the first response is taken |
| 18 | `a_dut_one_rd` | 126 | While RVALID is 1, ARREADY is 0 | The slave would accept a second read before the first data is taken |
| 19 | `a_dut_b_single` | 129 | After a B handshake, BVALID is 0 on the next clock | A duplicate write response |
| 20 | `a_dut_r_single` | 131 | After an R handshake, RVALID is 0 on the next clock | Duplicate read data |
| 21 | `a_dut_bresp_decode` | 134 | If BVALID is 1, BRESP is OKAY when the last write address < 0x40, else SLVERR | The slave answers wrongly for an out-of-range or in-range write |
| 22 | `a_dut_rresp_decode` | 136 | Same for reads using the last read address | The same, for reads |

## Group 7: Watchdogs, 2 assertions (lines 174-177)
| # | Name | Line | Rule |
|---|---|---|---|
| 23 | `a_wd_b` | 174 | If AW and W are done and BVALID is not up, BVALID must come within 64 clocks (`TIMEOUT`) |
| 24 | `a_wd_r` | 176 | If AR is done and RVALID is not up, RVALID must come within 64 clocks |

Note: the AXI spec sets **no** maximum latency. 64 is our own project limit. We say "watchdog", not "protocol rule". It catches a hang.

**Count: 5 + 2 + 3 + 2 + 4 + 6 + 2 = 24.**

## Summary
"Of the 24: 5 are the hold rule on all 5 channels, 2 are 'answer only after the request', 3 are reset behaviour, 2 forbid EXOKAY, 4 forbid X/Z values, 6 are our slave's own promises (one at a time, single response, correct OKAY/SLVERR), and 2 are watchdogs for a hang."

# Cover properties (lines 143-171)

An assertion that passes proves nothing if the situation never happened. Cover properties **prove that the interesting situations really occurred**. They show up in IMC with a hit count. A cover with 0 hits means the test never reached that situation.

| # | Name | Line | Situation it proves happened | Test that creates it |
|---|---|---|---|---|
| 1 | `cv_w_before_aw` | 159 | W handshake before AW | `scn_w_before_aw` |
| 2 | `cv_aw_before_w` | 160 | AW handshake before W | `scn_aw_before_w` |
| 3 | `cv_aw_w_same_edge` | 161 | AW and W on the same clock edge | normal writes with zero delay |
| 4 | `cv_b_backpressure` | 162 | BVALID waited at least one cycle for BREADY | `scn_backpressure` |
| 5 | `cv_r_backpressure` | 163 | RVALID waited at least one cycle for RREADY | `scn_backpressure` |
| 6 | `cv_back_to_back_wr` | 164 | A new write address right after a response | random traffic |
| 7 | `cv_back_to_back_rd` | 165 | A new read address right after a read data | random traffic |
| 8 | `cv_early_next_w` | 166 | The master offers the next W while B is still pending | `scn_pipelined` |
| 9 | `cv_slverr_write` | 167 | A write got SLVERR | `scn_oor` |
| 10 | `cv_slverr_read` | 168 | A read got SLVERR | `scn_oor` |
| 11 | `cv_unaligned_wr` | 169 | An unaligned write address | `scn_unaligned` |
| 12 | `cv_unaligned_rd` | 170 | An unaligned read address | `scn_unaligned` |
| 13 | `cv_reset_mid_test` | 171 | Reset released after traffic had started | `scn_reset` |

