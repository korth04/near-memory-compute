# FFT RTL shared by every FFT config (top levels and hardened blocks).
# Include with FFT_SRC set. Unused modules are harmless: Yosys keeps only
# the hierarchy under DESIGN_NAME.
FFT_RTL = $(FFT_SRC)/fft_pkg.sv \
          $(FFT_SRC)/fft_cos_rom.sv \
          $(FFT_SRC)/fft_twiddle.sv \
          $(FFT_SRC)/fft_csa.sv \
          $(FFT_SRC)/fft_bfly_mul.sv \
          $(FFT_SRC)/fft_core.sv \
          $(FFT_SRC)/fft_engine.sv \
          $(FFT_SRC)/fft_port0_mux.sv \
          $(FFT_SRC)/fft_cpu_stub.sv
