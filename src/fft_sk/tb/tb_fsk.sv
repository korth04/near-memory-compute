// Self-checking testbench for the Stockham FFT tops (src/fft/tb/tb_fft.sv
// adapted). Select the DUT with +define+TOP=fsk_top_f0 (default),
// fsk_top_f2 or fsk_top_f3.
//
// Each test loads N = 256 complex samples (4 per 128-bit word, 64 words),
// runs one FFT, reads the result back through the host port and checks it
// two ways:
//   1. bit-exact against the in-place FFT's fixed-point reference model
//      (radix-2 DIF, same rounding and saturation; twiddles computed directly
//      with $cos/$sin, so the quarter-wave table is checked too). Stockham
//      computes the same butterflies, so its natural-order result must equal
//      the model's bit-reversed result reordered, bit for bit
//   2. against a floating-point DFT / N, max error in LSBs (catches errors
//      the RTL and the model would share). Skipped for tests that saturate.
//
// Plusargs:
//   +vcd=<file>     dump a VCD of the loop-mode window only (4 back-to-back FFTs)
//   +seed=<n>       random data seed
//   +io_log=<file>  log every SRAM word the CPU side writes (input) and reads
//                   back (result, and the input buffer again after the FFT),
//                   per test, for the independent Python check (check_fft.py):
//                     TEST|<name>|<src>|<dst>   (tmp buffer = dst + 64)
//                     W <addr> <word>   input written      (hex)
//                     R <addr> <word>   result read back   (hex)
//                     S <addr> <word>   input buffer read back after the FFT
`timescale 1ns / 1ps

`ifndef TOP
  `define TOP fsk_top_f0
`endif

module tb_fsk;
  import fsk_pkg::*;

`ifndef CLK_NS
  `define CLK_NS 4.0                    // the study clock for the stub
`endif
  localparam real CLK_PERIOD = `CLK_NS;  // ibex versions: 10 ns (-DCLK_NS=10.0)
  localparam real PI         = 3.14159265358979323846;
  localparam int  MAX_ERR    = 4;        // float check tolerance, LSBs

  logic          clk = 1'b0;
  logic          rst_n;
  logic          host_start, host_loop, host_we, host_re;
  logic [AW-1:0] host_src, host_dst, host_addr;
  logic [WW-1:0] host_wdata;
  logic [MW-1:0] host_wmask;
  logic          host_busy, host_done, host_rvalid;
  logic [WW-1:0] host_rdata;

  int            x_re [N], x_im [N];     // input samples
  int            m_re [N], m_im [N];     // reference model result (natural order)
  int            r_re [N], r_im [N];     // RTL result read back
  int            errors = 0;
  int            checks = 0;
  int            last_cycles;

  always #(CLK_PERIOD / 2) clk = ~clk;

  `TOP dut (.*);

  // ---- helpers ---------------------------------------------------------------

  function automatic int sx16(input logic [15:0] v);
    return int'(signed'(v));
  endfunction

  function automatic int bitrev(input int k);
    int r = 0;
    for (int b = 0; b < LOGN; b++) if (k & (1 << b)) r |= 1 << (LOGN - 1 - b);
    return r;
  endfunction

  function automatic int rnd(input real v);
    return int'($floor(v + 0.5));
  endfunction

  function automatic real fabs(input real v);
    return (v < 0.0) ? -v : v;
  endfunction

  function automatic int sat16(input longint v);
    if (v > 32767)  return 32767;
    if (v < -32768) return -32768;
    return int'(v);
  endfunction

  int io_fd = 0;   // +io_log file, 0 = off

  task automatic write_word(input logic [AW-1:0] a, input logic [WW-1:0] d);
    @(negedge clk);
    host_we    = 1'b1;
    host_addr  = a;
    host_wdata = d;
    host_wmask = '1;
    @(negedge clk);
    host_we    = 1'b0;
  endtask

  task automatic read_word(input logic [AW-1:0] a, output logic [WW-1:0] d);
    @(negedge clk);
    host_re   = 1'b1;
    host_addr = a;
    @(negedge clk);
    host_re = 1'b0;
    while (!host_rvalid) @(negedge clk);
    d = host_rdata;
  endtask

  // Word w of a buffer = {sample 4w+3, 4w+2, 4w+1, 4w}, sample = {im, re}.
  function automatic logic [WW-1:0] in_word(input int w);
    logic [WW-1:0] d;
    for (int l = 0; l < LANES; l++)
      d[l*CW +: CW] = {x_im[LANES*w+l][15:0], x_re[LANES*w+l][15:0]};
    return d;
  endfunction

  task automatic load_input(input logic [AW-1:0] base);
    for (int w = 0; w < N / LANES; w++) begin
      write_word(base + AW'(w), in_word(w));
      if (io_fd != 0) $fdisplay(io_fd, "W %02h %032h", base + AW'(w), in_word(w));
    end
  endtask

  task automatic read_result(input logic [AW-1:0] base);
    logic [WW-1:0] d;
    for (int w = 0; w < N / LANES; w++) begin
      read_word(base + AW'(w), d);
      if (io_fd != 0) $fdisplay(io_fd, "R %02h %032h", base + AW'(w), d);
      for (int l = 0; l < LANES; l++) begin
        r_re[LANES*w+l] = sx16(d[l*CW      +: 16]);
        r_im[LANES*w+l] = sx16(d[l*CW + 16 +: 16]);
      end
    end
  endtask

  // Fixed-point reference: the in-place FFT's model (radix-2 DIF, same
  // arithmetic as fft_bfly_mul), then reordered from bit-reversed to natural
  // order. Returns 1 if any butterfly saturated.
  function automatic bit ref_fft();
    int     h, j, e, w_re, w_im, s_re, s_im, d_re, d_im;
    longint q_re, q_im, y_re, y_im;
    bit     sat = 0;
    int     t_re [N], t_im [N];
    for (int i = 0; i < N; i++) begin
      m_re[i] = x_re[i];
      m_im[i] = x_im[i];
    end
    for (int s = 0; s < LOGN; s++) begin
      h = (N / 2) >> s;
      for (int i = 0; i < N; i++) begin
        if ((i & h) == 0) begin
          j    = i + h;
          e    = (i << s) & (N / 2 - 1);
          w_re = rnd(32767.0 * $cos(2.0 * PI * e / N));
          w_im = rnd(-32767.0 * $sin(2.0 * PI * e / N));
          s_re = m_re[i] + m_re[j];
          s_im = m_im[i] + m_im[j];
          d_re = m_re[i] - m_re[j];
          d_im = m_im[i] - m_im[j];
          q_re = longint'(d_re) * w_re - longint'(d_im) * w_im;
          q_im = longint'(d_re) * w_im + longint'(d_im) * w_re;
          y_re = (q_re + 32768) >>> 16;
          y_im = (q_im + 32768) >>> 16;
          if (y_re != sat16(y_re) || y_im != sat16(y_im)) sat = 1;
          m_re[i] = (s_re + 1) >>> 1;
          m_im[i] = (s_im + 1) >>> 1;
          m_re[j] = sat16(y_re);
          m_im[j] = sat16(y_im);
        end
      end
    end
    for (int k = 0; k < N; k++) begin
      t_re[k] = m_re[bitrev(k)];
      t_im[k] = m_im[bitrev(k)];
    end
    for (int k = 0; k < N; k++) begin
      m_re[k] = t_re[k];
      m_im[k] = t_im[k];
    end
    return sat;
  endfunction

  // Max |RTL - DFT/N| over all bins and both components, in LSBs (natural order).
  function automatic real float_err();
    real acc_re, acc_im, ang, err, worst = 0.0;
    for (int k = 0; k < N; k++) begin
      acc_re = 0.0;
      acc_im = 0.0;
      for (int n = 0; n < N; n++) begin
        ang     = -2.0 * PI * ((k * n) % N) / N;
        acc_re += x_re[n] * $cos(ang) - x_im[n] * $sin(ang);
        acc_im += x_re[n] * $sin(ang) + x_im[n] * $cos(ang);
      end
      err = fabs(r_re[k] - acc_re / N);
      if (err > worst) worst = err;
      err = fabs(r_im[k] - acc_im / N);
      if (err > worst) worst = err;
    end
    return worst;
  endfunction

  task automatic run_fft(input logic [AW-1:0] src, input logic [AW-1:0] dst);
    int cycles = 0;
    @(negedge clk);
    host_src   = src;
    host_dst   = dst;
    host_start = 1'b1;
    @(negedge clk);
    host_start = 1'b0;
    while (!host_done && cycles < 5000) begin
      @(negedge clk);
      cycles++;
    end
    if (!host_done) begin
      $display("FAIL timeout");
      errors++;
    end
    last_cycles = cycles + 1;
  endtask

  // Compare the read-back result with the model and the float DFT.
  task automatic check_result(input string name, input bit sat);
    int  mism = 0;
    real ferr;
    for (int i = 0; i < N; i++) begin
      if (r_re[i] != m_re[i] || r_im[i] != m_im[i]) begin
        if (mism < 4) $display("     %s: sample %0d got (%0d,%0d) model (%0d,%0d)",
                               name, i, r_re[i], r_im[i], m_re[i], m_im[i]);
        mism++;
      end
    end
    checks++;
    if (mism != 0) begin
      errors++;
      $display("FAIL %-30s %0d samples differ from the bit-exact model", name, mism);
    end else begin
      $display("ok   %-30s bit-exact", name);
    end
    if (!sat) begin
      checks++;
      ferr = float_err();
      if (ferr > MAX_ERR) begin
        errors++;
        $display("FAIL %-30s max error vs float DFT %.2f LSB", name, ferr);
      end else begin
        $display("ok   %-30s max error vs float DFT %.2f LSB", name, ferr);
      end
    end
  endtask

  // Input buffer read back after an FFT, for the I/O log only (the Python
  // check verifies the FFT left it unchanged). Skipped when the log is off,
  // so the self-checks and the VCD window are the same either way.
  task automatic log_src(input logic [AW-1:0] base);
    logic [WW-1:0] d;
    if (io_fd != 0) begin
      for (int w = 0; w < N / LANES; w++) begin
        read_word(base + AW'(w), d);
        $fdisplay(io_fd, "S %02h %032h", base + AW'(w), d);
      end
    end
  endtask

  // Load, run, read back, check.
  task automatic test(input string name, input logic [AW-1:0] src,
                      input logic [AW-1:0] dst);
    bit sat;
    if (io_fd != 0) $fdisplay(io_fd, "TEST|%s|%0d|%0d", name, src, dst);
    load_input(src);
    sat = ref_fft();
    run_fft(src, dst);
    read_result(dst);
    if (src != dst) log_src(src);
    check_result(name, sat);
    $display("     %-30s src=%0d dst=%0d, %0d cycles start to done%s", "", src, dst,
             last_cycles, sat ? " (saturates)" : "");
  endtask

  task automatic fill_random(input int lim);   // components in [-lim, lim]
    for (int i = 0; i < N; i++) begin
      x_re[i] = $urandom_range(2 * lim) - lim;
      x_im[i] = $urandom_range(2 * lim) - lim;
    end
  endtask

  // ---- stimulus --------------------------------------------------------------

  initial begin
    int unsigned seed;
    string       vcd_file;
    string       io_file;

    if (!$value$plusargs("seed=%d", seed)) seed = 1;
    if ($value$plusargs("io_log=%s", io_file)) begin
      io_fd = $fopen(io_file, "w");
      if (io_fd == 0) $fatal(1, "cannot open the +io_log file");
    end
    void'($urandom(seed));

    // A falling edge, so two-state simulators also apply the asynchronous
    // reset (ibex's privilege level resets to machine mode, not to 0).
    rst_n      = 1'b1;
    #1;
    rst_n      = 1'b0;
    host_start = 1'b0;
    host_loop  = 1'b0;
    host_we    = 1'b0;
    host_re    = 1'b0;
    host_src   = '0;
    host_dst   = '0;
    host_addr  = '0;
    host_wdata = '0;
    host_wmask = '0;
    repeat (4) @(negedge clk);
    rst_n = 1'b1;
    repeat (2) @(negedge clk);

    // Impulse: flat spectrum, every bin = 16384 / 256 = 64.
    for (int i = 0; i < N; i++) begin x_re[i] = 0; x_im[i] = 0; end
    x_re[0] = 16384;
    test("impulse", 0, 64);

    // Constant (DC): all energy in bin 0.
    for (int i = 0; i < N; i++) begin x_re[i] = 8192; x_im[i] = -8192; end
    test("dc", 0, 64);

    // Complex tone at bin 5: X[5] = 16000, others ~0.
    for (int i = 0; i < N; i++) begin
      x_re[i] = rnd(16000.0 * $cos(2.0 * PI * 5 * i / N));
      x_im[i] = rnd(16000.0 * $sin(2.0 * PI * 5 * i / N));
    end
    test("tone bin 5", 0, 64);

    // Random data, the power-measurement case.
    fill_random(16384);
    test("random", 0, 64);
    fill_random(16384);
    test("random, other buffers", 128, 0);   // tmp 64
    fill_random(23170);                   // complex magnitude up to 1
    test("random full scale", 0, 64);
    fill_random(16384);
    test("random, wrapping addresses", 200, 72);   // src 200..7, tmp 136
    fill_random(16384);
    test("random, in place", 64, 64);   // input consumed in stage 0

    // Full 16-bit range: exercises saturation, bit-exact check only.
    fill_random(32767);
    // Stage 0 pairs samples 32 and 160 with W = 0.707(1 - j). diff = 65535(1 - j),
    // so y = diff * W / 2 has |im| ~ 46341: saturates in every simulator.
    x_re[32]  = 32767;  x_im[32]  = -32768;
    x_re[160] = -32768; x_im[160] = 32767;
    test("full range (saturating)", 0, 64);

    // Loop mode: back-to-back FFTs, the steady state used for power. The
    // source buffer is never overwritten, so every FFT is identical. The
    // first is a warm-up; the VCD covers exactly the next 4 (from the warm-up's
    // host_done pulse to 1 ps after the 4th following one).
    fill_random(16384);
    if (io_fd != 0) $fdisplay(io_fd, "TEST|loop mode (5 FFTs)|0|64");
    load_input(0);
    void'(ref_fft());
    @(negedge clk);
    host_src   = 0;
    host_dst   = 64;
    host_loop  = 1'b1;
    host_start = 1'b1;
    @(negedge clk);
    host_start = 1'b0;
    @(posedge host_done);
    if ($value$plusargs("vcd=%s", vcd_file)) begin
      $dumpfile(vcd_file);
      $dumpvars(0, dut);
    end
    last_cycles = 0;
    for (int i = 0; i < 4; i++) begin
      @(posedge host_done);
      if (i == 3) begin
        #0.001;
        $dumpoff;
      end
    end
    host_loop = 1'b0;
    @(negedge host_busy);
    repeat (4) @(negedge clk);
    read_result(64);
    log_src(0);
    check_result("loop mode (5 FFTs)", 0);

    if (io_fd != 0) $fclose(io_fd);
    $display("%s: %0d checks, %0d errors", (errors == 0) ? "PASS" : "FAIL", checks, errors);
    if (errors != 0) $fatal(1, "testbench failed");
    $finish;
  end

  // Loop-mode FFT period, measured between host_done pulses.
  int t_prev = -1, cyc = 0;
  always @(posedge clk) begin
    cyc++;
    if (host_done && host_loop) begin
      if (t_prev >= 0 && cyc - t_prev != last_cycles) begin
        $display("     loop-mode period %0d cycles per FFT", cyc - t_prev);
        last_cycles = cyc - t_prev;
      end
      t_prev = cyc;
    end
  end

endmodule
