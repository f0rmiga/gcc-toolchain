# Copyright (c) Thulio Ferraz Assis 2026
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

"""Rules for fuzzing with AFL++."""

load("@bazel_skylib//lib:dicts.bzl", "dicts")
load("@bazel_skylib//lib:paths.bzl", "paths")

_AFLPLUSPLUS = "//toolchain:aflplusplus"
_AFLPLUSPLUS_CMPLOG = "//toolchain:aflplusplus_cmplog"
_FEATURES = "//command_line_option:features"

_ARCHS = ["aarch64", "armv7", "x86_64"]

_SANITIZERS = ["asan", "lsan", "tsan", "ubsan"]

# The features that make a variant, which those of the build do not change.
_VARIANT_FEATURES = ["aflplusplus", "aflplusplus-cmplog"] + _SANITIZERS

def _variants_transition_impl(settings, attr):
    features = [
        feature
        for feature in settings[_FEATURES]
        if feature.removeprefix("-") not in _VARIANT_FEATURES
    ]
    plain = {
        _AFLPLUSPLUS: True,
        _AFLPLUSPLUS_CMPLOG: False,
        _FEATURES: features,
    }
    variants = {"plain": plain}
    if attr.cmplog:
        variants["cmplog"] = dicts.add(plain, {_AFLPLUSPLUS_CMPLOG: True})
    for sanitizer in attr.sanitizers:
        variants[sanitizer] = dicts.add(plain, {_FEATURES: features + [sanitizer]})
    return variants

_variants_transition = transition(
    implementation = _variants_transition_impl,
    inputs = [_FEATURES],
    outputs = [
        _AFLPLUSPLUS,
        _AFLPLUSPLUS_CMPLOG,
        _FEATURES,
    ],
)

def _runfiles_path(ctx, file):
    if file.short_path.startswith("../"):
        return file.short_path[len("../"):]
    return paths.join(ctx.workspace_name, file.short_path)

def _bash_map(entries):
    return " ".join(['[{}]="{}"'.format(key, value) for key, value in entries.items()])

def _variant_runfiles(ctx, variant, target):
    """Returns the runfiles of a variant, in a tree of their own next to its binary."""
    info = target[DefaultInfo]
    entries = {
        _runfiles_path(ctx, file): file
        for file in info.default_runfiles.files.to_list()
    }
    for symlink in info.default_runfiles.symlinks.to_list():
        entries[paths.join(ctx.workspace_name, symlink.path)] = symlink.target_file
    for symlink in info.default_runfiles.root_symlinks.to_list():
        entries[symlink.path] = symlink.target_file
    if info.files_to_run.repo_mapping_manifest:
        entries["_repo_mapping"] = info.files_to_run.repo_mapping_manifest

    files = []
    for path, file in entries.items():
        declare = ctx.actions.declare_directory if file.is_directory else ctx.actions.declare_file
        output = declare("{}.{}.runfiles/{}".format(ctx.label.name, variant, path))
        ctx.actions.symlink(output = output, target_file = file)
        files.append(output)
    return files

def _aflplusplus_campaign_impl(ctx):
    for index, sanitizer in enumerate(ctx.attr.sanitizers):
        if sanitizer not in _SANITIZERS:
            fail("unknown sanitizer '{}', expected one of {}".format(sanitizer, _SANITIZERS))
        if sanitizer in ctx.attr.sanitizers[:index]:
            fail("the sanitizer '{}' is listed more than once".format(sanitizer))

    runtimes = {sanitizer: [] for sanitizer in ctx.attr.sanitizers}
    for runtime, sanitizer in ctx.attr.sanitizer_runtimes.items():
        if sanitizer in runtimes:
            runtimes[sanitizer].extend(runtime[DefaultInfo].files.to_list())

    runner = ctx.actions.declare_file(ctx.label.name)
    binaries = []
    targets = {}
    files = [ctx.executable.afl_fuzz] + [file for libraries in runtimes.values() for file in libraries]
    for variant, target in ctx.split_attr.target.items():
        executable = target[DefaultInfo].files_to_run.executable
        targets[variant] = _runfiles_path(ctx, executable)

        # For replaying what an instance found.
        binary = ctx.actions.declare_file("{}.{}".format(ctx.label.name, variant))
        ctx.actions.symlink(output = binary, target_file = executable, is_executable = True)
        binaries.append(binary)

        # The variants have the same paths in their runfiles.
        files.extend(_variant_runfiles(ctx, variant, target))

    ctx.actions.expand_template(
        template = ctx.file._runner_template,
        output = runner,
        substitutions = {
            "__afl_fuzz__": _runfiles_path(ctx, ctx.executable.afl_fuzz),
            "__campaign__": _runfiles_path(ctx, runner),
            "__sanitizer_runtimes__": _bash_map({
                sanitizer: ":".join(["${RUNFILES_DIR}/" + _runfiles_path(ctx, file) for file in libraries])
                for sanitizer, libraries in runtimes.items()
            }),
            "__secondaries__": str(ctx.attr.secondaries),
            "__targets__": _bash_map(targets),
        },
        is_executable = True,
    )
    return [DefaultInfo(
        executable = runner,
        files = depset([runner] + binaries),
        runfiles = ctx.runfiles(files = files).merge(
            ctx.attr.afl_fuzz[DefaultInfo].default_runfiles,
        ),
    )]

_aflplusplus_campaign = rule(
    implementation = _aflplusplus_campaign_impl,
    attrs = {
        "afl_fuzz": attr.label(
            cfg = "target",
            executable = True,
            mandatory = True,
        ),
        "cmplog": attr.bool(default = True),
        "sanitizer_runtimes": attr.label_keyed_string_dict(allow_files = True),
        "sanitizers": attr.string_list(),
        "secondaries": attr.int(),
        # Bazel 7 crashes on an executable attribute with a split transition.
        "target": attr.label(
            cfg = _variants_transition,
            mandatory = True,
        ),
        "_runner_template": attr.label(
            allow_single_file = True,
            default = Label("//aflplusplus:campaign.sh.tpl"),
        ),
    },
    executable = True,
)

def aflplusplus_campaign(
        name,
        target,
        afl_fuzz = None,
        cmplog = True,
        sanitizer_runtimes = None,
        sanitizers = [],
        secondaries = 0,
        **kwargs):
    """Runs one afl-fuzz for each variant of a fuzz target, all in the same output directory.

    The main instance fuzzes the plain variant, which is the target built with the aflplusplus flag
    of the toolchain. The arguments of the campaign go to every afl-fuzz, and those after a `--` go
    to the target.

    Args:
        name: The name of the campaign.
        target: The fuzz target.
        afl_fuzz: The afl-fuzz of the toolchain. Defaults to the one of `@gcc_toolchain_<arch>`.
        cmplog: Whether an instance uses the CMPLOG variant.
        sanitizer_runtimes: The sanitizer of each runtime library of the toolchain. Defaults to the
            ones of `@gcc_toolchain_<arch>`.
        sanitizers: The sanitizers that get an instance each, out of asan, lsan, tsan and ubsan.
            The sanitizers of the build do not apply to the variants.
        secondaries: The number of extra instances that fuzz the plain variant.
        **kwargs: The common attributes of the rules.
    """
    if afl_fuzz == None:
        afl_fuzz = select({
            "@platforms//cpu:{}".format(arch): "@gcc_toolchain_{}//:afl-fuzz".format(arch)
            for arch in _ARCHS
        })
    if sanitizer_runtimes == None:
        sanitizer_runtimes = select({
            "@platforms//cpu:{}".format(arch): {
                "@gcc_toolchain_{}//:lib{}".format(arch, sanitizer): sanitizer
                for sanitizer in _SANITIZERS
            }
            for arch in _ARCHS
        })
    _aflplusplus_campaign(
        name = name,
        afl_fuzz = afl_fuzz,
        cmplog = cmplog,
        sanitizer_runtimes = sanitizer_runtimes,
        sanitizers = sanitizers,
        secondaries = secondaries,
        target = target,
        **kwargs
    )
