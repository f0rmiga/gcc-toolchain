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

def _variants_transition_impl(settings, attr):
    # A variant only has its own sanitizer, whatever the ones of the build.
    features = [feature for feature in settings[_FEATURES] if feature not in _SANITIZERS]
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

def _bash_map(ctx, files):
    entries = []
    for key in sorted(files):
        runfiles_paths = ["${RUNFILES}/" + _runfiles_path(ctx, file) for file in files[key]]
        entries.append('[{}]="{}"'.format(key, ":".join(runfiles_paths)))
    return " ".join(entries)

def _aflplusplus_campaign_impl(ctx):
    for sanitizer in ctx.attr.sanitizers:
        if sanitizer not in _SANITIZERS:
            fail("unknown sanitizer '{}', expected one of {}".format(sanitizer, _SANITIZERS))

    runtimes = {
        sanitizer: runtime[DefaultInfo].files.to_list()
        for runtime, sanitizer in ctx.attr.sanitizer_runtimes.items()
    }
    targets = {}
    variant_runtimes = {}
    runfiles = ctx.runfiles(files = [ctx.executable.afl_fuzz])
    runfiles = runfiles.merge(ctx.attr.afl_fuzz[DefaultInfo].default_runfiles)
    for variant, target in ctx.split_attr.target.items():
        # The variants have the same path in the runfiles.
        binary = ctx.actions.declare_file("{}.{}".format(ctx.label.name, variant))
        ctx.actions.symlink(
            output = binary,
            target_file = target[DefaultInfo].files_to_run.executable,
            is_executable = True,
        )
        targets[variant] = [binary]
        variant_runtimes[variant] = runtimes.get(variant, [])
        runfiles = runfiles.merge(ctx.runfiles(files = targets[variant] + variant_runtimes[variant]))
        runfiles = runfiles.merge(target[DefaultInfo].default_runfiles)

    runner = ctx.actions.declare_file(ctx.label.name)
    ctx.actions.expand_template(
        template = ctx.file._runner_template,
        output = runner,
        substitutions = {
            "__afl_fuzz__": _runfiles_path(ctx, ctx.executable.afl_fuzz),
            "__sanitizer_runtimes__": _bash_map(ctx, variant_runtimes),
            "__sanitizers__": " ".join(ctx.attr.sanitizers),
            "__secondaries__": str(ctx.attr.secondaries),
            "__targets__": _bash_map(ctx, targets),
        },
        is_executable = True,
    )
    return [DefaultInfo(
        executable = runner,
        runfiles = runfiles,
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

def aflplusplus_campaign(name, target, cmplog = True, sanitizers = [], secondaries = 0, **kwargs):
    """Runs one afl-fuzz for each variant of a fuzz target, all in the same output directory.

    The main instance fuzzes the plain variant, which is the target built with the aflplusplus flag
    of the toolchain. The arguments of the campaign go to every afl-fuzz, and those after a `--` go
    to the target.

    Args:
        name: The name of the campaign.
        target: The fuzz target.
        cmplog: Whether an instance uses the CMPLOG variant.
        sanitizers: The sanitizers that get an instance each, out of asan, lsan, tsan and ubsan.
            The sanitizers of the build do not apply to the variants.
        secondaries: The number of extra instances that fuzz the plain variant.
        **kwargs: The common attributes of the rules.
    """
    _aflplusplus_campaign(
        name = name,
        afl_fuzz = select({
            "@platforms//cpu:{}".format(arch): "@gcc_toolchain_{}//:afl-fuzz".format(arch)
            for arch in _ARCHS
        }),
        cmplog = cmplog,
        sanitizer_runtimes = select({
            "@platforms//cpu:{}".format(arch): {
                "@gcc_toolchain_{}//:lib{}".format(arch, sanitizer): sanitizer
                for sanitizer in _SANITIZERS
            }
            for arch in _ARCHS
        }),
        sanitizers = sanitizers,
        secondaries = secondaries,
        target = target,
        **kwargs
    )
