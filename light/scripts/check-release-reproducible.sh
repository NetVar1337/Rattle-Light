#!/usr/bin/env bash
# Copyright 2026 NetVar1337
# SPDX-License-Identifier: Apache-2.0
#
# Reproduces a release from two independent checkout directories using the same toolchain and
# compares every artifact. Source paths must not leak into archives, manifests, or checksums.

set -euo pipefail

usage() {
    cat <<'USAGE'
Usage: check-release-reproducible.sh --repo DIR --compiler FILE --light FILE --library DIR [OPTION]...

  --repo DIR       repository containing light/scripts
  --compiler FILE  full compiler (may be a copy; identity is checked separately)
  --light FILE     lightweight compiler
  --library DIR    stdlib artifact directory
  --work DIR       scratch directory (default: temporary)
  -h, --help       show this help

Builds twice from two checkout copies with different absolute paths, then requires every file in
the release trees to match byte for byte.
USAGE
}

repo=
compiler=
light=
library=
work=
while [ $# -gt 0 ]; do
    case $1 in
        --repo) repo=${2:?}; shift 2 ;;
        --compiler) compiler=${2:?}; shift 2 ;;
        --light) light=${2:?}; shift 2 ;;
        --library) library=${2:?}; shift 2 ;;
        --work) work=${2:?}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) printf 'check-release-reproducible.sh: unknown option: %s\n' "$1" >&2; exit 2 ;;
    esac
done
[ -n "$repo" ] && [ -n "$compiler" ] && [ -n "$light" ] && [ -n "$library" ] || { usage >&2; exit 2; }
[ -x "$compiler" ] && [ -x "$light" ] && [ -d "$library" ] || {
    printf 'check-release-reproducible.sh: toolchain or library missing\n' >&2; exit 1;
}
if [ -z "$work" ]; then
    work=$(mktemp -d "${TMPDIR:-/tmp}/rattle-light-release-repro.XXXXXXXX")
    trap 'rm -rf "$work"' EXIT HUP INT TERM
fi
mkdir -p "$work"
repo=$(CDPATH= cd -- "$repo" && pwd -P)

for checkout in one two; do
    mkdir -p "$work/$checkout/rattle/compiler/cli"
    cp -a "$repo/light" "$work/$checkout/"
    cp -a "$repo/rattle/compiler/cli/light" "$work/$checkout/rattle/compiler/cli/"
    cp "$repo/LICENSE" "$repo/NOTICE" "$repo/README.md" "$repo/CONTRIBUTING.md" "$repo/SECURITY.md" "$work/$checkout/"
    "$work/$checkout/light/scripts/package.sh" \
        --compiler "$compiler" \
        --light-core "$light" \
        --library "$library" \
        --output "$work/$checkout/dist" \
        --source-commit reproducible \
        --version 0.0.0-repro > "$work/$checkout/package.log"
    "$work/$checkout/light/scripts/release.sh" \
        --dist "$work/$checkout/dist" \
        --output "$work/$checkout/release" \
        --version 0.0.0-repro \
        --source-commit reproducible > "$work/$checkout/release.log"
done

diff -r "$work/one/release" "$work/two/release" > "$work/diff" || {
    printf 'release trees differ:\n' >&2
    cat "$work/diff" >&2
    exit 1
}
printf 'reproducible: every release file matches across independent checkouts\n'
