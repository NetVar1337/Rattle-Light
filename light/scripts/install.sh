#!/usr/bin/env bash
# Copyright 2026 NetVar1337
# SPDX-License-Identifier: Apache-2.0
#
# Installs Rattle-Light components from a components.tsv manifest. Downloads are verified against
# their SHA-256 before extraction, and archives are rejected if they contain absolute paths, parent
# traversal, links, or special files.

set -euo pipefail

usage() {
    cat <<'USAGE'
Usage: install.sh --manifest FILE_OR_URL --prefix DIR [OPTION]...

Required:
  --manifest FILE_OR_URL  components.tsv from a release, locally or over HTTPS
  --prefix DIR            installation directory

Options:
  --components LIST       comma-separated component names (default: manifest defaults)
  --base-url URL          override the manifest's archive URL prefix
  --all                   install every component, including optional ones
  --force                 reinstall components already recorded
  --dry-run               print actions without downloading or writing
  -h, --help              show this help

Environment:
  RATTLE_LIGHT_MANIFEST   default manifest when --manifest is omitted
  RATTLE_LIGHT_BASE_URL   default archive URL prefix

The installer needs curl (for HTTPS), tar, sha256sum, and standard POSIX utilities. It does not need
Rattle, Bazel, Rust, Python, or jq.
USAGE
}

manifest=${RATTLE_LIGHT_MANIFEST:-}
prefix=
components=
base_url=${RATTLE_LIGHT_BASE_URL:-}
all=no
force=no
dry_run=no

while [ $# -gt 0 ]; do
    case $1 in
        --manifest) manifest=${2:?}; shift 2 ;;
        --prefix) prefix=${2:?}; shift 2 ;;
        --components) components=${2:?}; shift 2 ;;
        --base-url) base_url=${2:?}; shift 2 ;;
        --all) all=yes; shift ;;
        --force) force=yes; shift ;;
        --dry-run) dry_run=yes; shift ;;
        -h|--help) usage; exit 0 ;;
        *) printf 'install.sh: unknown option: %s\n' "$1" >&2; exit 2 ;;
    esac
done
[ -n "$manifest" ] && [ -n "$prefix" ] || { usage >&2; exit 2; }

work=$(mktemp -d "${TMPDIR:-/tmp}/rattle-light-install.XXXXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM

fetch() {
    local source=$1 destination=$2
    case $source in
        https://*)
            command -v curl >/dev/null 2>&1 || {
                printf 'install.sh: curl is required for HTTPS downloads\n' >&2
                exit 1
            }
            curl -fL --proto '=https' --tlsv1.2 --retry 2 -o "$destination" "$source"
            ;;
        file://*)
            cp "${source#file://}" "$destination"
            ;;
        /*|./*|../*)
            cp "$source" "$destination"
            ;;
        *)
            printf 'install.sh: unsupported manifest location: %s\n' "$source" >&2
            exit 2
            ;;
    esac
}

manifest_file=$work/components.tsv
fetch "$manifest" "$manifest_file"
[ -s "$manifest_file" ] || { printf 'install.sh: empty manifest\n' >&2; exit 1; }

state=$prefix/.components
mkdir -p "$prefix"
installed=
if [ -f "$state" ]; then installed=$(cat "$state"); fi

want() {
    local name=$1 default=$2
    if [ "$all" = yes ]; then return 0; fi
    if [ -n "$components" ]; then
        case ",$components," in *",$name,"*) return 0 ;; *) return 1 ;; esac
    fi
    [ "$default" = yes ]
}

installed_has() {
    case " $installed " in *" $1 "*) return 0 ;; *) return 1 ;; esac
}

selected=()
while IFS=$'\t' read -r name archive sum bytes default description; do
    [ -n "$name" ] || continue
    if ! want "$name" "$default"; then continue; fi
    if [ "$force" = no ] && installed_has "$name"; then continue; fi
    case $archive in
        */*|*..*|"") printf 'install.sh: unsafe archive name: %s\n' "$archive" >&2; exit 1 ;;
    esac
    selected+=("$name|$archive|$sum|$bytes|$description")
done < "$manifest_file"

if [ ${#selected[@]} -eq 0 ]; then
    printf 'nothing to install\n'
    exit 0
fi

for entry in "${selected[@]}"; do
    IFS='|' read -r name archive sum bytes description <<EOF
$entry
EOF
    if [ "$dry_run" = yes ]; then
        printf 'would install %s (%s bytes) from %s\n' "$name" "$bytes" "$archive"
        continue
    fi
    if [ -n "$base_url" ]; then
        url=$base_url/$archive
    else
        url=$(dirname "$manifest")/$archive
    fi
    archive_path=$work/$archive
    printf 'downloading %s\n' "$name"
    fetch "$url" "$archive_path"
    actual=$(sha256sum "$archive_path" | awk '{print $1}')
    [ "$actual" = "$sum" ] || {
        printf 'install.sh: checksum mismatch for %s\n' "$name" >&2
        exit 1
    }

    listing=$work/$name.list
    tar -tzf "$archive_path" > "$listing"
    while IFS= read -r path; do
        case $path in
            /*|*..*|"") printf 'install.sh: unsafe archive path in %s: %s\n' "$name" "$path" >&2; exit 1 ;;
        esac
    done < "$listing"
    if tar -tvzf "$archive_path" | awk 'substr($1,1,1) !~ /^[-d]$/ { bad=1 } END { exit bad ? 0 : 1 }'; then
        printf 'install.sh: %s contains links or special files\n' "$name" >&2
        exit 1
    fi

    tar -xzf "$archive_path" -C "$prefix" --no-same-owner --no-same-permissions
    installed="$installed $name"
    printf 'installed %s\n' "$name"
done

if [ "$dry_run" = no ]; then
    printf '%s\n' "$installed" | xargs -n1 | sort -u | xargs > "$state"
    cp "$manifest_file" "$prefix/components.tsv"
    printf 'components: %s\n' "$(tr '\n' ' ' < "$state")"
fi