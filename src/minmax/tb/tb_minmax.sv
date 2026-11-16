// Self-checking testbench for top_a / top_b (same ports).
// Select the DUT with +define+TOP=top_a or +define+TOP=top_b.
//
// Plusargs:
//   +vcd=<file>   dump a VCD of the loop-mode window only (for power analysis)
//   +seed=<n>     random data seed
//   +op=sum       run the loop-mode (power) window with OP_SUM (default max)
`timescale 1ns / 1ps

`ifndef TOP
  `define TOP top_a
`endif
// Clock period (ns), matches the design's SDC: 4 ns for the stub designs,
// 10 ns for the ibex designs (top_is / top_ia / top_ib).
`ifndef CLK_NS
  `define CLK_NS 4.0
`endif
// Per-scan timeout in cycles. The engine needs ~265 for a full scan; ibex
// software needs far more (the Makefile raises it for top_is).
`ifndef SCAN_TIMEOUT
  `define SCAN_TIMEOUT (4 * (2**AW) + 50)
`endif

module tb_minmax;
  import minmax_pkg::*;

  // gen_sram_model.sh sets the SRAM model's read delay to 0.4 ns (Liberty
  // clk->dout) so it fits in the cycle.
  localparam real CLK_PERIOD = `CLK_NS;

  logic          clk = 1'b0;
  logic          rst_n;
  logic          host_start, host_op, host_loop, host_we;
  logic [AW-1:0] host_base, host_waddr;
  logic [LW-1:0] host_len;
  logic [WW-1:0] host_wdata;
  logic [MW-1:0] host_wmask;
  logic          host_busy, host_done;
  logic [RW-1:0] host_result;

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

  function automatic logic [RW-1:0] ref_reduce(input logic op,
                                               input logic [AW-1:0] base,
                                               input logic [LW-1:0] len);
    logic [RW-1:0] r = '0;
    logic [RW-1:0] e;
    logic [AW-1:0] a;
    for (int w = 0; w < int'(len); w++) begin
      a = base + AW'(w);
      for (int l = 0; l < LANES; l++) begin
        e = RW'(ref_mem[a][l*DW +: DW]);
        if (op == OP_SUM) r = r + e;
        else if (e > r)   r = e;
      end
    end
    return r;
  endfunction

  task automatic check(input string name, input logic [RW-1:0] exp);
    checks++;
    if (host_result !== exp) begin
      errors++;
      $display("FAIL %-28s got %011h expected %011h", name, host_result, exp);
    end else begin
      $display("ok   %-28s %011h", name, host_result);
    end
  endtask

  // Launch one scan and wait for host_done. Returns cycles from host_start
  // to host_done.
  task automatic run_scan(input string name, input logic op,
                          input logic [AW-1:0] base, input logic [LW-1:0] len);
    int cycles = 0;
    @(negedge clk);
    host_base  = base;
    host_len   = len;
    host_op    = op;
    host_start = 1'b1;
    @(negedge clk);
    host_start = 1'b0;
    while (!host_done && cycles <= `SCAN_TIMEOUT) begin
      @(negedge clk);
      cycles++;
    end
    if (!host_done) begin
      $display("FAIL %-28s timeout", name);
      errors++;
    end else begin
      check(name, ref_reduce(op, base, len));
      $display("     %-28s base=%0d len=%0d latency=%0d cycles", "", base, len, cycles + 1);
    end
  endtask

  task automatic fill_random();
    for (int a = 0; a < 2**AW; a++) write_word(AW'(a), {$urandom, $urandom});
  endtask

  // ---- stimulus ---------------------------------------------------------

  initial begin
    int unsigned seed;
    string       vcd_file;
    string       op_arg;
    logic        loop_op;
    logic [AW-1:0] lb;
    logic [LW-1:0] ll;

    if (!$value$plusargs("seed=%d", seed)) seed = 1;
    if (!$value$plusargs("op=%s", op_arg)) op_arg = "max";
    loop_op = (op_arg == "sum") ? OP_SUM : OP_MAX;
    void'($urandom(seed));

    // A falling edge, so two-state simulators also apply the asynchronous
    // reset (ibex's privilege level resets to machine mode, not to 0).
    rst_n      = 1'b1;
    #1;
    rst_n      = 1'b0;
    host_start = 1'b0;
    host_op    = OP_MAX;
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
    run_scan("all zeros", OP_MAX, 0, 256);
    run_scan("all zeros sum", OP_SUM, 0, 256);
    write_word(8'd0, {32'h0, 32'hFFFF_FFFF});
    run_scan("max in first lane 0", OP_MAX, 0, 256);
    write_word(8'd0, '0);
    write_word(8'd255, {32'hFFFF_FFFF, 32'h0});
    run_scan("max in last lane 1", OP_MAX, 0, 256);
    write_word(8'd128, {32'h8000_0000, 32'h7FFF_FFFF});
    run_scan("unsigned MSB, excl last", OP_MAX, 0, 255);  // must not see addr 255
    run_scan("len 0", OP_MAX, 10, 0);

    // Random data.
    fill_random();
    run_scan("full array", OP_MAX, 0, 256);
    run_scan("len 1", OP_MAX, 77, 1);
    run_scan("partial", OP_MAX, 17, 5);
    run_scan("wrap-around", OP_MAX, 250, 10);
    run_scan("full array sum", OP_SUM, 0, 256);
    run_scan("len 1 sum", OP_SUM, 77, 1);
    run_scan("wrap-around sum", OP_SUM, 250, 10);
    run_scan("len 0 sum", OP_SUM, 10, 0);
    // All ones: largest possible sum, 512 * (2**32 - 1), needs all 41 bits.
    for (int a = 0; a < 2**AW; a++) write_word(AW'(a), '1);
    run_scan("all ones sum (41-bit)", OP_SUM, 0, 256);
    run_scan("all ones max", OP_MAX, 0, 256);
    fill_random();

    for (int i = 0; i < 8; i++) begin
      lb = AW'($urandom);
      ll = LW'($urandom_range(1, 2**AW));
      run_scan($sformatf("random %0d max", i), OP_MAX, lb, ll);
      run_scan($sformatf("random %0d sum", i), OP_SUM, lb, ll);
    end

    // Loop mode: back-to-back full scans, the steady state used for power.
    // The first scan is a warm-up. The VCD then covers exactly the next 4
    // scans: it starts at the warm-up's host_done pulse and stops 1 ps after
    // the 4th following one, so the window is 4 whole scan periods.
    @(negedge clk);
    host_base  = 0;
    host_len   = 256;
    host_op    = loop_op;
    host_loop  = 1'b1;
    host_start = 1'b1;
    @(negedge clk);
    host_start = 1'b0;
    @(posedge host_done);
    if ($value$plusargs("vcd=%s", vcd_file)) begin
      $dumpfile(vcd_file);
      $dumpvars(0, dut);
    end
    @(negedge clk);
    check($sformatf("loop warm-up %s", op_arg), ref_reduce(loop_op, 0, 256));
    for (int i = 0; i < 4; i++) begin
      @(posedge host_done);
      if (i == 3) begin
        #0.001;
        $dumpoff;
      end
      @(negedge clk);
      check($sformatf("loop iter %0d %s", i, op_arg), ref_reduce(loop_op, 0, 256));
    end
    host_loop = 1'b0;
    @(negedge host_busy);
    repeat (4) @(negedge clk);

    $display("%s: %0d checks, %0d errors", (errors == 0) ? "PASS" : "FAIL", checks, errors);
    if (errors != 0) $fatal(1, "testbench failed");
    $finish;
  end

endmodule
