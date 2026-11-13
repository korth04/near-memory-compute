// Stockham radix-2 FFT engine, N = 256, two butterflies per clock: fsk_core
// with fsk_mul2 attached directly. The whole FFT logic in one place, as used
// by F0 (fsk_cpu_side_f0, far from the SRAM) and F3 (fsk_near_f3, next to
// it). F2 places the two halves apart (fsk_near_f2, fsk_cpu_side_f2). All
// variants have the same registers, so cycle counts and logic are identical.
//
// See fsk_core.sv for the schedule and pipeline.
import fsk_pkg::*;

module fsk_engine (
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
  // SRAM port 0 (write), through fsk_port0_mux
  output logic          sram_wr_en,
  output logic [AW-1:0] sram_wr_addr,
  output logic [WW-1:0] sram_wr_data
);

  logic               mul_v, mul_yv;
  logic [NBF*DCW-1:0] mul_d;
  logic [NBF*EW-1:0]  mul_e;
  logic [NBF*CW-1:0]  mul_y;

  fsk_core u_core (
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

  fsk_mul2 u_mul (
    .clk   (clk),
    .rst_n (rst_n),
    .in_v  (mul_v),
    .d     (mul_d),
    .e     (mul_e),
    .out_v (mul_yv),
    .y     (mul_y)
  );

endmodule
