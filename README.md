# Rattle-Light

**The lightweight, fast, reproducible way to compile Rattle.**

Rattle-Light is an unofficial community distribution of [Rattle](https://github.com/anthropics/rattle). It uses Rattle's real compiler, standard library, linker, and x86-64 backend, packaged so a user can go from download to native executable without Bazel, Rust, AnTT, or a multi-hour bootstrap.

> **All Rattle-Light builds are unproved.** They check no contracts, proofs, or verdicts, and provide no memory-safety or correctness guarantee. Use full Rattle's proof pipeline when a result must be proved.

## Why this exists

Rattle's research preview already has ambitious compile-time goals. The barrier is reaching them:

- a documented 4–6 hour bootstrap with 32 GiB RAM;
- no official prebuilt toolchain;
- a large source tree and Bazel-based setup;
- no focused lightweight distribution.

Rattle-Light packages the compiler and standard library, adds a small native compiler target with no prover, and measures startup, compile latency, memory, and artifact size. The goal is a toolchain that feels immediate while preserving Rattle's real semantics and a clear path to full verification.

## What's included

- **`rattle-light` launcher** — `build`, `run`, `doctor`, atomic outputs, sensible defaults.
- **Lightweight compiler target** — built from Rattle's actual frontend, build driver, linker, and code generators; excludes the AnTT facade, prover, and proof steps.
- **Prebuilt standard library** — `core`, `os`, `access`, `heap`, `global`, `alloc`, and `std` artifacts.
- **Core-only distribution** — omit the full compiler for the smallest download and install.
- **Reproducible packaging** — source commit, manifest, SHA-256 checksums, relocation checks.
- **Benchmark harness** — deterministic compile-time and memory workloads with raw samples.
- **Honest trust boundaries** — no unproved output is ever described as verified.

## Quick start

Download a release and verify it:

```sh
sha256sum -c SHA256SUMS
./bin/rattle-light doctor
./bin/rattle-light build tests/programs/hello/src/main.rt -o hello
./hello
```

Or from a checkout that has already built the toolchain:

```sh
light/scripts/build-stdlib-cli.sh \
    --compiler rattle/build/rattle \
    --output build/rattle-light-stdlib \
    --o3

light/scripts/package.sh \
    --compiler rattle/build/rattle \
    --library build/rattle-light-stdlib \
    --output dist/rattle-light

dist/rattle-light/bin/rattle-light build app.rt -o app
```

## Scope

Rattle-Light is a focused distribution, not a general fork. It tracks a pinned Rattle commit and a small, reviewed patch stack. See [ROADMAP](light/docs/ROADMAP.md) and [CONTRIBUTING.md](CONTRIBUTING.md).

| Document | Purpose |
|---|---|
| [Rattle-Light guide](light/docs/RATTLE-LIGHT.md) | Install, commands, engines, supported target, build process |
| [Trust and security](light/docs/TRUST.md) | Exact meaning of unproved builds and release integrity |
| [Roadmap](light/docs/ROADMAP.md) | Milestones and candidates, including performance PRs |
| [Benchmarks](light/bench/README.md) | Workloads and measurement rules |
| [Contributing](CONTRIBUTING.md) | Evidence and review requirements |

## Status

The toolchain is implemented and has been validated end to end on the pinned base: the full compiler reaches a byte-identical fixed point, both engines produce byte-identical executables at dev, O3, and baseline, and the core-only package is roughly half the size of the full package. No performance claim is made beyond the published measurements, and no platform beyond Linux x86-64 AVX2 should be assumed.

Rattle itself remains a research preview, not security audited. Rattle-Light does not change that.

## License

Apache-2.0, matching Rattle. See [LICENSE](LICENSE) and [NOTICE](NOTICE).