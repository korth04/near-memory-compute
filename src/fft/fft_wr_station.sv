// Write station for F0 over long distances (fft_top_f0st): one register stage
// on the engine's SRAM writes, hardened as a small block half way between the
// CPU-side block and the port-0 station.
//
// Address and data load every cycle. Gating them with the write enable would
// make eng_wr_en, at the end of its long wire, the load enable of ~72 flops
// (the mistake fft_port0_mux had with cpu_csb0); they come from registers that
// only change on a write, so they don't toggle when idle.
import fft_pkg::*;

module fft_wr_station (
  input  logic          clk,
  input  logic          rst_n,
  // from the CPU side
  input  logic          eng_wr_en,
  input  logic [AW-1:0] eng_wr_addr,
  input  logic [WW-1:0] eng_wr_data,
  // toward the SRAM (to the port-0 station)
  output logic          sram_wr_en,
  output logic [AW-1:0] sram_wr_addr,
  output logic [WW-1:0] sram_wr_data
);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      sram_wr_en   <= 1'b0;
      sram_wr_addr <= '0;
      sram_wr_data <= '0;
    end else begin
      sram_wr_en   <= eng_wr_en;
      sram_wr_addr <= eng_wr_addr;
      sram_wr_data <= eng_wr_data;
    end
  end

endmodule
