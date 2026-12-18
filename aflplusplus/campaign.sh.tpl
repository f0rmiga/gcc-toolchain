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

# Runs one afl-fuzz for each variant of a fuzz target, all in the same output directory.

set -o errexit -o nounset -o pipefail

# afl-fuzz has the runfiles of the campaign.
RUNFILES_DIR="$(realpath --no-symlinks "${RUNFILES_DIR:-$0.runfiles}")"
export RUNFILES_DIR
unset RUNFILES_MANIFEST_FILE
readonly AFL_FUZZ="${RUNFILES_DIR}/__afl_fuzz__"
# Each variant has runfiles of its own, with its build of the target.
readonly CAMPAIGN="${RUNFILES_DIR}/__campaign__"
readonly -A TARGETS=(__targets__)
# The sanitizers that get an instance, and their runtimes.
readonly -A SANITIZER_RUNTIMES=(__sanitizer_runtimes__)
readonly SECONDARIES=__secondaries__
# One for each secondary, as AFL++ recommends.
readonly POWER_SCHEDULES=(fast coe lin quad exploit rare explore)

output=
options=()
while (($# > 0)) && [[ "$1" != -- ]]; do
    if [[ "$1" == -o && $# -gt 1 ]]; then
        output=$2
    fi
    options+=("$1")
    shift
done
readonly target_arguments=("${@:2}")

if [[ -z "${output}" ]]; then
    >&2 echo "usage: $(basename "$0") -i <seeds> -o <output> [<afl-fuzz options>] [-- <target arguments>]"
    exit 1
fi
mkdir --parents "${output}"

declare -A pids

stop() {
    kill "${pids[@]}" 2>/dev/null || true
}

interrupted=false
trap 'interrupted=true; stop' INT TERM

start() {
    local -r name=$1
    local -r variant=$2
    shift 2
    (
        # The main instance keeps the terminal, and ends with what the others found.
        if [[ "${name}" == main ]]; then
            export AFL_FINAL_SYNC=1
        else
            exec >"${output}/${name}.log" 2>&1
        fi
        # The machine may not have the runtimes of the sanitizers.
        if [[ -n "${SANITIZER_RUNTIMES[${variant}]:-}" ]]; then
            export AFL_PRELOAD="${SANITIZER_RUNTIMES[${variant}]}${AFL_PRELOAD:+:${AFL_PRELOAD}}"
        fi
        # afl-fuzz only takes an abort for a crash, and has no defaults for the thread sanitizer.
        if [[ "${variant}" == tsan ]]; then
            export TSAN_OPTIONS="halt_on_error=1:abort_on_error=1${TSAN_OPTIONS:+:${TSAN_OPTIONS}}"
        fi
        # The target has the runfiles of its variant.
        local -r runfiles="${CAMPAIGN}.${variant}.runfiles"
        export AFL_TARGET_ENV="RUNFILES_DIR='${runfiles}'${AFL_TARGET_ENV:+ ${AFL_TARGET_ENV}}"
        exec "${AFL_FUZZ}" "$@" "${options[@]}" -- \
            "${runfiles}/${TARGETS[${variant}]}" "${target_arguments[@]}"
    ) &
    pids[${name}]=$!
}

start main plain -M main
if [[ -n "${TARGETS[cmplog]:-}" ]]; then
    start cmplog plain -S cmplog -c "${CAMPAIGN}.cmplog.runfiles/${TARGETS[cmplog]}" -l 2AT
fi
for sanitizer in "${!SANITIZER_RUNTIMES[@]}"; do
    start "${sanitizer}" "${sanitizer}" -S "${sanitizer}"
done
for ((i = 0; i < SECONDARIES; i++)); do
    start "secondary${i}" plain -S "secondary${i}" -p "${POWER_SCHEDULES[i % ${#POWER_SCHEDULES[@]}]}"
done

# The campaign stops when it is interrupted and when an instance fails.
status=0
for _ in "${pids[@]}"; do
    wait -n || status=$?
    if ((status != 0)); then
        break
    fi
done
stopped=()
if [[ "${interrupted}" == false && "${status}" != 0 ]]; then
    for name in "${!pids[@]}"; do
        if [[ "${name}" != main ]] && ! kill -0 "${pids[${name}]}" 2>/dev/null; then
            stopped+=("${name}")
        fi
    done
fi
stop
wait
for name in "${stopped[@]}"; do
    >&2 echo "ERROR: the ${name} instance stopped, see '${output}/${name}.log'."
done
exit "${status}"
