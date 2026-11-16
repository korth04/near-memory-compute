#!/usr/bin/env python3
"""Minimal RV32I assembler for the cpu_ibex firmware, writes the ROM module.

There is no RISC-V toolchain on the host or in the ORFS image, and the
firmware is ~45 instructions, so this covers exactly the instructions it
uses: lui, addi, andi, slli, srli, add, sltu, lw, sw, beq, bne, blt, bge,
bgeu, jal, csrrw, wfi. Syntax: one instruction per line, `label:` lines, `#` comments,
`.org <addr>` (pads with the trap instruction).

Every ROM word that is not code is `jal zero, 0` (jump to itself), so a
trap (vector table at 0x00..0x7c) or a stray jump hangs, and the testbench
times out instead of passing by accident.

Usage: asm.py minmax.s ../mi_rom.sv [--list out.lst]
"""
import argparse
import re
import sys

ROM_WORDS = 128
TRAP = 0x0000006F  # jal zero, 0

REGS = {f"x{i}": i for i in range(32)}
REGS.update({"zero": 0, "ra": 1, "sp": 2, "gp": 3, "tp": 4, "t0": 5, "t1": 6, "t2": 7,
             "s0": 8, "fp": 8, "s1": 9, "a0": 10, "a1": 11, "a2": 12, "a3": 13, "a4": 14,
             "a5": 15, "a6": 16, "a7": 17, "s2": 18, "s3": 19, "s4": 20, "s5": 21,
             "s6": 22, "s7": 23, "s8": 24, "s9": 25, "s10": 26, "s11": 27, "t3": 28,
             "t4": 29, "t5": 30, "t6": 31})

R_OPS = {"add": (0b000, 0b0000000), "sltu": (0b011, 0b0000000)}
I_OPS = {"addi": 0b000, "andi": 0b111}
SH_OPS = {"slli": (0b001, 0b0000000), "srli": (0b101, 0b0000000)}
B_OPS = {"beq": 0b000, "bne": 0b001, "blt": 0b100, "bge": 0b101, "bgeu": 0b111}


def reg(s):
    if s not in REGS:
        raise ValueError(f"unknown register {s}")
    return REGS[s]


def imm(s, bits, signed=True):
    v = int(s, 0)
    lo, hi = (-(1 << (bits - 1)), (1 << (bits - 1)) - 1) if signed else (0, (1 << bits) - 1)
    if not lo <= v <= hi:
        raise ValueError(f"immediate {s} out of range for {bits} bits")
    return v & ((1 << bits) - 1)


def encode(op, args, pc, labels):
    if op in R_OPS:
        f3, f7 = R_OPS[op]
        rd, rs1, rs2 = map(reg, args)
        return f7 << 25 | rs2 << 20 | rs1 << 15 | f3 << 12 | rd << 7 | 0b0110011
    if op in I_OPS:
        rd, rs1, i = reg(args[0]), reg(args[1]), imm(args[2], 12)
        return i << 20 | rs1 << 15 | I_OPS[op] << 12 | rd << 7 | 0b0010011
    if op in SH_OPS:
        f3, f7 = SH_OPS[op]
        rd, rs1, sh = reg(args[0]), reg(args[1]), imm(args[2], 5, signed=False)
        return f7 << 25 | sh << 20 | rs1 << 15 | f3 << 12 | rd << 7 | 0b0010011
    if op == "lui":
        return imm(args[1], 20, signed=False) << 12 | reg(args[0]) << 7 | 0b0110111
    if op in ("lw", "sw"):
        m = re.fullmatch(r"(-?\w+)\((\w+)\)", args[1])
        if not m:
            raise ValueError(f"bad memory operand {args[1]}")
        off, base = imm(m.group(1), 12), reg(m.group(2))
        if op == "lw":
            return off << 20 | base << 15 | 0b010 << 12 | reg(args[0]) << 7 | 0b0000011
        return ((off >> 5) << 25 | reg(args[0]) << 20 | base << 15 | 0b010 << 12
                | (off & 0x1F) << 7 | 0b0100011)
    if op in B_OPS:
        rs1, rs2 = reg(args[0]), reg(args[1])
        d = labels[args[2]] - pc
        o = imm(str(d), 13)
        return ((o >> 12 & 1) << 31 | (o >> 5 & 0x3F) << 25 | rs2 << 20 | rs1 << 15
                | B_OPS[op] << 12 | (o >> 1 & 0xF) << 8 | (o >> 11 & 1) << 7 | 0b1100011)
    if op == "csrrw":  # csrrw rd, csr, rs1 (csr: number or mie)
        csr = {"mie": 0x304}.get(args[1]) or imm(args[1], 12, signed=False)
        return csr << 20 | reg(args[2]) << 15 | 0b001 << 12 | reg(args[0]) << 7 | 0b1110011
    if op == "wfi":
        return 0x10500073
    if op == "jal":
        rd = reg(args[0])
        d = labels[args[1]] - pc
        o = imm(str(d), 21)
        return ((o >> 20 & 1) << 31 | (o >> 1 & 0x3FF) << 21 | (o >> 11 & 1) << 20
                | (o >> 12 & 0xFF) << 12 | rd << 7 | 0b1101111)
    raise ValueError(f"unsupported instruction {op}")


def parse(path):
    """Two passes: label addresses, then encodings. Returns {word: (insn, text)}."""
    lines = []
    for n, raw in enumerate(open(path), 1):
        text = raw.split("#", 1)[0].strip()
        if text:
            lines.append((n, text))
    for pass_no in (1, 2):
        pc, labels_out, words = 0, {}, {}
        for n, text in lines:
            try:
                if text.endswith(":"):
                    labels_out[text[:-1]] = pc
                    continue
                if text.startswith(".org"):
                    pc = int(text.split()[1], 0)
                    continue
                op, _, rest = text.partition(" ")
                args = [a.strip() for a in rest.split(",")] if rest.strip() else []
                if pass_no == 2:
                    words[pc // 4] = (encode(op, args, pc, labels), text)
                pc += 4
            except (ValueError, KeyError) as e:
                sys.exit(f"{path}:{n}: {e}: {text}")
        labels = labels_out
    return words, labels


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("src")
    ap.add_argument("out")
    ap.add_argument("--list")
    ap.add_argument("--module", default="mi_rom", help="name of the generated ROM module")
    args = ap.parse_args()
    words, labels = parse(args.src)
    if max(words) >= ROM_WORDS:
        sys.exit(f"program needs {max(words) + 1} words, ROM has {ROM_WORDS}")

    with open(args.out, "w") as f:
        f.write(f"// GENERATED by fw/asm.py from {args.src}; do not edit.\n"
                "// Program ROM of cpu_ibex: 128 x 32 bits, combinational (synthesizes to\n"
                f"// logic). {len(words)} instructions; every other word is jal zero, 0.\n"
                f"module {args.module} (\n"
                "  input  logic [6:0]  addr,\n"
                "  output logic [31:0] data\n"
                ");\n\n"
                "  always_comb begin\n"
                "    unique case (addr)\n")
        for w in sorted(words):
            insn, text = words[w]
            f.write(f"      7'd{w:<3d}: data = 32'h{insn:08x};  // {w * 4:#05x} {text}\n")
        f.write(f"      default: data = 32'h{TRAP:08x};\n"
                "    endcase\n"
                "  end\n\n"
                "endmodule\n")
    if args.list:
        with open(args.list, "w") as f:
            names = {v: k for k, v in labels.items()}
            for w in sorted(words):
                insn, text = words[w]
                lab = names.get(w * 4, "")
                f.write(f"{w * 4:08x}  {insn:08x}  {lab + ':' if lab else '':10s} {text}\n")
    print(f"asm: {len(words)} instructions -> {args.out}")


if __name__ == "__main__":
    main()
