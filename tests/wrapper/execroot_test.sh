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

set -o errexit -o nounset -o pipefail

root="$(mktemp -d "${TEST_TMPDIR}/execroot_test.XXXXXX")"
root="$(cd "${root}" && pwd -P)"

# The toolchain repository lives outside the execroot and is reached through a
# symlink, like a repository served from the repository contents cache.
repo="${root}/cache/contents/gcc_toolchain"
execroot="${root}/output_base/execroot/_main"
mkdir -p "${repo}/bin" "${repo}/xbin" "${execroot}/external"
ln -s "${repo}" "${execroot}/external/gcc_toolchain"

# A stand-in for the real compiler that reports the execroot the wrapper chose.
cat > "${repo}/bin/gcc" <<'GCC'
#!/bin/bash
echo "${EXECROOT}"
GCC
chmod +x "${repo}/bin/gcc"

sed \
    -e 's|__PATH__|/nonexistent|' \
    -e 's|__binary__|external/gcc_toolchain/bin/gcc|' \
    "${WRAPPER_TEMPLATE}" > "${repo}/xbin/gcc"
chmod +x "${repo}/xbin/gcc"

check() {
    local description="$1" got="$2"
    if [[ "${got}" != "${execroot}" ]]; then
        >&2 echo "FAILED: ${description}: expected EXECROOT '${execroot}', got '${got}'"
        exit 1
    fi
    echo "OK: ${description}"
}

# Bazel actions run the wrapper by its execroot-relative path.
check "relative invocation from the execroot" \
    "$(cd "${execroot}" && env -u EXECROOT external/gcc_toolchain/xbin/gcc)"

# rules_foreign_cc runs it by absolute path from another working directory.
check "absolute invocation from another directory" \
    "$(cd "${root}" && env -u EXECROOT "${execroot}/external/gcc_toolchain/xbin/gcc")"

# The sandbox stages each input as a symlink to the same path in the execroot.
# The wrapper follows that link, so the toolchain runs from the execroot, where
# its sysroot and the glibc linker scripts in it agree on their real paths.
sandbox="${root}/sandbox/execroot/_main"
mkdir -p "${sandbox}/external/gcc_toolchain/bin" "${sandbox}/external/gcc_toolchain/xbin"
for tool in bin/gcc xbin/gcc; do
    ln -s "${execroot}/external/gcc_toolchain/${tool}" "${sandbox}/external/gcc_toolchain/${tool}"
done
check "relative invocation from a sandbox" \
    "$(cd "${sandbox}" && env -u EXECROOT external/gcc_toolchain/xbin/gcc)"
