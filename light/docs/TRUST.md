# Trust and security boundaries

## What Rattle-Light is

An unofficial distribution of Rattle with:

- a launcher;
- a lightweight compiler assembled from Rattle's own compiler modules;
- prebuilt standard-library artifacts;
- reproducible packaging and benchmark tooling.

## What every build means

`rattle-light build` writes an unproved executable. This is equivalent in trust to Rattle's `rattle build --unproved`.

- No source contract is checked.
- No AnTT proof is checked.
- No verdict is produced.
- Safe source can still compile to memory-unsafe code.
- No theorem covers the executable.

The launcher says `unproved` on every successful build to keep this fact visible. Scripts may suppress the message, but the semantics do not change.

## The lightweight compiler itself

`rattle-light-core` excludes the prover, AnTT facade, and proof-producing verdict path. It keeps const-evaluation support and shares the frontend and backend with full Rattle. Sharing code reduces drift; it does not validate the compiler.

The target can be built as a Rattle program, and its build process can be checked by the full toolchain. However:

- a verified compiler binary would not make its unproved outputs verified;
- the compiler's final executable is not itself covered by Rattle's bootstrap theorem;
- Rattle's trusted base includes AnTT, Rust, the reference frontend, semantics/models, and build scripts.

## Standard-library artifacts

The `.rti`, `.rtc`, `.rtg`, `.rts`, `.rtb`, and `.rto` files are build artifacts from Rattle's own compiler at the same pinned source revision and compiler identity.

They are not proof receipts. In particular:

- `.rti` and `.rtc` describe interfaces and layouts for compilation;
- `.rtg` carries exported generic and inline bodies;
- `.rts`, `.rtb`, and `.rto` carry compiled code used by unproved builds;
- none is a substitute for a verdict.

Do not mix artifacts from different compiler builds. The launcher checks presence, and Rattle's headers/version checks reject many mismatches, but release tooling must still verify the manifest and source commit.

## Release process

Protected release branches must:

1. Build from a tagged commit with clean provenance.
2. Build twice in separate checkout paths.
3. Compare compiler and library artifact hashes.
4. Run end-to-end tests in both resulting distributions.
5. Generate `manifest.json` and `SHA256SUMS` after all files are final.
6. Publish the source commit and exact build commands.
7. Sign the checksum file once a signing identity is established.
8. Never consume artifacts from untrusted pull requests.

A checksum detects accidental or malicious substitution only if the checksum itself comes from a trusted channel.

## Running untrusted programs

Rattle's own warning applies here: it is a research preview, not security audited. Rattle-Light's unproved builds are less trustworthy than proved builds, not more.

- Compile and run untrusted source only in a sandbox or disposable VM.
- Do not share AnTT/Bazel caches with untrusted jobs.
- Treat compiler, linker, and build-script inputs as trusted.
- Do not deploy Rattle-Light output where Rattle itself would be unsafe to deploy.

## Reporting security issues

For Rattle-Light packaging and launcher issues, use the repository's security policy. For Rattle or AnTT vulnerabilities, report them to the appropriate upstream project or vendor. Do not include secrets, private exploit code, or third-party target data in a public issue.

No Rattle-Light artifact should be represented as production-ready until that status is demonstrated and documented.