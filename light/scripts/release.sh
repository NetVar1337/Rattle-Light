#!/usr/bin/env bash
# Copyright 2026 NetVar1337
# SPDX-License-Identifier: Apache-2.0
#
# Builds deterministic release archives and a provenance manifest from a packaged distribution.
# It also emits components and records the exact source/compiler identities used.

set -euo pipefail

usage() {
    cat <<'USAGE'
Usage: release.sh --dist DIR --output DIR [OPTION]...

Required:
  --dist DIR          packaged distribution from package.sh
  --output DIR        release output directory

Options:
  --version VERSION   release version (default: contents of dist/VERSION)
  --target TARGET     target name (default: x86_64-linux)
  --include-full      include full compiler as a component
  --base-url URL      URL prefix recorded in components.json
  --source-commit REV source revision (default: dist/SOURCE_COMMIT)
  -h, --help          show this help

Outputs:
  rattle-light-VERSION-TARGET.tar.gz       full distribution archive
  rattle-light-core-VERSION-TARGET.tar.gz  core-only component archives
  components/                              component archives and manifests
  SHA256SUMS                               checksums for every release artifact
  release-manifest.json                    source, compiler, and artifact identities

Archives are reproducible: sorted entries, fixed owner/group/mtime, no gzip timestamp, and no
absolute paths. They are not encrypted or signed here; the release workflow signs SHA256SUMS.
USAGE
}

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
dist=
output=
version=
target=x86_64-linux
include_full=no
base_url=
source_commit=

while [ $# -gt 0 ]; do
    case $1 in
        --dist) dist=${2:?}; shift 2 ;;
        --output) output=${2:?}; shift 2 ;;
        --version) version=${2:?}; shift 2 ;;
        --target) target=${2:?}; shift 2 ;;
        --include-full) include_full=yes; shift ;;
        --base-url) base_url=${2:?}; shift 2 ;;
        --source-commit) source_commit=${2:?}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) printf 'release.sh: unknown option: %s\n' "$1" >&2; exit 2 ;;
    esac
done
[ -n "$dist" ] && [ -n "$output" ] || { usage >&2; exit 2; }
[ -d "$dist" ] || { printf 'release.sh: distribution not found: %s\n' "$dist" >&2; exit 1; }
[ -n "$version" ] || version=$(cat "$dist/VERSION" 2>/dev/null || printf '0.0.0')
[ -n "$source_commit" ] || source_commit=$(cat "$dist/SOURCE_COMMIT" 2>/dev/null || printf 'unknown')
mkdir -p "$output/components"
output=$(CDPATH= cd -- "$output" && pwd -P)
dist=$(CDPATH= cd -- "$dist" && pwd -P)

component_args=(--dist "$dist" --output "$output/components")
if [ -n "$base_url" ]; then
    component_args+=(--base-url "$base_url")
fi
if [ "$include_full" = yes ]; then
    component_args+=(--include-full)
fi
"$script_dir/components.sh" "${component_args[@]}" > "$output/components.log"
# Keep provenance independent of the caller's absolute output path.
sed -i "s|$output/components|components|g" "$output/components.log"

archive_dir() {
    local source=$1 archive=$2
    (
        cd "$source"
        find . -mindepth 1 | LC_ALL=C sort | tar \
            --no-recursion --format=ustar --owner=0 --group=0 --numeric-owner \
            --mtime='UTC 1970-01-01' --hard-dereference -cf - -T - | gzip -n -1 > "$archive"
    )
}

name=rattle-light-$version-$target
archive_dir "$dist" "$output/$name.tar.gz"
if command -v zstd >/dev/null 2>&1; then
    (
        cd "$dist"
        find . -mindepth 1 | LC_ALL=C sort | tar \
            --no-recursion --format=ustar --owner=0 --group=0 --numeric-owner \
            --mtime='UTC 1970-01-01' --hard-dereference -cf - -T - | \
            zstd -q -3 --no-progress -o "$output/$name.tar.zst"
    )
fi

# The core-only archive is the default download: launcher, light compiler, dev stdlib, manifests.
core=$output/$name-core
mkdir -p "$core/bin" "$core/lib/rattle-light/$target" "$core/share"
cp "$dist/bin/rattle-light" "$dist/bin/rattle-light-build" "$core/bin/"
if [ -f "$dist/bin/rattle-light-core" ]; then cp "$dist/bin/rattle-light-core" "$core/bin/"; fi
cp -a "$dist/lib/rattle-light/$target" "$core/lib/rattle-light/"
[ ! -d "$dist/share/doc" ] || cp -a "$dist/share/doc" "$core/share/"
if [ -f "$dist/share/rattle-light/install.sh" ]; then
    cp "$dist/share/rattle-light/install.sh" "$core/"
elif [ -f "$dist/install.sh" ]; then
    cp "$dist/install.sh" "$core/"
fi
for meta in SOURCE_COMMIT VERSION LICENSE NOTICE; do
    [ ! -f "$dist/$meta" ] || cp "$dist/$meta" "$core/"
done
printf 'core\n' > "$core/ENGINE"
# Keep only dev-mode artifacts in the core archive.
for crate in core os access heap global alloc std; do
    for extension in rtb rto baseline.rto; do
        rm -f "$core/lib/rattle-light/$target/$crate.$extension"
    done
done
archive_dir "$core" "$output/$name-core.tar.gz"
if command -v zstd >/dev/null 2>&1; then
    (
        cd "$core"
        find . -mindepth 1 | LC_ALL=C sort | tar \
            --no-recursion --format=ustar --owner=0 --group=0 --numeric-owner \
            --mtime='UTC 1970-01-01' --hard-dereference -cf - -T - | \
            zstd -q -3 --no-progress -o "$output/$name-core.tar.zst"
    )
fi
rm -rf "$core"

# Software bill of materials: what the archives contain, in machine-readable form.
{
    printf '{
'
    printf '  "bomFormat": "CycloneDX",
'
    printf '  "specVersion": "1.5",
'
    printf '  "version": 1,
'
    printf '  "metadata": {"component": {"type": "application", "name": "rattle-light", "version": "%s"}},\n' "$version"
    printf '  "components": [\n'
    first_component=yes
    for component in         "rattle-light-launcher:shell:launcher and component installer" \
        "rattle-light-core:executable:lightweight Rattle compiler" \
        "rattle-full:executable:full Rattle compiler and proof tooling" \
        "rattle-stdlib:library:core, os, access, heap, global, alloc, std artifacts" \
        "antt:library:logic and proof kernel used only by the full compiler"
    do
        name=${component%%:*}
        rest=${component#*:}
        kind=${rest%%:*}
        description=${rest#*:}
        if [ "$first_component" = yes ]; then first_component=no; else printf ',\n'; fi
        printf '    {"type": "%s", "name": "%s", "description": "%s"}' "$kind" "$name" "$description"
    done
    printf '\n  ]\n}\n'
} > "$output/sbom.cdx.json"

cat > "$output/RELEASE_NOTES.md" <<EOF
# Rattle-Light $version

Target: \`$target\`. Source commit: \`$source_commit\`.

Every binary built by this toolchain is **unproved**. No contracts, proofs, or verdicts are
checked by the lightweight compiler, and the full compiler remains optional.

## Downloads

- \`$name-core.tar.gz\`: launcher, light compiler, and dev standard library.
- \`$name.tar.gz\`: full distribution, with the full compiler when included.
- \`components/\`: independently installable components and \`components.tsv\`.
- \`SHA256SUMS\`: checksums for every archive and manifest.
- \`release-manifest.json\`: source, compiler identity, sizes, and hashes.
- \`sbom.cdx.json\`: CycloneDX component inventory.

Verify before installing:

\`\`\`sh
sha256sum -c SHA256SUMS
./install.sh --manifest components/components.tsv --prefix ~/.local/rattle-light
\`\`\`
EOF

# Provenance: source, toolchain identity, component list, and release archive hashes.
{
    printf '{\n'
    printf '  "name": "rattle-light",\n'
    printf '  "version": "%s",\n' "$version"
    printf '  "target": "%s",\n' "$target"
    printf '  "source_commit": "%s",\n' "$source_commit"
    printf '  "compiler_identity": "%s",\n' "$(cat "$dist/SOURCE_COMPILER" 2>/dev/null || printf 'unknown')"
    printf '  "proofs_checked": false,\n'
    printf '  "artifacts": {\n'
    first=yes
    for artifact in "$output"/*.tar.gz "$output"/*.tar.zst "$output/components"/*.tar.gz "$output/components"/*.tar.zst; do
        [ -f "$artifact" ] || continue
        rel=${artifact#"$output"/}
        sum=$(sha256sum "$artifact" | awk '{print $1}')
        bytes=$(stat -c %s "$artifact")
        if [ "$first" = yes ]; then first=no; else printf ',\n'; fi
        printf '    "%s": {"sha256": "%s", "bytes": %s}' "$rel" "$sum" "$bytes"
    done
    printf '\n  }\n}\n'
} > "$output/release-manifest.json"

(
    cd "$output"
    find . -maxdepth 2 -type f \( -name '*.tar.gz' -o -name '*.tar.zst' -o -name '*.json' -o -name '*.tsv' -o -name '*.log' \) -print0 |
        LC_ALL=C sort -z | xargs -0 sha256sum
) > "$output/SHA256SUMS"

printf 'release artifacts written to %s\n' "$output"
cat "$output/SHA256SUMS"