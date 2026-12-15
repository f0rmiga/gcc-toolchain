#!/bin/bash

# Copyright (c) Joby Aviation 2022
# Original authors: Thulio Ferraz Assis (thulio@aspect.dev), Aspect.dev
#
# Copyright (c) Thulio Ferraz Assis 2024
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

set -o errexit -o nounset -o pipefail

# Getting the execroot by navigating to a relative directory from the path of
# BASH_SOURCE[0] is more reliable than navigating to the execroot from $PWD.
# This is due to the fact that the Bazel C++ toolchain can be called from
# different working directories (e.g. rules_foreign_cc rules).
#
# Bazel's sandbox stages the wrapper as a symlink to the same path in the real
# execroot. Following that one link keeps the toolchain outside the sandbox,
# where its sysroot and the glibc linker scripts in it agree on their real
# paths. Symlinks must not be resolved any further: the external repository
# directory may itself be a symlink out of the execroot (e.g. into Bazel's
# repository contents cache), so "../../.." is applied lexically by `cd` and
# `pwd`. Plain `readlink` and these builtins work on any host.
if [[ -z "${EXECROOT:-}" ]]; then
    wrapper="${BASH_SOURCE[0]}"
    if [[ -L "${wrapper}" ]]; then
        target="$(readlink "${wrapper}")"
        if [[ "${target}" != "/"* ]]; then target="${wrapper%/*}/${target}"; fi
        wrapper="${target}"
    fi
    EXECROOT="$(CDPATH='' cd -- "${wrapper%/*}/../../.." && pwd)"
fi
export EXECROOT
export PATH="__PATH__"
args=("$@")

for i in "${!args[@]}"; do
    val="${args[i]}"

    # Make --sysroot flag absolute for GCC.
    if [[ "${val}" == "--sysroot" ]]; then
        next_index=$((i+1))
        val=${args["${next_index}"]}
        if [ -n "${EXT_BUILD_ROOT:-}" ]; then val=${val/"${EXT_BUILD_ROOT}/"/""}; fi
        if [[ "${val}" == "/"* ]]; then
            # The path already seems to be absolute.
            continue
        fi
        args["${next_index}"]="${EXECROOT}/${val}"
    fi
done

# Under `bazel coverage`, Bazel's collect_cc_coverage.sh leaks gcov's per-file
# summary into the test's stdout (test.log): it declares gcov_log but never
# redirects the gcov invocation into it, still unfixed upstream as of Bazel
# master. Bazel only consumes the .gcov.json.gz data files gcov writes to disk,
# never its stdout, so drop the summary when the wrapped tool is gcov running
# under a Bazel coverage test action (COVERAGE_DIR is only set there). stderr
# is left alone so real gcov errors still surface.
if [[ "__binary__" == *gcov && -n "${COVERAGE_DIR:-}" ]]; then
    exec > /dev/null
fi

exec "${EXECROOT}/__binary__" "${args[@]}"
