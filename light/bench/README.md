# Benchmarks

The harness measures **compiler wall time and peak RSS** for deterministic workloads. It does not measure the runtime performance of generated executables, and it does not establish a universal winner.

`--engine` is optional. Without it, the launcher uses the distribution's default, so a core-only package benchmarks the lightweight engine and a full package benchmarks the full engine.

## Run

```sh
light/bench/run.sh \
    --rattle-light dist/rattle-light-0.1.0-dev-x86_64-linux/bin/rattle-light \
    --output bench-results \
    --runs 9 --warmups 2 --cpu 0
```

Results are JSON Lines in `bench-results/results.jsonl`. Each record includes the command, raw samples, min/median/max, and peak RSS when `/usr/bin/time` is available.

## Workloads

| Name | What it stresses |
|---|---|
| `hello` | Process startup, frontend, link of a minimal Rust-dialect program |
| `large` | A deterministic 20,001-line function |
| `fanout` | 512 source modules and cross-module references |
| `enum` | A generated 2,048-variant enum, an area targeted by upstream PRs |
| `fib` | Recursive code generation, not runtime performance |

Generated sources are deterministic. Their content is written under `bench-results/workloads/` so a result can be audited.

## Reporting rules

1. Pin the CPU where possible and record `lscpu`, kernel, and memory.
2. Keep the compiler, stdlib, and launcher from one distribution.
3. Use enough samples to expose noise; preserve every sample.
4. Compare only on the same host and equivalent compiler mode.
5. Do not use `fib` output time as a compiler benchmark; it measures compilation.
6. Report compiler speed separately from generated-code speed.
7. State whether caches were warm or cold. This harness warms by default, so it is not a cold-disk benchmark.

For authoritative comparisons with the full compiler, run both engines on the same prebuilt library and include the full `rattle --help`/version identity in the report.

## Tuning and regression gates

`light/bench/tune.sh` records startup latency, thread scaling, and an O3 profile comparison when a
profile file is supplied:

```sh
light/bench/tune.sh --rattle-light dist/bin/rattle-light --library dist/lib/rattle-light/x86_64-linux \
    --output tuning --thread-list 1,2,4,8 --runs 9 --profile profile.txt
```

The compiler's `--profile` flag is passed only for O3 builds. Profiles are advisory: they guide
optimization choices and never affect proofs.

`light/bench/gate.sh` compares two result files and fails when a median wall time or peak RSS grows
beyond the configured percentage. It is a measurement gate, not a correctness gate.

## Published measurements

Point-in-time measurements from this repository, not universal performance claims. Host: Linux
x86-64 AVX2, warm cache. Full = the full Rattle compiler with the prebuilt stdlib; light = the
lightweight compiler with the same stdlib and output shape.

| Workload | Full median (ms) | Light median (ms) | Notes |
|---|---:|---:|---|
| hello | 65 | 67 | startup-dominated |
| large | 133 | 148 | 20,001-line function |
| fanout | 72 | 78 | 512 modules |
| enum | 74 | 69 | 2,048 variants |
| fib | 68 | 69 | recursive code generation |

The lightweight engine is not consistently faster. It is smaller and avoids the proof graph; the
compiler code generation is otherwise the same. Treat benchmark deltas as workload-specific.

## Current status

No performance claim is made in this repository until the harness has produced and published a complete result set for the exact distributed artifacts. A PR that changes compiler performance must add its result file, or a link to it, with the raw samples.

## Evaluated upstream candidates

- **PR #382 (bootstrap planning):** `bootstrap/steps.sh` crate traversal rewritten to one `awk`
  process with equivalent dependency ordering. Measured on the 207-crate compiler graph: **0.40–0.48 s
  → ≤0.01 s** over seven runs. `crates()` output matched the baseline for every `BUILD.bazel` target,
  and `bootstrap/check-steps.sh` passes. No compiler source changes, so compiler identity is
  unchanged. Adopted.
- **PR #1628 (x86 emission scratch):** reduced per-item buffer from 80 to the proven 15-byte
  instruction bound. The 408-test differential corpus and stdlib artifacts matched baseline, and an
  A/B benchmark was neutral-to-better (about 1–4% faster wall time). **Not adopted yet** because it
  changes compiler source and therefore breaks the pinned full/light compiler identity; it needs a
  coordinated source-hash/fixed-point update.
- PRs #259, #1165, #1547, #1548, #220, and #1605 apply cleanly but have not been benchmarked.
