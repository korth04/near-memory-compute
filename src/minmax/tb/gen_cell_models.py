#!/usr/bin/env python3
"""Zero-delay Verilog models of sky130hd standard cells, from the Liberty file.

The platform ships no cell Verilog models, so gate-level simulation of the
ORFS netlists (6_final.v) needs these. Each model is built only from what the
Liberty states about the cell's logic:
  pin function      "(A1&A2) | (!B1)"   -> assign X = (A1&A2) | (~B1);
  ff group          clocked_on, next_state, clear, preset
  latch group       enable, data_in, clear, preset
No timing: outputs change in the same timestep as their inputs. That gives
the logical toggles of every net (what power analysis needs) but no glitches.

Usage: gen_cell_models.py <liberty> <out.v> <netlist.v> [<netlist.v> ...]
Models are written for the cells the netlists use; an unsupported cell
(e.g. one described only by a statetable) is an error, not a silent gap.
"""
import re
import sys


def groups(text, kind):
    """Yield (name, body) for each top-level `kind (name) { ... }` in text."""
    pat = re.compile(r'\b' + kind + r'\s*\(([^)]*)\)\s*\{')
    pos = 0
    while True:
        m = pat.search(text, pos)
        if not m:
            return
        depth, i = 1, m.end()
        while depth:
            c = text[i]
            if c == '{':
                depth += 1
            elif c == '}':
                depth -= 1
            i += 1
        yield m.group(1).strip().strip('"'), text[m.end():i - 1]
        pos = i


def attr(body, name):
    """Value of a simple attribute at the top level of a group body."""
    # strip nested groups so we only see this level's attributes
    flat = re.sub(r'\{[^{}]*\}', '', body)
    while re.search(r'\{[^{}]*\}', flat):
        flat = re.sub(r'\{[^{}]*\}', '', flat)
    m = re.search(r'\b' + name + r'\s*:\s*"?([^";]*)"?\s*;', flat)
    return m.group(1).strip() if m else None


def expr(f):
    """Liberty boolean expression -> Verilog expression."""
    if not re.fullmatch(r"[A-Za-z0-9_!&|^() ]+", f):
        raise ValueError(f"unsupported function syntax: {f!r}")
    return f.replace('!', '~')


def model(cell, body):
    pins_in, pins_out, lines = [], [], []
    for pname, pbody in groups(body, 'pin'):
        d = attr(pbody, 'direction')
        if d == 'input':
            pins_in.append(pname)
        elif d == 'output':
            f = attr(pbody, 'function')
            if f is None:
                raise ValueError(f"{cell}: output {pname} has no function")
            pins_out.append(pname)
            lines.append(f"  assign {pname} = {expr(f)};")
        else:
            raise ValueError(f"{cell}: pin {pname} direction {d}")
    for kind in ('ff', 'latch'):
        for names, sbody in groups(body, kind):
            q, qn = [n.strip().strip('"') for n in names.split('","')]
            clr, pre = attr(sbody, 'clear'), attr(sbody, 'preset')
            if clr and pre and (attr(sbody, 'clear_preset_var1'), attr(sbody, 'clear_preset_var2')) != ('H', 'L'):
                raise ValueError(f"{cell}: unsupported clear/preset priority")
            # GLS_FLOP_INIT (opt-in): state starts at 0, as in the two-state RTL
            # sim (Verilator). Needed where X from un-reset flops (ibex's
            # instr_rdata_id) reconverges in gate-level logic and 4-state sim
            # cannot resolve it, although valid bits mask it in RTL.
            lines.insert(0, f"  reg {q};\n  wire {qn} = ~{q};\n"
                            f"`ifdef GLS_FLOP_INIT\n  initial {q} = 1'b0;\n`endif")
            c = f"({expr(clr)})" if clr else "1'b0"
            p = f"({expr(pre)})" if pre else "1'b0"
            lines.insert(1, f"  wire clr_ = {c};\n  wire pre_ = {p};")
            if kind == 'ff':
                lines.insert(2, f"  wire ck_ = {expr(attr(sbody, 'clocked_on'))};\n"
                                f"  always @(posedge ck_ or posedge clr_ or posedge pre_)\n"
                                f"    if (clr_) {q} <= 1'b0; else if (pre_) {q} <= 1'b1;\n"
                                f"    else {q} <= {expr(attr(sbody, 'next_state'))};")
            else:
                lines.insert(2, f"  wire en_ = {expr(attr(sbody, 'enable'))};\n"
                                f"  always @*\n"
                                f"    if (clr_) {q} = 1'b0; else if (pre_) {q} = 1'b1;\n"
                                f"    else if (en_) {q} = {expr(attr(sbody, 'data_in'))};")
    if 'statetable' in body:
        raise ValueError(f"{cell}: statetable cells are not supported")
    ports = ", ".join(pins_out + pins_in)
    decl = [f"  output {p};" for p in pins_out] + [f"  input {p};" for p in pins_in]
    return f"module {cell} ({ports});\n" + "\n".join(decl + lines) + "\nendmodule\n"


def main():
    lib, out, *netlists = sys.argv[1:]
    used = set()
    for n in netlists:
        used |= set(re.findall(r'^\s*(sky130_fd_sc_hd__\w+)\s', open(n).read(), re.M))
    text = open(lib).read()
    cells = dict(groups(text, 'cell'))
    missing = used - set(cells)
    if missing:
        sys.exit(f"cells not in {lib}: {sorted(missing)}")
    with open(out, 'w') as fh:
        fh.write("// Generated by gen_cell_models.py from " + lib.split('/')[-1] + ". Zero-delay.\n"
                 "`timescale 1ns / 1ps\n")
        for c in sorted(used):
            fh.write(model(c, cells[c]))
    print(f"gen_cell_models: {len(used)} cell models -> {out}")


if __name__ == '__main__':
    main()
