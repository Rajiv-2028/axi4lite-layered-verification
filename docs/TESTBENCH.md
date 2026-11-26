# Layered testbench

## Testbench, file by file

### Big picture
```
generator --> mailboxes (aw_mb, w_mb, ar_mb) --> driver --> pins --> DUT
                                                              |
DUT --> pins --> monitor --> mon2sb mailbox --> scoreboard
                    |
                    +--> coverage
assertions: separate module, also watches the pins
```
Why "layered": each block has one job and talks to the next through a mailbox or the interface, so you can change one block without touching the others.

### `tb/axi_cfg.sv` (22 lines): the knobs
| Line | Knob | Meaning |
|---|---|---|
| 6-7 | `b_ready_pct`, `r_ready_pct` | Chance per cycle that BREADY / RREADY is high. 100 = always, 15 = heavy backpressure |
| 8 | `verbose` | Print one line per checked transaction |
| 9 | `exp_err_oor` | Expect SLVERR for addresses >= 0x40 |
| 10 | `n_random` | Number of random batches (default 50, override `+N_RANDOM=n`) |
| 11 | `drain_timeout` | Cycles without progress that count as a deadlock |
| 12 | `serialize_writes` | `+SERIAL` makes one write at a time |
| 13 | `random_only` | `+RANDOM_ONLY` skips directed tests (coverage-hole demo) |

### `tb/axi_transaction.sv` (48 lines): one read or write as an object
- Lines 8-15: the **random** fields: `op`, `addr`, `data`, `strb`, `unaligned`, and a delay for each channel (`aw_dly`, `w_dly`, `ar_dly`).
- Lines 18-21: **observed** fields, filled by the monitor: response, read data, and cycle numbers of each handshake.
- Lines 24-26: knobs the generator sets **before** randomizing (`addr_lo`, `addr_hi`, `force_op`).
- **Constraints (lines 28-38):**
  - `c_op`: forces read or write.
  - `c_range`: address inside the window.
  - `c_align`: `dist` gives 80% aligned, 20% unaligned, and an **implication** (`->`) ties the `unaligned` flag to address bits [1:0].
  - `c_strb`: `dist` gives strobe F most often (10), 0 sometimes (1), any partial pattern otherwise (8 spread).
  - `c_dly`: every delay 0 to 6 cycles.
- Line 40-42: `do_random()` calls `randomize()` once.

### `tb/axi_generator.sv` (285 lines): the test plan
- `put_wr` / `put_rd` (lines 30-40): put the same transaction object into the AW and W mailboxes for a write, or AR for a read.
- `mk_wr` / `mk_rd` (lines 42-53): build one transaction.
- `set_ready` (line 55): sets the backpressure level.
- **`drain` (lines 65-86): waits until every response is back** (or reports a timeout after 3000 idle cycles). This makes sure a read never races a write to the same register, so the scoreboard's expected value is always clear.
- Directed scenarios (section 7 explains each): lines 89-212.
- Random (lines 215-258) and the final sweep (lines 260-265).
- `run_all` (lines 267-284) runs everything in order.

### `tb/axi_driver.sv` (112 lines): turns transactions into pin wiggles
**Key idea (header, lines 4-14): AXI has 5 independent channels, so the driver is 5 independent engines.**
- `aw_engine` (60-70): waits `aw_dly` cycles, drives AWVALID and AWADDR, keeps them until AWREADY.
- `w_engine` (72-83): same for W.
- `ar_engine` (85-95): same for AR.
- `b_ready_engine` and `r_ready_engine` (99-111): toggle BREADY / RREADY randomly with the chance from `cfg`. **This is how we create backpressure.**
- Because AW and W engines never wait for each other, the order is whatever the delays say: AW first, W first, or the same cycle. 
- Handshake style (line 67): `do @(posedge aclk); while (!awready);`. VALID stays up until the edge where READY is 1.

### `tb/axi_monitor.sv` (93 lines): passive observer
- **Never looks at what the driver intended**, only at the pins. Otherwise a driver bug would be checked against itself.
- Every clock edge, a transfer happened if VALID and READY are both 1.
- Lines 40-45: records AW and W transfers in queues.
- Lines 46-63: when B is handshaken, pairs it with the oldest AW and W, builds a complete write transaction, **samples coverage** (line 60) and sends it to the scoreboard (line 61). If no matching AW/W exists it counts a protocol error (lines 50-53).
- Lines 65-84: the same for reads.
- Lines 34-36: on reset, clears all queues.

### `tb/axi_scoreboard.sv` (77 lines): the answer key
- Line 15: `mem[16]`, the reference copy of the registers.
- `check` (lines 42-72) for each transaction the monitor reports:
  - **Write:** if out of range, expect SLVERR (line 50). Otherwise expect OKAY (line 52) and update `mem` using the strobe (lines 53-54).
  - **Read:** if out of range, expect SLVERR (line 60). Otherwise expect OKAY and compare data with `mem` (lines 62-64).
- `reset_model` (24-26): clears the copy after a reset.
- `fail` (36-40): counts mismatches and prints the first 10.

### `tb/axi_coverage.sv` (85 lines)
See section 9.

### `tb/axi_env.sv` (64 lines)
- `build` (21-30): creates config, mailboxes, coverage, driver, monitor, scoreboard, generator.
- `run` (32-42): starts the driver, monitor and scoreboard, waits for reset release, runs the generator.
- `report` (45-63): **the pass/fail rule** (line 51-52): PASS only if scoreboard mismatches = 0, monitor protocol errors = 0, no leftover requests, no timeout, and assertion failures = 0.

### `tb/tb_top.sv` (78 lines)
- Lines 24-25: 100 MHz clock. Lines 27-31: 5-cycle power-up reset.
- Line 34: `aresetn = rstn & ~rst_req`. The generator can pull reset low in the middle of the test.
- Line 42: the assertion checker is instantiated and watches the same pins.
- Lines 47-54: creates the environment, runs it, prints the reports, finishes.
- Lines 56-60: global timeout safety net.
- Lines 62-77: waveform dump (`SHM_WAVES` for SimVision, otherwise a VCD file).

### `tb/axi_pkg.sv` (20 lines)
Puts all classes in one package. Compile order matters: interface, package, assertions, DUT, top.

---

## How the output is evaluated

We judge the DUT in **four independent ways**, because each catches something different:

| Layer | Question it answers | File | How a failure shows up |
|---|---|---|---|
| **Scoreboard** | Is the **data and the response code** right? | `axi_scoreboard.sv` | `[SB] ... expected 0x..., got 0x...` |
| **Monitor** | Did every response have a matching request, and did every request get a response? | `axi_monitor.sv` | `B response with no matching AW/W handshake` or "leftover requests" |
| **Assertions** | Is the **protocol timing** right, every clock? | `axi_assertions.sv` | `[SVA @time] message` and a summary at the end |
| **Coverage** | Did we **try enough situations**? | `axi_coverage.sv` and IMC | percentage per bin in IMC |

**Pass rule (`axi_env.sv` lines 51-52):** PASS only if all of these are true:
- scoreboard mismatches = 0
- monitor unmatched responses = 0 and no leftover requests
- assertion failures = 0
- no deadlock timeout

**How to say it:** "The scoreboard checks *what* came back. The assertions check *when and how* it came back. Coverage tells us *how much we tried*. A test passes only if the scoreboard, monitor and assertions are all clean."

**Where to see the result:** the end of the run log prints `AXI4-Lite layered testbench RESULT : PASS` and the counts. The IMC window shows coverage. SimVision shows the waveforms.

---

## Test scenarios and edge cases

All in `tb/axi_generator.sv`. Each is a small story aimed at one kind of problem.

| # | Scenario (lines) | What we send | What we expect | Why it matters (edge case) |
|---|---|---|---|---|
| 1 | `scn_sanity` (89-96) | Write registers 0 to 3, read back | Same data | Basic path works |
| 2 | `scn_w_before_aw` (98-105) | W data first, address 6 cycles later | Slave waits for both, then OKAY | **Order case.** A legal order many designs get wrong |
| 3 | `scn_aw_before_w` (107-114) | Address first, data 6 cycles later | Same | The opposite order |
| 4 | `scn_strobes` (116-128) | Write with strobes 1, 2, 4, 8, 3, C, 0, 5, A to register 15, read back each time | Only the selected bytes change; strobe 0 changes nothing | **Hard to judge case.** A wrong byte can hide for a long time |
| 5 | `scn_oor` (130-154) | Addresses 0x40, 0x44, 0x100, 0xFFFFFFFC write and read; also out-of-range writes with different strobes | SLVERR, no state change, **no aliasing** (0x50 must not show register 4's data) | **Address decode edge case** |
| 6 | `scn_unaligned` (157-172) | Addresses 0x05, 0x0A, 0x4F | Bits [1:0] ignored: 0x05 is register 1, 0x0A is register 2; 0x4F is SLVERR | **Unaligned address case** |
| 7 | `scn_backpressure` (194-202) | BREADY and RREADY high only 15% of cycles | Responses wait, VALID and data stay stable | **Slow case.** Tests the hold rule and the watchdog |
| 9 | `scn_reset` (175-192) | Write 3 registers, read one, **pull reset low**, then read all 16 | Every register reads 0, no response survives | **Reset in the middle** |
| 10 | `scn_random` (232-258) | 50 batches: random addresses (about 10% out of range), strobes, delays, backpressure of 100%, 50% or 15% | Scoreboard agrees on every read | Finds what we did not think of |
| 11 | `scn_sweep` (260-265) | Read all 16 registers at the end | All match the model | Catches silent corruption |

**How to explain the slow / hard-to-judge cases:** "These are cases where the design does not fail loudly. A wrong strobe byte, an address that wraps, or an extra write swallowed under backpressure only shows up if you check every byte and every response against a reference model. That is why we use a scoreboard with a full model and assertions instead of looking at a few values."

