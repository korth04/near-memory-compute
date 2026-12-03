# FFT F3 with a command station (distance scan, 6 mm and beyond): fft_f3's
# blocks and floorplan plus fft_cmd_station half way between the CPU side and
# the engine block (one register on start/src/dst, one on done; 2 cycles per
# FFT). See src/fft/fft_top_f3st.sv.
#
#   scan.py (points of version f3st), or by hand through
#   sky130hd/scan/run_layout.sh
export PLATFORM        = sky130hd
export DESIGN_NAME     = fft_top_f3st
export DESIGN_NICKNAME = fft_f3st

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FFT_SRC  := $(abspath $(THIS_DIR)/../../src/fft)
include $(THIS_DIR)/../fft_common/fft_files.mk

export VERILOG_FILES = $(FFT_RTL) \
                       $(FFT_SRC)/fft_near_f3.sv \
                       $(FFT_SRC)/fft_cmd_station.sv \
                       $(FFT_SRC)/fft_top_f3st.sv
export BLOCKS = fft_near_f3 fft_cpu_stub fft_cmd_station

include $(THIS_DIR)/../fft_common/top.mk
export MACRO_PLACEMENT_TCL = $(THIS_DIR)/macros.tcl
