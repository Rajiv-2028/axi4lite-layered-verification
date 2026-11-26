//==============================================================
// axi_driver : turns transactions into pin wiggles.
//
// KEY IDEA: AXI has 5 INDEPENDENT channels, so the driver is 5 independent
// engines running in parallel (one thread per channel):
//     aw_engine  : drives AWVALID/AWADDR   (waits t.aw_dly cycles first)
//     w_engine   : drives WVALID/WDATA/WSTRB (waits t.w_dly cycles first)
//     ar_engine  : drives ARVALID/ARADDR   (waits t.ar_dly cycles first)
//     b_ready_engine / r_ready_engine : toggle BREADY / RREADY randomly
//                                       (this creates BACKPRESSURE)
// Because aw_engine and w_engine never wait for each other, the relative
// order of AW and W is whatever the delays say: AW first, W first, or same
// cycle. And the W of the NEXT write goes out before the B of the previous one
// has even been accepted -- exactly what a real AXI manager may do.
//
// Handshake rule used everywhere:  after setting VALID at a clock edge, look at
// READY at each following clock edge (value just BEFORE the edge). The first
// edge where READY is 1 is the edge where the transfer happens.
//==============================================================
class axi_driver;
  virtual axi_if vif;
  axi_cfg        cfg;
  mailbox #(axi_transaction) aw_mb, w_mb, ar_mb;

  function new(virtual axi_if vif, axi_cfg cfg,
               mailbox #(axi_transaction) aw_mb,
               mailbox #(axi_transaction) w_mb,
               mailbox #(axi_transaction) ar_mb);
    this.vif = vif;  this.cfg = cfg;
    this.aw_mb = aw_mb;  this.w_mb = w_mb;  this.ar_mb = ar_mb;
  endfunction

  task init_pins();
    vif.awvalid <= 1'b0;  vif.awaddr <= '0;
    vif.wvalid  <= 1'b0;  vif.wdata  <= '0;  vif.wstrb <= '0;
    vif.arvalid <= 1'b0;  vif.araddr <= '0;
    vif.bready  <= 1'b0;  vif.rready <= 1'b0;
  endtask

  // start everything once reset is released
  task run();
    init_pins();
    fork
      start_engines();
    join_none
  endtask

  task start_engines();
    wait (vif.aresetn === 1'b1);
    repeat (2) @(posedge vif.aclk);
    fork
      aw_engine();
      w_engine();
      ar_engine();
      b_ready_engine();
      r_ready_engine();
    join_none
  endtask

  task aw_engine();
    axi_transaction t;
    forever begin
      aw_mb.get(t);
      repeat (t.aw_dly) @(posedge vif.aclk);
      vif.awvalid <= 1'b1;
      vif.awaddr  <= t.addr;
      do @(posedge vif.aclk); while (!vif.awready);   // handshake happens at this edge
      vif.awvalid <= 1'b0;
    end
  endtask

  task w_engine();
    axi_transaction t;
    forever begin
      w_mb.get(t);
      repeat (t.w_dly) @(posedge vif.aclk);
      vif.wvalid <= 1'b1;
      vif.wdata  <= t.data;
      vif.wstrb  <= t.strb;
      do @(posedge vif.aclk); while (!vif.wready);
      vif.wvalid <= 1'b0;
    end
  endtask

  task ar_engine();
    axi_transaction t;
    forever begin
      ar_mb.get(t);
      repeat (t.ar_dly) @(posedge vif.aclk);
      vif.arvalid <= 1'b1;
      vif.araddr  <= t.addr;
      do @(posedge vif.aclk); while (!vif.arready);
      vif.arvalid <= 1'b0;
    end
  endtask

  // BREADY / RREADY: high with probability cfg.*_ready_pct every cycle.
  // 100 = always ready, 15 = heavy backpressure on the response channels.
  task b_ready_engine();
    forever begin
      @(posedge vif.aclk);
      vif.bready <= ($urandom_range(0, 99) < cfg.b_ready_pct);
    end
  endtask

  task r_ready_engine();
    forever begin
      @(posedge vif.aclk);
      vif.rready <= ($urandom_range(0, 99) < cfg.r_ready_pct);
    end
  endtask
endclass
