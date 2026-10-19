// Self-checking testbench for top_a / top_b (same ports).
// Select the DUT with +define+TOP=top_a or +define+TOP=top_b.
//
// Plusargs:
//   +vcd=<file>   dump a VCD of the loop-mode window only (for power analysis)
//   +seed=<n>     random data seed
`timescale 1ns / 1ps

`ifndef TOP
  `define TOP top_a
`endif

module tb_minmax;
  import minmax_pkg::*;

  localparam real CLK_PERIOD = 20.0;  // sim only; the OpenRAM model's
                                      // read DELAY is 3 time units

  logic          clk = 1'b0;
  logic          rst_n;
  logic          host_start, host_loop, host_we;
  logic [AW-1:0] host_base, host_waddr;
  logic [LW-1:0] host_len;
  logic [WW-1:0] host_wdata;
  logic [MW-1:0] host_wmask;
  logic          host_busy, host_done;
  logic [DW-1:0] host_result;

  logic [WW-1:0] ref_mem [2**AW];
  int            errors = 0;
  int            checks = 0;

  always #(CLK_PERIOD / 2) clk = ~clk;

  `TOP dut (.*);

  // ---- helpers ----------------------------------------------------------

  task automatic write_word(input logic [AW-1:0] a, input logic [WW-1:0] d);
    @(negedge clk);
    host_we    = 1'b1;
    host_waddr = a;
    host_wdata = d;
    host_wmask = '1;
    @(negedge clk);
    host_we    = 1'b0;
    ref_mem[a] = d;
  endtask

  function automatic logic [DW-1:0] ref_max(input logic [AW-1:0] base,
                                            input logic [LW-1:0] len);
    logic [DW-1:0] m = '0;
    logic [AW-1:0] a;
    for (int w = 0; w < int'(len); w++) begin
      a = base + AW'(w);
      for (int l = 0; l < LANES; l++) begin
        if (ref_mem[a][l*DW +: DW] > m) m = ref_mem[a][l*DW +: DW];
      end
    end
    return m;
  endfunction

  task automatic check(input string name, input logic [DW-1:0] exp);
    checks++;
    if (host_result !== exp) begin
      errors++;
      $display("FAIL %-24s got %08h expected %08h", name, host_result, exp);
    end else begin
      $display("ok   %-24s %08h", name, host_result);
    end
  endtask

  // Launch one scan and wait for host_done. Returns cycles from host_start
  // to host_done.
  task automatic run_scan(input string name, input logic [AW-1:0] base,
                          input logic [LW-1:0] len);
    int cycles = 0;
    @(negedge clk);
    host_base  = base;
    host_len   = len;
    host_start = 1'b1;
    @(negedge clk);
    host_start = 1'b0;
    while (!host_done && cycles <= 4 * (2**AW) + 50) begin
      @(negedge clk);
      cycles++;
    end
    if (!host_done) begin
      $display("FAIL %-24s timeout", name);
      errors++;
    end else begin
      check(name, ref_max(base, len));
      $display("     %-24s base=%0d len=%0d latency=%0d cycles", "", base, len, cycles + 1);
    end
  endtask

  task automatic fill_random();
    for (int a = 0; a < 2**AW; a++) write_word(AW'(a), {$urandom, $urandom});
  endtask

  // ---- stimulus ---------------------------------------------------------

  initial begin
    int unsigned seed;
    string       vcd_file;
    logic [AW-1:0] lb;
    logic [LW-1:0] ll;

    if (!$value$plusargs("seed=%d", seed)) seed = 1;
    void'($urandom(seed));

    rst_n      = 1'b0;
    host_start = 1'b0;
    host_loop  = 1'b0;
    host_we    = 1'b0;
    host_base  = '0;
    host_len   = '0;
    host_waddr = '0;
    host_wdata = '0;
    host_wmask = '0;
    repeat (4) @(negedge clk);
    rst_n = 1'b1;
    repeat (2) @(negedge clk);

    // Directed: all zeros, then single maxima at the edges.
    for (int a = 0; a < 2**AW; a++) write_word(AW'(a), '0);
    run_scan("all zeros", 0, 256);
    write_word(8'd0, {32'h0, 32'hFFFF_FFFF});
    run_scan("max in first lane 0", 0, 256);
    write_word(8'd0, '0);
    write_word(8'd255, {32'hFFFF_FFFF, 32'h0});
    run_scan("max in last lane 1", 0, 256);
    write_word(8'd128, {32'h8000_0000, 32'h7FFF_FFFF});
    run_scan("unsigned MSB, excl last", 0, 255);  // must not see addr 255
    run_scan("len 0", 10, 0);

    // Random data.
    fill_random();
    run_scan("full array", 0, 256);
    run_scan("len 1", 77, 1);
    run_scan("partial", 17, 5);
    run_scan("wrap-around", 250, 10);
    for (int i = 0; i < 8; i++) begin
      lb = AW'($urandom);
      ll = LW'($urandom_range(1, 2**AW));
      run_scan($sformatf("random %0d", i), lb, ll);
    end

    // Loop mode: back-to-back full scans. This is the steady-state window
    // used for power, so the VCD covers only this part.
    if ($value$plusargs("vcd=%s", vcd_file)) begin
      $dumpfile(vcd_file);
      $dumpvars(0, dut);
    end
    @(negedge clk);
    host_base  = 0;
    host_len   = 256;
    host_loop  = 1'b1;
    host_start = 1'b1;
    @(negedge clk);
    host_start = 1'b0;
    for (int i = 0; i < 4; i++) begin
      @(posedge host_done);
      @(negedge clk);
      check($sformatf("loop iter %0d", i), ref_max(0, 256));
    end
    host_loop = 1'b0;
    @(negedge host_busy);
    $dumpoff;
    repeat (4) @(negedge clk);

    $display("%s: %0d checks, %0d errors", (errors == 0) ? "PASS" : "FAIL", checks, errors);
    if (errors != 0) $fatal(1, "testbench failed");
    $finish;
  end

endmodule
