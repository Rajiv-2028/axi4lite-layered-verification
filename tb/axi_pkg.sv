`timescale 1ns/1ps
//==============================================================
// axi_pkg : all testbench classes in one package.
// Compile order:  axi_if.sv  ->  axi_pkg.sv  ->  axi_assertions.sv -> DUT -> tb_top.sv
//==============================================================
package axi_pkg;
  localparam int NUM_REGS   = 16;
  localparam int ADDR_SPACE = NUM_REGS * 4;      // 0x00..0x3F is valid

  typedef enum bit {WRITE = 1'b0, READ = 1'b1} op_e;

  `include "axi_cfg.sv"
  `include "axi_transaction.sv"
  `include "axi_coverage.sv"
  `include "axi_driver.sv"
  `include "axi_monitor.sv"
  `include "axi_scoreboard.sv"
  `include "axi_generator.sv"
  `include "axi_env.sv"
endpackage
