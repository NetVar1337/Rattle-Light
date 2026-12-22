# Contributing to Rattle-Light

Rattle-Light is a focused community distribution of Rattle. Contributions are welcome, including AI-assisted work, when they preserve the project's scope, trust boundaries, and evidence standards.

## Scope

Good fits:

- smaller or faster compiler/distribution work;
- reproducible builds and release verification;
- prebuilt standard-library packaging;
- compile-time, memory, startup, and benchmark work;
- correctness fixes with a reproducer;
- documentation that makes the proof boundary clearer.

Out of scope for this repository:

- a new programming-language implementation from scratch;
- a third package registry;
- broad unrelated ecosystem features;
- relicensing;
- unverified claims that a program or compiler is proved;
- patches that bypass Rattle's semantics or silently discard proof obligations.

## Before you start

1. Read `light/docs/RATTLE-LIGHT.md` and `light/docs/TRUST.md`.
2. Search existing issues and PRs.
3. For a large change, open an issue first with the intended scope and measurement.
4. Keep each PR to one coherent change.

## Evidence required

### Correctness changes

- A minimal reproducer, ideally added as a test.
- The expected and actual behavior.
- The exact source commit and compiler identity.
- Tests for the changed behavior and affected callers.

### Performance changes

- The workload and why it represents a real use.
- Exact compiler commands and commit.
- Host CPU, kernel, memory, thread count, and cache state.
- Raw samples, not only a headline percentage.
- Alternating A/B runs against the unmodified base, or an equivalent controlled method.
- Correctness/differential results for every affected path.

A number in a PR title is not evidence. If a result cannot be reproduced, the optimization can still be investigated, but the claim will not be published.

### Packaging/release changes

- `manifest.json` and `SHA256SUMS` updated by the packaging script.
- No absolute paths, hostnames, timestamps, or user-specific data in artifacts.
- A relocation test: the distribution must work after being moved.
- A test that a mismatched/missing artifact fails clearly.

## Build and test

The lightweight launcher and packaging scripts have tests that run without the full compiler:

```sh
light/tests/run.sh
```

To build the actual compiler and stdlib, follow `light/docs/RATTLE-LIGHT.md`. That path can take substantial time and memory. CI builds it for release changes.

## AI-assisted contributions

AI tools are allowed and often useful. The human submitter is responsible for:

- reviewing every line;
- verifying the claims;
- understanding the trust boundary;
- ensuring no secrets or unauthorized third-party code are included.

Mention the model or tool in the PR. Do not submit generated patches you cannot explain.

## Review process

- A maintainer checks scope, correctness, test evidence, and licensing.
- Performance work gets an independent reproduction before its numbers are accepted.
- Large security- or proof-relevant changes get extra review.
- A green CI run is necessary but not sufficient for compiler-internal changes.

Be direct, specific, and respectful. No harassment, discriminatory content, or attacks on upstream maintainers.