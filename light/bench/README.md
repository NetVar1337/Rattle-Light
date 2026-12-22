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

## Current status

No performance claim is made in this repository until the harness has produced and published a complete result set for the exact distributed artifacts. A PR that changes compiler performance must add its result file, or a link to it, with the raw samples.