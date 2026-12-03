// Read data station for F0 over long distances (fft_top_f0st,
// FFT_STATIONS=2): a register at the SRAM's read port, the FFT counterpart of
// minmax's rd_capture. The SRAM drives dout1 after the falling edge, so a far
// reader has half a cycle for the whole distance; this register takes the
// word right there and gives the long wire a full cycle. With the read
// request station (fft_rq_station) the read latency grows by two cycles;
// fft_core (built with FFT_RD_STATION) captures two cycles later. No reset:
// data only, and the core captures only on its own valid bit.
import fft_pkg::*;

module fft_rd_station (
  input  logic          clk,
  input  logic [WW-1:0] sram_rd_data,   // from SRAM dout1
  output logic [WW-1:0] cpu_rd_data     // toward the CPU side
);

  always_ff @(posedge clk) begin
    cpu_rd_data <= sram_rd_data;
  end

endmodule
