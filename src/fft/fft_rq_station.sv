// Read request station for F0 over long distances (fft_top_f0st,
// FFT_STATIONS=2): one register on the read request (csb1, addr1), half way
// between the CPU side and the SRAM, beside the write station. 4 mm in one
// 4 ns cycle failed both with no register (-0.33 ns) and with the register at
// the SRAM end (-0.22 ns, CPU side to the register): the CPU-side block's
// clock-to-pin delay (~1.7 ns) plus 4 mm doesn't fit, half of it does (as for
// the engine writes). One cycle more read latency (fft_core: FFT_RD_STATION).
import fft_pkg::*;

module fft_rq_station (
  input  logic          clk,
  input  logic          rst_n,
  input  logic          cpu_rd_csb,     // from the CPU side
  input  logic [AW-1:0] cpu_rd_addr,
  output logic          sram_csb1,      // toward the SRAM
  output logic [AW-1:0] sram_addr1
);

  // csb resets inactive; the address only matters with csb active.
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      sram_csb1 <= 1'b1;
    end else begin
      sram_csb1 <= cpu_rd_csb;
    end
  end

  always_ff @(posedge clk) begin
    sram_addr1 <= cpu_rd_addr;
  end

endmodule
