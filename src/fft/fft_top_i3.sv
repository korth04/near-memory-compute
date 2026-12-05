// In-place FFT on ibex, I3: whole engine near the SRAM, ibex alone on the CPU side.
// Same as fft_top_f3 with the CPU stand-in replaced by fft_cpu_ibex (ibex running
// the FFT control firmware, sleeping while the engine runs); mirrors
// src/fft_sk/fsk_top_i3.sv. 10 ns clock.
//
// F3 (reference bound, counterpart of minmax B): the whole FFT engine and
// the port-0 mux next to the SRAM (fft_near_f3); on the CPU side only the
// CPU stand-in (fft_cpu_stub, hardened on its own). Per FFT only the
// command and done cross the separation, plus the CPU's own port-0 accesses
// (input load, result read-back) while the engine is idle.
import fft_pkg::*;

module fft_top_i3 (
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
  logic          eng_start, eng_done;
  logic [AW-1:0] eng_src, eng_dst;
  logic          cpu_csb0, cpu_web0;
  logic [MW-1:0] cpu_wmask0;
  logic [AW-1:0] cpu_addr0;
  logic [WW-1:0] cpu_din0;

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
    .sram_dout0  (cpu_dout0)
  );

  fft_near_f3 u_near (
    .clk         (clk),
    .rst_n       (rst_n),
    .start       (eng_start),
    .src_base    (eng_src),
    .dst_base    (eng_dst),
    .done        (eng_done),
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
    .cpu_dout0   (cpu_dout0),
    .sram_csb1   (sram_csb1),
    .sram_addr1  (sram_addr1),
    .sram_dout1  (sram_dout1)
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
