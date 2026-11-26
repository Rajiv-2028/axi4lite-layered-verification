//==============================================================
// axi_scoreboard : the "answer key".
// Keeps its own copy of the 16 registers (a REFERENCE MODEL).
//   * every write the monitor SAW is applied to the model (respecting WSTRB)
//   * every read the monitor SAW is compared against the model
// So it works for any random traffic -- nothing is hard-coded.
// Intended behaviour (the spec we hold the DUT to):
//   address < 0x40  -> OKAY, register access
//   address >= 0x40 -> SLVERR, no state change
//==============================================================
class axi_scoreboard;
  mailbox #(axi_transaction) mon2sb;
  axi_cfg cfg;

  bit [31:0]   mem [NUM_REGS];
  int unsigned n_wr, n_rd, n_err;

  function new(mailbox #(axi_transaction) mon2sb, axi_cfg cfg);
    this.mon2sb = mon2sb;  this.cfg = cfg;
    foreach (mem[i]) mem[i] = 32'h0;
  endfunction

  // called by the generator after it has reset the DUT: the registers are 0 again
  function void reset_model();
    foreach (mem[i]) mem[i] = 32'h0;
  endfunction

  task run();
    axi_transaction t;
    forever begin
      mon2sb.get(t);
      check(t);
    end
  endtask

  function void fail(string msg);
    n_err++;
    if (n_err <= 10)      $error("[SB @%0t] %s", $time, msg);
    else if (n_err == 11) $display("[SB] more mismatches follow; printing suppressed (all are still counted)");
  endfunction

  function void check(axi_transaction t);
    bit oor = (t.addr >= ADDR_SPACE);
    int idx = int'(t.addr[5:2]);
    bit [31:0] exp_data;
    string tag;
    if (t.op == WRITE) begin
      n_wr++;
      if (oor && cfg.exp_err_oor) begin
        if (t.resp !== 2'b10) fail($sformatf("WRITE out-of-range addr=0x%08h: expected SLVERR(10), got %b", t.addr, t.resp));
      end else begin
        if (t.resp !== 2'b00) fail($sformatf("WRITE addr=0x%08h: expected OKAY(00), got %b", t.addr, t.resp));
        for (int j = 0; j < 4; j++)
          if (t.strb[j]) mem[idx][8*j +: 8] = t.data[8*j +: 8];
      end
      tag = "WR";
    end else begin
      n_rd++;
      if (oor && cfg.exp_err_oor) begin
        if (t.resp !== 2'b10) fail($sformatf("READ out-of-range addr=0x%08h: expected SLVERR(10), got %b", t.addr, t.resp));
      end else begin
        exp_data = mem[idx];
        if (t.resp !== 2'b00)        fail($sformatf("READ addr=0x%08h: expected OKAY(00), got %b", t.addr, t.resp));
        if (t.rdata !== exp_data)    fail($sformatf("READ addr=0x%08h: data mismatch, expected 0x%08h, got 0x%08h", t.addr, exp_data, t.rdata));
      end
      tag = "RD";
    end
    if (cfg.verbose)
      $display("[SB @%0t] %s addr=0x%08h %s strb=%b resp=%b", $time, tag, t.addr,
               (t.op == WRITE) ? $sformatf("data=0x%08h", t.data) : $sformatf("data=0x%08h", t.rdata),
               t.strb, t.resp);
  endfunction

  function void report();
    $display("SCOREBOARD: writes checked=%0d reads checked=%0d mismatches=%0d", n_wr, n_rd, n_err);
  endfunction
endclass
