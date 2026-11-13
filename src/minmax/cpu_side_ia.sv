// Version IA CPU side: ibex (cpu_ibex) and the reduction engine in one block,
// the ibex counterpart of cpu_side_a. The firmware starts the engine
// (use_engine = 1); the engine's read port is the block's SRAM port 1, so
// its 64-bit read data and its address travel the full distance.
import minmax_pkg::*;

module cpu_side_ia (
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
  input  logic [MW-1:0] host_wmask,
  // SRAM port 0 (write)
  output logic          sram_csb0,
  output logic          sram_web0,
  output logic [MW-1:0] sram_wmask0,
  output logic [AW-1:0] sram_addr0,
  output logic [WW-1:0] sram_din0,
  // static: extra read-latency cycles added by pipeline stations (top level)
  input  logic [XW-1:0] rd_extra,
  // SRAM port 1 (read, by the engine)
  output logic          sram_csb1,
  output logic [AW-1:0] sram_addr1,
  input  logic [WW-1:0] sram_dout1
);

  logic          eng_start;
  logic          eng_op;
  logic [AW-1:0] eng_base;
  logic [LW-1:0] eng_len;
  logic          eng_done;
  logic [RW-1:0] eng_result;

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
    .rd_extra  (rd_extra),
    .sram_csb  (sram_csb1),
    .sram_addr (sram_addr1),
    .sram_dout (sram_dout1)
  );

endmodule
