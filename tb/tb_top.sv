//==============================================================
// tb_top : clock, reset, DUT, assertion checker, and the layered environment.
//==============================================================
`timescale 1ns/1ps

`define DUT_PORTS \
  .aclk(vif.aclk), .aresetn(vif.aresetn), \
  .s_awvalid(vif.awvalid), .s_awready(vif.awready), .s_awaddr(vif.awaddr), \
  .s_wvalid(vif.wvalid),   .s_wready(vif.wready),   .s_wdata(vif.wdata), .s_wstrb(vif.wstrb), \
  .s_bvalid(vif.bvalid),   .s_bready(vif.bready),   .s_bresp(vif.bresp), \
  .s_arvalid(vif.arvalid), .s_arready(vif.arready), .s_araddr(vif.araddr), \
  .s_rvalid(vif.rvalid),   .s_rready(vif.rready),   .s_rdata(vif.rdata), .s_rresp(vif.rresp)

module tb_top;
  import axi_pkg::*;

  logic clk;
  logic rstn;
  axi_if vif();

  initial clk = 1'b0;
  always #5 clk = ~clk;                       // 100 MHz

  initial begin                               // reset for 5 clock edges
    rstn = 1'b0;
    repeat (5) @(posedge clk);
    #1 rstn = 1'b1;
  end

  assign vif.aclk    = clk;
  assign vif.aresetn = rstn & ~vif.rst_req;     // power-up reset, or a reset requested by the generator

  axi_slave_v2 dut (`DUT_PORTS);

  axi_assertions u_chk (vif);                 // protocol checker, watches the same pins

  axi_env env;
  bit     pass;

  initial begin
    env = new(vif);
    env.build();
    env.run();
    u_chk.report();
    pass = env.report(u_chk.fail_cnt);
    $finish;
  end

  initial begin                               // global safety net
    #20_000_000;
    $display("GLOBAL TIMEOUT");
    $finish;
  end

// Waveforms. Xcelium 22.09 needs a literal string in $shm_open (a string variable is rejected).
//   Cadence lab (SimVision) : compile with +define+SHM_WAVES  -> database waves.shm
//   EDA Playground / others : default -> dump.vcd
`ifdef SHM_WAVES
  initial begin
    $shm_open("waves.shm");
    $shm_probe(tb_top, "AC");                    // all signals in tb_top and below
  end
`elsif VERILATOR
  // no waveform file in Verilator
`else
  initial begin
    $dumpfile("dump.vcd");
    $dumpvars(0, tb_top);
  end
`endif
endmodule
