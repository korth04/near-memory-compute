#!/usr/bin/env python3
"""Independent check of the Stockham FFT hardware against NumPy, from I/O logs.

Same checks as src/fft/tb/check_fft.py (see its docstring: input decode,
input preserved, saturation prediction, result vs numpy.fft / N within the
rounding bound, bit-exact model, cross-log identity), with the Stockham
design's differences:
  - SRAM word = {sample 4w+3, 4w+2, 4w+1, 4w} (128 bits), 64 words per buffer
  - result in natural order (X[k] at sample k, no bit reversal)
  - two bit-exact models, both must match:
      a. the in-place FFT's fixed-point model (check_fft.fixed_model),
         reordered from bit-reversed to natural order. Stockham computes the
         same butterflies, so this must hold bit for bit.
      b. a word-level model of the Stockham schedule written here (fsk_core:
         pair g reads words g and g + 32, writes words wx, wy with the
         stage-0/1 lane interleave), so the hardware's addressing is checked
         against its own documented schedule, not only its end result.
The "in place" test (src == dst) consumes the input in stage 0, so the
input-preserved check is skipped for it, as in check_fft.py.

Usage:
  python3 check_fsk.py [--json out.json] <io.log> [<io.log> ...]
Needs numpy.
"""
import argparse
import json
import math
import os
import sys

import numpy as np

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../fft/tb"))
import check_fft as cf  # noqa: E402  (shared, hardware-independent pieces)

N = cf.N
LOGN = cf.LOGN
LANES = 4
WORDS = N // LANES


def decode_words(words):
    """64 words (in buffer order) -> complex int samples (re, im) arrays."""
    re = np.zeros(N, dtype=np.int64)
    im = np.zeros(N, dtype=np.int64)
    for w, d in enumerate(words):
        for l in range(LANES):
            re[LANES * w + l] = cf.s16(d >> (32 * l))
            im[LANES * w + l] = cf.s16(d >> (32 * l + 16))
    return re, im


def buffer(words_by_addr, base):
    """The 64 words of the buffer at base (addresses wrap at 256)."""
    return [words_by_addr[(base + w) % 256] for w in range(WORDS)]


def stockham_model(re, im):
    """Word-level fixed-point model of fsk_core's schedule. Natural order."""
    def rnd(v):
        return math.floor(v + 0.5)

    def sat(v):
        return max(-32768, min(32767, v))

    x = [(int(a), int(b)) for a, b in zip(re, im)]
    for t in range(LOGN):
        y = [None] * N
        for g in range(WORDS // 2):
            xs, ys = [], []
            for l in range(LANES):
                (ar, ai), (br, bi) = x[4 * g + l], x[4 * g + l + N // 2]
                e = ((4 * g + l) >> t) << t
                wr = rnd(32767 * math.cos(2 * math.pi * e / N))
                wi = rnd(-32767 * math.sin(2 * math.pi * e / N))
                dr, di = ar - br, ai - bi
                xs.append(((ar + br + 1) >> 1, (ai + bi + 1) >> 1))
                ys.append((sat((dr * wr - di * wi + 32768) >> 16),
                           sat((dr * wi + di * wr + 32768) >> 16)))
            j = 4 * g
            wx = (j + ((j >> t) << t)) >> 2
            if t == 0:
                w1, w2, wy = [xs[0], ys[0], xs[1], ys[1]], [xs[2], ys[2], xs[3], ys[3]], wx + 1
            elif t == 1:
                w1, w2, wy = [xs[0], xs[1], ys[0], ys[1]], [xs[2], xs[3], ys[2], ys[3]], wx + 1
            else:
                w1, w2, wy = xs, ys, wx + (1 << (t - 2))
            for l in range(LANES):
                y[4 * wx + l] = w1[l]
                y[4 * wy + l] = w2[l]
        x = y
    return np.array([v[0] for v in x]), np.array([v[1] for v in x])


def check_test(t):
    res = {"name": t["name"], "src": t["src"], "dst": t["dst"], "problems": []}
    win = buffer(t["W"], t["src"])
    rout = buffer(t["R"], t["dst"])
    re, im = decode_words(win)
    x = re + 1j * im
    exp = cf.expected_inputs(t["name"])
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
    if t["S"]:
        same = buffer(t["S"], t["src"]) == win
        res["input_preserved"] = bool(same)
        if not same:
            res["problems"].append("source buffer changed by the FFT")
    peak = cf.float_dif_peak(x)
    res["float_peak"] = peak
    res["saturates"] = bool(peak > cf.FULL + 0.5)
    ore, oim = decode_words(rout)
    X = np.fft.fft(x) / N
    err = np.concatenate([ore - X.real, oim - X.imag])
    res["max_err_lsb"] = float(np.max(np.abs(err)))
    res["rms_err_lsb"] = float(np.sqrt(np.mean(err ** 2)))
    res["mean_err_lsb"] = float(np.mean(err))
    res["bound_lsb"] = cf.error_bound(x)
    m_re, m_im = cf.fixed_model(re, im)
    perm = [cf.bitrev(k) for k in range(N)]
    m_re, m_im = m_re[perm], m_im[perm]
    res["model_mismatches"] = int(np.sum(m_re != ore) + np.sum(m_im != oim))
    if res["model_mismatches"]:
        res["problems"].append(f"{res['model_mismatches']} components differ from the in-place model")
    s_re, s_im = stockham_model(re, im)
    res["stockham_mismatches"] = int(np.sum(s_re != ore) + np.sum(s_im != oim))
    if res["stockham_mismatches"]:
        res["problems"].append(f"{res['stockham_mismatches']} components differ from the Stockham model")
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
        tests = [check_test(t) for t in cf.parse_log(path)]
        print(f"== {path}: {len(tests)} tests")
        print(f"   {'test':30s} {'input':>8s} {'kept':>5s} {'peak':>8s} {'max err':>8s} {'rms':>6s} "
              f"{'bound':>6s} {'in-pl':>6s} {'stock':>6s}  result")
        for r in tests:
            print(f"   {r['name']:30s} "
                  f"{({True: 'as def', False: 'WRONG'}.get(r.get('input_matches_definition'), 'random')):>8s} "
                  f"{({True: 'yes', False: 'NO'}.get(r.get('input_preserved'), '-')):>5s} "
                  f"{r['float_peak']:8.0f} {r['max_err_lsb']:8.2f} {r['rms_err_lsb']:6.2f} {r['bound_lsb']:6.2f} "
                  f"{('exact' if r['model_mismatches'] == 0 else str(r['model_mismatches'])):>6s} "
                  f"{('exact' if r['stockham_mismatches'] == 0 else str(r['stockham_mismatches'])):>6s}  "
                  f"{r['result']}")
            failures += len(r["problems"])
            for p in r["problems"]:
                print(f"      PROBLEM: {p}")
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
