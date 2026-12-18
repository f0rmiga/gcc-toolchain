# Documentation

For the rules definitions, see [defs.md](./defs.md).

For examples on how to use this repository, see the [examples](../examples).

For how to bump the pinned toolchain tarballs, see
[updating-gcc-builds.md](./updating-gcc-builds.md).


## Getting Started

### Basic Setup

Add the following to your `WORKSPACE` file:

```bazel
load("@bazel_tools//tools/build_defs/repo:http.bzl", "http_archive")

http_archive(
    name = "gcc_toolchain",
    # Add appropriate URL and SHA for your desired version
)

load("@gcc_toolchain//toolchain:repositories.bzl", "gcc_toolchain_dependencies")

gcc_toolchain_dependencies()

load("@gcc_toolchain//toolchain:defs.bzl", "gcc_register_toolchain", "ARCHS")

# Register toolchains for desired architectures
gcc_register_toolchain(
    name = "gcc_toolchain_x86_64",
    target_arch = ARCHS.x86_64,
)

gcc_register_toolchain(
    name = "gcc_toolchain_aarch64", 
    target_arch = ARCHS.aarch64,
)

gcc_register_toolchain(
    name = "gcc_toolchain_armv7",
    target_arch = ARCHS.armv7,
)
```

## Selecting the GCC version

Every GCC version listed in `AVAILABLE_GCC_VERSIONS` is registered as a toolchain, and the
`@gcc_toolchain//toolchain:gcc_version` flag picks which one resolves:

```shell
bazel build --@gcc_toolchain//toolchain:gcc_version=15.2.0 //...
```

Leaving the flag unset uses the `gcc_version` the toolchain was declared with, which defaults to
the newest available version. Only the selected version is downloaded — the others are declared but
never fetched.

Because it is an ordinary build flag, it can be bound to a `.bazelrc` config:

```shell
build:gcc15 --@gcc_toolchain//toolchain:gcc_version=15.2.0
```

To change which version is used while the flag is unset, set it when declaring the toolchain. An
explicit `--@gcc_toolchain//toolchain:gcc_version` still overrides it:

```bazel
gcc_toolchains.toolchain(
    name = "gcc_toolchain_x86_64",
    gcc_version = "15.2.0",
    target_arch = "x86_64",
)
```

Each version also gets a `config_setting`, so build rules can branch on the selected compiler:

```bazel
copts = select({
    "@gcc_toolchain//toolchain:gcc_version_12_5_0": ["-Wno-maybe-uninitialized"],
    "//conditions:default": [],
})
```

Note that these settings only match when the flag is set explicitly, so a `select()` over them
needs a `//conditions:default` branch to cover the unset case.

## Language Support

### Pure C

For C-only code, no additional configuration is needed. The toolchain does not automatically link
`libstdc++`, allowing for clean C compilation without C++ standard library dependencies.

### C++

Full C++ support with modern standards (C++17 by default). The toolchain includes optimized include
paths and flags for improved compilation performance. C++ programs that need the standard library
should explicitly link it:

```bazel
cc_binary(
    name = "my_cpp_program",
    srcs = ["main.cpp"],
    linkopts = ["-lstdc++"],  # Add when using C++ standard library.
)
```

### Fortran

Complete Fortran support including:
- Modern Fortran standards.
- **OpenMP support** for parallel computing.
- Integration with C/C++ code.

Example Fortran target with OpenMP:

```bazel
fortran_library(
    name = "my_fortran_lib",
    srcs = ["source.f90"],
    copts = ["-fopenmp"],
    linkopts = ["-fopenmp"],
)
```

## Advanced Configuration

### Linking C++ Standard Library

The toolchain does not automatically link the C++ standard library, giving you full control over the
linking behavior:

**Dynamic linking (default for C++):**

```bazel
cc_binary(
    name = "my_program",
    srcs = ["main.cpp"],
    linkopts = ["-lstdc++"],
)
```

**Static linking:**

```bazel
cc_binary(
    name = "my_program", 
    srcs = ["main.cpp"],
    linkopts = ["-l:libstdc++.a"],
)
```

**No C++ standard library (for C code or custom implementations):**

```bazel
cc_binary(
    name = "my_c_program",
    srcs = ["main.c"],
    # No additional linkopts needed.
)
```

## Remote Build Execution (RBE)

The toolchain has been optimized for remote execution with improved performance and macOS host
compatibility. Add the following to your `.bazelrc`, replacing `@<gcc_toolchain_workspace>` with the
name given to the `http_archive` when importing this repository:

```shell
build --host_platform=@<gcc_toolchain_workspace>//platforms:x86_64_linux_remote
build --extra_execution_platforms=@<gcc_toolchain_workspace>//platforms:x86_64_linux_remote
build --cpu k8 # Force host platforms other than Linux to use this configuration.
build --crosstool_top=@gcc_toolchain_x86_64//:_cc_toolchain # Allows the toolchain resolution for --cpu k8.
build --strategy=remote
build --genrule_strategy=remote
build --spawn_strategy=remote
```

## Linking with lld

By default the toolchain links with the GNU BFD linker (`ld`). The toolchain also ships LLVM's
`lld`, which you can opt into through the `linker-lld` feature. `lld` is generally faster than BFD
and is a drop-in replacement for most use cases.

Enable it for an individual target with the `features` attribute:

```bazel
cc_binary(
    name = "my_program",
    srcs = ["main.c"],
    features = ["linker-lld"],
)
```

Or enable it for an entire build. Add the following to your `.bazelrc`:

```shell
build:lld --features linker-lld
```

Then build with:

```shell
bazel build --config lld //<your_binary>
```

## Running sanitizers

If you want to run automated tests with the sanitizers enabled, see how we do testing under
`//tests/sanitizers`, and how we call them from CI.

For running the binaries with the sanitizers enabled, check the following topics.

### Address Sanitizer (asan)

Add the following to your `.bazelrc`:

```shell
build:asan --features asan
build:asan --strip never
build:asan --action_env ASAN_OPTIONS=detect_leaks=0:color=always
```

Then run:

```shell
bazel run --config asan //<your_binary>
```

### Leak Sanitizer (lsan)

Add the following to your `.bazelrc`:

```shell
build:lsan --features lsan
build:lsan --strip never
build:lsan --action_env LSAN_OPTIONS=verbosity=1:log_threads=1:report_objects=1
```

Then run:

```shell
bazel run --config lsan //<your_binary>
```

### Thread Sanitizer (tsan)

Add the following to your `.bazelrc`:

```shell
build:tsan --features tsan
build:tsan --strip never
build:tsan --action_env TSAN_OPTIONS=halt_on_error=1:second_deadlock_stack=1
```

Then run:

```shell
bazel run --config tsan //<your_binary>
```

### Undefined Behaviour Sanitizer (ubsan)

Add the following to your `.bazelrc`:

```shell
build:ubsan --features ubsan
build:ubsan --strip never
build:ubsan --action_env UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1
```

Then run:

```shell
bazel run --config ubsan //<your_binary>
```

## Fuzzing with AFL++

The toolchain ships [AFL++](https://aflplus.plus/). The `aflplusplus` flag makes it compile and
link through `afl-cc`, which instruments C, C++ and Fortran code. `afl-cc` leaves the optimization
flags to the build, so prefer `-c opt`:

```shell
bazel build -c opt --@gcc_toolchain//toolchain:aflplusplus //<your_fuzz_target>
```

To instrument a target whatever the flags of the build, give it the `aflplusplus` feature instead.
To leave one out, give it `-aflplusplus`. A feature only applies to the target that has it: the
libraries of a fuzz target need `aflplusplus` as well to be instrumented, and a binary that links
instrumented libraries needs it for the runtime of AFL++. The tools that the build runs are never
instrumented.

Then run the fuzzer of the toolchain:

```shell
bazel run @gcc_toolchain_x86_64//:afl-fuzz -- \
    -i "$PWD/seeds" \
    -o "$PWD/findings" \
    -- "$(realpath bazel-bin/<path_to_your_fuzz_target>)"
```

`realpath` resolves the fuzz target before `bazel run` points `bazel-bin` at the outputs of its own
configuration.

`afl-fuzz` and its tools are built for the target architecture of each toolchain, since they run
where the code under test runs. The dictionaries are in
`@gcc_toolchain_x86_64//:aflplusplus_dictionaries`.

### libFuzzer harnesses

Link the targets that define `LLVMFuzzerTestOneInput` with the `aflplusplus_driver` of the
toolchain that builds them, or with `linkopts = ["-fsanitize=fuzzer"]`:

```bazel
cc_binary(
    name = "my_fuzz_target",
    srcs = ["my_fuzz_target.cc"],
    deps = ["@gcc_toolchain_x86_64//:aflplusplus_driver"],
)
```

### Sanitizers

Combine the flag with the config of a sanitizer:

```shell
bazel build --@gcc_toolchain//toolchain:aflplusplus --config asan //<your_fuzz_target>
```

### CMPLOG

The `aflplusplus_cmplog` flag builds the CMPLOG variant of a target, for `afl-fuzz -c`:

```shell
bazel build --@gcc_toolchain//toolchain:aflplusplus_cmplog //<your_fuzz_target>
```

Both flags build to the same path in `bazel-bin`, so copy the binary of one build before running
the other.

### Campaigns

`aflplusplus_campaign` builds a fuzz target once per variant and runs one `afl-fuzz` for each, all
in the same output directory:

```bazel
load("@gcc_toolchain//aflplusplus:defs.bzl", "aflplusplus_campaign")

aflplusplus_campaign(
    name = "my_campaign",
    sanitizers = [
        "asan",
        "ubsan",
    ],
    secondaries = 4,
    target = ":my_fuzz_target",
)
```

```shell
bazel run -c opt //:my_campaign -- -i "$PWD/seeds" -o "$PWD/findings"
```

The main instance fuzzes the plain variant and keeps the terminal. The others log to
`findings/<instance>.log`: one with CMPLOG, one per sanitizer, and the secondaries, which fuzz the
plain variant with a different power schedule each. The arguments go to every `afl-fuzz`, and those
after a `--` go to the target. `afl-whatsup` summarizes the campaign:

```shell
bazel run @gcc_toolchain_x86_64//:afl-whatsup -- "$PWD/findings"
```

The variants are next to the campaign in `bazel-bin`, such as `my_campaign.plain` and
`my_campaign.asan`, to replay what an instance found. The campaign preloads the runtime of each
sanitizer from the toolchain, and so can a replay:

```shell
libasan="$(bazel info execution_root)/$(bazel cquery --output=files @gcc_toolchain_x86_64//:libasan)"
LD_PRELOAD="${libasan}" bazel-bin/my_campaign.asan < findings/asan/crashes/<crash>
```

### License

AFL++ is licensed under the AGPL-3.0, which matters if you distribute `afl-fuzz` or the
instrumented binaries. The license texts are in `share/doc/afl` of the toolchain.

## Troubleshooting

### Getting Help

- Check the [examples](../examples/) for working configurations.
- Open an issue on [GitHub](https://github.com/f0rmiga/gcc-toolchain/issues) for persistent
  problems.
