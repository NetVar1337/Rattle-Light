#!/usr/bin/env bash
# Copyright 2026 NetVar1337
# SPDX-License-Identifier: Apache-2.0
#
# Differential behavioral corpus: builds every self-contained first_programs source with both
# compiler engines at dev, O3, and baseline, then checks:
#   1. full/light executables are byte-identical for identical crate and output names,
#   2. stdout matches the checked-in expected.txt,
#   3. exactly the six documented programs panic, and no others do.
#
# The six panic programs are expected to exit nonzero after writing their normal stdout. Their
# panic text is not stable across paths, so only stdout is compared. This test proves behavioral
# parity of unproved builds, not program correctness.

set -euo pipefail

usage() {
    cat <<'EOF'
Usage: corpus.sh --full FILE --light FILE --library DIR [--work DIR]

  --full FILE      full compiler executable
  --light FILE     lightweight compiler executable
  --library DIR    prebuilt stdlib artifact directory (core.rti, ...)
  --work DIR       scratch directory (default: temporary directory)
  --rattle-dir DIR Rattle source tree (default: repository rattle/)
  -h, --help       show this help
EOF
}

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
root=$(CDPATH= cd -- "$script_dir/../.." && pwd -P)
rattle_dir=$root/rattle
full=
light=
library=
work=

while [ $# -gt 0 ]; do
    case $1 in
        --full) full=${2:?}; shift 2 ;;
        --light) light=${2:?}; shift 2 ;;
        --library) library=${2:?}; shift 2 ;;
        --work) work=${2:?}; shift 2 ;;
        --rattle-dir) rattle_dir=${2:?}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) printf 'corpus.sh: unknown option: %s\n' "$1" >&2; exit 2 ;;
    esac
done
[ -n "$full" ] && [ -n "$light" ] && [ -n "$library" ] || { usage >&2; exit 2; }
[ -x "$full" ] || { printf 'corpus.sh: full compiler missing: %s\n' "$full" >&2; exit 1; }
[ -x "$light" ] || { printf 'corpus.sh: light compiler missing: %s\n' "$light" >&2; exit 1; }
[ -f "$library/std.rti" ] || { printf 'corpus.sh: library missing: %s\n' "$library" >&2; exit 1; }
if [ -z "$work" ]; then
    work=$(mktemp -d "${TMPDIR:-/tmp}/rattle-light-corpus.XXXXXXXX")
    trap 'rm -rf "$work"' EXIT HUP INT TERM
fi
mkdir -p "$work"

pass=0
fail=0
ok() {
    pass=$((pass + 1))
    printf 'ok %d - %s\n' "$pass" "$1"
}
bad() {
    fail=$((fail + 1))
    printf 'not ok %d - %s\n' "$((pass + fail))" "$1"
}

# Documented in tests/first_programs/README.md.
panic_programs='bowling_night dungeon_crawl grocery_receipt matrix_product meter_ring_buffer weekly_timesheet'
is_panic_program() {
    case " $panic_programs " in
        *" $1 "*) return 0 ;;
        *) return 1 ;;
    esac
}

crate_args=()
for crate in core os access heap global alloc std; do
    crate_args+=("$crate=$library/$crate.rti")
done

for source in "$rattle_dir"/tests/first_programs/*/src/main.rt; do
    [ -f "$source" ] || continue
    name=$(basename "$(dirname "$(dirname "$source")")")
    expected=$rattle_dir/tests/first_programs/$name/expected.txt
    for level in dev release baseline; do
        level_args=()
        case $level in
            release) level_args=(-O3) ;;
            baseline) level_args=(--baseline) ;;
        esac
        for engine in full light; do
            compiler=$full
            [ "$engine" = light ] && compiler=$light
            outdir=$work/$engine/$level/$name
            mkdir -p "$outdir"
            "$compiler" build --unproved "${level_args[@]}" \
                --crate-name "$name" --output "$outdir/program" \
                --library-crates core,os,access,heap,global,alloc,std \
                "${crate_args[@]}" \
                "$name=$source,core,os,access,heap,global,alloc,std" \
                > "$outdir/build.out" 2> "$outdir/build.err" || {
                    bad "$name $level/$engine builds"
                    continue
                }
            ok "$name $level/$engine builds"
        done
        full_bin=$work/full/$level/$name/program
        light_bin=$work/light/$level/$name/program
        if [ -x "$full_bin" ] && [ -x "$light_bin" ]; then
            if cmp -s "$full_bin" "$light_bin"; then
                ok "$name $level full/light executable identity"
            else
                bad "$name $level full/light executable identity"
            fi
            run_status=0
            set +e
            "$light_bin" > "$work/light/$level/$name/stdout" 2> "$work/light/$level/$name/stderr"
            run_status=$?
            set -e
            if cmp -s "$expected" "$work/light/$level/$name/stdout"; then
                ok "$name $level stdout matches expected"
            else
                bad "$name $level stdout matches expected"
            fi
            if is_panic_program "$name"; then
                [ $run_status -ne 0 ] && ok "$name $level exits nonzero as documented" || bad "$name $level exits nonzero as documented"
                [ -s "$work/light/$level/$name/stderr" ] && ok "$name $level panic is reported" || bad "$name $level panic is reported"
            else
                [ $run_status -eq 0 ] && ok "$name $level exits zero" || bad "$name $level exits zero"
            fi
        fi
    done
done

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]