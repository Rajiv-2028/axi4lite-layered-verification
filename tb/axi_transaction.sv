//==============================================================
// axi_transaction : ONE read or write, as an object.
//   * rand fields  : what the generator decides (what to do and how slowly)
//   * observed     : filled in by the monitor (what really happened)
//==============================================================
class axi_transaction;
  // ---- stimulus (decided by generator) ----
  rand op_e         op;
  rand bit [31:0]   addr;
  rand bit [31:0]   data;
  rand bit [3:0]    strb;
  rand bit          unaligned;  // 1 = address bits [1:0] are not zero (the slave must ignore them)
  rand int unsigned aw_dly;   // cycles to wait before driving AWVALID
  rand int unsigned w_dly;    // cycles to wait before driving WVALID
  rand int unsigned ar_dly;   // cycles to wait before driving ARVALID

  // ---- observed (filled by monitor) ----
  bit [1:0]         resp;
  bit [31:0]        rdata;
  longint unsigned  aw_cyc, w_cyc, bv_cyc, b_cyc;   // write timestamps
  longint unsigned  ar_cyc, rv_cyc, r_cyc;          // read timestamps

  // knobs set by the generator BEFORE calling randomize() (they are not random themselves)
  bit [31:0]        addr_lo = 32'h0;
  bit [31:0]        addr_hi = 32'h3C;
  op_e              force_op = WRITE;

  constraint c_op    { op == force_op; }
  constraint c_range { addr inside {[addr_lo : addr_hi]}; }
  // 80 % word aligned, 20 % unaligned (implication + dist: both are syllabus topics)
  constraint c_align { unaligned dist {1'b0 := 8, 1'b1 := 2};
                       (unaligned == 1'b0) -> (addr[1:0] == 2'b00);
                       (unaligned == 1'b1) -> (addr[1:0] != 2'b00); }
  // write strobe: mostly full word, sometimes none, otherwise any partial pattern
  constraint c_strb  { strb dist {4'hF := 10, 4'h0 := 1, [4'h1:4'hE] :/ 8}; }
  constraint c_dly   { aw_dly inside {[0:6]};
                       w_dly  inside {[0:6]};
                       ar_dly inside {[0:6]}; }

  function void do_random();
    if (!randomize()) $fatal(1, "axi_transaction: randomize() failed");
  endfunction

  function string sprint();
    return $sformatf("%s addr=0x%08h data=0x%08h strb=%b resp=%b",
                     op.name(), addr, (op == WRITE) ? data : rdata, strb, resp);
  endfunction
endclass
