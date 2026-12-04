# Waveforms explained

## Screenshots (Cadence SimVision)

![reset and first writes](images/waveform_reset_and_first_writes.png)
*Reset is released at 46 ns. Four writes (A0000000 to A0000003, strobe F), then the reads return the same data.*

![first microsecond](images/waveform_first_1us.png)
*The first microsecond: directed scenarios in order, including data arriving before the address (around 440 ns).*

![stable data and responses](images/waveform_stable_data_and_responses.png)
*A close-up around 6930 ns: address, data and strobe stay stable while the handshake is pending, and BRESP holds the last response (2 = SLVERR from an earlier out-of-range write) until the next write sets it to 0.*



### How to read the waveform window
Each row is a signal over time. Time goes left to right. A line high is 1, low is 0. A bus (like `awaddr`) shows its value in hex in the middle of a box. The red vertical line is the cursor. The names on the left are the signals.

| Signal | Meaning | What to look for |
|---|---|---|
| `aclk` | The 100 MHz clock | A regular square wave |
| `aresetn` | Reset, active low | Low at the start, then goes high at about 46 ns. The simulation starts working after that |
| `awvalid` / `awready` / `awaddr` | Write address channel | Handshake when both are high on a clock edge |
| `wvalid` / `wready` / `wdata` / `wstrb` | Write data channel | Same handshake. `wstrb` F means all bytes |
| `bvalid` / `bready` / `bresp` | Write response | `bresp` 0 = OKAY, 2 = SLVERR |
| `arvalid` / `arready` / `araddr` | Read address channel | Handshake, then the data comes back |
| `rvalid` / `rready` / `rdata` / `rresp` | Read data channel | `rdata` should equal what was written |

### Walk-through of the 0 to 400 ns screenshot
1. At the start `aresetn` is low. Nothing happens.
2. At about 46 ns it goes high. The driver starts.
3. You see `awvalid` and `wvalid` go high. `awready` and `wready` are high (the slave is idle), so the handshake happens on the next clock edge. `awaddr` shows the register address and `wdata` shows the data (values like A0000001, A0000002 ...).
4. After the handshake, `awready` and `wready` drop. The slave writes the register and raises `bvalid`. `bresp` shows 0 (OKAY).
5. When `bready` is high, the handshake completes and `bvalid` drops. `awready` and `wready` come back.
6. Later, `arvalid` goes high with `araddr`. After the handshake, `rvalid` goes high with `rdata`. The value equals the data written earlier. `rresp` is 0.

### Walk-through of the second screenshot (about 6930 to 7040 ns)
- `awaddr`, `wdata` and `wstrb` hold a steady value while the handshake is pending, as `p_hold` demands.
- `bresp` only means something while `bvalid` is high. The slave does not clear it afterwards, so it keeps the last response: the **2 (SLVERR)** at the left edge is left over from an earlier out-of-range write, and it becomes **0 (OKAY)** when the next in-range write completes.

### Common questions
| Question | Answer |
|---|---|
| What is this signal? | Use the table in 11.1 |
| Where is the handshake? | On the clock edge where both VALID and READY are 1 |
| Why does AWREADY go low after the handshake? | Because the slave now holds that address (`aw_pend`) and, once the write finishes, a response is pending. READY comes from state only (line 68) |
| Why is there a gap between the handshake and BVALID? | The slave needs one clock to write the register after it has both address and data, then raises BVALID |
| What is SLVERR here? | The address was outside 0x00 to 0x3C. No register changed |
| What if BREADY stays low? | BVALID must stay high and BRESP must not change (`a_b_stable`). In `scn_backpressure` this happens with BREADY high only 15% of the time |
| Why do some writes have W before AW? | Deliberate: `scn_w_before_aw` delays AW by 6 cycles. The slave waits for both |

