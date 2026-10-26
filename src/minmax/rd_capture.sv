// Read-data capture register at the SRAM (version A only).
//
// The SRAM drives dout1 after the FALLING clock edge (Liberty: falling_edge,
// clk->dout ~0.4-0.5 ns), so a reader has only half a cycle to capture it.
// A reader far from the SRAM can't, so in version A this block sits at the
// SRAM's read port (where B's engine sits) and re-launches the word on the
// next rising edge, giving the long wire to the CPU side a full cycle. It
// adds one cycle of read latency (rd_extra = 1).
//
// Hardened as its own block. No reset: it only carries data, and the engine
// captures only on its own valid bit.
import minmax_pkg::*;

module rd_capture (
  input  logic          clk,
  input  logic [WW-1:0] rd_data_i,  // from SRAM dout1
  output logic [WW-1:0] rd_data_o   // toward the CPU side
);

  always_ff @(posedge clk) begin
    rd_data_o <= rd_data_i;
  end

endmodule
