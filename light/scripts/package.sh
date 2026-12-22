#!/usr/bin/env bash
# Copyright 2026 NetVar1337
# SPDX-License-Identifier: Apache-2.0
#
# Assembles a Rattle-Light distribution from a built compiler and the standard library's artifacts.
# It makes no claim that the compiler or the programs it builds are proved.

set -euo pipefail

usage() {
    cat <<'EOF'
Usage: package.sh --library DIR --output DIR [OPTION]...

Required:
  --library DIR         directory holding core/os/access/heap/global/alloc/std artifacts
  --output DIR          empty or absent output directory

Options:
  --compiler FILE       full `rattle` executable (required unless --core-only)
  --light-core FILE     lightweight compiler executable (bin/rattle-light-core)
  --core-only           omit the full compiler and default to the lightweight engine
  --source-commit REV   source revision (default: current Git HEAD)
  --version VERSION     release version (default: 0.1.0-dev)
  --target TARGET       target name (default: x86_64-linux)
  --skip-verify         do not run `rattle-light doctor` after assembly
  -h, --help            show this help

The result is a relocatable tree with bin/, lib/rattle-light/TARGET/, manifest.json,
SOURCE_COMMIT, SHA256SUMS, LICENSE and NOTICE.
EOF
}

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
root=$(CDPATH= cd -- "$script_dir/../.." && pwd -P)
compiler=
library=
output=
light_core=
core_only=no
source_commit=
version=0.1.0-dev
target=x86_64-linux
verify=yes

while [ $# -gt 0 ]; do
    case $1 in
        --compiler) compiler=${2:?}; shift 2 ;;
        --library) library=${2:?}; shift 2 ;;
        --output) output=${2:?}; shift 2 ;;
        --light-core) light_core=${2:?}; shift 2 ;;
        --core-only) core_only=yes; shift ;;
        --source-commit) source_commit=${2:?}; shift 2 ;;
        --version) version=${2:?}; shift 2 ;;
        --target) target=${2:?}; shift 2 ;;
        --skip-verify) verify=no; shift ;;
        -h|--help) usage; exit 0 ;;
        *) printf 'package.sh: unknown option: %s\n' "$1" >&2; exit 2 ;;
    esac
done

[ -n "$library" ] && [ -n "$output" ] || {
    usage >&2
    exit 2
}
if [ "$core_only" = yes ]; then
    [ -n "$light_core" ] || {
        printf 'package.sh: --core-only needs --light-core\n' >&2
        exit 2
    }
else
    [ -n "$compiler" ] || {
        printf 'package.sh: --compiler is required unless --core-only\n' >&2
        exit 2
    }
fi
if [ -n "$compiler" ]; then
    [ -f "$compiler" ] && [ -x "$compiler" ] || {
        printf 'package.sh: compiler is not executable: %s\n' "$compiler" >&2
        exit 1
    }
fi
[ -d "$library" ] || {
    printf 'package.sh: library directory not found: %s\n' "$library" >&2
    exit 1
}
[ "$target" = x86_64-linux ] || {
    printf 'package.sh: unsupported target: %s\n' "$target" >&2
    exit 1
}
if [ -e "$output" ] && [ -n "$(ls -A "$output" 2>/dev/null)" ]; then
    printf 'package.sh: output directory is not empty: %s\n' "$output" >&2
    exit 1
fi

if [ -z "$source_commit" ]; then
    source_commit=$(git -C "$root" rev-parse HEAD 2>/dev/null || printf 'unknown')
fi

# Record the identity of the compiler artifacts. The light compiler deliberately shares this
# identity so artifacts are interchangeable, but full and light binaries remain separate.
compiler_identity=unknown
if [ -f "$root/rattle/compiler/cli/light/src/source_hash.rt" ]; then
    compiler_identity=$(grep -oE '[0-9a-f]{16}' "$root/rattle/compiler/cli/light/src/source_hash.rt" | head -1)
fi

mkdir -p "$output/bin" "$output/lib/rattle-light/$target" "$output/share/doc/rattle-light"
printf '%s\n' "$compiler_identity" > "$output/SOURCE_COMPILER"
if [ "$core_only" = yes ]; then
    printf 'core\n' > "$output/ENGINE"
else
    cp "$compiler" "$output/bin/rattle"
    chmod 755 "$output/bin/rattle"
    printf '%s\n' "$compiler_identity" > "$output/SOURCE_COMPILER"
    if [ -n "$light_core" ]; then
        printf 'core\n' > "$output/ENGINE"
    else
        printf 'full\n' > "$output/ENGINE"
    fi
fi
if [ -n "$light_core" ]; then
    [ -f "$light_core" ] && [ -x "$light_core" ] || {
        printf 'package.sh: lightweight compiler is not executable: %s\n' "$light_core" >&2
        exit 1
    }
    cp "$light_core" "$output/bin/rattle-light-core"
    chmod 755 "$output/bin/rattle-light-core"
fi
cp "$script_dir/../bin/rattle-light" "$output/bin/rattle-light-build"
chmod 755 "$output/bin/rattle-light-build"
cp "$script_dir/../bin/rattle-light-ux" "$output/bin/rattle-light"
chmod 755 "$output/bin/rattle-light"
cp "$script_dir/install.sh" "$output/install.sh"
chmod 755 "$output/install.sh"
mkdir -p "$output/share/rattle-light"
cp "$script_dir/install.sh" "$output/share/rattle-light/install.sh"
chmod 755 "$output/share/rattle-light/install.sh"
cp "$root/LICENSE" "$root/NOTICE" "$output/"
cp "$root/README.md" "$output/share/doc/rattle-light/RATTLE-LIGHT-README.md"
cp "$root/light/docs/"*.md "$output/share/doc/rattle-light/"
cp "$root/CONTRIBUTING.md" "$root/SECURITY.md" "$output/share/doc/rattle-light/"

# Rattle's build resolves a prebuilt crate by its .rti, then finds the companion files beside it.
# Preserve all artifact classes so the same library works for dev, O3, and baseline builds.
for crate in core os access heap global alloc std; do
    for extension in rti rtc rtg rts rtb rto baseline.rto; do
        source_file="$library/$crate.$extension"
        if [ -f "$source_file" ]; then
            cp "$source_file" "$output/lib/rattle-light/$target/"
        fi
    done
done

for crate in core os access heap global alloc std; do
    for extension in rti rtc; do
        [ -f "$output/lib/rattle-light/$target/$crate.$extension" ] || {
            printf 'package.sh: missing %s.%s in %s\n' "$crate" "$extension" "$library" >&2
            exit 1
        }
    done
    for extension in rtb rtg; do
        [ -f "$output/lib/rattle-light/$target/$crate.$extension" ] || {
            printf 'package.sh: missing %s.%s in %s\n' "$crate" "$extension" "$library" >&2
            exit 1
        }
    done
    # At least one code-generation mode must be complete. Dev is the default and needs .rts+.rtg;
    # O3 needs .rtb; baseline needs .rto.
    found=no
    if [ -f "$output/lib/rattle-light/$target/$crate.rts" ]; then found=yes; fi
    if [ -f "$output/lib/rattle-light/$target/$crate.rtb" ]; then found=yes; fi
    if [ -f "$output/lib/rattle-light/$target/$crate.rto" ]; then found=yes; fi
    [ "$found" = yes ] || {
        printf 'package.sh: missing a complete object set for %s in %s\n' "$crate" "$library" >&2
        exit 1
    }
done

printf '%s\n' "$source_commit" > "$output/SOURCE_COMMIT"
printf '%s\n' "$version" > "$output/VERSION"

# Deterministic manifest. Timestamps, host names, and absolute paths are deliberately absent.
{
    printf '{\n'
    printf '  "name": "rattle-light",\n'
    printf '  "version": "%s",\n' "$version"
    printf '  "target": "%s",\n' "$target"
    printf '  "source_commit": "%s",\n' "$source_commit"
    if [ "$core_only" = yes ]; then
        printf '  "compiler_kind": "rattle-light-core",\n'
    elif [ -n "$light_core" ]; then
        printf '  "compiler_kind": "rattle-light-core+full-rattle",\n'
    else
        printf '  "compiler_kind": "full-rattle",\n'
    fi
    printf '  "proofs_checked": false,\n'
    printf '  "guarantees": "none",\n'
    printf '  "files": {\n'
    first=yes
    while IFS= read -r file; do
        sum=$(sha256sum "$output/$file" | awk '{print $1}')
        bytes=$(stat -c %s "$output/$file")
        if [ "$first" = yes ]; then first=no; else printf ',\n'; fi
        printf '    "%s": {"sha256": "%s", "bytes": %s}' "$file" "$sum" "$bytes"
    done < <(cd "$output" && find bin lib -type f | LC_ALL=C sort)
    printf '\n  }\n}\n'
} > "$output/manifest.json"

(
    cd "$output"
    find bin lib -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum
    sha256sum SOURCE_COMMIT VERSION manifest.json LICENSE NOTICE
    [ ! -f ENGINE ] || sha256sum ENGINE
) > "$output/SHA256SUMS"

if [ "$verify" = yes ]; then
    RATTLE_LIGHT_HOME="$output" "$output/bin/rattle-light" doctor
fi

printf 'packaged %s (%s) at %s\n' "$version" "$target" "$output"
