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

"""Rules for the tests of the AFL++ instrumentation."""

def _aflplusplus_transition_impl(_settings, attr):
    return {
        "//toolchain:aflplusplus": not attr.cmplog,
        "//toolchain:aflplusplus_cmplog": attr.cmplog,
    }

_aflplusplus_transition = transition(
    implementation = _aflplusplus_transition_impl,
    inputs = [],
    outputs = [
        "//toolchain:aflplusplus",
        "//toolchain:aflplusplus_cmplog",
    ],
)

def _forward_binary(ctx, binary):
    executable = ctx.actions.declare_file(ctx.label.name)
    ctx.actions.symlink(
        output = executable,
        target_file = binary.files_to_run.executable,
        is_executable = True,
    )
    return [DefaultInfo(
        executable = executable,
        files = depset([executable]),
        runfiles = ctx.runfiles(files = [executable]).merge(binary.default_runfiles),
    )]

def _aflplusplus_binary_impl(ctx):
    return _forward_binary(ctx, ctx.attr.binary[0][DefaultInfo])

aflplusplus_binary = rule(
    implementation = _aflplusplus_binary_impl,
    doc = "Builds a binary with the aflplusplus flag of the toolchain, or aflplusplus_cmplog.",
    attrs = {
        "binary": attr.label(
            cfg = _aflplusplus_transition,
            doc = "The binary to build.",
            executable = True,
            mandatory = True,
        ),
        "cmplog": attr.bool(
            doc = "Whether to build the CMPLOG variant of the binary.",
        ),
    },
    executable = True,
)

def _exec_binary_impl(ctx):
    return _forward_binary(ctx, ctx.attr.binary[DefaultInfo])

exec_binary = rule(
    implementation = _exec_binary_impl,
    doc = "Builds a binary for the exec configuration.",
    attrs = {
        "binary": attr.label(
            cfg = "exec",
            doc = "The binary to build.",
            executable = True,
            mandatory = True,
        ),
    },
    executable = True,
)
