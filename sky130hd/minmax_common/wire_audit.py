#!/usr/bin/env python3
"""Where does the read-data wire length come from? Per bit of the 64-bit
read bus of a finished layout:

  routed    routed length of the whole bit (every net from the SRAM's dout1
            pin through the repeaters to the receiving block pin), from the DEF
  pin2pin   Manhattan distance between the SRAM pin and the block pin
  ideal     Manhattan distance from the SRAM pin to the nearest point on the
            receiving block's edge that faces the SRAM (bottom edge), i.e.
            what the bit would need if the block's pins were on that edge

routed - pin2pin = routing detour; pin2pin - ideal = cost of where the
block's pins were placed (ORFS places them when hardening the block alone,
with no knowledge of the SRAM).

Usage (from flow/): python3 nmc-study/sky130hd/minmax_common/wire_audit.py <a|b> <variant> [--json out]
"""
import argparse
import json
import re
import sys

sys.path.insert(0, __file__.rsplit("/", 1)[0])
from analyze import def_lengths  # noqa: E402

SRAM_LEF = "platforms/sky130ram/sky130_sram_1rw1r_64x256_8/sky130_sram_1rw1r_64x256_8.lef"


def lef_pins(path):
    """{pin name: (x, y) centre of its first rect}, macro size."""
    txt = open(path).read()
    size = re.search(r"SIZE ([\d.]+) BY ([\d.]+)", txt)
    out = {}
    for m in re.finditer(r"\n\s*PIN (\S+)\n(.*?)\n\s*END \1(?=\s)", txt, re.S):
        r = re.search(r"RECT\s+([\d.-]+)\s+([\d.-]+)\s+([\d.-]+)\s+([\d.-]+)", m.group(2))
        if r:
            x0, y0, x1, y1 = map(float, r.groups())
            out[m.group(1)] = ((x0 + x1) / 2, (y0 + y1) / 2)
    return out, (float(size.group(1)), float(size.group(2)))


def def_parse(path):
    """components {inst: (master, x, y)} (um) and nets {net: [(inst, pin)]}."""
    comps, nets = {}, {}
    units = 1000.0
    section = None
    cur = None
    buf = ""
    for line in open(path):
        s = line.strip()
        m = re.match(r"UNITS DISTANCE MICRONS (\d+)", s)
        if m:
            units = float(m.group(1))
        if s.startswith("COMPONENTS"):
            section = "c"
            continue
        if s.startswith("NETS"):
            section = "n"
            continue
        if s.startswith("END COMPONENTS") or s.startswith("END NETS"):
            section = None
            continue
        if section == "c":
            buf += " " + s
            if s.endswith(";"):
                m = re.match(r"\s*-\s+(\S+)\s+(\S+).*?\(\s*(-?\d+)\s+(-?\d+)\s*\)", buf)
                if m:
                    comps[m.group(1).replace("\\", "")] = (m.group(2), int(m.group(3)) / units,
                                                          int(m.group(4)) / units)
                buf = ""
        elif section == "n":
            if s.startswith("- "):
                cur = s.split()[1].replace("\\", "")
                nets[cur] = []
            if cur is not None and "ROUTED" not in s and "NEW" not in s:
                for inst, pin in re.findall(r"\(\s*(\S+)\s+(\S+)\s*\)", s):
                    if inst.lstrip("-").replace(".", "").isdigit() or inst == "*":
                        continue
                    nets[cur].append((inst.replace("\\", ""), pin.replace("\\", "")))
            if s.endswith(";"):
                cur = None
    return comps, nets


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("ver", choices=["a", "b"])
    ap.add_argument("variant")
    ap.add_argument("--json")
    args = ap.parse_args()
    nick = f"minmax_{args.ver}"
    res = f"results/sky130hd/{nick}/{args.variant}"
    comps, nets = def_parse(f"{res}/6_final.def")
    lengths = def_lengths(f"{res}/6_final.def")

    # receiver: the block that takes the read data
    rx_inst = "u_cap" if "u_cap" in comps else ("u_eng" if args.ver == "b" else "u_cpu")
    rx_master = comps[rx_inst][0]
    blk = f"results/sky130hd/{nick}_{rx_master}/{args.variant}/{rx_master}.lef"
    rx_pins, (rw, rh) = lef_pins(blk)
    sram_pins, _ = lef_pins(SRAM_LEF)
    sx, sy = comps["u_sram"][1:]
    rx, ry = comps[rx_inst][1:]

    pin_net = {}
    for n, conns in nets.items():
        for c in conns:
            pin_net[c] = n

    rows = []
    for j in range(64):
        start = ("u_sram", f"dout1[{j}]")
        if start not in pin_net:
            continue
        total = 0.0
        net = pin_net[start]
        end = None
        seen = set()
        while net and net not in seen:
            seen.add(net)
            total += lengths.get(net, 0.0)
            nxt = None
            for inst, pin in nets[net]:
                if inst == rx_inst:
                    end = pin
                elif inst != "u_sram" and inst in comps and comps[inst][0].startswith("sky130_fd_sc_hd__") \
                        and pin == "A":
                    out = (inst, "X") if (inst, "X") in pin_net else (inst, "Y")
                    nxt = pin_net.get(out)
            if end:
                break
            net = nxt
        if not end:
            continue
        spx, spy = sram_pins[f"dout1[{j}]"]
        spx += sx
        spy += sy
        bpx, bpy = rx_pins[end]
        bpx += rx
        bpy += ry
        pin2pin = abs(spx - bpx) + abs(spy - bpy)
        # nearest point on the receiving block's bottom edge
        ex = min(max(spx, rx), rx + rw)
        ideal = abs(spx - ex) + abs(spy - ry)
        side = "S" if bpy - ry < 1 else "N" if bpy - ry > rh - 1 else "W" if bpx - rx < 1 else "E"
        rows.append({"sram_pin": j, "block_pin": end, "side": side, "routed": total,
                     "pin2pin": pin2pin, "ideal": ideal})

    tot = {k: sum(r[k] for r in rows) for k in ("routed", "pin2pin", "ideal")}
    sides = {}
    for r in rows:
        sides[r["side"]] = sides.get(r["side"], 0) + 1
    print(f"{args.variant}: read data into {rx_inst} ({rx_master}), {len(rows)} bits, pin sides {sides}")
    print(f"  routed {tot['routed'] / 1e3:.2f} mm   pin-to-pin {tot['pin2pin'] / 1e3:.2f} mm   "
          f"ideal (pins on the facing edge) {tot['ideal'] / 1e3:.2f} mm")
    print(f"  detour {100 * (tot['routed'] / tot['pin2pin'] - 1):.0f}%  "
          f"pin-placement penalty {100 * (tot['pin2pin'] / tot['ideal'] - 1):.0f}%  "
          f"routed vs ideal {100 * (tot['routed'] / tot['ideal'] - 1):.0f}%")
    if args.json:
        json.dump({"variant": args.variant, "receiver": rx_inst, "bits": rows, "totals": tot, "sides": sides},
                  open(args.json, "w"), indent=1)


if __name__ == "__main__":
    main()
