// Command station for F3 over long distances (fft_top_f3st): one register
// stage on the engine command (start, src, dst; CPU side -> engine) and one on
// done (engine -> CPU side), hardened as a small block half way between the
// CPU stand-in and the near-memory engine. At 6 mm the direct crossing failed
// setup (command -0.57 ns, done -0.49 ns); at 4 mm it met with +0.86 ns or
// more, so two 3 mm halves fit. Start and done each take one cycle more:
// 2 cycles per FFT in loop mode.
//
// Port names follow minmax_common/block_pins.tcl (role near): eng_* face the
// CPU side (top edge), sram_* face the SRAM side (bottom edge), where the
// engine block sits. src/dst load every cycle with start, so the three stay
// aligned; they only change when the CPU side issues a command.
import fft_pkg::*;

module fft_cmd_station (
  input  logic          clk,
  input  logic          rst_n,
  // CPU side
  input  logic          eng_start,
  input  logic [AW-1:0] eng_src,
  input  logic [AW-1:0] eng_dst,
  output logic          eng_done,
  // engine side (toward the SRAM)
  output logic          sram_start,
  output logic [AW-1:0] sram_src,
  output logic [AW-1:0] sram_dst,
  input  logic          sram_done
);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      sram_start <= 1'b0;
      eng_done   <= 1'b0;
    end else begin
      sram_start <= eng_start;
      eng_done   <= sram_done;
    end
  end

  always_ff @(posedge clk) begin
    sram_src <= eng_src;
    sram_dst <= eng_dst;
  end

endmodule
