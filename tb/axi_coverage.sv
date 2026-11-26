//==============================================================
// axi_coverage : functional coverage (covergroups only).
// The monitor calls sample_wr() / sample_rd() once per completed transaction.
//==============================================================
class axi_coverage;
  bit [3:0] s_strb;
  int       s_region;   // 0..15 = register index, 16 = out of range
  int       s_order;    // 0 = AW first, 1 = W first, 2 = same cycle
  int       s_gap;      // |AW cycle - W cycle|
  int       s_wait;     // cycles VALID waited for READY on the response channel
  bit [1:0] s_resp;
  bit       s_unal;     // address bits [1:0] not zero
  bit       s_op;       // 0 = write, 1 = read

  covergroup cg_wr;
    option.per_instance = 1;
    cp_region : coverpoint s_region { bins rg[16] = {[0:15]}; bins oor = {16}; }
    cp_strb   : coverpoint s_strb   { bins full = {4'hF};  bins none = {4'h0};
                                      bins single = {4'h1, 4'h2, 4'h4, 4'h8};
                                      bins pair   = {4'h3, 4'hC};
                                      bins other  = {4'h5, 4'h6, 4'h7, 4'h9, 4'hA, 4'hB, 4'hD, 4'hE}; }
    cp_order  : coverpoint s_order  { bins aw_first = {0}; bins w_first = {1}; bins same = {2}; }
    cp_gap    : coverpoint s_gap    { bins g0 = {0}; bins g1_3 = {[1:3]}; bins g4p = {[4:$]}; }
    cp_wait   : coverpoint s_wait   { bins w0 = {0}; bins w1_3 = {[1:3]}; bins w4p = {[4:$]}; }
    cp_resp   : coverpoint s_resp   { bins okay = {2'b00}; bins slverr = {2'b10};
                                      illegal_bins bad = {2'b01, 2'b11}; }
    cp_align  : coverpoint s_unal   { bins aligned = {0}; bins unaligned = {1}; }
    x_order_wait : cross cp_order, cp_wait;
    x_strb_resp  : cross cp_strb,  cp_resp;
  endgroup

  covergroup cg_rd;
    option.per_instance = 1;
    cp_region : coverpoint s_region { bins rg[16] = {[0:15]}; bins oor = {16}; }
    cp_wait   : coverpoint s_wait   { bins w0 = {0}; bins w1_3 = {[1:3]}; bins w4p = {[4:$]}; }
    cp_resp   : coverpoint s_resp   { bins okay = {2'b00}; bins slverr = {2'b10};
                                      illegal_bins bad = {2'b01, 2'b11}; }
    cp_align  : coverpoint s_unal   { bins aligned = {0}; bins unaligned = {1}; }
    x_wait_resp : cross cp_wait, cp_resp;
  endgroup

  // which operation follows which
  covergroup cg_ops;
    option.per_instance = 1;
    cp_seq : coverpoint s_op { bins wr_then_rd = (0 => 1); bins rd_then_wr = (1 => 0);
                               bins wr_wr = (0 => 0);      bins rd_rd = (1 => 1); }
  endgroup

  function new();
    cg_wr = new();  cg_rd = new();  cg_ops = new();
  endfunction

  function int region_of(bit [31:0] a);
    return (a >= ADDR_SPACE) ? 16 : int'(a[5:2]);
  endfunction

  function void sample_wr(axi_transaction t);
    s_strb   = t.strb;
    s_region = region_of(t.addr);
    s_order  = (t.aw_cyc < t.w_cyc) ? 0 : (t.aw_cyc > t.w_cyc) ? 1 : 2;
    s_gap    = (t.aw_cyc > t.w_cyc) ? int'(t.aw_cyc - t.w_cyc) : int'(t.w_cyc - t.aw_cyc);
    s_wait   = int'(t.b_cyc - t.bv_cyc);
    s_resp   = t.resp;
    s_unal   = (t.addr[1:0] != 2'b00);
    s_op     = 1'b0;
    cg_wr.sample();  cg_ops.sample();
  endfunction

  function void sample_rd(axi_transaction t);
    s_region = region_of(t.addr);
    s_wait   = int'(t.r_cyc - t.rv_cyc);
    s_resp   = t.resp;
    s_unal   = (t.addr[1:0] != 2'b00);
    s_op     = 1'b1;
    cg_rd.sample();  cg_ops.sample();
  endfunction

  function void report();
    $display("---------------- FUNCTIONAL COVERAGE ----------------");
    $display("  cg_wr = %0.1f %%   cg_rd = %0.1f %%   cg_ops = %0.1f %%",
             cg_wr.get_inst_coverage(), cg_rd.get_inst_coverage(), cg_ops.get_inst_coverage());
    $display("  (per-bin and cross detail: open the run in IMC)");
    $display("-----------------------------------------------------");
  endfunction
endclass
