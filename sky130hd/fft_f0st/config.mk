# FFT F0 with pipeline stations on its long crossings (distance scan): same
# blocks and floorplan as fft_f0, plus fft_wr_station half way along the engine
# write path and, with FFT_STATIONS=2, fft_rd_station at the SRAM's read port
# and fft_rq_station beside the write station (read data and read request
# registers)
# (fft_core is then built with FFT_RD_STATION). See src/fft/fft_top_f0st.sv.
#
#   scan.py (points of version f0st), or by hand through
#   sky130hd/scan/run_layout.sh
export PLATFORM        = sky130hd
export DESIGN_NAME     = fft_top_f0st
export DESIGN_NICKNAME = fft_f0st

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FFT_SRC  := $(abspath $(THIS_DIR)/../../src/fft)
include $(THIS_DIR)/../fft_common/fft_files.mk

export FFT_STATIONS ?= 1
export VERILOG_FILES = $(FFT_RTL) \
                       $(FFT_SRC)/fft_p0_station.sv \
                       $(FFT_SRC)/fft_cpu_side_f0.sv \
                       $(FFT_SRC)/fft_wr_station.sv \
                       $(FFT_SRC)/fft_rd_station.sv \
                       $(FFT_SRC)/fft_rq_station.sv \
                       $(FFT_SRC)/fft_top_f0st.sv
export BLOCKS = fft_cpu_side_f0 fft_p0_station fft_wr_station

ifeq ($(FFT_STATIONS),2)
  export BLOCKS += fft_rd_station fft_rq_station
  export VERILOG_DEFINES += -DFFT_RD_STATION
else ifneq ($(FFT_STATIONS),1)
  $(error FFT_STATIONS=$(FFT_STATIONS) not supported (1: write, 2: write + read))
endif

include $(THIS_DIR)/../fft_common/top.mk
export MACRO_PLACEMENT_TCL = $(THIS_DIR)/macros.tcl
