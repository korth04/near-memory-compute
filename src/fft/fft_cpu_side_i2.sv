// I2 CPU-side block: ibex + the butterfly multiplier.
// Same as fft_cpu_side_f2 with the CPU stand-in replaced by fft_cpu_ibex (ibex running
// the FFT control firmware, sleeping while the engine runs); mirrors
// src/fft_sk/fsk_cpu_side_i2.sv. 10 ns clock.
//
// F2 CPU-side block: CPU stand-in plus the butterfly's multiplier
// (fft_bfly_mul, with the twiddle ROM). fft_near_f2 sends it d and the
// twiddle exponent and gets y back; both directions are registered at both
// blocks (study rule: register block boundaries).
import fft_pkg::*;

module fft_cpu_side_i2 (
  input  logic          clk,
  input  logic          rst_n,
  input  logic          host_start,
  input  logic          host_loop,
  input  logic [AW-1:0] host_src,
  input  logic [AW-1:0] host_dst,
  output logic          host_busy,
  output logic          host_done,
  input  logic          host_we,
  input  logic          host_re,
  input  logic [AW-1:0] host_addr,
  input  logic [WW-1:0] host_wdata,
  input  logic [MW-1:0] host_wmask,
  output logic          host_rvalid,
  output logic [WW-1:0] host_rdata,
  // engine command interface (to fft_near_f2)
  output logic           eng_start,
  output logic [AW-1:0]  eng_src,
  output logic [AW-1:0]  eng_dst,
  input  logic           eng_done,
  // SRAM port 0 (through the mux in fft_near_f2, which also registers the read data)
  output logic           cpu_csb0,
  output logic           cpu_web0,
  output logic [MW-1:0]  cpu_wmask0,
  output logic [AW-1:0]  cpu_addr0,
  output logic [WW-1:0]  cpu_din0,
  input  logic [WW-1:0]  sram_dout0,
  // multiplier interface (from / to fft_near_f2)
  input  logic           mul_v,
  input  logic [DCW-1:0] mul_d,
  input  logic [EW-1:0]  mul_e,
  output logic           mul_yv,
  output logic [CW-1:0]  mul_y
);

  fft_cpu_ibex u_cpu (
    .clk         (clk),
    .rst_n       (rst_n),
    .host_start  (host_start),
    .host_loop   (host_loop),
    .host_src    (host_src),
    .host_dst    (host_dst),
    .host_busy   (host_busy),
    .host_done   (host_done),
    .host_we     (host_we),
    .host_re     (host_re),
    .host_addr   (host_addr),
    .host_wdata  (host_wdata),
    .host_wmask  (host_wmask),
    .host_rvalid (host_rvalid),
    .host_rdata  (host_rdata),
    .eng_start   (eng_start),
    .eng_src     (eng_src),
    .eng_dst     (eng_dst),
    .eng_done    (eng_done),
    .sram_csb0   (cpu_csb0),
    .sram_web0   (cpu_web0),
    .sram_wmask0 (cpu_wmask0),
    .sram_addr0  (cpu_addr0),
    .sram_din0   (cpu_din0),
    .sram_dout0  (sram_dout0)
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
