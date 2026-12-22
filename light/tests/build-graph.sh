#!/usr/bin/env bash
# Copyright 2026 NetVar1337
# SPDX-License-Identifier: Apache-2.0
#
# Verifies the lightweight compiler's Bazel dependency closure never reaches AnTT, the prover,
# logic checking, or their build artifacts. The full compiler must keep them.

set -euo pipefail

here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
rattle_dir=$(CDPATH= cd -- "$here/../../rattle" && pwd -P)
bazel=${BAZEL:-bazel}

command -v "$bazel" >/dev/null 2>&1 || {
    printf 'build-graph.sh: Bazel not found: %s\n' "$bazel" >&2
    exit 1
}
cd "$rattle_dir"

has_path() {
    "$bazel" query "$1" 2>/dev/null | grep -v '^Loading:' | grep -q .
}

for target in //compiler/antt:antt //compiler/proving/prover //compiler/proving/goals //compiler/proving/known-logic:known_logic //compiler/proving/statements; do
    if has_path "somepath(//compiler/cli/rattle:rattle_light_core, $target)"; then
        printf 'not ok - light compiler must not depend on %s\n' "$target" >&2
        exit 1
    fi
    printf 'ok - light compiler has no path to %s\n' "$target"
done

if ! has_path 'somepath(//compiler/cli/rattle:rattle, //compiler/antt:antt)'; then
    printf 'not ok - full compiler lost its AnTT path\n' >&2
    exit 1
fi
printf 'ok - full compiler retains AnTT\n'

if ! has_path 'somepath(//compiler/cli/rattle:rattle_light_core, //compiler/interpreter)'; then
    printf 'not ok - light compiler lost const evaluation\n' >&2
    exit 1
fi
printf 'ok - light compiler retains const evaluation\n'

printf 'build graph isolation verified\n'