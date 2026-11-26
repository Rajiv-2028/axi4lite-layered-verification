//==============================================================
// axi_monitor : PASSIVE. Watches the pins and rebuilds what really happened.
// It never looks at what the driver intended -- otherwise a driver bug would
// be "checked" against itself.
//
// At every clock edge it looks at the value just before the edge. A channel
// transfer happened if VALID && READY.
//   write = (AW transfer) + (W transfer) + (B transfer)   -- matched in order
//   read  = (AR transfer) + (R transfer)                  -- matched in order
// (AXI4-Lite has no IDs, so everything is in order.)
//==============================================================
class axi_monitor;
  virtual axi_if vif;
  mailbox #(axi_transaction) mon2sb;
  axi_coverage cov;

  axi_transaction aw_q[$], w_q[$], ar_q[$];
  longint unsigned cyc;
  longint unsigned bv_start, rv_start;
  bit bv_seen, rv_seen;

  int unsigned n_wr, n_rd;                 // matched, completed transactions
  int unsigned n_b_total, n_r_total;       // ALL B / R transfers (matched or not)
  int unsigned n_proto_err;                // responses with no matching request

  function new(virtual axi_if vif, mailbox #(axi_transaction) mon2sb, axi_coverage cov);
    this.vif = vif;  this.mon2sb = mon2sb;  this.cov = cov;
  endfunction

  task run();
    axi_transaction t, a, w;
    forever begin
      @(posedge vif.aclk);
      if (vif.aresetn !== 1'b1) begin
        aw_q.delete();  w_q.delete();  ar_q.delete();
        bv_seen = 0;    rv_seen = 0;
      end else begin
        cyc++;
        // ---------------- write channels ----------------
        if (vif.awvalid && vif.awready) begin
          t = new();  t.addr = vif.awaddr;  t.aw_cyc = cyc;  aw_q.push_back(t);
        end
        if (vif.wvalid && vif.wready) begin
          t = new();  t.data = vif.wdata;  t.strb = vif.wstrb;  t.w_cyc = cyc;  w_q.push_back(t);
        end
        if (vif.bvalid && !bv_seen) begin bv_seen = 1;  bv_start = cyc; end
        if (vif.bvalid && vif.bready) begin
          bv_seen = 0;
          n_b_total++;
          if (aw_q.size() == 0 || w_q.size() == 0) begin
            n_proto_err++;
            $error("[MON @%0t] B response with no matching AW/W handshake (AW pending=%0d, W pending=%0d)",
                   $time, aw_q.size(), w_q.size());
          end else begin
            a = aw_q.pop_front();  w = w_q.pop_front();
            t = new();
            t.op = WRITE;  t.addr = a.addr;  t.data = w.data;  t.strb = w.strb;  t.resp = vif.bresp;
            t.aw_cyc = a.aw_cyc;  t.w_cyc = w.w_cyc;  t.bv_cyc = bv_start;  t.b_cyc = cyc;
            n_wr++;
            cov.sample_wr(t);
            mon2sb.put(t);
          end
        end
        // ---------------- read channels ----------------
        if (vif.arvalid && vif.arready) begin
          t = new();  t.addr = vif.araddr;  t.ar_cyc = cyc;  ar_q.push_back(t);
        end
        if (vif.rvalid && !rv_seen) begin rv_seen = 1;  rv_start = cyc; end
        if (vif.rvalid && vif.rready) begin
          rv_seen = 0;
          n_r_total++;
          if (ar_q.size() == 0) begin
            n_proto_err++;
            $error("[MON @%0t] R response with no matching AR handshake", $time);
          end else begin
            a = ar_q.pop_front();
            t = new();
            t.op = READ;  t.addr = a.addr;  t.rdata = vif.rdata;  t.resp = vif.rresp;
            t.ar_cyc = a.ar_cyc;  t.rv_cyc = rv_start;  t.r_cyc = cyc;
            n_rd++;
            cov.sample_rd(t);
            mon2sb.put(t);
          end
        end
      end
    end
  endtask

  function void report();
    $display("MONITOR : completed writes=%0d reads=%0d | B transfers=%0d R transfers=%0d | unmatched responses=%0d | write data/addr left over: AW=%0d W=%0d",
             n_wr, n_rd, n_b_total, n_r_total, n_proto_err, aw_q.size(), w_q.size());
  endfunction
endclass
