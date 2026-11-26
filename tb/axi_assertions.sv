`timescale 1ns/1ps
//==============================================================
// axi_assertions : SVA protocol checker. PASSIVE (only looks at the pins).
// Every property is a rule from ARM IHI 0022H.c (section noted next to it),
// so it can be reused on ANY AXI4-Lite slave.
//
// Trick used for "X happens only AFTER Y": small counters of completed
// handshakes. SVA samples values just before the clock edge, so a counter
// that was incremented at the same edge is not yet visible -> "after" is strict.
//==============================================================
module axi_assertions #(parameter int TIMEOUT = 64) (axi_if vif);

  int unsigned fail_cnt = 0;
  int unsigned aw_cnt, w_cnt, b_cnt, ar_cnt, r_cnt;   // completed handshakes

  always @(posedge vif.aclk or negedge vif.aresetn) begin
    if (!vif.aresetn) begin
      aw_cnt <= 0;  w_cnt <= 0;  b_cnt <= 0;  ar_cnt <= 0;  r_cnt <= 0;
    end else begin
      if (vif.awvalid && vif.awready) aw_cnt <= aw_cnt + 1;
      if (vif.wvalid  && vif.wready ) w_cnt  <= w_cnt  + 1;
      if (vif.bvalid  && vif.bready ) b_cnt  <= b_cnt  + 1;
      if (vif.arvalid && vif.arready) ar_cnt <= ar_cnt + 1;
      if (vif.rvalid  && vif.rready ) r_cnt  <= r_cnt  + 1;
    end
  end

  int unsigned fail_by_msg[string];
  logic [31:0] last_aw_addr, last_ar_addr;      // address of the most recently accepted AW / AR

  always @(posedge vif.aclk) begin
    if (vif.awvalid && vif.awready) last_aw_addr <= vif.awaddr;
    if (vif.arvalid && vif.arready) last_ar_addr <= vif.araddr;
  end

  // one-cycle-delayed copies, so "A then B in the next cycle" needs no ## sequence operator
  logic b_stall_q, r_stall_q, b_hs_q, r_hs_q;
  always @(posedge vif.aclk) begin
    b_stall_q <= vif.bvalid && !vif.bready;
    r_stall_q <= vif.rvalid && !vif.rready;
    b_hs_q    <= vif.bvalid &&  vif.bready;
    r_hs_q    <= vif.rvalid &&  vif.rready;
  end

  function void sva_fail(string msg);
    fail_cnt++;
    if (!fail_by_msg.exists(msg)) fail_by_msg[msg] = 0;
    fail_by_msg[msg]++;
    if (fail_by_msg[msg] <= 3)       $error("[SVA @%0t] %s", $time, msg);
    else if (fail_by_msg[msg] == 4)  $display("[SVA] repeated failure, further prints suppressed: %s", msg);
  endfunction

  function void report();
    $display("---------------- ASSERTION SUMMARY ----------------");
    if (fail_cnt == 0) $display("  all protocol assertions held (0 failures)");
    foreach (fail_by_msg[m]) $display("  FAILED %0d x : %s", fail_by_msg[m], m);
    $display("  scenario cover properties (cv_*): see their hit counts in IMC / the xrun coverage report");
    $display("---------------------------------------------------");
  endfunction

`define AXI_CLK @(posedge vif.aclk) disable iff (!vif.aresetn)
`define AXI_FAIL(MSG) else sva_fail(MSG);

  // ---------- A3.2.1: once VALID is up it stays up and the payload stays stable until READY ----------
  // ONE parameterised property reused for all 5 channels (syllabus: properties with arguments)
  property p_hold(valid, ready, payload);
    @(posedge vif.aclk) disable iff (!vif.aresetn)
      (valid && !ready) |=> (valid && $stable(payload));
  endproperty

  a_aw_stable : assert property (p_hold(vif.awvalid, vif.awready, vif.awaddr))
    `AXI_FAIL("AW: AWVALID dropped or AWADDR changed before AWREADY")
  a_w_stable  : assert property (p_hold(vif.wvalid,  vif.wready,  {vif.wdata, vif.wstrb}))
    `AXI_FAIL("W: WVALID dropped or WDATA/WSTRB changed before WREADY")
  a_ar_stable : assert property (p_hold(vif.arvalid, vif.arready, vif.araddr))
    `AXI_FAIL("AR: ARVALID dropped or ARADDR changed before ARREADY")
  a_b_stable  : assert property (p_hold(vif.bvalid,  vif.bready,  vif.bresp))
    `AXI_FAIL("B: BVALID dropped or BRESP changed before BREADY")
  a_r_stable  : assert property (p_hold(vif.rvalid,  vif.rready,  {vif.rdata, vif.rresp}))
    `AXI_FAIL("R: RVALID dropped or RDATA/RRESP changed before RREADY")

  // ---------- A3.3.1: channel dependencies ----------
  // BVALID only after BOTH the AW and the W handshake of that write are complete
  a_b_after_aw_w : assert property (`AXI_CLK vif.bvalid |-> (aw_cnt > b_cnt) && (w_cnt > b_cnt))
    `AXI_FAIL("B: BVALID raised before both AW and W handshakes completed (or response without a write)")
  // RVALID only after the AR handshake is complete
  a_r_after_ar   : assert property (`AXI_CLK vif.rvalid |-> (ar_cnt > r_cnt))
    `AXI_FAIL("R: RVALID raised before the AR handshake completed (or read data without a request)")

  // ---------- A3.1.2: reset ----------
  a_rst_slave  : assert property (@(posedge vif.aclk) !vif.aresetn |=> (!vif.bvalid && !vif.rvalid))
    `AXI_FAIL("RESET: slave BVALID/RVALID not low during reset")
  a_rst_master : assert property (@(posedge vif.aclk) !vif.aresetn |=> (!vif.awvalid && !vif.wvalid && !vif.arvalid))
    `AXI_FAIL("RESET: manager VALID signals not low during reset")
  // the first cycle after reset is released: still no response pending (nothing survives a reset)
  a_rst_release : assert property (@(posedge vif.aclk) $rose(vif.aresetn) |-> (!vif.bvalid && !vif.rvalid))
    `AXI_FAIL("RESET: response pending right after reset release")

  // ---------- B1.1.1: AXI4-Lite does not support exclusive access -> EXOKAY (01) is illegal ----------
  a_no_exokay_b : assert property (`AXI_CLK vif.bvalid |-> (vif.bresp != 2'b01))
    `AXI_FAIL("B: EXOKAY returned (not supported in AXI4-Lite)")
  a_no_exokay_r : assert property (`AXI_CLK vif.rvalid |-> (vif.rresp != 2'b01))
    `AXI_FAIL("R: EXOKAY returned (not supported in AXI4-Lite)")

  // ---------- sanity: no X/Z on control and payload when valid ----------
  a_no_x_ctrl : assert property (`AXI_CLK !$isunknown({vif.awready, vif.wready, vif.arready, vif.bvalid, vif.rvalid}))
    `AXI_FAIL("X/Z on a slave control output")
  a_no_x_b    : assert property (`AXI_CLK vif.bvalid |-> !$isunknown(vif.bresp))
    `AXI_FAIL("X/Z on BRESP while BVALID")
  a_no_x_m    : assert property (`AXI_CLK !$isunknown({vif.awvalid, vif.wvalid, vif.arvalid, vif.bready, vif.rready}))
    `AXI_FAIL("X/Z on a manager control output")
  a_no_x_r    : assert property (`AXI_CLK vif.rvalid |-> !$isunknown({vif.rdata, vif.rresp}))
    `AXI_FAIL("X/Z on RDATA/RRESP while RVALID")


  // =====================================================================================
  // DUT CONTRACT assertions  (NOT AXI-spec rules: these are promises of OUR slave design,
  // taken from the design spec in docs/DUT_EXPLAINED.md. They would be wrong for a
  // different slave, so they sit in their own section.)
  // =====================================================================================
  // One outstanding write: while a write response is pending the slave must refuse new AW / W.
  a_dut_one_wr : assert property (`AXI_CLK vif.bvalid |-> (!vif.awready && !vif.wready))
    `AXI_FAIL("DUT CONTRACT: AWREADY/WREADY high while a write response is pending")
  // One outstanding read.
  a_dut_one_rd : assert property (`AXI_CLK vif.rvalid |-> !vif.arready)
    `AXI_FAIL("DUT CONTRACT: ARREADY high while read data is pending")
  // A response is a single pulse: after the B (R) handshake BVALID (RVALID) must drop.
  a_dut_b_single : assert property (`AXI_CLK (vif.bvalid && vif.bready) |=> !vif.bvalid)
    `AXI_FAIL("DUT CONTRACT: BVALID still high after the B handshake (duplicate response)")
  a_dut_r_single : assert property (`AXI_CLK (vif.rvalid && vif.rready) |=> !vif.rvalid)
    `AXI_FAIL("DUT CONTRACT: RVALID still high after the R handshake (duplicate read data)")
  // Address decode: 0x00-0x3F -> OKAY, anything else -> SLVERR. (Valid because only one write/read is in flight.)
  a_dut_bresp_decode : assert property (`AXI_CLK vif.bvalid |-> (vif.bresp == ((last_aw_addr < 32'd64) ? 2'b00 : 2'b10)))
    `AXI_FAIL("DUT CONTRACT: BRESP does not match the address map (in range -> OKAY, out of range -> SLVERR)")
  a_dut_rresp_decode : assert property (`AXI_CLK vif.rvalid |-> (vif.rresp == ((last_ar_addr < 32'd64) ? 2'b00 : 2'b10)))
    `AXI_FAIL("DUT CONTRACT: RRESP does not match the address map (in range -> OKAY, out of range -> SLVERR)")

  // =====================================================================================
  // SCENARIO COVER properties: prove that the interesting situations really happened.
  // (A passing assertion that was never exercised proves nothing.)
  // =====================================================================================
  wire c_w_before_aw    = vif.wvalid && vif.wready && !(vif.awvalid && vif.awready) && (w_cnt >= aw_cnt);
  wire c_aw_before_w    = vif.awvalid && vif.awready && !(vif.wvalid && vif.wready) && (aw_cnt >= w_cnt);
  wire c_aw_w_same_edge = vif.awvalid && vif.awready &&  vif.wvalid && vif.wready;
  wire c_b_backpressure = b_stall_q && vif.bvalid && vif.bready;      // BVALID waited >= 1 cycle for BREADY
  wire c_r_backpressure = r_stall_q && vif.rvalid && vif.rready;      // RVALID waited >= 1 cycle for RREADY
  wire c_back_to_back_wr = b_hs_q && vif.awvalid && vif.awready;      // next write address right after a B
  wire c_back_to_back_rd = r_hs_q && vif.arvalid && vif.arready;      // next read address right after an R
  wire c_early_next_w   = vif.bvalid && !vif.bready && vif.wvalid;    // manager offers the NEXT W while B is pending
  wire c_slverr_write   = vif.bvalid && vif.bready && (vif.bresp == 2'b10);
  wire c_slverr_read    = vif.rvalid && vif.rready && (vif.rresp == 2'b10);
  wire c_unaligned_wr   = vif.awvalid && vif.awready && (vif.awaddr[1:0] != 2'b00);
  wire c_unaligned_rd   = vif.arvalid && vif.arready && (vif.araddr[1:0] != 2'b00);
  bit  had_traffic = 1'b0;                                            // set by the first AW handshake, never cleared
  always @(posedge vif.aclk) if (vif.awvalid && vif.awready) had_traffic <= 1'b1;

  // the same situations as real SVA cover properties -> they appear in the tool's coverage database
  cv_w_before_aw     : cover property (@(posedge vif.aclk) disable iff (!vif.aresetn) c_w_before_aw);
  cv_aw_before_w     : cover property (@(posedge vif.aclk) disable iff (!vif.aresetn) c_aw_before_w);
  cv_aw_w_same_edge  : cover property (@(posedge vif.aclk) disable iff (!vif.aresetn) c_aw_w_same_edge);
  cv_b_backpressure  : cover property (@(posedge vif.aclk) disable iff (!vif.aresetn) c_b_backpressure);
  cv_r_backpressure  : cover property (@(posedge vif.aclk) disable iff (!vif.aresetn) c_r_backpressure);
  cv_back_to_back_wr : cover property (@(posedge vif.aclk) disable iff (!vif.aresetn) c_back_to_back_wr);
  cv_back_to_back_rd : cover property (@(posedge vif.aclk) disable iff (!vif.aresetn) c_back_to_back_rd);
  cv_early_next_w    : cover property (@(posedge vif.aclk) disable iff (!vif.aresetn) c_early_next_w);
  cv_slverr_write    : cover property (@(posedge vif.aclk) disable iff (!vif.aresetn) c_slverr_write);
  cv_slverr_read     : cover property (@(posedge vif.aclk) disable iff (!vif.aresetn) c_slverr_read);
  cv_unaligned_wr    : cover property (@(posedge vif.aclk) disable iff (!vif.aresetn) c_unaligned_wr);
  cv_unaligned_rd    : cover property (@(posedge vif.aclk) disable iff (!vif.aresetn) c_unaligned_rd);
  cv_reset_mid_test  : cover property (@(posedge vif.aclk) $rose(vif.aresetn) && had_traffic);   // reset in the middle of the test

  // ---------- WATCHDOGS (NOT AXI rules: the spec sets no latency limit; TIMEOUT is a project setting) ----------
  a_wd_b : assert property (`AXI_CLK ((aw_cnt > b_cnt) && (w_cnt > b_cnt) && !vif.bvalid) |-> ##[1:TIMEOUT] vif.bvalid)
    `AXI_FAIL("WATCHDOG: no write response within TIMEOUT cycles after AW+W")
  a_wd_r : assert property (`AXI_CLK ((ar_cnt > r_cnt) && !vif.rvalid) |-> ##[1:TIMEOUT] vif.rvalid)
    `AXI_FAIL("WATCHDOG: no read data within TIMEOUT cycles after AR")

endmodule
