// Version IB: ibex on the CPU side starts the reduction engine, which is its
// own block next to the SRAM (top_b with a real CPU in place of cpu_stub).
// Only the command/result handshake travels the CPU-to-memory distance.
import minmax_pkg::*;

module top_ib (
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

  localparam logic [XW-1:0] RD_EXTRA = '0;

  logic          eng_start;
  logic          eng_op;
  logic [AW-1:0] eng_base;
  logic [LW-1:0] eng_len;
  logic          eng_done;
  logic [RW-1:0] eng_result;

  // Same hardened cpu_ibex as top_is; its SRAM read port is left open.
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
    .use_engine  (1'b1),
    .rd_extra    ('0),
    .eng_start   (eng_start),
    .eng_op      (eng_op),
    .eng_base    (eng_base),
    .eng_len     (eng_len),
    .eng_done    (eng_done),
    .eng_result  (eng_result),
    .sram_csb0   (sram_csb0),
    .sram_web0   (sram_web0),
    .sram_wmask0 (sram_wmask0),
    .sram_addr0  (sram_addr0),
    .sram_din0   (sram_din0),
    .sram_csb1   (),
    .sram_addr1  (),
    .sram_dout1  ('0)
  );

  reduce_engine u_eng (
    .clk       (clk),
    .rst_n     (rst_n),
    .start     (eng_start),
    .op        (eng_op),
    .base_addr (eng_base),
    .len_words (eng_len),
    .busy      (),
    .done      (eng_done),
    .result    (eng_result),
    .rd_extra  (RD_EXTRA),
    .sram_csb  (sram_csb1),
    .sram_addr (sram_addr1),
    .sram_dout (sram_dout1)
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
