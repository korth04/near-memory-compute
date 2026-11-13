# Stockham FFT RTL shared by every fsk config (top levels and hardened
# blocks). Include with FSK_SRC set. Unused modules are harmless: Yosys keeps
# only the hierarchy under DESIGN_NAME. fft_csa is shared with src/fft; the
# other arithmetic modules are generated copies (src/fft_sk/gen_arith.sh).
FSK_RTL = $(FSK_SRC)/fsk_pkg.sv \
          $(FSK_SRC)/fsk_cos_rom.sv \
          $(FSK_SRC)/fsk_twiddle.sv \
          $(FSK_SRC)/../fft/fft_csa.sv \
          $(FSK_SRC)/fsk_bfly_mul.sv \
          $(FSK_SRC)/fsk_mul2.sv \
          $(FSK_SRC)/fsk_core.sv \
          $(FSK_SRC)/fsk_engine.sv \
          $(FSK_SRC)/fsk_port0_mux.sv \
          $(FSK_SRC)/fsk_cpu_stub.sv
