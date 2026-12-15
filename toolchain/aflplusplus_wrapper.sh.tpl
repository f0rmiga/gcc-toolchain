#!/bin/bash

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

# Runs a compiler of the toolchain through afl-cc.

set -o errexit -o nounset -o pipefail

# See wrapper.sh.tpl for how the execroot is found.
EXECROOT="${EXECROOT:-"$(realpath "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/../../..")"}"
export EXECROOT

# Relative when possible: GCC records the path of the plugins in the debug info.
if [[ -e "__afl_path__" ]]; then
    export AFL_PATH="__afl_path__"
else
    export AFL_PATH="${EXECROOT}/__afl_path__"
fi

export __compiler_variable__="${EXECROOT}/__compiler__"

# Leaves the optimization flags to the compilation mode of the build.
export AFL_DONT_OPTIMIZE=1
export AFL_QUIET=1

if [[ "__cmplog__" == "true" ]]; then
    export AFL_GCC_CMPLOG=1
fi

if [[ ! -x "${EXECROOT}/__afl_cc__" ]]; then
    >&2 echo "ERROR: this toolchain does not ship AFL++: __afl_cc__ is missing."
    >&2 echo "Fuzzing needs a GCC version whose toolchain archive was built with AFL++."
    exit 1
fi

exec "${EXECROOT}/__afl_cc__" "$@"
