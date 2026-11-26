//==============================================================
// axi_cfg : knobs shared by generator, driver, scoreboard.
// The generator changes these between scenarios (e.g. backpressure).
//==============================================================
class axi_cfg;
  int unsigned b_ready_pct   = 100;  // chance per cycle that BREADY is high
  int unsigned r_ready_pct   = 100;  // chance per cycle that RREADY is high
  bit          verbose       = 1;    // print one line per checked transaction
  bit          exp_err_oor   = 1;    // expect SLVERR for addresses >= 0x40
  int unsigned n_random      = 50;   // random batches (override: +N_RANDOM=50)
  int unsigned drain_timeout = 3000; // cycles without progress => deadlock
  bit          serialize_writes = 0; // 1 = one write at a time ; 0 = pipelined manager (spec-legal)
  bit          random_only      = 0; // 1 = skip directed scenarios (for the coverage-hole demo)

  function void get_plusargs();
    int v;
    if ($value$plusargs("N_RANDOM=%d", v)) n_random = v;
    if ($test$plusargs("QUIET"))           verbose  = 0;
    if ($test$plusargs("SERIAL"))          serialize_writes = 1;
    if ($test$plusargs("RANDOM_ONLY"))     random_only      = 1;
  endfunction
endclass
