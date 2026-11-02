// F3 near-memory block: the whole FFT engine (fft_core + fft_bfly_mul) and
// the port-0 mux, next to the SRAM. This is the FFT counterpart of minmax B
// and the reference bound for the study: all SRAM traffic stays local, and
// only the command (start, src, dst), done, and the CPU side's own port-0
// accesses (input load, result read-back while the engine is idle) cross
// the separation.
//
// Same registers as F0 and F2 (the port-0 mux and its output / read-return
// registers are next to the SRAM in every variant), so the cycle count per
// FFT is identical in every variant.
import fft_pkg::*;

module fft_near_f3 (
  input  logic          clk,
  input  logic          rst_n,
  // command interface (from the CPU side)
  input  logic          start,
  input  logic [AW-1:0] src_base,
  input  logic [AW-1:0] dst_base,
  output logic          done,
  // CPU side's SRAM port-0 signals
  input  logic          cpu_csb0,
  input  logic          cpu_web0,
  input  logic [MW-1:0] cpu_wmask0,
  input  logic [AW-1:0] cpu_addr0,
  input  logic [WW-1:0] cpu_din0,
  // SRAM port 0 (RW)
  output logic          sram_csb0,
  output logic          sram_web0,
  output logic [MW-1:0] sram_wmask0,
  output logic [AW-1:0] sram_addr0,
  output logic [WW-1:0] sram_din0,
  input  logic [WW-1:0] sram_dout0,
  // registered port-0 read data, to the CPU side
  output logic [WW-1:0] cpu_dout0,
  // SRAM port 1 (R)
  output logic          sram_csb1,
  output logic [AW-1:0] sram_addr1,
  input  logic [WW-1:0] sram_dout1
);

  logic          eng_wr_en;
  logic [AW-1:0] eng_wr_addr;
  logic [WW-1:0] eng_wr_data;

  fft_engine u_eng (
    .clk          (clk),
    .rst_n        (rst_n),
    .start        (start),
    .src_base     (src_base),
    .dst_base     (dst_base),
    .busy         (),
    .done         (done),
    .sram_rd_csb  (sram_csb1),
    .sram_rd_addr (sram_addr1),
    .sram_rd_data (sram_dout1),
    .sram_wr_en   (eng_wr_en),
    .sram_wr_addr (eng_wr_addr),
    .sram_wr_data (eng_wr_data)
  );

  fft_port0_mux u_p0mux (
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

endmodule
