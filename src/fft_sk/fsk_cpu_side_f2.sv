// F2 CPU-side block (Stockham FFT): CPU stand-in plus the two butterfly
// multipliers (fsk_mul2, with the twiddle ROMs). fsk_near_f2 sends them d
// and the twiddle exponents and gets y back; both directions are registered
// at both blocks (study rule: register block boundaries).
import fsk_pkg::*;

module fsk_cpu_side_f2 (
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
  // engine command interface (to fsk_near_f2)
  output logic           eng_start,
  output logic [AW-1:0]  eng_src,
  output logic [AW-1:0]  eng_dst,
  input  logic           eng_done,
  // SRAM port 0 (through the mux in fsk_near_f2, which also registers the read data)
  output logic           cpu_csb0,
  output logic           cpu_web0,
  output logic [MW-1:0]  cpu_wmask0,
  output logic [AW-1:0]  cpu_addr0,
  output logic [WW-1:0]  cpu_din0,
  input  logic [WW-1:0]  sram_dout0,
  // multiplier interface (from / to fsk_near_f2)
  input  logic           mul_v,
  input  logic [NBF*DCW-1:0] mul_d,
  input  logic [NBF*EW-1:0]  mul_e,
  output logic           mul_yv,
  output logic [NBF*CW-1:0]  mul_y
);

  fsk_cpu_stub u_cpu (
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
