# AXI4-Lite slave: layered SystemVerilog testbench, assertions and coverage

**AXI-4-Lite Protocol Verification using Layered testbench**

This is my FFVD end-semester project, done as a team of three. We took an AXI4-Lite slave with 16 registers and tried to break it. The slave, the testbench, 24 assertions, three covergroups and a Genus synthesis run are all here. The main idea of the project is not the slave, which is small. It is how I convince myself, and now you, that it behaves.

![waveform of the first writes and reads](docs/images/waveform_reset_and_first_writes.png)

## If you only have two minutes

1. Look at the waveform above: reset is released at 46 ns, four writes go in, and the reads give the same data back.
2. Read the [verification plan](docs/VERIFICATION_PLAN.md). It lists 13 behaviours, and for each one the test, the checker and the coverage item.
3. Read "What it caught" below. The same testbench made a simpler slave from the course repository fail, in four different ways.
4. Look at the numbers at the end of the next section.

## What I built and what it does

The slave (`rtl/axi_slave_v2.sv`, 142 lines) has 16 registers of 32 bits at 0x00 to 0x3C.

- Write address and write data can arrive in any order. Each is held by its own flag, and the register is written, with byte strobes, once both are there.
- An address at 0x40 or above gets `SLVERR` and nothing is written.
- READY depends only on the slave's own state, never on the master's VALID.
- One write and one read can be in flight at a time. While a write response is waiting, the slave refuses the next address and data.

The testbench (`tb/`, 12 files) is layered: a generator, a driver, a passive monitor, a scoreboard and coverage, plus an assertion module on the same pins.

```mermaid
flowchart LR
  GEN["Generator<br/>directed + constrained random"] -->|mailboxes| DRV["Driver<br/>one engine per channel"]
  DRV --> PINS(("AXI4-Lite pins"))
  PINS --> DUT[("axi_slave_v2")]
  DUT --> PINS
  PINS --> MON["Monitor (passive)"]
  PINS --> SVA["24 assertions, 13 covers"]
  MON --> SB["Scoreboard<br/>16-register model"]
  MON --> COV["Covergroups"]
```

Two choices I would defend in an interview:

- **The driver has five independent engines (AW, W, AR, BREADY, RREADY).** AXI channels do not wait for each other, so a single-threaded driver can only produce one ordering. With five engines, "address first", "data first" and "same cycle" all happen, with random delays and back-pressure.
- **The monitor never looks at what the driver meant to send.** It only watches the pins. If it trusted the driver, a driver bug would be checked against itself.

A run passes only if the scoreboard has no mismatch, the monitor has no unmatched response or leftover request, no assertion fires and nothing times out.

## Numbers

| | |
|---|---|
| Simulation | PASS with 0 assertion failures and 0 scoreboard mismatches (Xcelium 22.09, also NCVerilog), 5 of 5 seeds |
| Functional coverage | 88 of 88 bins (`cg_wr` 54, `cg_rd` 30, `cg_ops` 4), with crosses, illegal bins and transition bins |
| Code coverage (IMC) | block 62/62, expression 44/44, toggle 518/522 (99.23 %) |
| Assertions | 24, plus 13 cover properties |
| Synthesis (Genus, SCL180 slow corner) | slack 0 ps at 2.0 ns (500 MHz), fails at 1.5 ns (-237 ps); 64,883 um2, 1131 cells, 3.53 mW at 10 ns |

A real end of a run (one of the runs; counts change with the seed):

```
---------------- ASSERTION SUMMARY ----------------
  all protocol assertions held (0 failures)
SCOREBOARD: writes checked=167 reads checked=191 mismatches=0
MONITOR : completed writes=167 reads=191 | B transfers=167 R transfers=191 | unmatched responses=0
=============================================================
  AXI4-Lite layered testbench RESULT :  PASS
```

## The part I like best: the 99.23 %

Toggle coverage is not 100 %, and I left it that way on purpose. The four missing items are two bits, `s_bresp[0]` and `s_rresp[0]`, each missing a rise and a fall. Bit 0 of a response is 1 only for EXOKAY (not allowed in AXI4-Lite, and I assert that it never happens) or DECERR (this slave never returns it). So those bits cannot toggle, and a 100 % would only mean I had broken something. The IMC views are in [docs/COVERAGE.md](docs/COVERAGE.md).

![IMC toggle view](docs/images/coverage_toggle_s_bresp.png)

## What it caught

The course repository comes with a small AXI4-Lite slave and a testbench that sends four serial writes. I ran my testbench against that slave, and it fails. Four findings:

1. `WREADY` stays high after the write data was accepted, so extra data can be swallowed.
2. A second, spurious write response.
3. `RVALID` rises in the same cycle as `ARREADY`, before the read address handshake is complete.
4. No error on an out-of-range address: 0x40 and above wrap onto the 16 registers.

Eight different assertions fire on it. The original testbench cannot see any of this because it never overlaps transfers, never uses partial strobes and never goes out of range. That is what made me build the testbench the way I did, and `axi_slave_v2` is the fixed version.

## Reading the waveforms

Nothing in AXI is called "handshake". A transfer happens on a rising clock edge where VALID and READY are both 1. A few things worth looking for in the pictures in [docs/WAVEFORMS.md](docs/WAVEFORMS.md):

- Data before address (around 440 ns in the first microsecond): `wvalid` rises first and `awvalid` comes six cycles later; `bvalid` only comes after both.
- Out-of-range write: `awaddr` is 0x40 or higher, `bresp` is 2, and the register is untouched.
- `bresp` is only meaningful while `bvalid` is high. The slave does not clear it afterwards, which is why a 2 can stay on the wire after the response is gone.
- Pipelined writes with a slow response channel: `awready` and `wready` stay low for as long as `bvalid` is high, and the next write waits.

## Synthesis

I swept the clock period down from 10 ns until timing broke: slack was +5522 ps at 10 ns, +579 ps at 5 ns, +11 ps at 3 ns, 0 ps at 2.0 ns, and -237 ps at 1.5 ns. The simple slave from the course repository gets to 1.5 ns, so correctness costs something: mine is about 10 % bigger (64,883 against 58,605 um2 at 10 ns) and tops out at 500 MHz instead of about 667 MHz. It stores the address and data and decodes the stored address before writing, which lengthens the write path. The critical path at 2 ns runs from `awaddr_q_reg[31]` through the decode to `regs_reg[0][22]`.

![critical path](docs/images/genus_critical_path.png)

More schematics, including the logic around each control flop, are in [docs/SYNTHESIS.md](docs/SYNTHESIS.md).

## Things I learned the hard way

- A passing test proves only what the test looks at. Four real problems were invisible to a testbench that sends four serial full-word writes.
- Random-only stimulus left holes: out-of-range crosses, reset, unaligned addresses. Directed scenarios closed them. Random then filled the crosses.
- Protocol rules and design promises are different things. My `a_dut_*` assertions are promises of this slave, not AXI rules, and the 64-cycle watchdog is my own limit.
- The tools have quirks: Xcelium 22.09 wants a literal string in `$shm_open`; covergroups inside classes can show "n/a" in IMC until the coverage scope is set; hit counts change between simulators while the 100 % does not.

## Known limits

It handles one outstanding transaction per direction, there is no UVM, no formal proof, and no coverage of a real multi-master interconnect. The numbers above come from Xcelium and IMC.

## Tools I used (and what I used them for)

| Tool | Used for |
|---|---|
| Cadence Xcelium 22.09 (`xrun`) | Compile and simulate the design and testbench, collect coverage |
| Cadence NCVerilog / Incisive 15.2 | Second simulator run (`SIM=ncverilog`), the design and testbench also pass there |
| SimVision | Waveform debugging (the screenshots in `docs/images/`) |
| Cadence IMC 23.09 | Merge and read functional and code coverage (block, expression, toggle) |
| Cadence Genus 21.1 + SCL180 standard cells | Synthesis, timing sweep, area, power, schematics |
| Bash and Tcl scripts | `run_sim.sh`, `regress.sh` (multi-seed), `genus.tcl`, `cov.ccf` |
| Git and GitHub | This repository |

SystemVerilog features used: classes, mailboxes, virtual interfaces, constrained randomization (`rand`, `dist`, implication), SVA (parameterised properties, `$stable`, `$rose`, `$isunknown`, cover properties, watchdogs with `##[1:N]`), covergroups with crosses, `illegal_bins` and transition bins.

## Run it

Cadence Xcelium, from the repository root:
```
bash scripts/run_sim.sh R1          # one run with coverage
bash scripts/regress.sh 5           # five seeds
```
Look for `RESULT : PASS`. Options: `+N_RANDOM=n`, `+SERIAL`, `+RANDOM_ONLY`, `+QUIET`.

Synthesis: `env DESIGN=axi_slave_v2 PERIOD=10 genus -f scripts/genus.tcl`.

## Where things are

```
rtl/             axi_slave_v2.sv
tb/              the 12 testbench files
scripts/         run_sim.sh, regress.sh, genus.tcl, cov.ccf
docs/            VERIFICATION_PLAN, DESIGN, TESTBENCH, ASSERTIONS, COVERAGE, WAVEFORMS, SYNTHESIS, AXI4LITE_BASICS
docs/images/     waveform, IMC and Genus screenshots
```

## Team

Y Rajiv (PES1UG24EC245), Y Chinmay Raju (PES1UG24EC244), Sudhanva (PES1UG24EC300). PES University, 3rd year ECE.

## Credits

The starting point was the course repository by Dibya Mohanty (https://github.com/DibyaMohanty23/verification_axi4-lite_protocol): a small AXI4-Lite slave with a basic testbench. The slave and the testbench here are rewritten and extended.
