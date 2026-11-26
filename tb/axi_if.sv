`timescale 1ns/1ps
//==============================================================
// AXI4-Lite interface  (signal bundle shared by TB and DUT)
//==============================================================
interface axi_if #(parameter ADDR_WIDTH = 32, DATA_WIDTH = 32);
  logic aclk;
  logic aresetn;
  bit   rst_req;   // TB only (not connected to the DUT): the generator sets it to 1 to ask tb_top for a reset in the middle of the test

  // Write address channel
  logic awvalid, awready;
  logic [ADDR_WIDTH-1:0] awaddr;
  // Write data channel
  logic wvalid, wready;
  logic [DATA_WIDTH-1:0] wdata;
  logic [(DATA_WIDTH/8)-1:0] wstrb;
  // Write response channel
  logic bvalid, bready;
  logic [1:0] bresp;
  // Read address channel
  logic arvalid, arready;
  logic [ADDR_WIDTH-1:0] araddr;
  // Read data channel
  logic rvalid, rready;
  logic [DATA_WIDTH-1:0] rdata;
  logic [1:0] rresp;
endinterface : axi_if
