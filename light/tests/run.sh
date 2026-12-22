#!/usr/bin/env bash
# Copyright 2026 NetVar1337
# SPDX-License-Identifier: Apache-2.0
#
# Fast tests for the launcher and packaging. A fake compiler records arguments and copies a real ELF
# test binary, so these tests need neither Bazel nor the actual Rattle toolchain.

set -uo pipefail

here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
root=$(CDPATH= cd -- "$here/../.." && pwd -P)
work=$(mktemp -d "${TMPDIR:-/tmp}/rattle-light-test.XXXXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM

pass=0
fail=0
ok() {
    pass=$((pass + 1))
    printf 'ok %d - %s\n' "$pass" "$1"
}
not_ok() {
    fail=$((fail + 1))
    printf 'not ok %d - %s\n' "$((pass + fail))" "$1" >&2
}
assert() {
    local description=$1
    shift
    if "$@"; then ok "$description"; else not_ok "$description"; fi
}

# A fake compiler copies $FAKE_OUTPUT to the path given after --output. Real ELF binaries are used
# so the launcher's atomic install and run paths are exercised exactly as they are for users.
mkdir -p "$work/fake-toolchain/bin" "$work/fake-toolchain/lib"
cat > "$work/fake-toolchain/bin/rattle" <<'SH'
#!/usr/bin/env bash
set -uo pipefail
printf '%s\n' "$@" > "$RATTLE_TEST_ARGS"
while [ $# -gt 0 ]; do
    if [ "$1" = --output ]; then
        cp "$FAKE_OUTPUT" "$2" || exit 1
        chmod +x "$2" || exit 1
        exit 0
    fi
    shift
done
exit 2
SH
chmod +x "$work/fake-toolchain/bin/rattle"
cp "$work/fake-toolchain/bin/rattle" "$work/fake-toolchain/bin/rattle-light-core"

for crate in core os access heap global alloc std; do
    printf 'fake %s interface\n' "$crate" > "$work/fake-toolchain/lib/$crate.rti"
    printf 'fake %s codegen interface\n' "$crate" > "$work/fake-toolchain/lib/$crate.rtc"
    printf 'fake %s object\n' "$crate" > "$work/fake-toolchain/lib/$crate.rts"
    printf 'fake %s export\n' "$crate" > "$work/fake-toolchain/lib/$crate.rtg"
    printf 'fake %s bodies\n' "$crate" > "$work/fake-toolchain/lib/$crate.rtb"
    printf 'fake %s baseline\n' "$crate" > "$work/fake-toolchain/lib/$crate.rto"
done

cat > "$work/hello.c" <<'C'
#include <stdio.h>
int main(void) { puts("fake-rattle-output"); return 0; }
C
cat > "$work/args.c" <<'C'
#include <stdio.h>
int main(int argc, char **argv) {
    printf("args");
    for (int i = 1; i < argc; i++) printf(":%s", argv[i]);
    puts("");
    return 0;
}
C
cc -Os -o "$work/fake-hello" "$work/hello.c"
cc -Os -o "$work/fake-args" "$work/args.c"

export RATTLE_TEST_ARGS=$work/args
export FAKE_OUTPUT=$work/fake-hello
export RATTLE_LIGHT_HOME=$work/fake-toolchain
export RATTLE_LIGHT_LIB=$work/fake-toolchain/lib
launcher=$root/light/bin/rattle-light

"$launcher" version > "$work/out" 2>&1
assert 'version works without artifacts' grep -q '^rattle-light ' "$work/out"
"$launcher" --help > "$work/out" 2>&1
assert 'help works without artifacts' grep -q 'Usage:' "$work/out"

# Missing library is diagnosed.
RATTLE_LIGHT_LIB=$work/missing "$launcher" build --print-command "$here/fixtures/hello.rt" > "$work/out" 2> "$work/err"
assert 'missing library is rejected' grep -q 'standard library not found' "$work/err"

# Normal full std build.
"$launcher" build --engine full --output "$work/app" "$here/fixtures/hello.rt" > "$work/out" 2> "$work/err"
assert 'full build succeeds' test -x "$work/app"
"$work/app" > "$work/app-out" 2>&1
assert 'built executable runs' grep -qx 'fake-rattle-output' "$work/app-out"
assert 'uses build step' grep -qx 'build' "$work/args"
assert 'build is explicitly unproved' grep -qx -- '--unproved' "$work/args"
assert 'passes core interface' grep -Eq '^core=.*/core\.rti$' "$work/args"
assert 'passes std interface' grep -Eq '^std=.*/std\.rti$' "$work/args"
assert 'passes source dependencies' grep -Eq '^[A-Za-z_][A-Za-z0-9_]*=.*/hello\.rt,core,os,access,heap,global,alloc,std$' "$work/args"
assert 'warns that build is unproved' grep -q 'unproved' "$work/err"

# Core-only and O3 modes.
"$launcher" build --no-std --release --output "$work/core-app" "$here/fixtures/hello.rt" > "$work/out" 2> "$work/err"
assert 'core-only build succeeds' test -x "$work/core-app"
if [ ! -x "$work/core-app" ]; then cat "$work/err" >&2; fi
assert 'release selects O3' grep -qx -- '-O3' "$work/args"
assert 'no-std links only core' grep -Eq '^(hello|core_app)=.*/hello\.rt,core$' "$work/args"

# The lightweight engine is a normal compiler invocation too.
"$launcher" build --engine core --output "$work/core-engine" "$here/fixtures/hello.rt" > "$work/out" 2> "$work/err"
assert 'lightweight engine builds' test -x "$work/core-engine"

# `run` separates build arguments from program arguments at --.
export FAKE_OUTPUT=$work/fake-args
"$launcher" run "$here/fixtures/hello.rt" -- alpha beta > "$work/run-out" 2> "$work/run-err"
assert 'run forwards program arguments' grep -qx 'args:alpha:beta' "$work/run-out"

# A compiler failure must not be replaced by a "temporary executable missing" error.
cat > "$work/fake-toolchain/bin/rattle" <<'SH'
#!/usr/bin/env bash
echo 'deliberate compiler failure' >&2
exit 7
SH
chmod +x "$work/fake-toolchain/bin/rattle"
"$launcher" run "$here/fixtures/hello.rt" > "$work/fail-out" 2> "$work/fail-err"
status=$?
assert 'run preserves compiler exit status' test $status -eq 7
assert 'run does not execute a missing temporary file' grep -q 'deliberate compiler failure' "$work/fail-err"
# Restore the fake compiler for later tests.
cp "$work/fake-toolchain/bin/rattle-light-core" "$work/fake-toolchain/bin/rattle"

# Doctor fails when artifacts are missing.
RATTLE_LIGHT_LIB=$work/missing "$launcher" doctor > "$work/doctor-out" 2>&1
assert 'doctor fails for missing library' grep -Eq '\[FAIL\].*library' "$work/doctor-out"

# Packaging copies every artifact, emits checksums, and records the source commit.
export FAKE_OUTPUT=$work/fake-hello
"$root/light/scripts/package.sh" \
    --compiler "$work/fake-toolchain/bin/rattle" \
    --light-core "$work/fake-toolchain/bin/rattle-light-core" \
    --library "$work/fake-toolchain/lib" \
    --output "$work/dist" \
    --source-commit 0123456789abcdef \
    --version 0.0.0-test > "$work/package-out" 2> "$work/package-err"
package_status=$?
assert 'package completes' test $package_status -eq 0
if [ $package_status -ne 0 ]; then cat "$work/package-err" >&2; fi
assert 'package installs launcher' test -x "$work/dist/bin/rattle-light"
assert 'package installs light compiler' test -x "$work/dist/bin/rattle-light-core"
assert 'package records source commit' test "$(cat "$work/dist/SOURCE_COMMIT")" = 0123456789abcdef
assert 'manifest states no proofs' grep -q '"proofs_checked": false' "$work/dist/manifest.json"
(
    cd "$work/dist" && sha256sum -c SHA256SUMS > /dev/null 2>&1
)
assert 'package checksums verify' test $? -eq 0

# Two packages of identical inputs must match byte for byte, including manifests.
"$root/light/scripts/check-reproducible.sh" \
    --compiler-a "$work/fake-toolchain/bin/rattle" \
    --compiler-b "$work/fake-toolchain/bin/rattle" \
    --library-a "$work/fake-toolchain/lib" \
    --library-b "$work/fake-toolchain/lib" \
    --light-core-a "$work/fake-toolchain/bin/rattle-light-core" \
    --light-core-b "$work/fake-toolchain/bin/rattle-light-core" \
    --source-commit 0123456789abcdef \
    --work "$work/repro" > "$work/repro-out" 2> "$work/repro-err"
assert 'two identical packages are byte-identical' grep -q '^reproducible: every file matches' "$work/repro-out"

# A core-only package omits the full compiler and defaults to the lightweight engine.
"$root/light/scripts/package.sh" \
    --light-core "$work/fake-toolchain/bin/rattle-light-core" \
    --library "$work/fake-toolchain/lib" \
    --core-only \
    --output "$work/core-dist" \
    --source-commit 0123456789abcdef \
    --version 0.0.0-test > "$work/core-package-out" 2> "$work/core-package-err"
assert 'core-only package omits full compiler' test ! -e "$work/core-dist/bin/rattle"
assert 'core-only package sets default engine' grep -qx 'core' "$work/core-dist/ENGINE"
(
    cd "$work/core-dist" && sha256sum -c SHA256SUMS > /dev/null 2>&1
)
assert 'core-only package checksums verify' test $? -eq 0
RATTLE_LIGHT_HOME=$work/core-dist "$work/core-dist/bin/rattle-light" build \
    --output "$work/core-dist-app" "$here/fixtures/hello.rt" > "$work/core-app-out" 2> "$work/core-app-err"
assert 'core-only package defaults to core engine' test -x "$work/core-dist-app"
assert 'core-only package warns unproved' grep -q 'unproved' "$work/core-app-err"

# Component packaging/install: default set excludes O3/baseline, and can install them on demand.
work_components="$work/components"
"$root/light/scripts/components.sh" \
    --dist "$work/core-dist" \
    --output "$work_components" > "$work/components-out" 2> "$work/components-err"
assert 'component manifest has defaults' grep -q $'^stdlib-o3\t' "$work_components/components.tsv"
assert 'component archive has no duplicate entries' test "$(for archive in "$work_components"/*.tar.gz; do tar -tzf "$archive" | sort | uniq -d | wc -l; done | awk '{s+=$1} END {print s+0}')" -eq 0
rm -rf "$work/installed"
"$root/light/scripts/install.sh" \
    --manifest "$work_components/components.tsv" \
    --prefix "$work/installed" > "$work/install-out" 2> "$work/install-err"
assert 'component install succeeds' test -x "$work/installed/bin/rattle-light"
assert 'component install records engine' grep -qx 'core' "$work/installed/ENGINE"
assert 'component install includes light compiler' test -x "$work/installed/bin/rattle-light-build"
assert 'component install includes UX wrapper' test -x "$work/installed/bin/rattle-light"
assert 'component install includes manifest' test -f "$work/installed/components.tsv"
assert 'component default excludes O3 objects' test ! -e "$work/installed/lib/rattle-light/x86_64-linux/core.rtb"
"$root/light/scripts/install.sh" \
    --manifest "$work_components/components.tsv" \
    --prefix "$work/installed" \
    --components stdlib-o3 > "$work/install-o3-out" 2> "$work/install-o3-err"
assert 'on-demand O3 component installs' test -f "$work/installed/lib/rattle-light/x86_64-linux/core.rtb"

# JSON diagnostics.
RATTLE_LIGHT_HOME=$work/core-dist "$work/core-dist/bin/rattle-light-build" doctor --json > "$work/doctor.json" 2> "$work/doctor-json.err"
assert 'doctor JSON reports ok' grep -q '"ok":true' "$work/doctor.json"
assert 'doctor JSON lists checks' grep -q '"checks":\[' "$work/doctor.json"
RATTLE_LIGHT_HOME=$work/core-dist "$work/core-dist/bin/rattle-light-build" build --json \
    --output "$work/json-app" "$here/fixtures/hello.rt" > "$work/build.json" 2> "$work/build-json.err"
assert 'build JSON reports success' grep -q '"ok":true' "$work/build.json"
assert 'build JSON says unproved' grep -q '"proved":false' "$work/build.json"
assert 'build JSON records engine' grep -q '"engine":"core"' "$work/build.json"

# Watch mode requires a real compiler, because it must stay resident. Use the repository's built
# light compiler when available; otherwise skip with a clear note rather than testing the fake.
real_light=${RATTLE_LIGHT_TEST_LIGHT:-$root/rattle/bazel-bin/compiler/cli/rattle/rattle_light_core}
real_stdlib=${RATTLE_LIGHT_TEST_STDLIB:-$work/stdlib}
if [ -x "$real_light" ] && [ -f "$real_stdlib/std.rti" ]; then
    watch_home=$work/watch-home
    mkdir -p "$watch_home/bin" "$watch_home/lib/rattle-light/x86_64-linux"
    cp "$root/light/bin/rattle-light" "$work/core-dist/bin/rattle-light-build" "$watch_home/bin/"
    cp "$real_light" "$watch_home/bin/rattle-light-core"
    cp "$real_stdlib/"* "$watch_home/lib/rattle-light/x86_64-linux/"
    cp "$work/core-dist/ENGINE" "$work/core-dist/VERSION" "$watch_home/"
    RATTLE_LIGHT_HOME=$watch_home RATTLE_LIGHT_LIB=$real_stdlib timeout -s INT 3 \
        "$watch_home/bin/rattle-light-build" watch \
        --output "$work/watched-app" "$here/fixtures/hello.rt" > "$work/watch-out" 2> "$work/watch-err" || watch_status=$?
    assert 'watch builds executable' test -x "$work/watched-app"
    assert 'watch reports a successful build' grep -q '^ok' "$work/watch-out"
else
    printf 'ok %d - watch skipped (no real light compiler or stdlib)\n' "$((pass + 1))"
    pass=$((pass + 1))
fi

# Update path: checksum-verified component reinstall into an installed prefix.
rm -rf "$work/update-prefix"
mkdir -p "$work/update-prefix"
cp -a "$work/core-dist/." "$work/update-prefix/"
cp "$work_components/components.tsv" "$work/update-prefix/components.tsv"
RATTLE_LIGHT_HOME=$work/update-prefix "$work/update-prefix/bin/rattle-light" update \
    --base-url "file://$work_components" > "$work/update-out" 2> "$work/update-err"
assert 'update reinstalls default components' grep -q 'updated ' "$work/update-out"
assert 'update records components' grep -q 'stdlib-dev' "$work/update-prefix/.components"

# Release archives: deterministic, checksummed, and containing provenance/SBOM.
rm -rf "$work/release-a" "$work/release-b"
"$root/light/scripts/release.sh" --dist "$work/core-dist" --output "$work/release-a" \
    --version 0.0.0-test --source-commit 0123456789abcdef > "$work/release-a.log" 2> "$work/release-a.err"
"$root/light/scripts/release.sh" --dist "$work/core-dist" --output "$work/release-b" \
    --version 0.0.0-test --source-commit 0123456789abcdef > "$work/release-b.log" 2> "$work/release-b.err"
assert 'release emits checksums' test -f "$work/release-a/SHA256SUMS"
assert 'release emits SBOM' grep -q 'CycloneDX' "$work/release-a/sbom.cdx.json"
assert 'release records compiler identity' grep -q '03aff1c1eb7e3003' "$work/release-a/release-manifest.json"
assert 'release is deterministic' diff -r "$work/release-a" "$work/release-b" > /dev/null
(
    cd "$work/release-a" && sha256sum -c SHA256SUMS > /dev/null 2>&1
)
assert 'release checksums verify' test $? -eq 0


# Installer rejects unsafe archives even when the manifest checksum matches.
sec=$work/security
mkdir -p "$sec/src/bin" "$sec/prefix"
printf 'evil\n' > "$sec/src/bin/evil"
(
    cd "$sec/src"
    tar -czf "$sec/traverse.tar.gz" --transform='s|bin|../../escape|' bin/evil 2>/dev/null
)
cat > "$sec/components.tsv" <<MANIFEST
evil	traverse.tar.gz	$(sha256sum "$sec/traverse.tar.gz" | awk '{print $1}')	100	yes	evil
MANIFEST
"$root/light/scripts/install.sh" --manifest "$sec/components.tsv" --prefix "$sec/prefix" \
    > "$sec/traverse.out" 2> "$sec/traverse.err" && traverse_status=$? || traverse_status=$?
assert 'installer rejects path traversal' test "$traverse_status" -ne 0
assert 'installer reports path traversal' grep -q 'unsafe archive path' "$sec/traverse.err"

ln -s /etc/passwd "$sec/src/bin/link"
(cd "$sec/src" && tar -czf "$sec/link.tar.gz" bin/link)
cat > "$sec/components.tsv" <<MANIFEST
evil	link.tar.gz	$(sha256sum "$sec/link.tar.gz" | awk '{print $1}')	100	yes	evil
MANIFEST
"$root/light/scripts/install.sh" --manifest "$sec/components.tsv" --prefix "$sec/prefix" \
    > "$sec/link.out" 2> "$sec/link.err" && link_status=$? || link_status=$?
assert 'installer rejects links' test "$link_status" -ne 0
assert 'installer reports links' grep -q 'links or special files' "$sec/link.err"

mkdir -p "$sec/good/bin"
printf 'ok\n' > "$sec/good/bin/x"
(cd "$sec/good" && tar -czf "$sec/good.tar.gz" bin/x)
cat > "$sec/components.tsv" <<MANIFEST
good	good.tar.gz	0000000000000000000000000000000000000000000000000000000000000000	100	yes	good
MANIFEST
"$root/light/scripts/install.sh" --manifest "$sec/components.tsv" --prefix "$sec/prefix" \
    > "$sec/checksum.out" 2> "$sec/checksum.err" && checksum_status=$? || checksum_status=$?
assert 'installer rejects checksum mismatch' test "$checksum_status" -ne 0
assert 'installer reports checksum mismatch' grep -q 'checksum mismatch' "$sec/checksum.err"
printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
