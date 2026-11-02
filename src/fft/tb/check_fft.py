#!/usr/bin/env python3
"""Independent check of the FFT hardware against NumPy, from I/O logs.

The testbench (+io_log, `make io-log` for RTL, `make gls` for a layout) logs
every 64-bit word the CPU side writes into the SRAM and every word it reads
back. This script uses only those raw words. It shares no code with the
testbench or the RTL: it decodes the words itself, computes the expected
result with numpy.fft (double precision), and compares.

Per test (one TEST block of the log):
  1. input decode: deterministic test inputs (impulse, dc, tone, the two
     forced samples of the saturating test) must match their definitions,
     so the word format and lane order are confirmed, not assumed
  2. input preserved: the source buffer read back after the FFT must equal
     what was written (the study relies on it for loop mode); skipped for
     the in-place test
  3. saturation: a floating-point model of the same schedule (radix-2 DIF,
     /2 per stage) predicts whether any intermediate value leaves the 16-bit
     range. If so, the float comparison doesn't apply (the hardware clips by
     design) and the test is reported as saturating
  4. result vs NumPy: X = fft(x) / N; the hardware's output is in
     bit-reversed order (sample position p holds X[bitrev(p)]). Max and RMS
     error per component in LSB; must stay within the rounding bound below.
     Answers: does the hardware compute a DFT?
  5. result vs a fixed-point model, bit for bit (every test, including the
     saturating one): the documented arithmetic (fft_pkg.sv, AGENTS.md),
     written here in Python separately from the testbench's SystemVerilog
     model: radix-2 DIF, x = (a + b + 1) >>> 1, d = a - b,
     y = sat16((d * w + 2^15) >>> 16) with w = {round(32767 cos t),
     round(-32767 sin t)}, t = 2 pi e / N, e = (i << stage) mod N/2. The
     twiddles are computed directly, so the hardware's quarter-wave table
     and its symmetry logic are checked too. Answers: does the hardware do
     exactly the intended arithmetic (a bug of 1 LSB fails here)?
Across logs: every log must hold the same inputs and bit-identical results
(F0, F2, F3 and every layout run the same algorithm on the same data).

Error bound: each of the LOGN stages rounds once per output (x = (a+b)/2,
y = d*w/2), at most 0.5 LSB per component, so sqrt(2)/2 LSB in magnitude.
The twiddle is effectively w_int / 32768 with w_int = round(32767 * cos ...)
(y = d * w_int / 65536), so each component of w is off by at most
1/32768 (32767 vs 32768 scale) + 0.5/32768 (rounding) = 1.5/32768, i.e.
|dw| <= 1.5 * sqrt(2) / 32768, giving an error <= |d|/2 * |dw| on y. No
stage magnitude exceeds the largest input magnitude M ((u+v)/2 and
(u-v)*w/2 with |w| <= 1), so |d|/2 <= M. An error entering at stage s
passes through the later stages, each forming (e1 + e2)/2 or
(e1 - e2)/2 * w, so it can't grow. Worst case per complex output, hence
per component: LOGN * (sqrt(2)/2 + M * 1.5 * sqrt(2) / 32768) LSB.

Data format (fft_pkg.sv): SRAM word w of a buffer = {sample 2w+1, sample 2w},
sample = {im, re}, each signed 16-bit (Q1.15).

Usage:
  python3 check_fft.py [--json out.json] <io.log> [<io.log> ...]
  (the first log is the reference for the cross-log comparison)
Needs numpy.
"""
import argparse
import json
import math
import sys

import numpy as np

N = 256
LOGN = 8
WORDS = N // 2
FULL = 32767


def s16(v):
    v &= 0xFFFF
    return v - 0x10000 if v & 0x8000 else v


def decode_words(words):
    """128 words (in buffer order) -> complex int samples (re, im) arrays."""
    re = np.zeros(N, dtype=np.int64)
    im = np.zeros(N, dtype=np.int64)
    for w, d in enumerate(words):
        re[2 * w] = s16(d)
        im[2 * w] = s16(d >> 16)
        re[2 * w + 1] = s16(d >> 32)
        im[2 * w + 1] = s16(d >> 48)
    return re, im


def parse_log(path):
    """List of tests: name, src, dst, and per kind (W, R, S) {addr: word}."""
    tests = []
    cur = None
    with open(path) as fh:
        for line in fh:
            line = line.strip()
            if not line:
                continue
            if line.startswith("TEST|"):
                _, name, src, dst = line.split("|")
                cur = {"name": name, "src": int(src), "dst": int(dst), "W": {}, "R": {}, "S": {}}
                tests.append(cur)
                continue
            kind, addr, word = line.split()
            cur[kind][int(addr, 16)] = int(word, 16)
    return tests


def buffer(words_by_addr, base):
    """The 128 words of the buffer at base (addresses wrap at 256)."""
    return [words_by_addr[(base + w) % 256] for w in range(WORDS)]


def bitrev(k):
    r = 0
    for b in range(LOGN):
        if k & (1 << b):
            r |= 1 << (LOGN - 1 - b)
    return r


def float_dif_peak(x):
    """Largest |component| any stage produces in a float radix-2 DIF with /2
    per stage (the hardware's schedule, without rounding)."""
    a = x.astype(np.complex128).copy()
    peak = 0.0
    for s in range(LOGN):
        h = (N // 2) >> s
        for i in range(N):
            if i & h == 0:
                j = i + h
                e = (i << s) & (N // 2 - 1)
                w = np.exp(-2j * np.pi * e / N)
                u, v = a[i], a[j]
                a[i] = (u + v) / 2
                a[j] = (u - v) * w / 2
                peak = max(peak, abs(a[i].real), abs(a[i].imag), abs(a[j].real), abs(a[j].imag))
    return peak


def fixed_model(re, im):
    """Bit-exact fixed-point model of the documented algorithm (see 5. above).
    Returns (re, im) in the hardware's output order (bit-reversed)."""
    def rnd(v):
        return math.floor(v + 0.5)

    def sat(v):
        return max(-32768, min(32767, v))

    a_re = [int(v) for v in re]
    a_im = [int(v) for v in im]
    for s in range(LOGN):
        h = (N // 2) >> s
        for i in range(N):
            if i & h:
                continue
            j = i + h
            e = (i << s) & (N // 2 - 1)
            w_re = rnd(32767 * math.cos(2 * math.pi * e / N))
            w_im = rnd(-32767 * math.sin(2 * math.pi * e / N))
            d_re, d_im = a_re[i] - a_re[j], a_im[i] - a_im[j]
            x_re, x_im = (a_re[i] + a_re[j] + 1) >> 1, (a_im[i] + a_im[j] + 1) >> 1
            q_re = d_re * w_re - d_im * w_im
            q_im = d_re * w_im + d_im * w_re
            a_re[i], a_im[i] = x_re, x_im
            a_re[j], a_im[j] = sat((q_re + 32768) >> 16), sat((q_im + 32768) >> 16)
    return np.array(a_re), np.array(a_im)


def expected_inputs(name):
    """Inputs of the deterministic tests, from their definitions in the test
    plan (independent of the log). None for random tests."""
    if name == "impulse":
        re = np.zeros(N, dtype=np.int64)
        im = np.zeros(N, dtype=np.int64)
        re[0] = 16384
        return re, im
    if name == "dc":
        return np.full(N, 8192, dtype=np.int64), np.full(N, -8192, dtype=np.int64)
    if name.startswith("tone bin"):
        k = int(name.split()[-1])
        n = np.arange(N)
        return (np.floor(16000 * np.cos(2 * np.pi * k * n / N) + 0.5).astype(np.int64),
                np.floor(16000 * np.sin(2 * np.pi * k * n / N) + 0.5).astype(np.int64))
    return None


def error_bound(x):
    """Per-component worst-case rounding error (LSB) for input x (see docstring)."""
    tw = 1.5 * math.sqrt(2) / 32768
    m = float(np.max(np.abs(x))) if len(x) else 0.0   # largest input magnitude
    return LOGN * (math.sqrt(2) * 0.5 + tw * m)


def check_test(t):
    res = {"name": t["name"], "src": t["src"], "dst": t["dst"], "problems": []}
    win = buffer(t["W"], t["src"])
    rout = buffer(t["R"], t["dst"])
    re, im = decode_words(win)
    x = re + 1j * im
    # 1. deterministic inputs
    exp = expected_inputs(t["name"])
    if exp is not None:
        ok = np.array_equal(exp[0], re) and np.array_equal(exp[1], im)
        res["input_matches_definition"] = bool(ok)
        if not ok:
            res["problems"].append("logged input differs from the test's definition")
    if t["name"].startswith("full range"):
        ok = (re[32], im[32], re[160], im[160]) == (32767, -32768, -32768, 32767)
        res["input_matches_definition"] = bool(ok)
        if not ok:
            res["problems"].append("forced samples 32/160 differ from the test's definition")
    # 2. input preserved
    if t["S"]:
        same = buffer(t["S"], t["src"]) == win
        res["input_preserved"] = bool(same)
        if not same:
            res["problems"].append("source buffer changed by the FFT")
    # 3. saturation prediction
    peak = float_dif_peak(x)
    res["float_peak"] = peak
    res["saturates"] = bool(peak > FULL + 0.5)
    # 4. result vs numpy
    ore, oim = decode_words(rout)
    X = np.fft.fft(x) / N
    perm = [bitrev(p) for p in range(N)]
    exp_re = np.array([X[k].real for k in perm])
    exp_im = np.array([X[k].imag for k in perm])
    err = np.concatenate([ore - exp_re, oim - exp_im])
    res["max_err_lsb"] = float(np.max(np.abs(err)))
    res["rms_err_lsb"] = float(np.sqrt(np.mean(err ** 2)))
    res["mean_err_lsb"] = float(np.mean(err))
    res["bound_lsb"] = error_bound(x)
    m_re, m_im = fixed_model(re, im)
    res["model_mismatches"] = int(np.sum(m_re != ore) + np.sum(m_im != oim))
    if res["model_mismatches"]:
        res["problems"].append(f"{res['model_mismatches']} components differ from the fixed-point model")
    if res["saturates"]:
        res["result"] = "saturating (float comparison not applicable)"
    elif res["max_err_lsb"] <= res["bound_lsb"]:
        res["result"] = "ok"
    else:
        res["result"] = "FAIL"
        res["problems"].append(f"max error {res['max_err_lsb']:.2f} LSB > bound {res['bound_lsb']:.2f}")
    res["result_words"] = rout
    res["input_words"] = win
    return res


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("logs", nargs="+")
    ap.add_argument("--json")
    args = ap.parse_args()

    all_res = {}
    failures = 0
    ref = None
    for path in args.logs:
        tests = [check_test(t) for t in parse_log(path)]
        print(f"== {path}: {len(tests)} tests")
        print(f"   {'test':30s} {'input':>8s} {'kept':>5s} {'peak':>8s} {'max err':>8s} {'rms':>6s} {'bound':>6s} {'model':>7s}  result")
        for r in tests:
            print(f"   {r['name']:30s} "
                  f"{({True: 'as def', False: 'WRONG'}.get(r.get('input_matches_definition'), 'random')):>8s} "
                  f"{({True: 'yes', False: 'NO'}.get(r.get('input_preserved'), '-')):>5s} "
                  f"{r['float_peak']:8.0f} {r['max_err_lsb']:8.2f} {r['rms_err_lsb']:6.2f} {r['bound_lsb']:6.2f} "
                  f"{('exact' if r['model_mismatches'] == 0 else str(r['model_mismatches'])):>7s}  "
                  f"{r['result']}")
            failures += len(r["problems"])
            for p in r["problems"]:
                print(f"      PROBLEM: {p}")
        # cross-log identity
        if ref is None:
            ref = (path, tests)
        else:
            diffs = []
            if [t["name"] for t in tests] != [t["name"] for t in ref[1]]:
                diffs.append("different test list")
            else:
                for a, b in zip(tests, ref[1]):
                    if a["input_words"] != b["input_words"]:
                        diffs.append(f"{a['name']}: inputs differ")
                    if a["result_words"] != b["result_words"]:
                        n = sum(1 for u, v in zip(a["result_words"], b["result_words"]) if u != v)
                        diffs.append(f"{a['name']}: {n} result words differ")
            print(f"   vs {ref[0]}: " + ("bit-identical inputs and results" if not diffs else "; ".join(diffs)))
            failures += len(diffs)
        all_res[path] = [{k: v for k, v in r.items() if k not in ("result_words", "input_words")} for r in tests]

    print(f"\n{'PASS' if failures == 0 else 'FAIL'}: {len(args.logs)} logs, {failures} problems")
    if args.json:
        with open(args.json, "w") as fh:
            json.dump({"logs": all_res, "problems": failures}, fh, indent=1)
    return 0 if failures == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
