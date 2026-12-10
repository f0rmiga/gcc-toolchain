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

for lib in libstdc++.so.6 libgcc_s.so.1; do
    if ! find -L . -path "*/_solib_*/${lib}" | grep --quiet .; then
        >&2 echo "FAILED: ${lib} is not in the runfiles of ${DYNAMIC_BINARY}"
        exit 1
    fi
done

if [[ "$("${DYNAMIC_BINARY}")" != "runtime libs" ]]; then
    >&2 echo "FAILED: ${DYNAMIC_BINARY} did not run"
    exit 1
fi

if "${READELF}" --dynamic "${STATIC_BINARY}" | grep --quiet --extended-regexp "libstdc\+\+|libgcc_s"; then
    >&2 echo "FAILED: ${STATIC_BINARY} still needs a shared C++ runtime"
    "${READELF}" --dynamic "${STATIC_BINARY}" >&2
    exit 1
fi

if [[ "$("${STATIC_BINARY}")" != "runtime libs" ]]; then
    >&2 echo "FAILED: ${STATIC_BINARY} did not run"
    exit 1
fi

echo "OK"
