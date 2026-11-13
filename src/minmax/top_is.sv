// Version IS: ibex reduces in software, loading every element from the SRAM
// across the separation. No engine: the compute is the CPU itself.
import minmax_pkg::*;

module top_is (
  input  logic          clk,
  input  logic          rst_n,
  input  logic          host_start,
  input  logic          host_op,
  input  logic          host_loop,
  input  logic [AW-1:0] host_base,
  input  logic [LW-1:0] host_len,
  output logic          host_busy,
  output logic          host_done,
  output logic [RW-1:0] host_result,
  input  logic          host_we,
  input  logic [AW-1:0] host_waddr,
  input  logic [WW-1:0] host_wdata,
  input  logic [MW-1:0] host_wmask
);

  logic          sram_csb0, sram_web0;
  logic [MW-1:0] sram_wmask0;
  logic [AW-1:0] sram_addr0;
  logic [WW-1:0] sram_din0;
  logic          sram_csb1;
  logic [AW-1:0] sram_addr1;
  logic [WW-1:0] sram_dout1;
  logic [WW-1:0] rd_data;     // read data as it arrives at the CPU side

  // MINMAX_RD_CAPTURE: capture register at the SRAM's read port (as top_a).
`ifdef MINMAX_RD_CAPTURE
  localparam logic [XW-1:0] RD_EXTRA = XW'(1);

  rd_capture u_cap (
    .clk       (clk),
    .rd_data_i (sram_dout1),
    .rd_data_o (rd_data)
  );
`else
  localparam logic [XW-1:0] RD_EXTRA = '0;

  assign rd_data = sram_dout1;
`endif

  cpu_ibex u_cpu (
    .clk         (clk),
    .rst_n       (rst_n),
    .host_start  (host_start),
    .host_op     (host_op),
    .host_loop   (host_loop),
    .host_base   (host_base),
    .host_len    (host_len),
    .host_busy   (host_busy),
    .host_done   (host_done),
    .host_result (host_result),
    .host_we     (host_we),
    .host_waddr  (host_waddr),
    .host_wdata  (host_wdata),
    .host_wmask  (host_wmask),
    .use_engine  (1'b0),
    .rd_extra    (RD_EXTRA),
    .eng_start   (),
    .eng_op      (),
    .eng_base    (),
    .eng_len     (),
    .eng_done    (1'b0),
    .eng_result  ('0),
    .sram_csb0   (sram_csb0),
    .sram_web0   (sram_web0),
    .sram_wmask0 (sram_wmask0),
    .sram_addr0  (sram_addr0),
    .sram_din0   (sram_din0),
    .sram_csb1   (sram_csb1),
    .sram_addr1  (sram_addr1),
    .sram_dout1  (rd_data)
  );

  // Both ports share the one clock. dout0 is unused (port 0 only writes).
  sky130_sram_1rw1r_64x256_8 u_sram (
    .clk0   (clk),
    .csb0   (sram_csb0),
    .web0   (sram_web0),
    .wmask0 (sram_wmask0),
    .addr0  (sram_addr0),
    .din0   (sram_din0),
    .dout0  (),
    .clk1   (clk),
    .csb1   (sram_csb1),
    .addr1  (sram_addr1),
    .dout1  (sram_dout1)
  );

endmodule
