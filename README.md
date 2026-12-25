# AXI-4-Lite Protocol Verification using Layered testbench

This is our FFVD end-sem mini project at PES University. We wrote a layered SystemVerilog testbench for an AXI4-Lite slave that has 16 registers, and checked it with assertions, functional coverage and code coverage. We also ran the slave through Genus to see how fast it can be clocked. Everything here was run in the college lab with Cadence tools, and the numbers below are copied from those runs.

![waveform of the first writes and reads](docs/images/waveform_reset_and_first_writes.png)

The picture is the start of a run: reset is released at 46 ns, four writes go in, and the reads give the same data back.

## What is in the repo

```
rtl/             axi_slave_v2.sv, the slave
tb/              the 12 testbench files
scripts/         run_sim.sh, regress.sh, genus.tcl, cov.ccf
docs/            notes on the design, testbench, assertions, coverage, waveforms, synthesis
docs/images/     waveform, IMC and Genus screenshots
```

If you are new to AXI4-Lite, start with [docs/AXI4LITE_BASICS.md](docs/AXI4LITE_BASICS.md). The line-by-line explanation of the slave is in [docs/DESIGN.md](docs/DESIGN.md). [docs/VERIFICATION_PLAN.md](docs/VERIFICATION_PLAN.md) has a table with 13 behaviours, and for each one the test, the checker and the coverage item.

## The slave

`rtl/axi_slave_v2.sv` is 142 lines. It has 16 registers of 32 bits, at 0x00 to 0x3C.

- Write address and write data can come in any order. The slave keeps a flag for each, and writes the register (with byte strobes) once both have arrived.
- An address of 0x40 or more gets SLVERR as the response and no register changes.
- AWREADY, WREADY and ARREADY depend only on the slave's own state, not on the master's VALID.
- Only one write and one read can be in progress at a time. While a write response is waiting, the slave does not accept the next address and data.

## The testbench

It has the usual layers: a generator, a driver, a monitor, a scoreboard and coverage. The assertions are a separate module that watches the same pins.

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

The generator has directed scenarios (data before address, out-of-range, back-pressure, pipelined writes, reset in the middle) and constrained random after that.

Two things we did on purpose:

- The driver has five engines running at the same time, one each for AW, W, AR, BREADY and RREADY. The AXI channels do not wait for each other, and with a single loop we could only send one ordering of address and data. With five engines we get address first, data first and same cycle, with random delays.
- The monitor only watches the pins. It does not look at what the driver planned to send, so a bug in the driver cannot hide itself.

A run counts as PASS only if the scoreboard has no mismatch, there is no leftover or unmatched request or response, no assertion fails and nothing times out.

## Results

| | |
|---|---|
| Simulation | PASS, 0 assertion failures, 0 scoreboard mismatches. Xcelium 22.09 (also checked on NCVerilog), 5 of 5 seeds |
| Functional coverage | 88 of 88 bins (cg_wr 54, cg_rd 30, cg_ops 4) |
| Code coverage (IMC) | block 62/62, expression 44/44, toggle 518/522 (99.23 %) |
| Assertions | 24 assertions and 13 cover properties |
| Synthesis (Genus, SCL180 slow corner) | slack 0 ps at 2.0 ns (500 MHz), fails at 1.5 ns (-237 ps). Area 64,883 um2, 1131 cells, 3.53 mW at 10 ns |

The end of one of our runs (the counts change with the seed):

```
---------------- ASSERTION SUMMARY ----------------
  all protocol assertions held (0 failures)
SCOREBOARD: writes checked=167 reads checked=191 mismatches=0
MONITOR : completed writes=167 reads=191 | B transfers=167 R transfers=191 | unmatched responses=0
=============================================================
  AXI4-Lite layered testbench RESULT :  PASS
```

### Why toggle coverage is 99.23 % and not 100 %

The 4 missing toggle bits are `s_bresp[0]` and `s_rresp[0]` (each is missing a rise and a fall). Bit 0 of a response is 1 only for EXOKAY, which AXI4-Lite does not allow (we have an assertion that checks it never happens), or for DECERR, which this slave never sends. So these bits cannot toggle. The IMC screenshots are in [docs/COVERAGE.md](docs/COVERAGE.md).

![IMC toggle view](docs/images/coverage_toggle_s_bresp.png)

## What happened with the course repository slave

We also ran our testbench on the small slave from the course repository (credit at the bottom). It fails, and these are the four problems we saw:

1. WREADY stays high after the write data has been accepted, so extra data can be taken.
2. There is a second write response that should not be there.
3. RVALID goes high in the same cycle as ARREADY, before the read address handshake is finished.
4. There is no error for an out-of-range address. Addresses 0x40 and above wrap around onto the 16 registers.

Eight of our assertions fire on it. The testbench that came with that slave does not see any of this. It sends four writes one after the other, always full words and always in range. `axi_slave_v2` is our fixed version.

## Reading the waveforms

A transfer happens on a rising clock edge where VALID and READY are both 1. A few things to look for in [docs/WAVEFORMS.md](docs/WAVEFORMS.md):

- Data before address (around 440 ns in the first microsecond): WVALID goes up first, AWVALID comes six cycles later, and BVALID comes only after both.
- Out-of-range write: AWADDR is 0x40 or more, BRESP is 2 (SLVERR) and the register does not change.
- BRESP only means something while BVALID is high. The slave does not clear it afterwards, so a 2 can stay on the wire after the response is over.
- Pipelined writes with a slow response channel: AWREADY and WREADY stay low as long as BVALID is high, and the next write waits.

## Synthesis

We reduced the clock period from 10 ns until timing failed. Slack was +5522 ps at 10 ns, +579 ps at 5 ns, +11 ps at 3 ns, 0 ps at 2.0 ns and -237 ps at 1.5 ns.

The simple slave from the course repository goes down to 1.5 ns. Ours is about 10 % bigger (64,883 against 58,605 um2 at 10 ns) and stops at 500 MHz instead of about 667 MHz. Our slave stores the address and data and then decodes the stored address before writing, and that makes the write path longer. At 2 ns the critical path runs from `awaddr_q_reg[31]` through the decode to `regs_reg[0][22]`.

![critical path](docs/images/genus_critical_path.png)

More schematics are in [docs/SYNTHESIS.md](docs/SYNTHESIS.md).

## Things we learned

- A test that passes only proves what it looks at. The course testbench passes on a slave that has four real problems.
- Random stimulus alone left holes in coverage (out-of-range crosses, reset, unaligned addresses). The directed scenarios closed them.
- AXI rules and the promises of our own slave are different things. The `a_dut_*` assertions are promises of this slave, and the 64-cycle watchdog is our own limit, not part of AXI.
- Tool problems: Xcelium 22.09 needs a literal string in `$shm_open`, and covergroups inside classes can show "n/a" in IMC until the coverage scope is set. The hit counts change between simulators, but the 100 % stays.

## Limits

The slave handles one transaction at a time per direction. We did not use UVM, we did not do formal verification, and we did not test with several masters. The numbers above are from Xcelium and IMC.

## Tools

| Tool | What we used it for |
|---|---|
| Cadence Xcelium 22.09 (`xrun`) | compile, simulate, collect coverage |
| Cadence NCVerilog / Incisive 15.2 | second simulator run (`SIM=ncverilog`) |
| SimVision | waveforms (the screenshots in `docs/images/`) |
| Cadence IMC 23.09 | functional and code coverage (block, expression, toggle) |
| Cadence Genus 21.1 with SCL180 cells | synthesis, timing sweep, area, power, schematics |
| Bash and Tcl | `run_sim.sh`, `regress.sh`, `genus.tcl`, `cov.ccf` |
| Git and GitHub | this repository |

SystemVerilog features used: classes, mailboxes, virtual interfaces, constrained randomization, SVA (parameterised properties, `$stable`, `$rose`, `$isunknown`, cover properties, watchdogs), covergroups with crosses, illegal bins and transition bins.

## Team

Y Rajiv (PES1UG24EC245), Y Chinmay Raju (PES1UG24EC244), Sudhanva (PES1UG24EC300). PES University, 3rd year ECE.

## Credit

We started from the course repository by Dibya Mohanty (https://github.com/DibyaMohanty23/verification_axi4-lite_protocol), which has a small AXI4-Lite slave and a basic testbench. The slave and the testbench here are rewritten and extended from that.
