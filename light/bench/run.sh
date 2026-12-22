#!/usr/bin/env bash
# Copyright 2026 NetVar1337
# SPDX-License-Identifier: Apache-2.0
#
# Reproducible Rattle-Light benchmark harness. It records raw samples and never prints a speedup
# unless both commands were measured on the same host in alternating order.

set -euo pipefail

usage() {
    cat <<'EOF'
Usage: run.sh --rattle-light FILE --output DIR [OPTION]...

Required:
  --rattle-light FILE   launcher or compiler wrapper to benchmark
  --output DIR           output directory for generated workloads and JSONL results

Options:
  --compiler FILE        full Rattle compiler for comparison
  --rattle-dir DIR       Rattle source tree (default: repository rattle/)
  --runs N               timed runs per arm (default: 5)
  --warmups N            untimed runs per arm (default: 1)
  --workloads LIST       comma-separated: hello,large,fanout,enum,fib (default: all)
  --engine ENGINE        engine for the launcher (default: the package's default)
  --cpu N                pin to a logical CPU when taskset is available
  -h, --help             show this help

Results are JSON Lines. One record holds the command, every sample, min/median/max wall time,
and peak RSS when /usr/bin/time is available. Generated workloads are deterministic.
EOF
}

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
root=$(CDPATH= cd -- "$script_dir/../.." && pwd -P)
rattle_dir=$root/rattle
rattle_light=
compiler=
output=
runs=5
warmups=1
workloads=hello,large,fanout,enum,fib
engine=
cpu=

while [ $# -gt 0 ]; do
    case $1 in
        --rattle-light) rattle_light=${2:?}; shift 2 ;;
        --compiler) compiler=${2:?}; shift 2 ;;
        --output) output=${2:?}; shift 2 ;;
        --rattle-dir) rattle_dir=${2:?}; shift 2 ;;
        --runs) runs=${2:?}; shift 2 ;;
        --warmups) warmups=${2:?}; shift 2 ;;
        --workloads) workloads=${2:?}; shift 2 ;;
        --engine) engine=${2:?}; shift 2 ;;
        --cpu) cpu=${2:?}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) printf 'run.sh: unknown option: %s\n' "$1" >&2; exit 2 ;;
    esac
done
[ -n "$rattle_light" ] && [ -n "$output" ] || { usage >&2; exit 2; }
case $runs in ''|*[!0-9]*|0) printf 'run.sh: --runs must be positive\n' >&2; exit 2 ;; esac
case $warmups in ''|*[!0-9]*) printf 'run.sh: --warmups must be nonnegative\n' >&2; exit 2 ;; esac
[ -f "$rattle_light" ] || { printf 'run.sh: not found: %s\n' "$rattle_light" >&2; exit 1; }
mkdir -p "$output/workloads" "$output/bin"
output=$(CDPATH= cd -- "$output" && pwd -P)
results=$output/results.jsonl
: > "$results"

if [ -n "$cpu" ]; then
    command -v taskset >/dev/null 2>&1 || { printf 'run.sh: taskset not available\n' >&2; exit 1; }
    prefix=(taskset -c "$cpu")
else
    prefix=()
fi

# Each workload writes deterministic source and, where useful, a checksum of the generated program.
generate_workload() {
    name=$1
    dir=$output/workloads/$name
    mkdir -p "$dir"
    case $name in
        hello)
            cat > "$dir/main.rt" <<'RS'
#![dialect(Rust)]
fn main() {
    println!("hello from rattle-light");
}
RS
            ;;
        large)
            python3 - "$dir/main.rt" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
lines = ['#![dialect(Rust)]', 'fn main() {']
lines.append('    let mut x: u64 = 0;')
for i in range(20000):
    lines.append(f'    x = x.wrapping_add({i}u64).wrapping_mul(3);')
lines.append('    println!("{x}");')
lines.append('}')
p.write_text('\n'.join(lines) + '\n')
PY
            ;;
        fanout)
            python3 - "$dir" <<'PY'
from pathlib import Path
import sys
d = Path(sys.argv[1])
(d / 'main.rt').write_text('#![dialect(Rust)]\n' + ''.join(f'mod m{i};\n' for i in range(512)) + 'fn main() { println!("{}", m0::f() + m511::f()); }\n')
for i in range(512):
    (d / f'm{i}.rt').write_text(f'pub fn f() -> u64 {{ {i} }}\n')
PY
            ;;
        enum)
            python3 - "$dir/main.rt" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
variants = ', '.join(f'V{i} = {i}' for i in range(2048))
p.write_text(f'''#![dialect(Rust)]
#[repr(u32)]
enum Large {{ {variants} }}
fn main() {{
    let x = Large::V2047;
    println!("{{}}", x as u32);
}}
''')
PY
            ;;
        fib)
            cat > "$dir/main.rt" <<'RS'
#![dialect(Rust)]
fn fib(n: u64) -> u64 {
    if n < 2 { n } else { fib(n - 1) + fib(n - 2) }
}
fn main() {
    println!("{}", fib(30));
}
RS
            ;;
        *) printf 'run.sh: unknown workload: %s\n' "$name" >&2; exit 2 ;;
    esac
}

measure() {
    label=$1
    command_json=$2
    shift 2
    times_file=$output/.times
    rss_file=$output/.rss
    : > "$times_file"
    : > "$rss_file"
    i=0
    while [ $i -lt $((warmups + runs)) ]; do
        out=$output/bin/bench-output
        rm -f "$out" "$out.time"
        start=$(python3 -c 'import time; print(time.monotonic_ns())')
        if [ -x /usr/bin/time ]; then
            "${prefix[@]}" /usr/bin/time -f '%M' -o "$out.rss" "$@" > "$out.stdout" 2> "$out.stderr" || {
                status=$?
                printf 'benchmark command failed (%s): %s\n' "$label" "$*" >&2
                cat "$out.stderr" >&2
                exit $status
            }
        else
            "${prefix[@]}" "$@" > "$out.stdout" 2> "$out.stderr" || {
                status=$?
                printf 'benchmark command failed (%s): %s\n' "$label" "$*" >&2
                cat "$out.stderr" >&2
                exit $status
            }
        fi
        end=$(python3 -c 'import time; print(time.monotonic_ns())')
        elapsed=$(( (end - start) / 1000000 ))
        if [ $i -ge "$warmups" ]; then
            printf '%s\n' "$elapsed" >> "$times_file"
            if [ -f "$out.rss" ]; then cat "$out.rss" >> "$rss_file"; fi
            cat "$out.stdout" > "$output/.last-stdout"
        fi
        rm -f "$out"
        i=$((i + 1))
    done
    samples=$(paste -sd, "$times_file")
    summary=$(python3 - "$times_file" "$rss_file" "$label" "$command_json" "$output/.last-stdout" <<'PY'
import json, sys
from pathlib import Path
times = [int(x) for x in Path(sys.argv[1]).read_text().split()]
rss = [int(x) for x in Path(sys.argv[2]).read_text().split()] if Path(sys.argv[2]).exists() else []
def stats(xs):
    if not xs: return None
    ys = sorted(xs)
    n = len(ys)
    median = ys[n//2] if n % 2 else (ys[n//2 - 1] + ys[n//2]) / 2
    return {"min": min(ys), "median": median, "max": max(ys), "samples": ys}
print(json.dumps({
    "label": sys.argv[3],
    "command": json.loads(sys.argv[4]),
    "wall_ms": stats(times),
    "peak_rss_kib": stats(rss),
    "stdout": Path(sys.argv[5]).read_text() if Path(sys.argv[5]).exists() else "",
}, sort_keys=True))
PY
)
    printf '%s\n' "$summary" >> "$results"
    printf '%s\n' "$summary"
}

IFS=,
for name in $workloads; do
    IFS=' '
    generate_workload "$name"
    source=$output/workloads/$name/main.rt
    light_cmd=("$rattle_light" build)
    if [ -n "$engine" ]; then
        light_cmd+=(--engine "$engine")
    fi
    light_cmd+=(--output "$output/bin/$name-light" "$source")
    light_json=$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1:]))' "${light_cmd[@]}")
    measure "$name:light" "$light_json" "${light_cmd[@]}"
    if [ -n "$compiler" ]; then
        # Same source and output shape, but invoking the full compiler directly requires the caller
        # to supply the exact same prebuilt library through RATTLE_LIGHT_LIB. This isolates launcher
        # overhead only when the library and engine are identical.
        full_cmd=("$compiler" build --unproved --crate-name "${name}_full" --output "$output/bin/$name-full"
            --library-crates core,os,access,heap,global,alloc,std)
        for crate in core os access heap global alloc std; do
            full_cmd+=("$crate=${RATTLE_LIGHT_LIB:?set RATTLE_LIGHT_LIB for --compiler}/$crate.rti")
        done
        full_cmd+=("${name}_full=$source,core,os,access,heap,global,alloc,std")
        full_json=$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1:]))' "${full_cmd[@]}")
        measure "$name:direct-full" "$full_json" "${full_cmd[@]}"
    fi
done
unset IFS

printf '\nresults: %s\n' "$results"
printf 'Note: results are raw measurements. Do not compare across machines or compiler modes.\n'