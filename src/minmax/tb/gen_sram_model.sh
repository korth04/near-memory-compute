#!/usr/bin/env bash
# Make a simulation copy of the OpenRAM behavioral model.
#
# The stock model does `dout = 'x` (blocking) at the rising clock edge, the
# same timestep in which the engine's capture flop samples dout. Whether the
# flop sees old data or X then depends on simulator event order. The Liberty
# model says dout changes only after the falling edge (timing_type
# falling_edge), so the X is a model artifact; this copy removes it. It also
# silences the per-access $display unless +sram_verbose is given, and sets a
# 1ns timescale (the model has none, so its #3 read delay would otherwise use
# the simulator default, which is 1 s in Icarus). The model's read delay
# ("FIXME: This delay is arbitrary", 3 time units) is set to 0.4 ns, the
# Liberty clk->dout delay, so read data arrives where static timing expects it.
#
# Usage: gen_sram_model.sh <platform model .v> <output .v>
set -euo pipefail
in=$1
out=$2
{
echo '`timescale 1ns / 1ps'
sed -E \
  -e '/^\s*dout[01] = [0-9]+'"'"'bx;/d' \
  -e 's/^(\s*parameter DELAY = )3 ;/\10.4 ;/' \
  -e 's/\$display\(/if ($test$plusargs("sram_verbose")) $display(/' \
  "$in"
} > "$out"
if ! grep -q "parameter DELAY = 0.4 ;" "$out"; then
  echo "gen_sram_model.sh: read delay not patched in $out" >&2
  exit 1
fi
if grep -q "'bx" "$out"; then
  echo "gen_sram_model.sh: X assignment still present in $out" >&2
  exit 1
fi
