#!/usr/bin/env bash
# Copyright 2026 NetVar1337
# SPDX-License-Identifier: Apache-2.0
#
# End-to-end validation with real Rattle compilers. This builds the standard library, packages a
# distribution, compiles test programs with both engines at every level, and checks outputs.
#
# It makes no proof claim. Every program built here is unproved.

set -euo pipefail

usage() {
    cat <<'EOF'
Usage: end-to-end.sh --compiler FILE --work DIR [OPTION]...

Required:
  --compiler FILE     full Rattle compiler (from this source tree)
  --work DIR          scratch directory for stdlib, package, and outputs

Options:
  --light-core FILE   lightweight compiler to test against the full one
  --rattle-dir DIR    Rattle source tree (default: repository rattle/)
  --skip-stdlib       reuse $WORK/stdlib instead of rebuilding it
  -h, --help          show this help

The script builds the standard library at O3 and baseline, packages it, runs doctor, compiles the
hello and bank examples at dev, O3, and baseline, and compares stdout with the checked-in expected
output. When --light-core is given, it also compares executable bytes with the full engine.
EOF
}

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
root=$(CDPATH= cd -- "$script_dir/../.." && pwd -P)
rattle_dir=$root/rattle
compiler=
light_core=
work=
skip_stdlib=no

while [ $# -gt 0 ]; do
    case $1 in
        --compiler) compiler=${2:?}; shift 2 ;;
        --light-core) light_core=${2:?}; shift 2 ;;
        --work) work=${2:?}; shift 2 ;;
        --rattle-dir) rattle_dir=${2:?}; shift 2 ;;
        --skip-stdlib) skip_stdlib=yes; shift ;;
        -h|--help) usage; exit 0 ;;
        *) printf 'end-to-end.sh: unknown option: %s\n' "$1" >&2; exit 2 ;;
    esac
done
[ -n "$compiler" ] && [ -n "$work" ] || { usage >&2; exit 2; }
[ -x "$compiler" ] || { printf 'end-to-end.sh: not executable: %s\n' "$compiler" >&2; exit 1; }
mkdir -p "$work"
work=$(CDPATH= cd -- "$work" && pwd -P)
stdlib=$work/stdlib

if [ "$skip_stdlib" = no ]; then
    rm -rf "$stdlib"
    "$root/light/scripts/build-stdlib-cli.sh" \
        --compiler "$compiler" \
        --rattle-dir "$rattle_dir" \
        --output "$stdlib" \
        --o3 --baseline
fi
"$root/light/scripts/build-stdlib-cli.sh" \
    --compiler "$compiler" \
    --rattle-dir "$rattle_dir" \
    --output "$stdlib" \
    --check

package_args=(
    --compiler "$compiler"
    --library "$stdlib"
    --output "$work/dist"
)
if [ -n "$light_core" ]; then
    [ -x "$light_core" ] || { printf 'end-to-end.sh: not executable: %s\n' "$light_core" >&2; exit 1; }
    package_args+=(--light-core "$light_core")
fi
rm -rf "$work/dist"
"$root/light/scripts/package.sh" "${package_args[@]}" > "$work/package.log"

export RATTLE_LIGHT_HOME=$work/dist
"$work/dist/bin/rattle-light" doctor > "$work/doctor.log"

pass=0
fail=0
ok() { pass=$((pass + 1)); printf 'ok %d - %s\n' "$pass" "$1"; }
not_ok() { fail=$((fail + 1)); printf 'not ok %d - %s\n' "$((pass + fail))" "$1" >&2; }

check_program() {
    name=$1
    source=$2
    expected=$3
    level_name=$4
    shift 4
    level_args=("$@")
    for engine in full ${light_core:+core}; do
        mkdir -p "$work/bin-$engine"
        # Same basename in each engine directory, so --crate-name and the executable name match.
        output=$work/bin-$engine/$name-$level_name
        if "$work/dist/bin/rattle-light" build --engine "$engine" "${level_args[@]}" \
            --output "$output" "$source" > "$work/build.log" 2>&1; then
            "$output" > "$output.actual" 2>&1 || true
            if cmp -s "$expected" "$output.actual"; then
                ok "$name $level_name ($engine) output"
            else
                not_ok "$name $level_name ($engine) output"
                diff -u "$expected" "$output.actual" || true
            fi
        else
            not_ok "$name $level_name ($engine) build"
            cat "$work/build.log" >&2
        fi
    done
    if [ -n "$light_core" ] && [ -f "$work/bin-full/$name-$level_name" ] && [ -f "$work/bin-core/$name-$level_name" ]; then
        if cmp -s "$work/bin-full/$name-$level_name" "$work/bin-core/$name-$level_name"; then
            ok "$name $level_name full and core executables are identical"
        else
            not_ok "$name $level_name full and core executables differ"
        fi
    fi
}

hello=$rattle_dir/tests/programs/hello/src/main.rt
hello_expected=$rattle_dir/tests/programs/hello/output
bank=$rattle_dir/tests/first_programs/bank/src/main.rt
bank_expected=$rattle_dir/tests/first_programs/bank/expected.txt

for spec in 'dev:' 'O3:--release' 'baseline:--baseline'; do
    name=${spec%%:*}
    flags=${spec#*:}
    # shellcheck disable=SC2086
    check_program hello "$hello" "$hello_expected" "$name" $flags
    # shellcheck disable=SC2086
    check_program bank "$bank" "$bank_expected" "$name" $flags
done

printf '\n%d passed, %d failed\n' "$pass" "$fail"
printf 'artifacts: %s\n' "$work/dist"
[ "$fail" -eq 0 ]