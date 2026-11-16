// CPU side with a real core: ibex (RV32IMC, ORFS's default configuration)
// running the firmware in mi_rom (fw/minmax.s).
//
// Same host interface as cpu_stub, so the same testbench drives it. The
// firmware serves host commands from a mailbox, either in software (ibex
// loads every element from the SRAM read port) or by starting the reduction
// engine, selected by the static strap use_engine (tied at the top level):
//   top_is: software, use_engine = 0, SRAM read port connected
//   top_ia: engine in the same CPU-side block (cpu_side_ia), use_engine = 1
//   top_ib: engine next to the SRAM (its own block), use_engine = 1
// One firmware and one block for every variant, so S and B harden the same
// cpu_ibex.
//
// Memory map (data bus; the instruction bus only fetches from the ROM):
//   0x0000_0000  ROM, 128 words (fetch only). Vector table at 0x00, reset
//                entry at 0x80 (ibex boots at boot_addr + 0x80).
//   0x1000_0000  SRAM read window, byte address = 8 * word + 4 * lane, so
//                one 32-bit element per load. addr[10:3] picks the word;
//                higher bits alias, so a pointer that runs past the last
//                word wraps to word 0 (like the engine). Loads only.
//   0x2000_0000  CMD      (R)  [31] command pending, [30] use_engine,
//                              [24] op, [23:16] base word, [8:0] length
//   0x2000_0004  RES_LO   (W)  result[31:0]
//   0x2000_0008  RES_HI   (W)  result[RW-1:32]; completes the command
//   0x2000_0010  ENG_CMD  (W)  [24] op, [23:16] base, [8:0] length; starts
//                              the engine (same layout as CMD)
//   0x2000_0014  ENG_STAT (R)  [31] engine done since the last ENG_CMD,
//                              [8:0] engine result[RW-1:32]
//   0x2000_0018  ENG_RES  (R)  engine result[31:0]
//
// While the engine runs the firmware executes wfi: ibex stops its own clock
// (its built-in clock gate) until the engine's done flag, wired to fast
// interrupt 0, wakes it. Interrupts are enabled in mie but not globally
// (mstatus.MIE = 0), so waking just continues after the wfi.
//
// Everything that crosses the block boundary is registered here, as in
// cpu_stub: SRAM request and returning data, engine command and response,
// host pins.
//
// SRAM loads: the request is granted at once and registered at edge k; the
// SRAM latches it at k+1; the selected lane is captured at k+2+rd_extra
// (rd_extra: read stations at the top level, as for the engine); ibex sees
// rvalid in the cycle after that. One load is outstanding at a time (ibex's
// LSU never issues more). Each load reads the SRAM once, so the two lanes
// of a word cost two SRAM reads.
import minmax_pkg::*;

module cpu_ibex (
  input  logic          clk,
  input  logic          rst_n,
  // host interface (top-level pins), as cpu_stub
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
  // static straps (tied at the top level)
  input  logic          use_engine,
  input  logic [XW-1:0] rd_extra,
  // engine command interface (unused in top_is)
  output logic          eng_start,
  output logic          eng_op,
  output logic [AW-1:0] eng_base,
  output logic [LW-1:0] eng_len,
  input  logic          eng_done,
  input  logic [RW-1:0] eng_result,
  // SRAM port 0 (host writes only)
  output logic          sram_csb0,
  output logic          sram_web0,
  output logic [MW-1:0] sram_wmask0,
  output logic [AW-1:0] sram_addr0,
  output logic [WW-1:0] sram_din0,
  // SRAM port 1 (software loads; unused in top_ia / top_ib)
  output logic          sram_csb1,
  output logic [AW-1:0] sram_addr1,
  input  logic [WW-1:0] sram_dout1
);

  localparam int unsigned RHW = RW - DW;  // result bits above 32

  // ---- ibex ----------------------------------------------------------------
  // Partial address decode and no byte enables (all accesses are words), so
  // some address bits and data_be are unused on purpose.
  logic        eng_flag_q;   // engine done since the last ENG_CMD (fast interrupt 0)
  logic        instr_req, instr_gnt, instr_rvalid;
  logic [31:0] instr_rdata;
  logic        data_req, data_gnt, data_rvalid, data_we;
  logic [31:0] data_wdata, data_rdata;
  /* verilator lint_off UNUSEDSIGNAL */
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

  mi_rom u_rom (
    .addr (iaddr_q),
    .data (instr_rdata)
  );

  assign instr_rvalid = irvalid_q;

  // ---- data bus --------------------------------------------------------------
  logic        pend_q;       // a granted transaction awaits its response
  logic        mmio_rsp_q;   // MMIO response due this cycle
  logic [31:0] mmio_rdata_q;
  logic        sel_sram, sel_mmio;
  logic        grant_sram_rd, grant_mmio;

  // SRAM load path
  logic          csb1_q;
  logic [AW-1:0] addr1_q;
  logic          lane_q;
  logic [MAX_EXTRA:0] vsh_q;
  logic          cap_v;
  logic          srsp_q;      // SRAM load response due this cycle
  logic [DW-1:0] srdata_q;

  assign sel_sram = (data_addr[31:28] == 4'h1);
  assign sel_mmio = (data_addr[31:28] == 4'h2);

  assign data_gnt      = data_req && !pend_q;
  assign grant_sram_rd = data_gnt && sel_sram && !data_we;
  assign grant_mmio    = data_gnt && !(sel_sram && !data_we);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      pend_q <= 1'b0;
    end else if (data_gnt) begin
      pend_q <= 1'b1;
    end else if (data_rvalid) begin
      pend_q <= 1'b0;
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      csb1_q  <= 1'b1;
      addr1_q <= '0;
      lane_q  <= 1'b0;
    end else begin
      csb1_q <= !grant_sram_rd;
      if (grant_sram_rd) begin
        addr1_q <= data_addr[3 +: AW];
        lane_q  <= data_addr[2];
      end
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      vsh_q    <= '0;
      srsp_q   <= 1'b0;
      srdata_q <= '0;
    end else begin
      vsh_q  <= {vsh_q[MAX_EXTRA-1:0], !csb1_q};
      srsp_q <= cap_v;
      if (cap_v) begin
        srdata_q <= lane_q ? sram_dout1[DW +: DW] : sram_dout1[0 +: DW];
      end
    end
  end

  assign cap_v = vsh_q[rd_extra];

  // ---- host mailbox ----------------------------------------------------------
  logic          start_q, loop_q, hop_q;
  logic [AW-1:0] hbase_q;
  logic [LW-1:0] hlen_q;
  logic          cmd_v_q, cmd_op_q;
  logic [AW-1:0] cmd_base_q;
  logic [LW-1:0] cmd_len_q;
  logic [DW-1:0] res_lo_q;
  logic [RW-1:0] result_q;
  logic          host_done_q;
  logic          fw_done;

  // ---- engine interface ------------------------------------------------------
  logic          eng_start_q, eng_op_q;
  logic [AW-1:0] eng_base_q;
  logic [LW-1:0] eng_len_q;
  logic          eng_done_q;
  logic [RW-1:0] eng_result_q;
  logic [RW-1:0] eng_res_q;
  logic          eng_cmd_wr;

  logic [2:0]    mmio_reg;
  assign mmio_reg = data_addr[4:2];

  assign fw_done    = grant_mmio && sel_mmio && data_we && (mmio_reg == 3'd2);
  assign eng_cmd_wr = grant_mmio && sel_mmio && data_we && (mmio_reg == 3'd4);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      start_q     <= 1'b0;
      loop_q      <= 1'b0;
      hop_q       <= OP_MAX;
      hbase_q     <= '0;
      hlen_q      <= '0;
      cmd_v_q     <= 1'b0;
      cmd_op_q    <= OP_MAX;
      cmd_base_q  <= '0;
      cmd_len_q   <= '0;
      res_lo_q    <= '0;
      result_q    <= '0;
      host_done_q <= 1'b0;
    end else begin
      start_q     <= host_start;
      loop_q      <= host_loop;
      hop_q       <= host_op;
      hbase_q     <= host_base;
      hlen_q      <= host_len;
      host_done_q <= fw_done;

      // A host start is taken only when no command is pending. In loop mode
      // a completed command stays pending, so the firmware runs it again.
      if (start_q && !cmd_v_q) begin
        cmd_v_q    <= 1'b1;
        cmd_op_q   <= hop_q;
        cmd_base_q <= hbase_q;
        cmd_len_q  <= hlen_q;
      end else if (fw_done && !loop_q) begin
        cmd_v_q <= 1'b0;
      end

      if (grant_mmio && sel_mmio && data_we && (mmio_reg == 3'd1)) begin
        res_lo_q <= data_wdata;
      end
      if (fw_done) begin
        result_q <= {data_wdata[RHW-1:0], res_lo_q};
      end
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      eng_start_q  <= 1'b0;
      eng_op_q     <= OP_MAX;
      eng_base_q   <= '0;
      eng_len_q    <= '0;
      eng_done_q   <= 1'b0;
      eng_result_q <= '0;
      eng_flag_q   <= 1'b0;
      eng_res_q    <= '0;
    end else begin
      eng_start_q <= eng_cmd_wr;
      eng_done_q  <= eng_done;
      if (eng_cmd_wr) begin
        eng_op_q   <= data_wdata[24];
        eng_base_q <= data_wdata[16 +: AW];
        eng_len_q  <= data_wdata[0 +: LW];
      end
      // The result input register loads only on done, so a long result
      // wire toggles once per scan (as in cpu_stub).
      if (eng_done) begin
        eng_result_q <= eng_result;
      end
      if (eng_cmd_wr) begin
        eng_flag_q <= 1'b0;
      end else if (eng_done_q) begin
        eng_flag_q <= 1'b1;
        eng_res_q  <= eng_result_q;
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
        mmio_rdata_q <= '0;
        if (sel_mmio) begin
          unique case (mmio_reg)
            3'd0: mmio_rdata_q <= {cmd_v_q, use_engine, 5'd0, cmd_op_q, cmd_base_q,
                                   7'd0, cmd_len_q};
            3'd5: mmio_rdata_q <= {eng_flag_q, 22'd0, eng_res_q[DW +: RHW]};
            3'd6: mmio_rdata_q <= eng_res_q[0 +: DW];
            default: mmio_rdata_q <= '0;
          endcase
        end
      end
    end
  end

  assign data_rvalid = mmio_rsp_q || srsp_q;
  assign data_rdata  = srsp_q ? srdata_q : mmio_rdata_q;

  // ---- host write path (SRAM port 0), as cpu_stub ----------------------------
  logic          we_q;
  logic [AW-1:0] waddr_q;
  logic [WW-1:0] wdata_q;
  logic [MW-1:0] wmask_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      we_q    <= 1'b0;
      waddr_q <= '0;
      wdata_q <= '0;
      wmask_q <= '0;
    end else begin
      we_q <= host_we;
      if (host_we) begin
        waddr_q <= host_waddr;
        wdata_q <= host_wdata;
        wmask_q <= host_wmask;
      end
    end
  end

  // ---- outputs -----------------------------------------------------------
  assign host_busy   = cmd_v_q;
  assign host_done   = host_done_q;
  assign host_result = result_q;

  assign eng_start = eng_start_q;
  assign eng_op    = eng_op_q;
  assign eng_base  = eng_base_q;
  assign eng_len   = eng_len_q;

  assign sram_csb0   = !we_q;
  assign sram_web0   = !we_q;
  assign sram_wmask0 = wmask_q;
  assign sram_addr0  = waddr_q;
  assign sram_din0   = wdata_q;

  assign sram_csb1  = csb1_q;
  assign sram_addr1 = addr1_q;

endmodule
