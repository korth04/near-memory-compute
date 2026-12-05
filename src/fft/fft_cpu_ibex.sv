// CPU side of the in-place FFT with a real core (copy of src/fft_sk/fsk_cpu_ibex.sv
// at the 64-bit word width): ibex (RV32IMC, ORFS's default
// configuration) running src/fft_sk/fw/fft.s from fft_rom. Counterpart of fft_cpu_stub,
// same ports, so the same top levels and testbench are used.
//
// The CPU only controls the FFT: take a command, start the engine, sleep,
// report done. The host's SRAM port-0 path (load the input, read the results
// back when the engine is idle) is the stub's, unchanged, so ibex needs no
// SRAM access of its own.
//
// Sleeping: the engine's done flag drives ibex's fast interrupt 0. The
// firmware enables it in mie (mstatus.MIE stays 0, so waking just continues
// after the wfi) and executes wfi while the engine runs; ibex stops its own
// clock (its built-in clock gate) until the interrupt (see src/minmax/cpu_ibex.sv).
//
// Memory map (data bus; the instruction bus only fetches from the ROM):
//   0x0000_0000  ROM, 128 words (fetch only); reset entry at 0x80
//   0x2000_0000  CMD      (R)  [31] command pending, [15:8] dst, [7:0] src
//   0x2000_0008  DONE     (W)  completes the command (host_done pulse);
//                              in loop mode the command stays pending
//   0x2000_0010  ENG_CMD  (W)  [15:8] dst, [7:0] src; starts the engine
//   0x2000_0014  ENG_STAT (R)  [31] engine done since the last ENG_CMD
// Everything crossing the block boundary is registered here, as in the stub.
import fft_pkg::*;

module fft_cpu_ibex (
  input  logic          clk,
  input  logic          rst_n,
  // host interface (top-level pins)
  input  logic          host_start,
  input  logic          host_loop,
  input  logic [AW-1:0] host_src,
  input  logic [AW-1:0] host_dst,
  output logic          host_busy,
  output logic          host_done,
  input  logic          host_we,
  input  logic          host_re,
  input  logic [AW-1:0] host_addr,
  input  logic [WW-1:0] host_wdata,
  input  logic [MW-1:0] host_wmask,
  output logic          host_rvalid,
  output logic [WW-1:0] host_rdata,
  // engine command interface
  output logic          eng_start,
  output logic [AW-1:0] eng_src,
  output logic [AW-1:0] eng_dst,
  input  logic          eng_done,
  // SRAM port 0 (through fft_port0_mux)
  output logic          sram_csb0,
  output logic          sram_web0,
  output logic [MW-1:0] sram_wmask0,
  output logic [AW-1:0] sram_addr0,
  output logic [WW-1:0] sram_din0,
  input  logic [WW-1:0] sram_dout0
);

  // ---- ibex ----------------------------------------------------------------
  logic        eng_flag_q;   // engine done since the last ENG_CMD (fast interrupt 0)
  logic        instr_req, instr_gnt, instr_rvalid;
  logic [31:0] instr_rdata;
  logic        data_req, data_gnt, data_rvalid, data_we;
  logic [31:0] data_rdata;
  /* verilator lint_off UNUSEDSIGNAL */
  logic [31:0] data_wdata;   // only [15:0] (src, dst) is used
  logic [31:0] instr_addr;
  logic [3:0]  data_be;
  logic [31:0] data_addr;
  /* verilator lint_on UNUSEDSIGNAL */

  ibex_core u_core (
    .clk_i          (clk),
    .rst_ni         (rst_n),
    .test_en_i      (1'b0),
    .hart_id_i      (32'h0),
    .boot_addr_i    (32'h0),
    .instr_req_o    (instr_req),
    .instr_gnt_i    (instr_gnt),
    .instr_rvalid_i (instr_rvalid),
    .instr_addr_o   (instr_addr),
    .instr_rdata_i  (instr_rdata),
    .instr_err_i    (1'b0),
    .data_req_o     (data_req),
    .data_gnt_i     (data_gnt),
    .data_rvalid_i  (data_rvalid),
    .data_we_o      (data_we),
    .data_be_o      (data_be),
    .data_addr_o    (data_addr),
    .data_wdata_o   (data_wdata),
    .data_rdata_i   (data_rdata),
    .data_err_i     (1'b0),
    .irq_software_i (1'b0),
    .irq_timer_i    (1'b0),
    .irq_external_i (1'b0),
    .irq_fast_i     ({14'h0, eng_flag_q}),  // engine done: wakes wfi
    .irq_nm_i       (1'b0),
    .debug_req_i    (1'b0),
    .fetch_enable_i (1'b1),
    .alert_minor_o  (),
    .alert_major_o  (),
    .core_sleep_o   ()
  );

  // ---- instruction bus: ROM, fixed one-cycle latency, pipelined ------------
  logic       irvalid_q;
  logic [6:0] iaddr_q;

  assign instr_gnt = instr_req;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      irvalid_q <= 1'b0;
      iaddr_q   <= '0;
    end else begin
      irvalid_q <= instr_req;
      if (instr_req) begin
        iaddr_q <= instr_addr[8:2];
      end
    end
  end

  fft_rom u_rom (
    .addr (iaddr_q),
    .data (instr_rdata)
  );

  assign instr_rvalid = irvalid_q;

  // ---- data bus: MMIO only, one transaction at a time -----------------------
  logic        pend_q, mmio_rsp_q;
  logic [31:0] mmio_rdata_q;
  logic [2:0]  mmio_reg;
  logic        grant_mmio, fw_done, eng_cmd_wr;

  assign data_gnt   = data_req && !pend_q;
  assign grant_mmio = data_gnt;
  assign mmio_reg   = data_addr[4:2];
  assign fw_done    = grant_mmio && data_we && (mmio_reg == 3'd2);
  assign eng_cmd_wr = grant_mmio && data_we && (mmio_reg == 3'd4);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      pend_q <= 1'b0;
    end else if (data_gnt) begin
      pend_q <= 1'b1;
    end else if (data_rvalid) begin
      pend_q <= 1'b0;
    end
  end

  // ---- host mailbox ----------------------------------------------------------
  logic          start_q, loop_q;
  logic [AW-1:0] hsrc_q, hdst_q;
  logic          cmd_v_q;
  logic [AW-1:0] cmd_src_q, cmd_dst_q;
  logic          host_done_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      start_q     <= 1'b0;
      loop_q      <= 1'b0;
      hsrc_q      <= '0;
      hdst_q      <= '0;
      cmd_v_q     <= 1'b0;
      cmd_src_q   <= '0;
      cmd_dst_q   <= '0;
      host_done_q <= 1'b0;
    end else begin
      start_q     <= host_start;
      loop_q      <= host_loop;
      hsrc_q      <= host_src;
      hdst_q      <= host_dst;
      host_done_q <= fw_done;

      // A host start is taken only when no command is pending. In loop mode
      // a completed command stays pending, so the firmware runs it again.
      if (start_q && !cmd_v_q) begin
        cmd_v_q   <= 1'b1;
        cmd_src_q <= hsrc_q;
        cmd_dst_q <= hdst_q;
      end else if (fw_done && !loop_q) begin
        cmd_v_q <= 1'b0;
      end
    end
  end

  // ---- engine interface ------------------------------------------------------
  logic          eng_start_q, eng_done_q;
  logic [AW-1:0] eng_src_q, eng_dst_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      eng_start_q <= 1'b0;
      eng_done_q  <= 1'b0;
      eng_src_q   <= '0;
      eng_dst_q   <= '0;
      eng_flag_q  <= 1'b0;
    end else begin
      eng_start_q <= eng_cmd_wr;
      eng_done_q  <= eng_done;
      if (eng_cmd_wr) begin
        eng_src_q <= data_wdata[0 +: AW];
        eng_dst_q <= data_wdata[8 +: AW];
        eng_flag_q <= 1'b0;
      end else if (eng_done_q) begin
        eng_flag_q <= 1'b1;
      end
    end
  end

  // ---- MMIO reads and responses ---------------------------------------------
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      mmio_rsp_q   <= 1'b0;
      mmio_rdata_q <= '0;
    end else begin
      mmio_rsp_q <= grant_mmio;
      if (grant_mmio && !data_we) begin
        unique case (mmio_reg)
          3'd0:    mmio_rdata_q <= {cmd_v_q, 15'd0, cmd_dst_q, cmd_src_q};
          3'd5:    mmio_rdata_q <= {eng_flag_q, 31'd0};
          default: mmio_rdata_q <= '0;
        endcase
      end
    end
  end

  assign data_rvalid = mmio_rsp_q;
  assign data_rdata  = mmio_rdata_q;

  // ---- SRAM port 0 host path: as fft_cpu_stub ----------------------------------
  logic          we_q, re_q, rv1_q, rv2_q, rv3_q, rvalid_q;
  logic [AW-1:0] addr_q;
  logic [WW-1:0] wdata_q, rdata_q;
  logic [MW-1:0] wmask_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      we_q     <= 1'b0;
      re_q     <= 1'b0;
      addr_q   <= '0;
      wdata_q  <= '0;
      wmask_q  <= '0;
      rv1_q    <= 1'b0;
      rv2_q    <= 1'b0;
      rv3_q    <= 1'b0;
      rvalid_q <= 1'b0;
      rdata_q  <= '0;
    end else begin
      we_q     <= host_we;
      re_q     <= host_re && !host_we;
      rv1_q    <= re_q;
      rv2_q    <= rv1_q;
      rv3_q    <= rv2_q;
      rvalid_q <= rv3_q;
      if (host_we || host_re) begin
        addr_q <= host_addr;
      end
      if (host_we) begin
        wdata_q <= host_wdata;
        wmask_q <= host_wmask;
      end
      if (rv3_q) begin
        rdata_q <= sram_dout0;
      end
    end
  end

  assign eng_start = eng_start_q;
  assign eng_src   = eng_src_q;
  assign eng_dst   = eng_dst_q;

  assign host_busy   = cmd_v_q;
  assign host_done   = host_done_q;
  assign host_rvalid = rvalid_q;
  assign host_rdata  = rdata_q;

  assign sram_csb0   = !(we_q || re_q);
  assign sram_web0   = !we_q;
  assign sram_wmask0 = wmask_q;
  assign sram_addr0  = addr_q;
  assign sram_din0   = wdata_q;

endmodule
