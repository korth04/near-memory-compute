// F0 port-0 station: the port-0 mux (fft_port0_mux, with its output and
// read-return registers) hardened as a small block next to the SRAM, centred
// over the SRAM's write pins (placed by fft_common/macros.tcl). In F2 and F3
// the same mux sits inside the near-memory block, so every variant has the
// same registers between the engine / CPU and the SRAM.
//
// Until 2026-11-01 this block also held its own engine write register (the
// mux had input registers on the CPU side only); that register is now the
// mux's output register, shared by all variants.
import fft_pkg::*;

module fft_p0_station (
  input  logic          clk,
  input  logic          rst_n,
  // engine writes (from the CPU-side block)
  input  logic          eng_wr_en,
  input  logic [AW-1:0] eng_wr_addr,
  input  logic [WW-1:0] eng_wr_data,
  // CPU side's SRAM port-0 signals
  input  logic          cpu_csb0,
  input  logic          cpu_web0,
  input  logic [MW-1:0] cpu_wmask0,
  input  logic [AW-1:0] cpu_addr0,
  input  logic [WW-1:0] cpu_din0,
  // SRAM port 0
  output logic          sram_csb0,
  output logic          sram_web0,
  output logic [MW-1:0] sram_wmask0,
  output logic [AW-1:0] sram_addr0,
  output logic [WW-1:0] sram_din0,
  input  logic [WW-1:0] sram_dout0,
  // registered port-0 read data, to the CPU side
  output logic [WW-1:0] cpu_dout0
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
