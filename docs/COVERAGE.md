# Functional and code coverage

## Covergroups (file: `tb/axi_coverage.sv`)

**Vocabulary:** A **covergroup** is a list of things we care about. A **coverpoint** is one variable we watch (for example the strobe). A **bin** is one value or range we want to see at least once. A **cross** wants two coverpoints to happen together. An **illegal bin** must never be hit. A **transition bin** is a sequence like "write then read".

The monitor calls `sample_wr` (line 57) and `sample_rd` (line 69) once per completed transaction.

## `cg_wr` (lines 15-30): 54 bins
| Coverpoint | Line | Bins | Count | Why it is there |
|---|---|---|---|---|
| `cp_region` | 17 | 16 registers + out-of-range | 17 | Every register was written and the error case was written |
| `cp_strb` | 18 | full (F), none (0), single (1,2,4,8), pair (3,C), other | 5 | Every kind of byte-strobe pattern |
| `cp_order` | 22 | AW first, W first, same cycle | 3 | Both legal arrival orders |
| `cp_gap` | 23 | gap 0, 1-3, 4 or more | 3 | How far apart AW and W arrived |
| `cp_wait` | 24 | 0, 1-3, 4 or more cycles | 3 | How long BVALID waited for BREADY (backpressure) |
| `cp_resp` | 25 | okay, slverr (+ illegal 01 and 11) | 2 | Both legal responses. The illegal bins are not counted as goals |
| `cp_align` | 27 | aligned, unaligned | 2 | Address bits [1:0] zero and non-zero |
| `x_order_wait` | 28 | cross 3 x 3 | 9 | Every arrival order with every wait length |
| `x_strb_resp` | 29 | cross 5 x 2 | 10 | Every strobe type with both responses, including strobes on out-of-range writes |

17 + 5 + 3 + 3 + 3 + 2 + 2 + 9 + 10 = **54**.

## `cg_rd` (lines 32-40): 30 bins
`cp_region` 17, `cp_wait` 3, `cp_resp` 2 (+illegal), `cp_align` 2, cross `x_wait_resp` 3 x 2 = 6. Total **30**.

## `cg_ops` (lines 43-47): 4 bins
`cp_seq` transitions: write then read, read then write, write then write, read then read. Total **4**.

**Grand total: 54 + 30 + 4 = 88 bins, 12 coverpoints, 3 crosses. Result 88/88 = 100%.**

## Which test hits which bin 
| Bins | Hit by |
|---|---|
| all 16 registers (write and read) | `scn_sanity`, `scn_strobes` (register 15), `scn_sweep`, random |
| out-of-range region and `slverr` | `scn_oor` and the 10% out-of-range random addresses |
| strobe none, single, pair, other | `scn_strobes` (1, 2, 4, 8, 3, C, 0, 5, A) and random strobes |
| `w_first` and `aw_first` | `scn_w_before_aw`, `scn_aw_before_w` |
| gap 4 or more | the same two scenarios (6 cycle delay) |
| `w1_3`, `w4p` (waits) | `scn_backpressure`, `scn_pipelined` and READY levels 50% and 15% |
| unaligned | `scn_unaligned` and the random unaligned bit |
| transitions | random mix of reads and writes |
| strobe x response cross | `scn_oor` writes with different strobes |

**Directed tests aim at the bins. Random fills the crosses.** That is the answer to "why both?".

---

## Why the coverage values are what they are

## The numbers
| Metric | Value | Meaning |
|---|---|---|
| Functional (covergroups) | 88/88 = **100%** | Every bin hit |
| Block | **100%** | Every block of RTL executed at least once |
| Expression | **100%** | Every condition combination was seen |
| Toggle | **99.23%** (518 of 522) | Every signal bit went 0 to 1 and 1 to 0, except 4 transitions |
| FSM | **n/a** | The design has no state machine (flags only), so there is nothing to measure |
| Block (IMC) | **100%** (62 of 62) | see above |
| Expression (IMC) | **100%** (44 of 44) | see above |
| Code coverage, total (IMC) | **99.36%** (624 of 628) | Block + expression + toggle |
| Code + functional, total (IMC) | **99.81%** (712 of 716) | Everything the tool counts |

## Why functional is 100%
We wrote the bins from the design's real features (registers, strobes, orders, delays, errors), then wrote one directed scenario for each rare bin, plus random traffic for crosses. We also had one more bin-hole check: a random-only run (`+RANDOM_ONLY`) shows holes, and the directed scenarios were added to close them. The holes were: out-of-range crosses, reset, and unaligned addresses.

## Why toggle is 99.23% and not 100%
Toggle coverage checks that each signal bit changes both from 0 to 1 and from 1 to 0. Two bits can never change: **bit 0 of `s_bresp` and of `s_rresp`**. Bit 0 of a response is 1 only for:
- `01` EXOKAY: **illegal** in AXI4-Lite (and we have assertions that it never occurs), or
- `11` DECERR: our slave never produces it (it only gives OKAY `00` or SLVERR `10`).

So these bits stay 0 forever. That is **correct behaviour, not a missed test**. In IMC we can waive them with this reason. The missing 4 of 522 are those two bits, going 0 to 1 and 1 to 0 on each.

The IMC toggle view lists exactly these two bits with a score of 0 (see `docs/images/coverage_toggle_s_bresp.png` and `coverage_toggle_s_rresp.png`).

If we waive those two bits, toggle coverage is effectively 100%.

## Why block and expression are 100%
The design is small, and every branch is reachable by our tests: write in range, write out of range, read in range, read out of range, each strobe bit, reset. The out-of-range tests and the strobe tests are what reach the last branches.

## Why FSM is "n/a"
FSM coverage measures states and transitions of a state machine. Our slave uses flags (`aw_pend`, `w_pend`, `ar_pend`, `s_bvalid`, `s_rvalid`) instead of an FSM, so the tool finds nothing to measure. It is not a failure.

## Why is functional coverage shown as "n/a" in IMC sometimes?
The covergroups live inside testbench classes, which are outside the DUT scope selected with `-covdut`. If IMC shows n/a for functional coverage, open the covergroup tab, or re-run with `setenv CCF 1`. The end-of-run log always prints the covergroup percentages, so use that as proof.

## Other numbers you may be asked
- **Verilator "88/96/100%"** that appears in some notes is a line-coverage number from another tool and is **not** the IMC result. Do not quote it.
- **Random numbers differ per simulator.** Hit counts (such as 161 or 183) change between runs. The 100% result does not, because the directed tests guarantee the rare bins.
- **5 of 5 seeds PASS:** we ran the same test with five different random seeds. All five passed with 0 assertion failures.
