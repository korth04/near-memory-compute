// I0 CPU-side block: ibex + whole in-place FFT engine.
// Same as fft_cpu_side_f0 with the CPU stand-in replaced by fft_cpu_ibex (ibex running
// the FFT control firmware, sleeping while the engine runs); mirrors
// src/fft_sk/fsk_cpu_side_i0.sv. 10 ns clock.
//
// F0 CPU-side block: CPU stand-in and the whole FFT engine, hardened as one
// macro far from the SRAM (counterpart of minmax's cpu_side_a). Every SRAM
// access travels the full distance: per butterfly, one 64-bit word read and
// one written, plus addresses. Engine writes and the CPU's port-0 signals go
// to the port-0 station next to the SRAM (fft_p0_station), which holds the
// mux; reads come straight from the SRAM.
import fft_pkg::*;

module fft_cpu_side_i0 (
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
  // engine writes (to fft_p0_station)
  output logic          eng_wr_en,
  output logic [AW-1:0] eng_wr_addr,
  output logic [WW-1:0] eng_wr_data,
  // CPU side's SRAM port-0 signals (to fft_p0_station; read data comes back registered)
  output logic          cpu_csb0,
  output logic          cpu_web0,
  output logic [MW-1:0] cpu_wmask0,
  output logic [AW-1:0] cpu_addr0,
  output logic [WW-1:0] cpu_din0,
  input  logic [WW-1:0] sram_dout0,
  // SRAM port 1 (R)
  output logic          sram_csb1,
  output logic [AW-1:0] sram_addr1,
  input  logic [WW-1:0] sram_dout1
);

  logic          eng_start, eng_done;
  logic [AW-1:0] eng_src, eng_dst;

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

  fft_engine u_eng (
    .clk          (clk),
    .rst_n        (rst_n),
    .start        (eng_start),
    .src_base     (eng_src),
    .dst_base     (eng_dst),
    .busy         (),
    .done         (eng_done),
    .sram_rd_csb  (sram_csb1),
    .sram_rd_addr (sram_addr1),
    .sram_rd_data (sram_dout1),
    .sram_wr_en   (eng_wr_en),
    .sram_wr_addr (eng_wr_addr),
    .sram_wr_data (eng_wr_data)
  );


endmodule
