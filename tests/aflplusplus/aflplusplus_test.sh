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

# afl-fuzz refuses to start on a machine that is not tuned for fuzzing.
export AFL_I_DONT_CARE_ABOUT_MISSING_CRASHES=1
export AFL_NO_AFFINITY=1
export AFL_NO_UI=1
export AFL_SKIP_CPUFREQ=1

# With the options that the sanitizer configs set, afl-fuzz refuses to start or leaves its own out.
unset ASAN_OPTIONS LSAN_OPTIONS MSAN_OPTIONS UBSAN_OPTIONS

# The machine that runs the test may not have the runtime of the sanitizer that the targets are
# built with.
for runtime in ${SANITIZER_RUNTIMES}; do
    if grep --quiet --text "$(basename "${runtime}")" "${STDIN_TARGET}"; then
        export AFL_PRELOAD="${AFL_PRELOAD:+${AFL_PRELOAD}:}${PWD}/${runtime}"
    fi
done

readonly FUZZ_TIMEOUT_SECS=120
readonly EXEC_TIMEOUT_MSECS=5000

fail() {
    >&2 echo "FAILED: $*"
    exit 1
}

coverage_map() {
    local -r target=$1
    local -r input=$2
    shift 2
    local -r map="${TEST_TMPDIR}/map"

    if ! printf '%s\n' "${input}" | "${TOOL_AFL_SHOWMAP}" -q -o "${map}" -- "${target}" "$@" >&2; then
        fail "afl-showmap could not get a coverage map from '${target}'"
    fi
    cat "${map}"
}

# Inputs that take different code paths must produce different coverage maps.
test_instrumentation() {
    local -r target=$1
    shift
    local shallow deep

    shallow="$(coverage_map "${target}" "hello" "$@")"
    deep="$(coverage_map "${target}" "bug" "$@")"

    if [[ -z "${shallow}" || -z "${deep}" ]]; then
        fail "'${target}' produced an empty coverage map"
    fi
    if [[ "${shallow}" == "${deep}" ]]; then
        fail "'${target}' produced the same coverage map for inputs that take different paths"
    fi
    echo "OK: '${target}' is instrumented"
}

# afl-cc links its runtime, which exports this symbol, in everything that it builds.
test_no_instrumentation() {
    local -r target=$1

    if grep --quiet --text '__afl_area_ptr' "${target}"; then
        fail "'${target}' is instrumented"
    fi
    echo "OK: '${target}' is not instrumented"
}

# The persistent mode macros of afl-cc leave a signature in the binary.
test_persistent_mode() {
    local -r target=$1

    if ! grep --quiet --text '##SIG_AFL_PERSISTENT##' "${target}"; then
        fail "'${target}' was not built in persistent mode"
    fi
    echo "OK: '${target}' is in persistent mode"
}

# afl-fuzz must find the input that crashes the target.
test_fuzzing() {
    local -r name=$1
    local -r crash_prefix=$2
    shift 2

    local -r seeds="${TEST_TMPDIR}/${name}/seeds"
    local -r findings="${TEST_TMPDIR}/${name}/findings"
    mkdir --parents "${seeds}"
    printf 'seed' >"${seeds}/seed"

    # With the default execution timeout, crashes are filed as hangs on the
    # machines that pipe core dumps to a utility.
    if ! AFL_BENCH_UNTIL_CRASH=1 "${TOOL_AFL_FUZZ}" \
        -i "${seeds}" \
        -o "${findings}" \
        -s 1 \
        -t "${EXEC_TIMEOUT_MSECS}" \
        -V "${FUZZ_TIMEOUT_SECS}" \
        "$@" >"${TEST_TMPDIR}/${name}/afl-fuzz.log" 2>&1; then
        cat "${TEST_TMPDIR}/${name}/afl-fuzz.log" >&2
        fail "afl-fuzz failed for '${name}'"
    fi

    local crash
    crash="$(find "${findings}/default/crashes" -name 'id:*' -print -quit)"
    if [[ -z "${crash}" ]]; then
        cat "${TEST_TMPDIR}/${name}/afl-fuzz.log" >&2
        fail "afl-fuzz found no crash for '${name}' in ${FUZZ_TIMEOUT_SECS}s"
    fi
    if [[ "$(head --bytes "${#crash_prefix}" "${crash}")" != "${crash_prefix}" ]]; then
        fail "the crash found for '${name}' is not the expected one: $(head --bytes 64 "${crash}" | od --format c)"
    fi
    echo "OK: afl-fuzz found the crash for '${name}'"
}

# Every instance of a campaign must fuzz in the same output directory, and the ones with CMPLOG or
# a sanitizer must find the crash that only they can.
test_campaign() {
    local -r seeds="${TEST_TMPDIR}/campaign/seeds"
    local -r findings="${TEST_TMPDIR}/campaign/findings"
    local -r log="${TEST_TMPDIR}/campaign/main.log"
    mkdir --parents "${seeds}"
    printf 'seed' >"${seeds}/seed"

    # The campaign preloads the runtimes of its own sanitizers.
    env --unset AFL_PRELOAD "${CAMPAIGN}" \
        -i "${seeds}" \
        -o "${findings}" \
        -s 1 \
        -t "${EXEC_TIMEOUT_MSECS}" \
        -V "${FUZZ_TIMEOUT_SECS}" >"${log}" 2>&1 &
    local -r campaign=$!

    local instance
    local missing="the instances"
    while [[ -n "${missing}" ]] && kill -0 "${campaign}" 2>/dev/null; do
        sleep 1
        missing=
        for instance in main cmplog asan ubsan secondary0; do
            if [[ ! -f "${findings}/${instance}/fuzzer_stats" ]]; then
                missing="the ${instance} instance"
            fi
        done
        for instance in cmplog asan ubsan; do
            if [[ -z "$(find "${findings}/${instance}/crashes" -name 'id:*' -print -quit 2>/dev/null)" ]]; then
                missing="the crash of the ${instance} instance"
            fi
        done
    done
    kill "${campaign}" 2>/dev/null || true
    wait "${campaign}" || true
    if [[ -n "${missing}" ]]; then
        cat "${log}" "${findings}"/*.log >&2 || true
        fail "the campaign stopped without ${missing}"
    fi
    echo "OK: the campaign ran every instance and found the crashes"
}

test_instrumentation "${STDIN_TARGET}"
test_instrumentation "${PERSISTENT_TARGET}"
test_persistent_mode "${PERSISTENT_TARGET}"
test_instrumentation "${FORTRAN_TARGET}"
# The driver of a libFuzzer harness takes `-` for stdin.
test_instrumentation "${HARNESS_TARGET}" -
test_instrumentation "${EXPLICIT_TARGET}"
for target in ${NOT_INSTRUMENTED_TARGETS}; do
    test_no_instrumentation "${target}"
done

test_fuzzing persistent "bug!" -- "${PERSISTENT_TARGET}"
test_fuzzing harness "bug!" -- "${HARNESS_TARGET}"
test_fuzzing cmplog "BGG!GCCAFL++" -c "${MAGIC_TARGET_CMPLOG}" -- "${MAGIC_TARGET}"
test_campaign
