//==============================================================
// axi_generator : decides WHAT traffic to create.
// It builds transaction objects and hands them to the driver through
// mailboxes. A scenario = a small story that targets one kind of bug.
// After each batch it DRAINS (waits until the monitor has seen every response),
// so a read is never in flight at the same time as a write to the same register
// and the scoreboard's expected value is unambiguous.
//==============================================================
class axi_generator;
  virtual axi_if vif;
  axi_cfg        cfg;
  axi_monitor    mon;
  axi_scoreboard sb;                 // needed only to clear the reference model after a reset
  mailbox #(axi_transaction) aw_mb, w_mb, ar_mb;

  int unsigned issued_wr, issued_rd;
  bit          timed_out;

  function new(virtual axi_if vif, axi_cfg cfg,
               mailbox #(axi_transaction) aw_mb,
               mailbox #(axi_transaction) w_mb,
               mailbox #(axi_transaction) ar_mb,
               axi_monitor mon,
               axi_scoreboard sb);
    this.vif = vif;  this.cfg = cfg;  this.mon = mon;  this.sb = sb;
    this.aw_mb = aw_mb;  this.w_mb = w_mb;  this.ar_mb = ar_mb;
  endfunction

  // ---------------- helpers ----------------
  task put_wr(axi_transaction t);
    issued_wr++;
    aw_mb.put(t);    // same object goes to the AW engine ...
    w_mb.put(t);     // ... and to the W engine
    if (cfg.serialize_writes) drain(1);   // serial traffic: wait for B before the next write
  endtask

  task put_rd(axi_transaction t);
    issued_rd++;
    ar_mb.put(t);
  endtask

  function axi_transaction mk_wr(bit [31:0] a, bit [31:0] d, bit [3:0] s = 4'hF,
                                 int unsigned awd = 0, int unsigned wd = 0);
    axi_transaction t = new();
    t.op = WRITE;  t.addr = a;  t.data = d;  t.strb = s;  t.aw_dly = awd;  t.w_dly = wd;
    return t;
  endfunction

  function axi_transaction mk_rd(bit [31:0] a, int unsigned ard = 0);
    axi_transaction t = new();
    t.op = READ;  t.addr = a;  t.ar_dly = ard;
    return t;
  endfunction

  task set_ready(int unsigned b, int unsigned r);
    cfg.b_ready_pct = b;
    cfg.r_ready_pct = r;
  endtask

  task banner(string s);
    $display("\n=== SCENARIO: %s ===", s);
  endtask

  // wait until every issued request has had its response, or give up (deadlock)
  task drain(bit wr_only = 0);
    int unsigned idle = 0;
    int unsigned last = 0;
    int unsigned cur;
    if (timed_out) return;
    forever begin
      if (mon.n_b_total >= issued_wr && (wr_only || mon.n_r_total >= issued_rd)) break;
      cur = mon.n_b_total + mon.n_r_total;
      if (cur != last) begin last = cur; idle = 0; end else idle++;
      if (idle > cfg.drain_timeout) begin
        $error("[GEN @%0t] TIMEOUT: no progress for %0d cycles (issued WR=%0d RD=%0d, got B=%0d R=%0d) -> DUT hang / deadlock",
               $time, cfg.drain_timeout, issued_wr, issued_rd, mon.n_b_total, mon.n_r_total);
        $display("[GEN] pins at timeout: AW %b/%b  W %b/%b  B %b/%b  AR %b/%b  R %b/%b",
                 vif.awvalid, vif.awready, vif.wvalid, vif.wready, vif.bvalid, vif.bready,
                 vif.arvalid, vif.arready, vif.rvalid, vif.rready);
        timed_out = 1;
        break;
      end
      @(posedge vif.aclk);
    end
    repeat (3) @(posedge vif.aclk);   // let the scoreboard finish
  endtask

  // ---------------- directed scenarios ----------------
  task scn_sanity();
    banner("sanity: write regs 0..3, read back");
    set_ready(100, 100);
    for (int i = 0; i < 4; i++) put_wr(mk_wr(i*4, 32'hA000_0000 + i));
    drain();
    for (int i = 0; i < 4; i++) put_rd(mk_rd(i*4));
    drain();
  endtask

  task scn_w_before_aw();
    banner("W data arrives BEFORE the address (legal order)");
    set_ready(100, 100);
    for (int i = 4; i < 8; i++) put_wr(mk_wr(i*4, 32'hB000_0000 + i, 4'hF, 6, 0));
    drain();
    for (int i = 4; i < 8; i++) put_rd(mk_rd(i*4));
    drain();
  endtask

  task scn_aw_before_w();
    banner("address arrives BEFORE the W data (legal order)");
    set_ready(100, 100);
    for (int i = 8; i < 12; i++) put_wr(mk_wr(i*4, 32'hC000_0000 + i, 4'hF, 0, 6));
    drain();
    for (int i = 8; i < 12; i++) put_rd(mk_rd(i*4));
    drain();
  endtask

  task scn_strobes();
    bit [3:0] sl[9] = '{4'h1, 4'h2, 4'h4, 4'h8, 4'h3, 4'hC, 4'h0, 4'h5, 4'hA};
    banner("partial write strobes on register 15");
    set_ready(100, 100);
    put_wr(mk_wr(32'h3C, 32'hFFFF_FFFF, 4'hF));
    drain();
    for (int i = 0; i < 9; i++) begin
      put_wr(mk_wr(32'h3C, 32'h1122_3344 + i, sl[i]));
      drain();
      put_rd(mk_rd(32'h3C));
      drain();
    end
  endtask

  task scn_oor();
    bit [31:0] al[4] = '{32'h40, 32'h44, 32'h100, 32'hFFFF_FFFC};
    banner("out-of-range addresses (expect SLVERR, no state change)");
    set_ready(100, 100);
    put_wr(mk_wr(32'h10, 32'h5A5A_5A5A));      // known value in reg 4
    drain();
    for (int i = 0; i < 4; i++) begin
      put_wr(mk_wr(al[i], 32'hDEAD_BEEF));
      drain();
      put_rd(mk_rd(al[i]));
      drain();
    end
    // out-of-range writes with none / pair / single / other strobes (closes the coverage holes the random-only run leaves)
    put_wr(mk_wr(32'h40, 32'h0BAD_F00D, 4'h0));
    drain();
    put_wr(mk_wr(32'h44, 32'h0BAD_F00D, 4'h3));
    drain();
    put_wr(mk_wr(32'h48, 32'h0BAD_F00D, 4'h1));     // "single" strobe
    drain();
    put_wr(mk_wr(32'h4C, 32'h0BAD_F00D, 4'h5));     // "other" strobe pattern
    drain();
    put_rd(mk_rd(32'h10));                      // reg 4 must be unchanged (no aliasing)
    put_rd(mk_rd(32'h50));                      // 0x50 must NOT alias onto 0x10
    drain();
  endtask

  // addresses whose bits [1:0] are not zero: the slave must ignore them (register = addr[5:2])
  task scn_unaligned();
    banner("unaligned addresses: bits [1:0] are ignored (0x05 is register 1, 0x0A is register 2)");
    set_ready(100, 100);
    put_wr(mk_wr(32'h05, 32'hCAFE_0001));        // register 1
    drain();
    put_wr(mk_wr(32'h0A, 32'hCAFE_0002));        // register 2
    drain();
    put_wr(mk_wr(32'h4F, 32'h1234_5678));        // out of range AND unaligned -> SLVERR
    drain();
    put_rd(mk_rd(32'h04));                       // 0x04 and 0x07 are both register 1
    put_rd(mk_rd(32'h07));
    put_rd(mk_rd(32'h08));                       // 0x08 and 0x0B are both register 2
    put_rd(mk_rd(32'h0B));
    put_rd(mk_rd(32'h4E));                       // out of range -> SLVERR
    drain();
  endtask

  // reset in the middle of the test: every register must be 0 afterwards
  task scn_reset();
    banner("reset in the middle of the test: all registers must read 0 afterwards");
    set_ready(100, 100);
    put_wr(mk_wr(32'h00, 32'h1111_1111));
    put_wr(mk_wr(32'h20, 32'h2222_2222));
    put_wr(mk_wr(32'h3C, 32'h3333_3333));
    drain();
    put_rd(mk_rd(32'h20));                       // proves the data was really written
    drain();
    @(posedge vif.aclk);
    vif.rst_req <= 1'b1;                         // tb_top pulls ARESETN low
    repeat (3) @(posedge vif.aclk);
    vif.rst_req <= 1'b0;
    repeat (2) @(posedge vif.aclk);
    sb.reset_model();                            // the reference model forgets everything too
    for (int i = 0; i < 16; i++) put_rd(mk_rd(i*4));
    drain();
  endtask

  task scn_backpressure();
    banner("heavy backpressure: BREADY / RREADY high only 15% of cycles");
    set_ready(15, 15);
    for (int i = 0; i < 4; i++) put_wr(mk_wr(i*4, 32'hD000_0000 + i));
    drain();
    for (int i = 0; i < 4; i++) put_rd(mk_rd(i*4));
    drain();
    set_ready(100, 100);
  endtask

  task scn_pipelined();
    banner("pipelined writes: next W/AW offered while previous B is still pending");
    set_ready(10, 100);
    for (int i = 0; i < 4; i++) put_wr(mk_wr(i*4, 32'hE000_0000 + i));
    drain();
    set_ready(100, 100);
    for (int i = 0; i < 4; i++) put_rd(mk_rd(i*4));
    drain();
  endtask

  // ---------------- constrained random ----------------
  function int unsigned pick_pct();
    case ($urandom_range(0, 2))
      0:       return 100;
      1:       return 50;
      default: return 15;
    endcase
  endfunction

  // choose the legal address window (0x00-0x3C) or, 1 time in 10, an out-of-range one
  function void set_range(axi_transaction t);
    if ($urandom_range(0, 9) == 0) begin
      t.addr_lo = ADDR_SPACE;       t.addr_hi = ADDR_SPACE + 255;
    end else begin
      t.addr_lo = 0;                t.addr_hi = ADDR_SPACE - 1;
    end
  endfunction

  task scn_random(int unsigned n);
    axi_transaction t;
    int unsigned k;
    banner($sformatf("constrained random: %0d batches", n));
    repeat (n) begin
      set_ready(pick_pct(), pick_pct());
      k = $urandom_range(1, 4);
      repeat (k) begin                                   // a batch of writes
        t = new();
        t.force_op = WRITE;
        set_range(t);                                    // ~10% out of range
        t.do_random();                                   // strobe bias is in the constraint c_strb
        put_wr(t);
      end
      drain();
      k = $urandom_range(1, 4);
      repeat (k) begin                                   // a batch of reads
        t = new();
        t.force_op = READ;
        set_range(t);
        t.do_random();
        put_rd(t);
      end
      drain();
    end
    set_ready(100, 100);
  endtask

  task scn_sweep();
    banner("final sweep: read all 16 registers (catches silent corruption)");
    set_ready(100, 100);
    for (int i = 0; i < 16; i++) put_rd(mk_rd(i*4));
    drain();
  endtask

  task run_all();
    if (cfg.random_only) begin
      scn_random(cfg.n_random);
      scn_sweep();
      return;
    end
    scn_sanity();
    scn_w_before_aw();
    scn_aw_before_w();
    scn_strobes();
    scn_oor();
    scn_unaligned();
    scn_backpressure();
    scn_pipelined();
    scn_reset();
    scn_random(cfg.n_random);
    scn_sweep();
  endtask
endclass
