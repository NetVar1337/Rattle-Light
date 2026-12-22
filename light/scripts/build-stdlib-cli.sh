#!/usr/bin/env bash
# Copyright 2026 NetVar1337
# SPDX-License-Identifier: Apache-2.0
#
# Builds the seven standard-library crates using only the Rattle compiler. No Bazel, Cargo, AnTT, or
# Rust toolchain is needed. The artifacts are unproved build products; they contain no verdict.
#
# Dependency order, const-evaluation inputs, and library-crate lists mirror library/*/BUILD.bazel
# and Bazel's crate_words. `needs_type_depth` belongs to proof steps, so these source/object steps use
# the compiler's default depth exactly as Bazel's _run_source_step does.

set -euo pipefail

usage() {
    cat <<'EOF'
Usage: build-stdlib-cli.sh --compiler FILE --output DIR [OPTION]...

Required:
  --compiler FILE     Rattle compiler whose identity the artifacts will carry
  --output DIR        destination directory, created if absent

Options:
  --rattle-dir DIR    Rattle source directory (default: repository rattle/)
  --threads N         compiler threads per step (default: compiler's choice)
  --baseline          emit baseline objects as NAME.baseline.rto
  --o3                emit optimized library objects as NAME.rto and NAME.rts
  --check             verify required artifacts exist, do not rebuild
  -h, --help          show this help

Default output for every crate:
  NAME.rti   interface
  NAME.rtc   codegen interface (layouts)
  NAME.rtb   all bodies
  NAME.rtg   exported generic and inline bodies

With --baseline, NAME.rto (and a copy named NAME.baseline.rto) is also written. With --o3, NAME.rto
and NAME.rts are written.

The O3 library is what Rattle's rules link into unproved programs. Build it for a normal
Rattle-Light distribution. A --baseline-only library is useful for compiler tests.
EOF
}

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
rattle_dir=$(CDPATH= cd -- "$script_dir/../../rattle" && pwd -P)
compiler=
output=
threads=
want_baseline=no
want_o3=no
check_only=no

while [ $# -gt 0 ]; do
    case $1 in
        --compiler) compiler=${2:?}; shift 2 ;;
        --output) output=${2:?}; shift 2 ;;
        --rattle-dir) rattle_dir=${2:?}; shift 2 ;;
        --threads) threads=${2:?}; shift 2 ;;
        --baseline) want_baseline=yes; shift ;;
        --o3) want_o3=yes; shift ;;
        --check) check_only=yes; shift ;;
        -h|--help) usage; exit 0 ;;
        *) printf 'build-stdlib-cli.sh: unknown option: %s\n' "$1" >&2; exit 2 ;;
    esac
done

[ -n "$compiler" ] && [ -n "$output" ] || { usage >&2; exit 2; }
[ -f "$compiler" ] && [ -x "$compiler" ] || {
    printf 'build-stdlib-cli.sh: compiler is not executable: %s\n' "$compiler" >&2
    exit 1
}
[ -d "$rattle_dir/library/core/src" ] || {
    printf 'build-stdlib-cli.sh: Rattle source directory not found: %s\n' "$rattle_dir" >&2
    exit 1
}
mkdir -p "$output"
output=$(CDPATH= cd -- "$output" && pwd -P)
thread_args=()
if [ -n "$threads" ]; then
    case $threads in ''|*[!0-9]*|0) printf 'build-stdlib-cli.sh: bad thread count\n' >&2; exit 2 ;; esac
    thread_args=(--threads "$threads")
fi

# Topological order. Values are direct dependencies, including the implicit core dependency.
order=(core os access heap global alloc std)
# Direct dependencies in the exact order Bazel passes them: _defaults prepends core to each
# BUILD.bazel deps list.
declare -A deps source_of
deps[core]=
deps[os]=core
deps[access]=core,os
deps[heap]=core,access,os
deps[global]=core
deps[alloc]=core,global
deps[std]=core,access,alloc,global,heap,os
for name in "${order[@]}"; do
    source_of[$name]=library/$name/src/lib.rt
done

declare -A interface_of codegen_of bodies_of baseline_of o3_of

# The direct dependency flags for a crate. `--library-crates` names only this library crate, matching
# Bazel's crate_words for a //library package.
dependency_args() {
    local name=$1
    local dep index
    DIRECT_ARGS=()
    ALL_DEPS=()
    [ -z "${deps[$name]}" ] && return 0
    IFS=, read -ra direct <<< "${deps[$name]}"
    for dep in "${direct[@]}"; do
        [ -n "${interface_of[$dep]:-}" ] || {
            printf 'build-stdlib-cli.sh: %s needs unbuilt dependency %s\n' "$name" "$dep" >&2
            exit 1
        }
        DIRECT_ARGS+=(--interface "${interface_of[$dep]}" --codegen-interface "${codegen_of[$dep]}")
    done
    # Expand transitive dependencies in topological order.
    local candidate
    for candidate in "${order[@]}"; do
        [ "$candidate" = "$name" ] && break
        for dep in "${direct[@]}"; do
            if [ "$candidate" = "$dep" ] || [[ ",${deps[$dep]}," == *",$candidate,"* ]]; then
                ALL_DEPS+=("$candidate")
                break
            fi
        done
    done
    return 0
}

for name in "${order[@]}"; do
    dependency_args "$name"
    # Bazel's crate_words for a library names only the library crate itself. Its dependencies are
    # already-built libraries and are identified by their interfaces.
    common=(
        --crate-name "$name"
        --library-crates "$name"
        "${thread_args[@]}"
    )
    source_file="$rattle_dir/${source_of[$name]}"
    [ -f "$source_file" ] || {
        printf 'build-stdlib-cli.sh: source not found: %s\n' "$source_file" >&2
        exit 1
    }

    if [ "$check_only" = yes ]; then
        for extension in rti rtc rtb rtg; do
            [ -f "$output/$name.$extension" ] || {
                printf 'build-stdlib-cli.sh: missing %s.%s\n' "$name" "$extension" >&2
                exit 1
            }
        done
        interface_of[$name]=$output/$name.rti
        codegen_of[$name]=$output/$name.rtc
        bodies_of[$name]=$output/$name.rtb
        continue
    fi

    printf '  %-7s interface\n' "$name"
    "$compiler" interface "${common[@]}" "${DIRECT_ARGS[@]}" \
        --output "$output/$name.rti" \
        --codegen-output "$output/$name.rtc" \
        "$source_file"

    # The codegen interfaces of direct dependencies are already in DIRECT_ARGS. Rattle's
    # `const_eval` steps additionally read them for constant layouts; interface/bodies consume them
    # through the same arguments, so one set is sufficient.
    printf '  %-7s bodies\n' "$name"
    "$compiler" bodies "${common[@]}" "${DIRECT_ARGS[@]}" \
        --output "$output/$name.rtb" \
        --export-output "$output/$name.rtg" \
        "$source_file"

    interface_of[$name]=$output/$name.rti
    codegen_of[$name]=$output/$name.rtc
    bodies_of[$name]=$output/$name.rtb

    if [ "$want_baseline" = yes ]; then
        printf '  %-7s baseline object\n' "$name"
        "$compiler" object "${common[@]}" "${DIRECT_ARGS[@]}" --baseline \
            --output "$output/$name.baseline.rto" \
            "$source_file"
        # `rattle build --baseline` resolves a prebuilt crate's .rto beside its .rti.
        cp "$output/$name.baseline.rto" "$output/$name.rto"
        baseline_of[$name]=$output/$name.baseline.rto
    fi

    if [ "$want_o3" = yes ]; then
        printf '  %-7s O3 object\n' "$name"
        object_inputs=("$output/$name.rtb")
        # Bazel passes bodies_below as a postorder depset. Reproduce that traversal so the object
        # step sees dependencies in the same order.
        ORDERED_BODIES=()
        declare -A seen_bodies=()
        collect_bodies() {
            local parent=$1 dep
            [ -n "${deps[$parent]}" ] || return 0
            local direct_list=()
            IFS=, read -ra direct_list <<< "${deps[$parent]}"
            for dep in "${direct_list[@]}"; do
                [ -n "${seen_bodies[$dep]:-}" ] && continue
                seen_bodies[$dep]=1
                collect_bodies "$dep"
                ORDERED_BODIES+=("${bodies_of[$dep]}")
            done
        }
        collect_bodies "$name"
        for body in "${ORDERED_BODIES[@]}"; do
            [ -n "$body" ] && [ -f "$body" ] || {
                printf 'build-stdlib-cli.sh: %s needs a missing dependency body: %s\n' "$name" "$body" >&2
                exit 1
            }
            object_inputs+=("$body")
        done
        "$compiler" object "${common[@]}" -O3 \
            --output "$output/$name.rto" \
            "${object_inputs[@]}"
        cp "$output/$name.rto" "$output/$name.rts"
        o3_of[$name]=$output/$name.rto
    fi
done

if [ "$check_only" = yes ]; then
    printf 'standard-library artifacts present in %s\n' "$output"
else
    printf 'standard-library artifacts written to %s\n' "$output"
fi
printf 'unproved build artifacts; no verdict covers them\n'