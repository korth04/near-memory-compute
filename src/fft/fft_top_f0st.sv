// F0 with pipeline stations on its long crossings (distance scan; used where
// plain F0 misses 4 ns). Same blocks and floorplan as fft_top_f0, plus
//   u_wst  fft_wr_station, half way between the CPU side and the port-0
//          station: one more register on the engine's writes. No extra cycles
//          per FFT.
//   only with FFT_RD_STATION (FFT_STATIONS=2); fft_core is built with the
//   same define. Two cycles more read latency, two per stage (16 per FFT):
//   u_rqs  fft_rq_station, beside u_wst: one register on the read request
//   u_rst  fft_rd_station, at the SRAM's read port: one on the read data
// The CPU side's port-0 signals (input load / result read-back) are not
// stationed: they are outside the FFT loop.
//
// Why the writes need no longer stage drain: a write now reaches the SRAM on
// the same edge as the next stage's first read. A stage's last write is word
// 127 of its destination buffer and the next stage starts reading at word 0,
// so the two never share an address, and word 127 is read last.
import fft_pkg::*;

module fft_top_f0st (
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
  logic          st_wr_en;       // engine writes after fft_wr_station
  logic [AW-1:0] st_wr_addr;
  logic [WW-1:0] st_wr_data;
  logic [WW-1:0] cpu_dout1;      // read data as the CPU side sees it
  logic          cpu_csb1;       // read request as the CPU side drives it
  logic [AW-1:0] cpu_addr1;
  logic          cpu_csb0, cpu_web0;
  logic [MW-1:0] cpu_wmask0;
  logic [AW-1:0] cpu_addr0;
  logic [WW-1:0] cpu_din0;

  fft_cpu_side_f0 u_cpu (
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
    .sram_csb1   (cpu_csb1),
    .sram_addr1  (cpu_addr1),
    .sram_dout1  (cpu_dout1)
  );

  fft_wr_station u_wst (
    .clk          (clk),
    .rst_n        (rst_n),
    .eng_wr_en    (eng_wr_en),
    .eng_wr_addr  (eng_wr_addr),
    .eng_wr_data  (eng_wr_data),
    .sram_wr_en   (st_wr_en),
    .sram_wr_addr (st_wr_addr),
    .sram_wr_data (st_wr_data)
  );

`ifdef FFT_RD_STATION
  fft_rq_station u_rqs (
    .clk         (clk),
    .rst_n       (rst_n),
    .cpu_rd_csb  (cpu_csb1),
    .cpu_rd_addr (cpu_addr1),
    .sram_csb1   (sram_csb1),
    .sram_addr1  (sram_addr1)
  );

  fft_rd_station u_rst (
    .clk          (clk),
    .sram_rd_data (sram_dout1),
    .cpu_rd_data  (cpu_dout1)
  );
`else
  assign sram_csb1  = cpu_csb1;
  assign sram_addr1 = cpu_addr1;
  assign cpu_dout1  = sram_dout1;
`endif

  fft_p0_station u_p0 (
    .clk         (clk),
    .rst_n       (rst_n),
    .eng_wr_en   (st_wr_en),
    .eng_wr_addr (st_wr_addr),
    .eng_wr_data (st_wr_data),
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
