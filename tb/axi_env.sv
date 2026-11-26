//==============================================================
// axi_env : builds the layers and connects them with mailboxes.
//   generator -> [aw_mb, w_mb, ar_mb] -> driver -> (pins) -> DUT
//   DUT -> (pins) -> monitor -> [mon2sb] -> scoreboard
//                           \-> coverage
//==============================================================
class axi_env;
  virtual axi_if vif;
  axi_cfg        cfg;
  axi_generator  gen;
  axi_driver     drv;
  axi_monitor    mon;
  axi_scoreboard sb;
  axi_coverage   cov;
  mailbox #(axi_transaction) aw_mb, w_mb, ar_mb, mon2sb;

  function new(virtual axi_if vif);
    this.vif = vif;
  endfunction

  function void build();
    cfg    = new();
    cfg.get_plusargs();
    aw_mb  = new();  w_mb = new();  ar_mb = new();  mon2sb = new();
    cov    = new();
    drv    = new(vif, cfg, aw_mb, w_mb, ar_mb);
    mon    = new(vif, mon2sb, cov);
    sb     = new(mon2sb, cfg);
    gen    = new(vif, cfg, aw_mb, w_mb, ar_mb, mon, sb);
  endfunction

  task run();
    drv.run();
    fork
      mon.run();
      sb.run();
    join_none
    wait (vif.aresetn === 1'b1);
    repeat (5) @(posedge vif.aclk);
    gen.run_all();
    repeat (10) @(posedge vif.aclk);
  endtask

  // returns 1 on PASS
  function bit report(int unsigned assert_fails);
    int unsigned leftover = mon.aw_q.size() + mon.w_q.size() + mon.ar_q.size();
    bit pass;
    sb.report();
    mon.report();
    cov.report();
    pass = (sb.n_err == 0) && (mon.n_proto_err == 0) && (leftover == 0) &&
           !gen.timed_out && (assert_fails == 0);
    $display("=============================================================");
    $display("  AXI4-Lite layered testbench RESULT :  %s", pass ? "PASS" : "FAIL");
    $display("    scoreboard mismatches = %0d", sb.n_err);
    $display("    monitor unmatched responses = %0d, leftover requests = %0d", mon.n_proto_err, leftover);
    $display("    assertion failures = %0d", assert_fails);
    $display("    deadlock timeout = %0d", gen.timed_out);
    if (cfg.serialize_writes) $display("    traffic mode = SERIAL (one write at a time)");
    else                      $display("    traffic mode = PIPELINED (spec-legal manager)");
    $display("=============================================================");
    return pass;
  endfunction
endclass
