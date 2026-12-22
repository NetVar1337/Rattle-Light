# Security Policy

Rattle-Light is an unofficial distribution of a research-preview compiler. It is not security audited and must not be used for production verification or execution of untrusted code.

## Reporting a vulnerability

For vulnerabilities in:

- the `rattle-light` launcher;
- the packaging scripts;
- release manifests/checksums;
- the light compiler's integration of Rattle modules;

open a private GitHub security advisory if available, or contact the maintainer privately. Include the affected version/commit, reproduction, impact, and whether the issue is already public.

For vulnerabilities in Rattle, AnTT, the x86 model, or their proof semantics, report to the upstream project or its vendor. Do not assume a bug in Rattle-Light's wrapper is a bug in Rattle itself, or vice versa.

## Scope and boundaries

- Unproved output is explicitly outside any safety guarantee.
- The release process must not accept artifacts from untrusted PRs.
- Do not run untrusted Rattle or Rattle-Light programs outside a sandbox.
- Do not share AnTT or Bazel caches with untrusted jobs.
- Credentials and private test data must never be committed.

## Release integrity

Every release should contain `SOURCE_COMMIT`, `manifest.json`, and `SHA256SUMS`. Verify them, and verify any release signature once one is published. A checksum hosted beside a compromised artifact is not independent evidence of authenticity.

## Disclosure

Coordinate disclosure with the maintainer and, when relevant, upstream Rattle. Allow reasonable time for a fix before publishing details. Never test against third-party systems or production infrastructure without written authorization.