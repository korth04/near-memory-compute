# Near-memory compute study: min/max next to a sky130 SRAM

Does moving memory-heavy logic (max and sum over an array) physically next to the
SRAM reduce its energy and access time? Built with OpenROAD-flow-scripts (ORFS)
on sky130hd with an OpenRAM SRAM macro.

- `src/minmax/`: SystemVerilog RTL and testbench (`tb/`)
- `sky130hd/minmax_a/`: version A, compute on the CPU side, data crosses the chip
- `sky130hd/minmax_b/`: version B, compute hardened as its own block next to the SRAM
- `sky130hd/minmax_common/`: shared SDC, power grid, and power-analysis scripts
- `src/fft/`: radix-2 FFT (N = 256) RTL and testbench, the next near-memory candidate
- `sky130hd/fft_engine_check/`: ORFS timing check of the FFT engine alone
- `sky130hd/fft_f0/`, `sky130hd/fft_f2/`, `sky130hd/fft_f3/`, `sky130hd/fft_common/`: FFT near-memory
  layouts (F0 all logic on the CPU side = A, F2 add/subtract half near memory, F3 whole engine near
  memory = B) and their run script
- `sky130hd/minmax_common/block_pins.tcl`: block pin sides (pins face the SRAM / CPU side)
- `AGENTS.md`: full technical notes, decisions and open items
- `TODO.md`: what is left to do

## Setup
This repo must sit at `flow/nmc-study` inside an ORFS clone (upstream commit
`ef421749a`), because the ORFS Docker shell mounts only `flow/` (as `/work`).

    cd OpenROAD-flow-scripts/flow
    git clone <this repo> nmc-study
    echo nmc-study/ >> ../.git/info/exclude
    cd nmc-study/src/minmax/tb && make lint && make sim TOP=top_a   # native Verilator
    cd ../../../.. && util/docker_shell make DESIGN_CONFIG=/work/nmc-study/sky130hd/minmax_a/config.mk
