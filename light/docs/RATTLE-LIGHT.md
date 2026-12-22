# Rattle-Light

Rattle-Light is the short path from Rattle source to an x86-64 Linux executable. It uses Rattle's real frontend, build driver, linker, and code generators, and ships the standard library as prebuilt artifacts. It does not require Bazel, Rust, AnTT, or a compiler bootstrap on the user's machine.

Rattle-Light is an unofficial community distribution of [Rattle](https://github.com/anthropics/rattle), not an Anthropic product. It tracks a pinned upstream commit and a small, reviewed patch set.

## The important boundary

**Every Rattle-Light build is unproved.**

Rattle-Light checks no contracts, proofs, logic libraries, or verdicts. It can build both `.rt` files and Rust-dialect `.rs` files, but successful compilation says only that the compiler produced an executable. It does **not** establish:

- memory safety;
- absence of undefined behavior;
- panic freedom or termination;
- correctness against a specification; or
- security for deployment.

This follows Rattle's own `build --unproved` semantics. Rattle's threat model explicitly warns that unproved builds can corrupt memory even when the source uses only safe constructs. Run untrusted programs in a sandbox.

Use full `rattle` with its proof pipeline when the result needs a verdict.

## Install a release

A distribution contains:

```text
bin/rattle-light          # the command
bin/rattle                # full compiler (omitted from core-only packages)
bin/rattle-light-core     # lightweight compiler, when included
ENGINE                    # default engine, present in core-only packages
lib/rattle-light/x86_64-linux/
                          # prebuilt standard-library artifacts
manifest.json             # deterministic artifact inventory
SHA256SUMS                # checksums for every shipped file
SOURCE_COMMIT             # exact source revision
LICENSE, NOTICE
```

Verify the archive before unpacking:

```sh
sha256sum -c SHA256SUMS
```

Then:

```sh
rattle-light doctor
rattle-light build examples/hello/src/main.rt -o hello
./hello
```

`doctor` checks the host kernel, architecture, AVX2 support, compiler executables, and library artifacts. It does not establish that the compiler is trustworthy.

## Commands

```sh
rattle-light build [OPTION]... SOURCE
rattle-light run [OPTION]... SOURCE [-- PROGRAM_ARGUMENT...]
rattle-light doctor [--json]
rattle-light version
rattle-light init [DIRECTORY]
rattle-light watch [OPTION]... SOURCE
rattle-light component list|path|install [OPTION]...
rattle-light full [ARGUMENT]...
rattle-light test|prove [ARGUMENT]...
```

Build options:

| Option | Meaning |
|---|---|
| `-o`, `--output FILE` | Output executable. Defaults to the source file's stem. |
| `--crate-name NAME` | Crate identifier when the output name is not a valid one. |
| `--release`, `-O3` | Optimize the program's own code with Rattle's O3 backend. |
| `--baseline` | Use the baseline generator. Intended for compiler testing and bootstrapping. |
| `--no-std` | Link only `core`, with no standard library. |
| `--threads N` | Compiler worker count. |
| `--target TARGET` | Artifact target. Currently only `x86_64-linux`. |
| `--engine full|core` | Select the compiler engine when both are installed. |
| `--json` | Emit a machine-readable result with `ok`, output, crate, engine, and `proved: false`. |
| `--print-command` | Print the compiler command without running it. |

The default engine is `core` whenever the distribution contains `rattle-light-core`. Select `full` explicitly when needed:

```sh
rattle-light build --engine full app.rt -o app
```

The full compiler remains available through `rattle-light full`, `rattle-light test`, and `rattle-light prove`. Core-only distributions do not contain a full compiler.

The launcher writes the executable beside its destination and installs it atomically, so a failed build does not leave a partial executable.

## Components

A distribution can be installed as components instead of one archive:

- `launcher`: launcher, documentation, manifests, and trust metadata.
- `compiler-light`: the lightweight compiler.
- `stdlib-dev`: interfaces, exports, and dev objects needed for normal builds.
- `stdlib-o3`: O3 bodies installed on demand for `--release`.
- `stdlib-baseline`: baseline objects installed on demand for `--baseline`.
- `compiler-full`: optional full compiler for proof tooling.

The default install is `launcher`, `compiler-light`, and `stdlib-dev`. `components.sh` writes a deterministic `components.json` and `components.tsv`; `install.sh` verifies SHA-256 before extraction and rejects path traversal, links, and special files.

```sh
# Default install.
./install.sh --manifest components.tsv --prefix ~/.local/rattle-light

# Add O3 objects later.
~/.local/rattle-light/bin/rattle-light component install --components stdlib-o3
```

The component manifest records the download URL for each archive. `rattle-light component install` uses `$RATTLE_LIGHT_BASE_URL` or the recorded URL, verifies the checksum, and installs into the current prefix.

## Project commands

`rattle-light init` creates a minimal `src/main.rt` and `rattle-light.json`.

`rattle-light build --json` prints one JSON result. `rattle-light doctor --json` reports machine-readable checks and the selected engine. Both preserve the same unproved status as text output.

`rattle-light watch` invokes the compiler's own `--watch` mode. It is a long-lived process that reparses the source and patches the executable on changes; use Ctrl-C to stop.

## Measured sizes

Measured on the pinned base with the final stage-4/stage-5 compiler:

| Artifact | Bytes |
|---|---:|
| Full compiler `bin/rattle` | 111,869,888 |
| Lightweight compiler `bin/rattle-light-core` | 25,254,856 |
| Standard library artifacts | 92,102,137 |
| Full distribution (both engines) | 229,288,794 |
| Core-only distribution | 117,419,591 |
| Core-only `.tar.gz` | 33 MiB |
| Full `.tar.gz` | 77 MiB |

The core-only package is 51.2% of the full package's bytes. These are point-in-time measurements,
not a promise about future versions.

## Supported target

The first target is:

- Linux
- x86-64
- AVX2, corresponding to Rattle's `x86-64-v3` processor model

Linux is required because Rattle's executable format and system-call layer are Linux-specific. AVX2 is required because the compiler defaults to `x86-64-v3`. An AVX-512 target exists in Rattle, but Rattle-Light does not enable it by default.

Unsupported at this stage:

- macOS and Windows
- ARM64 and other architectures
- glibc or dynamically linked Rattle executables
- GPU/device targets
- proved builds

See `docs/TARGET_SUPPORT.md` for the platform roadmap.

## Engines

### `full`

Rattle's complete compiler. In Rattle-Light it is invoked only through `build --unproved`, so the proof modules linked into the executable are not used for user builds.

### `core`

The lightweight compiler is built from Rattle's own compiler sources:

- `compiler/cli/rattle/src/build.rt` for whole-program builds and incremental builds;
- the real `driver`, `resolve`, `elaborate`, `lower`, and backend crates;
- all three code generators: baseline, dev, and O3;
- the real linker and runtime;
- the const-evaluation support needed to compile ordinary Rattle and Rust-dialect programs.

It excludes:

- the AnTT facade;
- the prover and proof-checking steps;
- logic checking;
- the proof-producing verdict path.

The compiler's source identity covers the full compiler source set, so artifacts written by the
full and lightweight compilers remain interchangeable. That identity is a build-time dependency,
not a claim that proof code is linked into the lightweight executable.

The entry point is `rattle/compiler/cli/rattle/src/light.rt`, and the Bazel target is `//compiler/cli/rattle:rattle_light_core`. It imports the same module files as the full compiler, so there is one build/backend implementation, not a fork of the compiler internals.

The lightweight compiler does not make user programs safe or proved. It has the same unproved semantics as `rattle build --unproved`.

## Reproducibility

Rattle's fixed-point bootstrap is the deepest reproducibility check: stages 4 and 5 must match byte for byte. Rattle-Light adds distribution-level checks:

1. `SOURCE_COMMIT` names the source revision.
2. `manifest.json` lists every executable and library artifact with its size and SHA-256.
3. `SHA256SUMS` covers every shipped file.
4. Release builds are produced in two independent checkout directories and compared.
5. The compiler identity embedded in library artifacts must match the compiler in the same distribution.

A matching checksum proves artifact identity, not correctness. Rattle's trusted base still includes AnTT, the Rust toolchain used for bootstrapping, the reference frontend, MIR and x86/Linux models, shell tooling, and the unverified final `rattle` executable.

## Performance claims

Rattle-Light targets compile latency, startup time, memory use, and distribution size. It does not claim that every workload compiles faster, or that its output runs faster, without a published measurement.

Benchmarks live under `light/bench/`. Every report must state:

- exact source commit and compiler identity;
- compiler command and optimization level;
- host CPU, kernel, and memory;
- cache state and thread count;
- raw samples and the comparison baseline.

Compiler speed and generated-code speed are reported separately.

## Continuous integration

Two workflows serve different needs:

- **Rattle-Light fast checks** run on every push/PR: shell syntax, ShellCheck, offline launcher and
  packaging tests, Bazel target loading, and trust-boundary checks.
- **Rattle-Light compiler integration** is manual and targets a self-hosted Linux x86-64 AVX2 runner.
  It can bootstrap the compiler, build the lightweight target, build the stdlib, run end-to-end
  tests, compare full/core outputs, and check reproducibility.

The integration workflow is intentionally manual. GitHub-hosted runners do not match Rattle's
memory, disk, CPU, or time requirements.

## Building the distribution

From a checkout with a compiler already built:

```sh
# Build or obtain the full compiler and its 7 standard-library crates.
light/scripts/build-stdlib-cli.sh \
    --compiler rattle/build/rattle \
    --output build/rattle-light-stdlib \
    --o3

# Build the lightweight compiler with Bazel.
light/scripts/build-light-compiler.sh \
    --compiler rattle/build/rattle \
    --output build/rattle-light-core

# Assemble a relocatable tree.
# Full distribution: both engines.
light/scripts/package.sh \
    --compiler rattle/build/rattle \
    --light-core build/rattle-light-core \
    --library build/rattle-light-stdlib \
    --output dist/rattle-light-0.1.0-dev-x86_64-linux

# Smallest distribution: lightweight engine only, no full compiler.
light/scripts/package.sh \
    --light-core build/rattle-light-core \
    --library build/rattle-light-stdlib \
    --core-only \
    --output dist/rattle-light-core-0.1.0-dev-x86_64-linux
```

The packages must come from the same source revision and compiler identity. Do not mix a compiler from one build with library artifacts from another.

For a two-directory reproducibility check:

```sh
light/scripts/check-reproducible.sh \
    --compiler-a /path/to/first/rattle \
    --compiler-b /path/to/second/rattle \
    --library-a /path/to/first/stdlib \
    --library-b /path/to/second/stdlib
```

## License

Rattle-Light's additions are Apache-2.0, like Rattle. See `LICENSE` and `NOTICE`. The compiler source and standard library remain Anthropic PBC's Apache-2.0 work; the lightweight target is a community addition.