// F2 near-memory block (Stockham FFT): fsk_core (sequencer, addresses,
// gather/scatter, add/subtract half of both butterflies) and the port-0 mux,
// next to the SRAM. The two multipliers (fsk_mul2) stay on the CPU side, so
// per clock 2 x (34 + 7) bits go out (d and twiddle exponent per lane) and
// 2 x 32 come back (y), instead of a 128-bit word read plus one written.
//
// The port-0 mux registers everything it sends to the SRAM and the read data
// it returns to the CPU side (see fsk_port0_mux.sv), as in every variant.
import fsk_pkg::*;

module fsk_near_f2 (
  input  logic           clk,
  input  logic           rst_n,
  // command interface (from the CPU side)
  input  logic           start,
  input  logic [AW-1:0]  src_base,
  input  logic [AW-1:0]  dst_base,
  output logic           done,
  // CPU side's SRAM port-0 signals
  input  logic           cpu_csb0,
  input  logic           cpu_web0,
  input  logic [MW-1:0]  cpu_wmask0,
  input  logic [AW-1:0]  cpu_addr0,
  input  logic [WW-1:0]  cpu_din0,
  // SRAM port 0 (RW)
  output logic           sram_csb0,
  output logic           sram_web0,
  output logic [MW-1:0]  sram_wmask0,
  output logic [AW-1:0]  sram_addr0,
  output logic [WW-1:0]  sram_din0,
  input  logic [WW-1:0]  sram_dout0,
  // registered port-0 read data, to the CPU side
  output logic [WW-1:0]  cpu_dout0,
  // SRAM port 1 (R)
  output logic           sram_csb1,
  output logic [AW-1:0]  sram_addr1,
  input  logic [WW-1:0]  sram_dout1,
  // to / from the multiplier on the CPU side
  output logic           mul_v,
  output logic [NBF*DCW-1:0] mul_d,
  output logic [NBF*EW-1:0]  mul_e,
  input  logic           mul_yv,
  input  logic [NBF*CW-1:0]  mul_y
);

  logic          eng_wr_en;
  logic [AW-1:0] eng_wr_addr;
  logic [WW-1:0] eng_wr_data;

  fsk_core u_core (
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
    .sram_wr_data (eng_wr_data),
    .mul_v        (mul_v),
    .mul_d        (mul_d),
    .mul_e        (mul_e),
    .mul_yv       (mul_yv),
    .mul_y        (mul_y)
  );

  fsk_port0_mux u_p0mux (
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
