#!/usr/bin/env python3
"""
Parameterized Reference Game Telemetry Curve Fitter (Pure Python Standard Library).
Reads frame-by-frame or sparse keyframe CSV logs (from MAME Lua or 60fps video audits),
fits linear and exponential decay models, and outputs delta-time normalized JSON
ready for docs/10_project_blueprints/02_REFERENCE_GAME_DNA.json.
"""
import argparse
import csv
import json
import math
from pathlib import Path


def load_series(csv_path: Path, x_col: str, y_col: str, fps: float):
    xs, ys = [], []
    with csv_path.open("r", encoding="utf-8") as f:
        reader = csv.DictReader(f)
        for row in reader:
            if row.get(x_col) is None or row.get(y_col) is None:
                continue
            xs.append(float(row[x_col]) / fps)
            ys.append(float(row[y_col]))
    return xs, ys


def r_squared(ys, preds):
    mean_y = sum(ys) / len(ys)
    ss_tot = sum((y - mean_y) ** 2 for y in ys)
    ss_res = sum((y - p) ** 2 for y, p in zip(ys, preds))
    if ss_tot == 0:
        return 1.0 if ss_res == 0 else 0.0
    return 1.0 - (ss_res / ss_tot)


def fit_linear(xs, ys):
    n = len(xs)
    mx = sum(xs) / n
    my = sum(ys) / n
    denom = sum((x - mx) ** 2 for x in xs)
    slope = sum((x - mx) * (y - my) for x, y in zip(xs, ys)) / denom if denom else 0.0
    intercept = my - slope * mx
    preds = [slope * x + intercept for x in xs]
    return {
        "model": "linear_dt",
        "expression": f"y(t) = {slope:.6f} * t + {intercept:.6f}",
        "slopePerSec": round(slope, 6),
        "intercept": round(intercept, 6),
        "rSquared": round(r_squared(ys, preds), 6),
    }


def fit_exponential_decay(xs, ys):
    valid = [(x, y) for x, y in zip(xs, ys) if y > 0]
    if len(valid) < 3:
        return None
    vx = [p[0] for p in valid]
    lny = [math.log(p[1]) for p in valid]
    lin = fit_linear(vx, lny)
    k = lin["slopePerSec"]
    a = math.exp(lin["intercept"])
    preds = [a * math.exp(k * x) for x in xs]
    return {
        "model": "exponential_dt",
        "expression": f"y(t) = {a:.6f} * exp({k:.6f} * t)",
        "amplitude": round(a, 6),
        "ratePerSec": round(k, 6),
        "rSquared": round(r_squared(ys, preds), 6),
    }


def compute_step_deltas(xs, ys):
    deltas = []
    for i in range(1, len(ys)):
        dt = xs[i] - xs[i - 1]
        if dt > 0:
            deltas.append((ys[i] - ys[i - 1]) / dt)
    pos = sorted(d for d in deltas if d > 0)
    neg = sorted(d for d in deltas if d < 0)
    return {
        "maxPositiveRatePerSec": round(pos[-1], 4) if pos else 0.0,
        "medianPositiveRatePerSec": round(pos[len(pos) // 2], 4) if pos else 0.0,
        "maxNegativeRatePerSec": round(neg[0], 4) if neg else 0.0,
        "medianNegativeRatePerSec": round(neg[len(neg) // 2], 4) if neg else 0.0,
        "minObservedValue": round(min(ys), 4),
        "maxObservedValue": round(max(ys), 4),
    }


def main():
    parser = argparse.ArgumentParser(description="Fit delta-time gameplay formulas from telemetry CSV.")
    parser.add_argument("--csv", required=True, help="Path to telemetry CSV")
    parser.add_argument("--x-col", default="frame", help="Frame or time column name")
    parser.add_argument("--y-col", required=True, help="Target variable column name")
    parser.add_argument("--fps", type=float, default=60.0, help="Capture framerate for dt normalization")
    parser.add_argument("--out", help="Optional JSON output file path")
    args = parser.parse_args()

    xs, ys = load_series(Path(args.csv), args.x_col, args.y_col, args.fps)
    if len(xs) < 2:
        raise SystemExit("Insufficient rows in CSV (need >= 2).")

    candidates = [fit_linear(xs, ys)]
    exp_fit = fit_exponential_decay(xs, ys)
    if exp_fit:
        candidates.append(exp_fit)
    candidates.sort(key=lambda c: c["rSquared"], reverse=True)

    result = {
        "gate": "G-RESEARCH",
        "sourceCsv": args.csv,
        "targetVariable": args.y_col,
        "sampleCount": len(xs),
        "captureFps": args.fps,
        "durationSec": round(xs[-1] - xs[0], 4),
        "stepRateSummary": compute_step_deltas(xs, ys),
        "bestFit": candidates[0],
        "allFits": candidates,
        "confidence": "measured",
    }

    output_str = json.dumps(result, indent=2)
    if args.out:
        Path(args.out).write_text(output_str + "\n", encoding="utf-8")
    print(output_str)


if __name__ == "__main__":
    main()
