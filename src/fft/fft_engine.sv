// Radix-2 DIF FFT engine, N = 256: fft_core with fft_bfly_mul attached
// directly. This is the whole FFT logic in one place, as used by
//   F0 (fft_cpu_side_f0): engine on the CPU side, far from the SRAM
//   F3 (not built yet):   engine next to the SRAM
// and by the timing check sky130hd/fft_engine_check. F2 places the two
// halves apart instead (fft_near_f2, fft_cpu_side_f2). All variants have
// the same registers, so the cycle count and logic are identical; only the
// wires between blocks change.
//
// See fft_core.sv for the memory schedule and pipeline, fft_bfly_mul.sv for
// the multiplier. 1146 cycles per FFT in loop mode (1024 butterfly cycles,
// 15 drain cycles per stage; the base version before the split, without the
// add and y return registers, took 1130).
import fft_pkg::*;

module fft_engine (
  input  logic          clk,
  input  logic          rst_n,
  // command interface (from the CPU side)
  input  logic          start,
  input  logic [AW-1:0] src_base,
  input  logic [AW-1:0] dst_base,
  output logic          busy,
  output logic          done,
  // SRAM port 1 (read)
  output logic          sram_rd_csb,
  output logic [AW-1:0] sram_rd_addr,
  input  logic [WW-1:0] sram_rd_data,
  // SRAM port 0 (write), through fft_port0_mux
  output logic          sram_wr_en,
  output logic [AW-1:0] sram_wr_addr,
  output logic [WW-1:0] sram_wr_data
);

  logic           mul_v, mul_yv;
  logic [DCW-1:0] mul_d;
  logic [EW-1:0]  mul_e;
  logic [CW-1:0]  mul_y;

  fft_core u_core (
    .clk          (clk),
    .rst_n        (rst_n),
    .start        (start),
    .src_base     (src_base),
    .dst_base     (dst_base),
    .busy         (busy),
    .done         (done),
    .sram_rd_csb  (sram_rd_csb),
    .sram_rd_addr (sram_rd_addr),
    .sram_rd_data (sram_rd_data),
    .sram_wr_en   (sram_wr_en),
    .sram_wr_addr (sram_wr_addr),
    .sram_wr_data (sram_wr_data),
    .mul_v        (mul_v),
    .mul_d        (mul_d),
    .mul_e        (mul_e),
    .mul_yv       (mul_yv),
    .mul_y        (mul_y)
  );

  fft_bfly_mul u_mul (
    .clk   (clk),
    .rst_n (rst_n),
    .in_v  (mul_v),
    .d     (mul_d),
    .e     (mul_e),
    .out_v (mul_yv),
    .y     (mul_y)
  );

endmodule
