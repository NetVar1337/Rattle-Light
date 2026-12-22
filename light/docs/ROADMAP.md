# Rattle-Light roadmap

The goal is the smallest, fastest path from Rattle source to a trustworthy-by-construction build process, with proof tooling available separately. "Trustworthy-by-construction" describes the build and release process, not the correctness of unproved programs.

## Milestone 1: usable lightweight distribution

- [x] Pin and document the upstream source base.
- [x] Add `rattle-light` launcher with `build`, `run`, and `doctor`.
- [x] Build the standard library into relocatable artifacts.
- [x] Add `rattle-light-core`, built from Rattle's compiler modules without the prover.
- [x] Emit a deterministic manifest and checksums.
- [x] Offer a core-only distribution with no full compiler.
- [x] Add an end-to-end test script covering both engines, all optimization levels, and real
      expected outputs.
- [x] Build and test both compiler engines end to end on the pinned base.
- [x] Build the first Linux x86-64 archives with checksums and verified full/core output identity.
- [x] Publish cold-start and edit-to-binary benchmarks.

## Milestone 2: reproducibility and release engineering

- [x] Reproduce a complete distribution in two independent checkout directories.
- [x] Add CI that compares release trees rather than only checking that a build exits 0.
- [x] Document the compiler identity embedded in each artifact.
- [x] Add a release signing policy and signed checksums.
- [x] Add an SBOM/provenance statement for AnTT, the Rust toolchain, and build scripts.
- [x] Build a minimal container image without Bazel, Rust, or proof tooling.

## Milestone 3: compiler performance

- [x] Build a deterministic benchmark corpus: startup, hello world, large source, fanout, generics, large enums, and large switches.
- [x] Measure cold compile latency and peak RSS for both engines.
- [x] Measure warm/incremental edit-to-executable latency.
- [ ] Reproduce the promising upstream PR benchmarks independently.
- [ ] Import individual optimizations only when they pass correctness and performance gates.

Candidates, not yet adopted claims:

- [#259](https://github.com/anthropics/rattle/pull/259): interface emission for large crates.
- [#382](https://github.com/anthropics/rattle/pull/382): bootstrap planning/dispatch.
- [#1165](https://github.com/anthropics/rattle/pull/1165): crate-argument planning.
- [#1547](https://github.com/anthropics/rattle/pull/1547): adjacent-word load simplification.
- [#1548](https://github.com/anthropics/rattle/pull/1548): large-enum layout.
- [#1628](https://github.com/anthropics/rattle/pull/1628): assembler scratch allocation.
- [#220](https://github.com/anthropics/rattle/pull/220): spill-slot allocation and switch lowering.
- [#1605](https://github.com/anthropics/rattle/pull/1605): Stage 0 import resolution and 16 GiB documentation.

## Milestone 4: platforms

- [x] Linux x86-64 AVX2 release, support matrix, and CI.
- [ ] Linux ARM64 artifacts, only when a usable backend or trusted external compiler path exists.
- [ ] macOS ARM64 artifacts, after evaluating the community ports and their proof boundaries.
- [ ] x86-64-v2/baseline CPU compatibility, if there is demand and a correct runtime/backend path.
- [ ] Windows checkout support independently of native Windows compilation.

## Explicit non-goals

- Replacing Rattle's frontend or backend with a new compiler written from scratch.
- Claiming that `rattle-light-core` proves its own outputs.
- Building a third package registry.
- Merging unreviewed performance patches because their PR titles report large speedups.
- Relicensing away from Apache-2.0.
- Supporting untrusted production deployment before Rattle itself supports it.