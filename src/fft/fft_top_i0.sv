// In-place FFT on ibex, I0: ibex + whole engine on the CPU side.
// Same as fft_top_f0 with the CPU stand-in replaced by fft_cpu_ibex (ibex running
// the FFT control firmware, sleeping while the engine runs); mirrors
// src/fft_sk/fsk_top_i0.sv. 10 ns clock.
//
// F0 (baseline): all FFT logic on the CPU side, far from the SRAM. Only the
// port-0 station (write register + port-0 mux, fft_p0_station) sits next to
// the SRAM, so the long write path gets a register stage at the SRAM end.
import fft_pkg::*;

module fft_top_i0 (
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
  output logic [WW-1:0] host_rdata
);

  logic          sram_csb0, sram_web0;
  logic [MW-1:0] sram_wmask0;
  logic [AW-1:0] sram_addr0;
  logic [WW-1:0] sram_din0, sram_dout0;
  logic [WW-1:0] cpu_dout0;      // port-0 read data after the mux's register
  logic          sram_csb1;
  logic [AW-1:0] sram_addr1;
  logic [WW-1:0] sram_dout1;

  logic          eng_wr_en;
  logic [AW-1:0] eng_wr_addr;
  logic [WW-1:0] eng_wr_data;
  logic          cpu_csb0, cpu_web0;
  logic [MW-1:0] cpu_wmask0;
  logic [AW-1:0] cpu_addr0;
  logic [WW-1:0] cpu_din0;

  fft_cpu_side_i0 u_cpu (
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
    .eng_wr_en   (eng_wr_en),
    .eng_wr_addr (eng_wr_addr),
    .eng_wr_data (eng_wr_data),
    .cpu_csb0    (cpu_csb0),
    .cpu_web0    (cpu_web0),
    .cpu_wmask0  (cpu_wmask0),
    .cpu_addr0   (cpu_addr0),
    .cpu_din0    (cpu_din0),
    .sram_dout0  (cpu_dout0),
    .sram_csb1   (sram_csb1),
    .sram_addr1  (sram_addr1),
    .sram_dout1  (sram_dout1)
  );

  fft_p0_station u_p0 (
    .clk         (clk),
    .rst_n       (rst_n),
    .eng_wr_en   (eng_wr_en),
    .eng_wr_addr (eng_wr_addr),
    .eng_wr_data (eng_wr_data),
    .cpu_csb0    (cpu_csb0),
    .cpu_web0    (cpu_web0),
    .cpu_wmask0  (cpu_wmask0),
    .cpu_addr0   (cpu_addr0),
    .cpu_din0    (cpu_din0),
    .sram_csb0   (sram_csb0),
    .sram_web0   (sram_web0),
    .sram_wmask0 (sram_wmask0),
    .sram_addr0  (sram_addr0),
    .sram_din0   (sram_din0),
    .sram_dout0  (sram_dout0),
    .cpu_dout0   (cpu_dout0)
  );

  // Both ports share the one clock.
  sky130_sram_1rw1r_64x256_8 u_sram (
    .clk0   (clk),
    .csb0   (sram_csb0),
    .web0   (sram_web0),
    .wmask0 (sram_wmask0),
    .addr0  (sram_addr0),
    .din0   (sram_din0),
    .dout0  (sram_dout0),
    .clk1   (clk),
    .csb1   (sram_csb1),
    .addr1  (sram_addr1),
    .dout1  (sram_dout1)
  );

endmodule
