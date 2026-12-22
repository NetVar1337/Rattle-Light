#!/usr/bin/env bash
# Copyright 2026 NetVar1337
# SPDX-License-Identifier: Apache-2.0
#
# Builds two Rattle-Light distributions from two independent artifact sets and compares every byte.
# A matching checksum proves that the inputs and packaging are deterministic. It does not prove that
# the compiler or its output is correct.

set -euo pipefail

usage() {
    cat <<'EOF'
Usage: check-reproducible.sh --compiler-a FILE --compiler-b FILE \
                             --library-a DIR --library-b DIR [OPTION]...

Required:
  --compiler-a FILE   compiler from build A
  --compiler-b FILE   compiler from build B
  --library-a DIR     standard-library artifacts from build A
  --library-b DIR     standard-library artifacts from build B

Options:
  --light-core-a FILE lightweight compiler from build A
  --light-core-b FILE lightweight compiler from build B
  --source-commit REV source revision recorded in both manifests
  --version VERSION   version recorded in both manifests (default: reproducibility-test)
  --work DIR          work directory (default: a temporary directory)
  -h, --help          show this help

The script packages both inputs with package.sh and compares the resulting trees. It exits nonzero
if any byte differs. It does not build Rattle itself.
EOF
}

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
compiler_a=
compiler_b=
library_a=
library_b=
light_core_a=
light_core_b=
source_commit=
version=reproducibility-test
work=

while [ $# -gt 0 ]; do
    case $1 in
        --compiler-a) compiler_a=${2:?}; shift 2 ;;
        --compiler-b) compiler_b=${2:?}; shift 2 ;;
        --library-a) library_a=${2:?}; shift 2 ;;
        --library-b) library_b=${2:?}; shift 2 ;;
        --light-core-a) light_core_a=${2:?}; shift 2 ;;
        --light-core-b) light_core_b=${2:?}; shift 2 ;;
        --source-commit) source_commit=${2:?}; shift 2 ;;
        --version) version=${2:?}; shift 2 ;;
        --work) work=${2:?}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) printf 'check-reproducible.sh: unknown option: %s\n' "$1" >&2; exit 2 ;;
    esac
done

[ -n "$compiler_a" ] && [ -n "$compiler_b" ] && [ -n "$library_a" ] && [ -n "$library_b" ] || {
    usage >&2
    exit 2
}
if [ -z "$source_commit" ]; then
    source_commit=$(git -C "$script_dir/../../.." rev-parse HEAD 2>/dev/null || printf 'unknown')
fi
if [ -z "$work" ]; then
    work=$(mktemp -d "${TMPDIR:-/tmp}/rattle-light-repro.XXXXXXXX")
    trap 'rm -rf "$work"' EXIT HUP INT TERM
else
    mkdir -p "$work"
fi

common=(
    --source-commit "$source_commit"
    --version "$version"
    --skip-verify
)
args_a=(--compiler "$compiler_a" --library "$library_a" "${common[@]}")
args_b=(--compiler "$compiler_b" --library "$library_b" "${common[@]}")
if [ -n "$light_core_a" ]; then args_a+=(--light-core "$light_core_a"); fi
if [ -n "$light_core_b" ]; then args_b+=(--light-core "$light_core_b"); fi

"$script_dir/package.sh" "${args_a[@]}" --output "$work/a" > "$work/a.log"
"$script_dir/package.sh" "${args_b[@]}" --output "$work/b" > "$work/b.log"

if diff -r "$work/a" "$work/b" > "$work/diff"; then
    printf 'reproducible: every file matches\n'
    (cd "$work/a" && sha256sum -c SHA256SUMS > /dev/null)
    printf 'checksums: verified\n'
    exit 0
fi

printf 'NOT reproducible: distributions differ\n' >&2
cat "$work/diff" >&2
exit 1