#!/usr/bin/env bash
# Copyright 2026 NetVar1337
# SPDX-License-Identifier: Apache-2.0
#
# Splits a Rattle-Light distribution into independently downloadable components and writes a
# checksummed manifest. The default install set is the launcher, light compiler, and dev stdlib;
# O3 and baseline objects are optional components.
#
# Archives are deterministic: sorted paths, fixed owner/group, fixed mtime, no compression timestamp.

set -euo pipefail

usage() {
    cat <<'USAGE'
Usage: components.sh --dist DIR --output DIR [OPTION]...

Required:
  --dist DIR          a packaged distribution made by package.sh
  --output DIR        destination for component archives and components.json/tsv

Options:
  --base-url URL      URL prefix recorded for downloads (default: empty, local use)
  --include-full      include the full compiler component when bin/rattle exists
  --zstd              also write .tar.zst archives when zstd is available
  -h, --help          show this help

Writes components.json, components.tsv, and one .tar.gz per component. The TSV has one line per
component: name, archive, sha256, bytes, default (yes/no), description.
USAGE
}

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
dist=
output=
base_url=
include_full=no
want_zstd=no

while [ $# -gt 0 ]; do
    case $1 in
        --dist) dist=${2:?}; shift 2 ;;
        --output) output=${2:?}; shift 2 ;;
        --base-url) base_url=${2:?}; shift 2 ;;
        --include-full) include_full=yes; shift ;;
        --zstd) want_zstd=yes; shift ;;
        -h|--help) usage; exit 0 ;;
        *) printf 'components.sh: unknown option: %s\n' "$1" >&2; exit 2 ;;
    esac
done
[ -n "$dist" ] && [ -n "$output" ] || { usage >&2; exit 2; }
[ -d "$dist" ] || { printf 'components.sh: distribution not found: %s\n' "$dist" >&2; exit 1; }
mkdir -p "$output"
output=$(CDPATH= cd -- "$output" && pwd -P)
dist=$(CDPATH= cd -- "$dist" && pwd -P)

work=$(mktemp -d "${TMPDIR:-/tmp}/rattle-light-components.XXXXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM

write_archive() {
    local stage=$1 archive=$2
    (
        cd "$stage"
        find . -mindepth 1 | LC_ALL=C sort | tar \
            --no-recursion --format=ustar --owner=0 --group=0 --numeric-owner \
            --mtime='UTC 1970-01-01' --hard-dereference -cf - -T - | gzip -n -9 > "$archive"
    )
    if [ "$want_zstd" = yes ] && command -v zstd >/dev/null 2>&1; then
        (
            cd "$stage"
            find . -mindepth 1 | LC_ALL=C sort | tar \
                --no-recursion --format=ustar --owner=0 --group=0 --numeric-owner \
                --mtime='UTC 1970-01-01' --hard-dereference -cf - -T - | \
                zstd -q -19 --no-progress -o "${archive%.tar.gz}.tar.zst"
        )
    fi
}


add_metadata() {
    local stage=$1 meta
    for meta in SOURCE_COMMIT VERSION LICENSE NOTICE ENGINE; do
        if [ -f "$dist/$meta" ]; then
            cp "$dist/$meta" "$stage/"
        fi
    done
    if [ -d "$dist/share/doc" ]; then
        mkdir -p "$stage/share"
        cp -a "$dist/share/doc" "$stage/share/"
    fi
}

mkdir -p "$work/launcher/bin" "$work/launcher/share/rattle-light" "$work/compiler-light/bin" "$work/stdlib-dev/lib/rattle-light/x86_64-linux"
cp "$dist/bin/rattle-light" "$work/launcher/bin/"
cp "$dist/bin/rattle-light-build" "$work/launcher/bin/"
cp "$dist/install.sh" "$work/launcher/"
cp "$dist/share/rattle-light/install.sh" "$work/launcher/share/rattle-light/"
add_metadata "$work/launcher"
write_archive "$work/launcher" "$output/launcher.tar.gz"

cp "$dist/bin/rattle-light-core" "$work/compiler-light/bin/"
add_metadata "$work/compiler-light"
write_archive "$work/compiler-light" "$output/compiler-light.tar.gz"

if [ "$include_full" = yes ] && [ -x "$dist/bin/rattle" ]; then
    mkdir -p "$work/compiler-full/bin"
    cp "$dist/bin/rattle" "$work/compiler-full/bin/"
    add_metadata "$work/compiler-full"
    write_archive "$work/compiler-full" "$output/compiler-full.tar.gz"
fi

for spec in \
    'stdlib-dev|rti rtc rtg rts' \
    'stdlib-o3|rtb' \
    'stdlib-baseline|rto baseline.rto'
do
    name=${spec%%|*}
    extensions=${spec#*|}
    stage=$work/$name
    mkdir -p "$stage/lib/rattle-light/x86_64-linux"
    for crate in core os access heap global alloc std; do
        for extension in $extensions; do
            if [ -f "$dist/lib/rattle-light/x86_64-linux/$crate.$extension" ]; then
                cp "$dist/lib/rattle-light/x86_64-linux/$crate.$extension" \
                    "$stage/lib/rattle-light/x86_64-linux/"
            fi
        done
    done
    add_metadata "$stage"
    write_archive "$stage" "$output/$name.tar.gz"
done

# name|required|default|description
components=(
    "launcher|yes|yes|Launcher, documentation, manifests, and trust metadata"
    "compiler-light|yes|yes|Lightweight compiler"
    "stdlib-dev|yes|yes|Standard-library interfaces, exports, and dev objects"
    "stdlib-o3|no|no|Standard-library O3 bodies for -O3 builds"
    "stdlib-baseline|no|no|Standard-library baseline objects"
)
if [ "$include_full" = yes ] && [ -x "$dist/bin/rattle" ]; then
    components+=("compiler-full|no|no|Full Rattle compiler with proof tooling")
fi

json=$output/components.json
tsv=$output/components.tsv
printf '{\n  "format": 1,\n  "target": "x86_64-linux",\n  "components": [\n' > "$json"
: > "$tsv"
first=yes
for spec in "${components[@]}"; do
    IFS='|' read -r name required default description <<EOF
$spec
EOF
    archive=$name.tar.gz
    [ -f "$output/$archive" ] || continue
    sum=$(sha256sum "$output/$archive" | awk '{print $1}')
    bytes=$(stat -c %s "$output/$archive")
    if [ "$first" = yes ]; then first=no; else printf ',\n' >> "$json"; fi
    cat >> "$json" <<JSON
    {
      "name": "$name",
      "archive": "$archive",
      "url": "${base_url:+$base_url/}$archive",
      "sha256": "$sum",
      "bytes": $bytes,
      "required": $([ "$required" = yes ] && printf true || printf false),
      "default": $([ "$default" = yes ] && printf true || printf false),
      "description": "$description"
    }
JSON
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$name" "$archive" "$sum" "$bytes" "$default" "$description" >> "$tsv"
done
printf '\n  ]\n}\n' >> "$json"

printf 'components written to %s\n' "$output"
cat "$tsv"