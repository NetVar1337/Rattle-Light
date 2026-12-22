#!/usr/bin/env bash
# Copyright 2026 NetVar1337
# SPDX-License-Identifier: Apache-2.0
#
# Builds //compiler/cli/rattle:rattle_light_core with a full Rattle compiler, without a separate
# bootstrap installation. The resulting compiler is unproved: its own build checks no proof.

set -euo pipefail

usage() {
    cat <<'EOF'
Usage: build-light-compiler.sh --compiler FILE --output FILE [OPTION]...

Required:
  --compiler FILE     full Rattle compiler used to build the lightweight target
  --output FILE       destination executable

Options:
  --rattle-dir DIR    Rattle source directory (default: repository rattle/)
  --bazel FILE        Bazel or Bazelisk executable (default: bazel on PATH)
  -h, --help          show this help

The build uses the same compiler identity for the tool and the target. Use the same compiler to
build the standard library (`build-stdlib-cli.sh`) and package both into one distribution.
EOF
}

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
rattle_dir=$(CDPATH= cd -- "$script_dir/../../rattle" && pwd -P)
compiler=
output=
bazel=bazel

while [ $# -gt 0 ]; do
    case $1 in
        --compiler) compiler=${2:?}; shift 2 ;;
        --output) output=${2:?}; shift 2 ;;
        --rattle-dir) rattle_dir=${2:?}; shift 2 ;;
        --bazel) bazel=${2:?}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) printf 'build-light-compiler.sh: unknown option: %s\n' "$1" >&2; exit 2 ;;
    esac
done

[ -n "$compiler" ] && [ -n "$output" ] || { usage >&2; exit 2; }
[ -f "$compiler" ] && [ -x "$compiler" ] || {
    printf 'build-light-compiler.sh: compiler is not executable: %s\n' "$compiler" >&2
    exit 1
}
command -v "$bazel" >/dev/null 2>&1 || {
    printf 'build-light-compiler.sh: Bazel not found: %s\n' "$bazel" >&2
    exit 1
}
mkdir -p "$(dirname "$output")"

cd "$rattle_dir"
"$bazel" build --//bazel:rattle="$compiler" //compiler/cli/rattle:rattle_light_core

artifact=$rattle_dir/bazel-bin/compiler/cli/rattle/rattle_light_core
[ -f "$artifact" ] && [ -x "$artifact" ] || {
    printf 'build-light-compiler.sh: Bazel did not produce %s\n' "$artifact" >&2
    exit 1
}
cp "$artifact" "$output"
chmod 755 "$output"

# A minimal sanity check. It proves only that the executable starts and prints its usage.
"$output" --help > /dev/null
printf 'lightweight compiler written to %s\n' "$output"
printf 'unproved build artifact; no verdict covers it\n'