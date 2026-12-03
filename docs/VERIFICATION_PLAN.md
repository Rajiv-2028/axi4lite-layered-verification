# Verification plan and traceability

Every behaviour I wanted to prove, the stimulus that exercises it, the checker that would catch it going wrong, and the coverage item that shows it really happened. If a row has no stimulus, no checker or no coverage, it is a hole. I used this table to find the holes.

Short names: `scn_*` are tasks in `tb/axi_generator.sv`, `a_*` are assertions in `tb/axi_assertions.sv`, `cv_*` are cover properties in the same file, `cg_*` / `cp_*` / `x_*` are in `tb/axi_coverage.sv`.

| # | Behaviour | Stimulus | Checked by | Shown to happen by |
|---|---|---|---|---|
| 1 | VALID stays up and payload stays stable until READY (all 5 channels) | `scn_backpressure`, random READY at 100 / 50 / 15 % | `a_aw_stable`, `a_w_stable`, `a_ar_stable`, `a_b_stable`, `a_r_stable` | `cv_b_backpressure`, `cv_r_backpressure`, `cp_wait` |
| 2 | Write address and data accepted in either order, or together | `scn_w_before_aw`, `scn_aw_before_w`, zero-delay writes | scoreboard, `a_b_after_aw_w` | `cv_w_before_aw`, `cv_aw_before_w`, `cv_aw_w_same_edge`, `cp_order`, `cp_gap` |
| 3 | Byte strobes write only the selected bytes | `scn_strobes`, random strobes | scoreboard (model applies the strobe) | `cp_strb`, `x_strb_resp` |
| 4 | Every register can be written and read back | `scn_sanity`, `scn_sweep`, random | scoreboard | `cp_region` (16 bins) |
| 5 | Address 0x40 and above: SLVERR, no state change, no aliasing | `scn_oor`, about 1 in 10 random addresses | scoreboard, `a_dut_bresp_decode`, `a_dut_rresp_decode` | `cv_slverr_write`, `cv_slverr_read`, `cp_region` (oor bin), `cp_resp`, `x_strb_resp` |
| 6 | Address bits [1:0] are ignored | `scn_unaligned`, random unaligned bit | scoreboard | `cv_unaligned_wr`, `cv_unaligned_rd`, `cp_align` |
| 7 | One write and one read outstanding, one response per request | `scn_pipelined` (BREADY high 10 % of the time) | `a_dut_one_wr`, `a_dut_one_rd`, `a_dut_b_single`, `a_dut_r_single` | `cv_early_next_w`, `cv_back_to_back_wr`, `cv_back_to_back_rd` |
| 8 | A response is never given before its request | all scenarios | `a_b_after_aw_w`, `a_r_after_ar`, monitor (unmatched response counter) | |
| 9 | Reset clears everything, also in the middle of traffic | `scn_reset` | `a_rst_slave`, `a_rst_master`, `a_rst_release`, scoreboard model reset | `cv_reset_mid_test` |
| 10 | Only legal response codes (no EXOKAY, no DECERR) | all scenarios | `a_no_exokay_b`, `a_no_exokay_r`, `illegal_bins` in `cp_resp` | |
| 11 | No X or Z on control and response signals | all scenarios | `a_no_x_ctrl`, `a_no_x_b`, `a_no_x_m`, `a_no_x_r` | |
| 12 | The slave never hangs | all scenarios | `a_wd_b`, `a_wd_r` (64 cycles), generator drain timeout | |
| 13 | Read and write mixed in every order | random | scoreboard | `cg_ops` (4 transition bins) |

## What this table does not claim
- Only one outstanding transaction per direction is verified, because that is all the design supports.
- The 64-cycle watchdog is my own limit. AXI4-Lite has no latency bound.
- Passing this plan means "no failures in the situations listed". It is not a proof of correctness.
