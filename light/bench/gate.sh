#!/usr/bin/env bash
# Copyright 2026 NetVar1337
# SPDX-License-Identifier: Apache-2.0
#
# Compares two benchmark result files and fails when the candidate regresses beyond a threshold.
# It does not decide correctness; run light/tests/end-to-end.sh and corpus.sh separately.

set -euo pipefail

usage() {
    cat <<'USAGE'
Usage: gate.sh --baseline RESULTS.jsonl --candidate RESULTS.jsonl [OPTION]...

  --baseline FILE     baseline results from bench/run.sh
  --candidate FILE    candidate results from bench/run.sh
  --max-regression N  allowed median slowdown percent (default: 5)
  --max-rss N         allowed peak-RSS growth percent (default: 5)
  --allow-missing     ignore workloads absent on one side
  -h, --help          show this help

Exit status is 1 if any workload regresses beyond either threshold, 2 on usage errors.
USAGE
}

baseline=
candidate=
max_regression=5
max_rss=5
allow_missing=no
while [ $# -gt 0 ]; do
    case $1 in
        --baseline) baseline=${2:?}; shift 2 ;;
        --candidate) candidate=${2:?}; shift 2 ;;
        --max-regression) max_regression=${2:?}; shift 2 ;;
        --max-rss) max_rss=${2:?}; shift 2 ;;
        --allow-missing) allow_missing=yes; shift ;;
        -h|--help) usage; exit 0 ;;
        *) printf 'gate.sh: unknown option: %s\n' "$1" >&2; exit 2 ;;
    esac
done
[ -n "$baseline" ] && [ -n "$candidate" ] || { usage >&2; exit 2; }
[ -f "$baseline" ] || { printf 'gate.sh: baseline missing: %s\n' "$baseline" >&2; exit 1; }
[ -f "$candidate" ] || { printf 'gate.sh: candidate missing: %s\n' "$candidate" >&2; exit 1; }

python3 - "$baseline" "$candidate" "$max_regression" "$max_rss" "$allow_missing" <<'PY'
import json, sys
baseline_path, candidate_path, max_wall, max_rss, allow_missing = sys.argv[1:]
max_wall = float(max_wall)
max_rss = float(max_rss)
allow_missing = allow_missing == "yes"

def load(path):
    out = {}
    with open(path) as f:
        for line in f:
            line = line.strip()
            if line:
                record = json.loads(line)
                out[record["label"]] = record
    return out

base = load(baseline_path)
cand = load(candidate_path)
failed = False
labels = sorted(set(base) | set(cand))
print(f"{'workload':30} {'base ms':>10} {'cand ms':>10} {'delta':>9} {'base RSS':>10} {'cand RSS':>10} {'delta':>9}")
for label in labels:
    if label not in base or label not in cand:
        if allow_missing:
            print(f"{label:30} missing on one side (allowed)")
            continue
        print(f"{label:30} missing on one side")
        failed = True
        continue
    b, c = base[label], cand[label]
    bw = b.get("wall_ms") or {}
    cw = c.get("wall_ms") or {}
    brss = b.get("peak_rss_kib") or {}
    crss = c.get("peak_rss_kib") or {}
    if not bw.get("median") or not cw.get("median"):
        print(f"{label:30} missing wall samples")
        failed = True
        continue
    wall_delta = (cw["median"] - bw["median"]) / bw["median"] * 100
    rss_delta = None
    if brss.get("median") and crss.get("median"):
        rss_delta = (crss["median"] - brss["median"]) / brss["median"] * 100
    rss_text = f"{rss_delta:+8.2f}%" if rss_delta is not None else "     n/a"
    print(f"{label:30} {bw['median']:10.1f} {cw['median']:10.1f} {wall_delta:+8.2f}% {brss.get('median', 0):10.0f} {crss.get('median', 0):10.0f} {rss_text}")
    if wall_delta > max_wall:
        print(f"REGRESSION: {label} wall median grew {wall_delta:.2f}% > {max_wall}%")
        failed = True
    if rss_delta is not None and rss_delta > max_rss:
        print(f"REGRESSION: {label} peak RSS grew {rss_delta:.2f}% > {max_rss}%")
        failed = True
sys.exit(1 if failed else 0)
PY