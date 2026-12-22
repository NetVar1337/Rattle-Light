# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

"""Hashes the compiler's source, for the header of each file that it writes."""

CLI_COMMON_DEPS = [
    "//compiler/backend/abi/ffi/adapters",
    "//compiler/backend/abi/ffi/foreign",
    "//compiler/backend/abi/ffi/hosted",
    "//compiler/backend/bodies:mir_library",
    "//compiler/backend/codegen",
    "//compiler/backend/link",
    "//compiler/backend/link/prune:link_prune",
    "//compiler/backend/link/versions:link_versions",
    "//compiler/backend/object",
    "//compiler/backend/runtime",
    "//compiler/base",
    "//compiler/cli/header:file_header",
    "//compiler/cli/sparse:sparse_file",
    "//compiler/driver",
    "//compiler/driver/files",
    "//compiler/elaborate",
    "//compiler/encoding",
    "//compiler/engine",
    "//compiler/lemmas/goals:goal_lemmas",
    "//compiler/limits",
    "//compiler/lower",
    "//compiler/pool",
    "//compiler/pool/parallel",
    "//compiler/resolve",
    "//compiler/syntax",
    "//compiler/traits",
    "//library/alloc",
    "//library/global",
    "//library/std",
]

_SourcesInfo = provider("The source of a crate and of those below it.", fields = ["files"])

def _below(deps):
    return [dep[_SourcesInfo].files for dep in deps]

def _collect_impl(_target, ctx):
    # The bootstrap hashes only these, and a crate's folder can also hold licenses.
    files = [file for file in getattr(ctx.rule.files, "srcs", []) if file.extension == "rt"]
    return [_SourcesInfo(files = depset(files, transitive = _below(getattr(ctx.rule.attr, "deps", []))))]

_collect = aspect(implementation = _collect_impl, attr_aspects = ["deps"])

def _sources_impl(ctx):
    return [DefaultInfo(files = depset(ctx.files.srcs, transitive = _below(ctx.attr.deps)))]

_sources = rule(
    implementation = _sources_impl,
    attrs = {
        "deps": attr.label_list(aspects = [_collect]),
        "srcs": attr.label_list(allow_files = True),
    },
)

def all_sources(name, crate = None, leaving_out = [], srcs = None, deps = None):
    """The source of this package's crate and of those below it.

    It doesn't depend on `crate` or on `leaving_out`, so those can depend on the hash.
    `srcs` defaults to every Rattle source in the package. A compiler variant with a different
    entry point gives only the files that it actually uses, so its identity does not name the
    dependencies of the other variants.
    `deps` supplies the dependency labels directly when the caller is a macro whose helper rule
    does not exist yet, or should not exist.
    """
    left_out = [native.package_relative_label(label) for label in leaving_out]
    if deps == None:
        deps = [dep for dep in native.existing_rule(crate)["deps"] if native.package_relative_label(dep) not in left_out]
    _sources(
        name = name,
        srcs = srcs if srcs != None else native.glob(["src/**/*.rt"]),
        visibility = ["//compiler/cli:__pkg__"],
        deps = deps,
    )
