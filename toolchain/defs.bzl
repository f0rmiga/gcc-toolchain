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

"""This module provides the definitions for registering a GCC toolchain for C and C++.
"""

load("@bazel_lib//lib:utils.bzl", "is_bzlmod_enabled")
load("@bazel_skylib//lib:dicts.bzl", "dicts")
load("@bazel_skylib//lib:paths.bzl", "paths")
load("@bazel_tools//tools/build_defs/repo:utils.bzl", "read_user_netrc", "use_netrc")

_AUTO_BINARY_PREFIX = "auto"

_AFLPLUSPLUS_HELPER_PATH = "lib/afl"

# The name afl-cc is called by for each compiler, and the variable that tells it which one to run.
_AFLPLUSPLUS_COMPILERS = {
    "g++": struct(afl_cc = "afl-g++-fast", compiler_variable = "AFL_CXX"),
    "gcc": struct(afl_cc = "afl-gcc-fast", compiler_variable = "AFL_CC"),
    "gfortran": struct(afl_cc = "afl-gcc-fast", compiler_variable = "AFL_CC"),
}

_AFLPLUSPLUS_TARGET_PROGRAMS = [
    "afl-analyze",
    "afl-cmin",
    "afl-fuzz",
    "afl-gotcpu",
    "afl-showmap",
    "afl-tmin",
    "afl-whatsup",
]

_TRIPLE_BINARY_PREFIXES = {
    "aarch64": "aarch64-linux-",
    "armv7": "arm-linux-gnueabihf-",
    "x86_64": "x86_64-linux-",
}

def _detect_binary_prefix(rctx, target_arch):
    """Resolves the prefix that `bin/` binaries carry in the extracted toolchain.

    Some gcc-builds releases lay the binaries out under the target triple prefix and
    others leave them unprefixed. `as` tells the two layouts apart, since the
    unprefixed layout never provides a prefixed alias for it.

    Args:
        rctx: The repository context, with the toolchain already extracted.
        target_arch: The target architecture of the toolchain.

    Returns:
        The binary prefix, either the target triple prefix or the empty string.
    """
    triple_prefix = _TRIPLE_BINARY_PREFIXES[target_arch]
    if rctx.path("bin/{}as".format(triple_prefix)).exists:
        return triple_prefix
    return ""

def _gcc_toolchain_impl(rctx):
    versions = json.decode(rctx.attr.gcc_versions)
    url = versions[rctx.attr.gcc_version][rctx.attr.target_arch]["url"]
    sha256 = versions[rctx.attr.gcc_version][rctx.attr.target_arch]["sha256"]
    rctx.download_and_extract(
        url = url,
        sha256 = sha256,
        auth = use_netrc(read_user_netrc(rctx), [url], {}),
    )

    absolute_toolchain_root = str(rctx.path("."))
    execroot = paths.normalize(paths.join(absolute_toolchain_root, "..", ".."))
    toolchain_root = paths.relativize(absolute_toolchain_root, execroot)

    def _format_flags(flags):
        return [
            flag.replace("%workspace%", toolchain_root)
            for flag in flags
        ]

    def _format_builtins(builtins):
        # In bzlmod, external dependencies have their own canonical subdirectories, so we can't rely on %workspace%.
        # Instead, we want to resolve paths relative to the root of the module where the toolchain is installed.
        if is_bzlmod_enabled():
            return [d.replace("%workspace%", toolchain_root) for d in builtins]
        return builtins

    target_arch = rctx.attr.target_arch

    binary_prefix = rctx.attr.binary_prefix
    if binary_prefix == _AUTO_BINARY_PREFIX:
        binary_prefix = _detect_binary_prefix(rctx, target_arch)
    tool_paths = _render_tool_paths(rctx, toolchain_root, binary_prefix)
    aflplusplus_tool_paths = _render_aflplusplus_tool_paths(rctx, toolchain_root)
    rctx.file("tool_paths.bzl", "tool_paths = {}\n\naflplusplus_tool_paths = {}\n".format(
        str(tool_paths),
        str(aflplusplus_tool_paths),
    ))

    include_prefix = None
    if target_arch == ARCHS.aarch64:
        include_prefix = "aarch64-linux/"
    elif target_arch == ARCHS.armv7:
        include_prefix = "arm-linux-gnueabihf/"
    elif target_arch == ARCHS.x86_64:
        include_prefix = "x86_64-linux/"

    c_builtin_includes = [
        include.format(
            gcc_version = rctx.attr.gcc_version,
            include_prefix = include_prefix,
        )
        for include in [
            "%workspace%/lib/gcc/{include_prefix}{gcc_version}/include",
            "%workspace%/lib/gcc/{include_prefix}{gcc_version}/include-fixed",
        ] + ([
            "%workspace%/{include_prefix}include",
        ] if target_arch != ARCHS.x86_64 else []) + [
            "%workspace%/sysroot/usr/include",
        ]
    ]

    cxx_builtin_includes = []
    if target_arch == ARCHS.x86_64:
        cxx_builtin_includes.extend([
            include.format(
                gcc_version = rctx.attr.gcc_version,
                include_prefix = include_prefix,
            )
            for include in [
                "%workspace%/include/c++/{gcc_version}",
                "%workspace%/include/c++/{gcc_version}/{include_prefix}",
                "%workspace%/include/c++/{gcc_version}/backward",
            ]
        ])
    else:
        cxx_builtin_includes.extend([
            include.format(
                gcc_version = rctx.attr.gcc_version,
                include_prefix = include_prefix,
            )
            for include in [
                "%workspace%/{include_prefix}include/c++/{gcc_version}",
                "%workspace%/{include_prefix}include/c++/{gcc_version}/{include_prefix}",
                "%workspace%/{include_prefix}include/c++/{gcc_version}/backward",
            ]
        ])

    f_builtin_includes = [
        include.format(
            gcc_version = rctx.attr.gcc_version,
            include_prefix = include_prefix,
        )
        for include in [
            "%workspace%/lib/gcc/{include_prefix}{gcc_version}/finclude",
        ]
    ]

    builtin_include_directories = []
    builtin_include_directories.extend(c_builtin_includes)
    builtin_include_directories.extend(cxx_builtin_includes)
    if rctx.attr.enable_fortran:
        builtin_include_directories.extend(f_builtin_includes)
    builtin_include_directories.extend(rctx.attr.includes)
    if rctx.attr.enable_fortran:
        builtin_include_directories.extend(rctx.attr.fincludes)

    extra_cflags = [
        "-nostdinc",
        "-B%workspace%/bin",
        "-B%workspace%/xbin",
    ]
    extra_cflags.extend([
        "-isystem{}".format(include)
        for include in c_builtin_includes
    ])
    extra_cflags.extend([
        "-I{}".format(include)
        for include in rctx.attr.includes
    ])
    extra_cflags.extend(rctx.attr.extra_cflags)

    extra_cxxflags = [
        "-nostdinc",
        "-nostdinc++",
        "-B%workspace%/bin",
        "-B%workspace%/xbin",
    ]
    extra_cxxflags.extend([
        "-isystem{}".format(include)
        for include in cxx_builtin_includes
    ])
    extra_cxxflags.extend([
        "-isystem{}".format(include)
        for include in c_builtin_includes
    ])
    extra_cxxflags.extend([
        "-I{}".format(include)
        for include in rctx.attr.includes
    ])
    extra_cxxflags.extend(rctx.attr.extra_cxxflags)

    extra_fflags = [
        "-nostdinc",
        "-B%workspace%/bin",
        "-B%workspace%/xbin",
    ]
    extra_fflags.extend([
        "-I{}".format(include)
        for include in f_builtin_includes
    ])
    extra_fflags.extend([
        "-I{}".format(include)
        for include in c_builtin_includes
    ])
    extra_fflags.extend([
        "-I{}".format(finclude)
        for finclude in rctx.attr.fincludes
    ])
    extra_fflags.extend(rctx.attr.extra_fflags)

    # Note: we deliberately do NOT add `-B`/`-L` flags for the sysroot lib dirs
    # (`%workspace%/sysroot/lib`, `%workspace%/sysroot/usr/lib`). GCC already
    # searches them via its built-in sysroot, so they are redundant. They are
    # also harmful to `lld` (the `linker-lld` feature): these flags are relative,
    # so in the sandbox they resolve against the action's cwd, and `lld` then
    # finds glibc's `libm.so`/`libc.so` linker scripts via a path that is not
    # under the absolute sysroot. Unlike BFD, `lld` then refuses to rewrite the
    # absolute `GROUP(/lib/libm.so.6)` entries in those scripts and the link
    # fails with `cannot open /lib/libm.so.6`. Relying on GCC's built-in sysroot
    # keeps both linkers working.
    extra_ldflags = [
        lib.format(
            include_prefix = include_prefix,
        )
        for lib in [
            "-B%workspace%/bin",
            "-B%workspace%/xbin",
            "-B%workspace%/lib",
            "-B%workspace%/{include_prefix}lib",
            "-B%workspace%/lib64",
            "-B%workspace%/{include_prefix}lib64",
            "-L%workspace%/lib",
            "-L%workspace%/{include_prefix}lib",
            "-L%workspace%/lib64",
            "-L%workspace%/{include_prefix}lib64",
        ]
    ]
    extra_ldflags.extend(rctx.attr.extra_ldflags)

    extra_asmflags = []
    extra_asmflags.extend([
        "-isystem{}".format(include)
        for include in c_builtin_includes
    ])
    extra_asmflags.extend([
        "-I{}".format(include)
        for include in rctx.attr.includes
    ])
    extra_asmflags.extend(rctx.attr.extra_asmflags)

    rctx.file("BUILD.bazel", _TOOLCHAIN_BUILD_FILE_CONTENT.format(
        gcc_toolchain_workspace_name = rctx.attr.gcc_toolchain_workspace_name,
        enable_fortran = str(rctx.attr.enable_fortran),
        binary_prefix = binary_prefix,
        include_prefix = include_prefix,

        # Includes
        cxx_builtin_include_directories = _format_builtins(builtin_include_directories),

        # Flags
        extra_cflags = _format_flags(extra_cflags),
        extra_cxxflags = _format_flags(extra_cxxflags),
        extra_fflags = _format_flags(extra_fflags) if rctx.attr.enable_fortran else [],
        extra_ldflags = _format_flags(extra_ldflags),
        extra_asmflags = _format_flags(extra_asmflags),

        # AFL++
        aflplusplus_cmplog_enabled_setting = str(rctx.attr._aflplusplus_cmplog_enabled_setting),
        aflplusplus_enabled_setting = str(rctx.attr._aflplusplus_enabled_setting),
        aflplusplus_helper_path = _AFLPLUSPLUS_HELPER_PATH,
        aflplusplus_target_programs = _AFLPLUSPLUS_TARGET_PROGRAMS,
        exec_configuration_setting = str(rctx.attr._exec_configuration_setting),

        # Features
        extra_enabled_features = [str(feature_label) for feature_label in rctx.attr.extra_enabled_features],
        extra_known_features = [str(feature_label) for feature_label in rctx.attr.extra_known_features],

        # cc_toolchain attributes
        supports_param_files = 1 if rctx.attr.supports_param_files else 0,

        # Fortran, if enabled
        **_fortran_vars(
            rctx.attr.enable_fortran,
            rctx.attr.gcc_toolchain_workspace_name,
            include_prefix,
            binary_prefix,
        )
    ))

def _fortran_vars(enable_fortran, gcc_toolchain_workspace_name, include_prefix, binary_prefix):
    load_ = ""
    toolchain = ""
    includes = ""
    bin_gfortran = ""
    xbin_gfortran = ""
    f951 = ""
    specs = ""

    if enable_fortran:
        load_ = 'load("@{gcc_toolchain_workspace_name}//toolchain/fortran:defs.bzl", "fortran_toolchain")'.format(
            gcc_toolchain_workspace_name = gcc_toolchain_workspace_name,
        )
        toolchain = '''fortran_toolchain(
    name = "_fortran_toolchain",
    cc_toolchain = ":_cc_toolchain",
)'''
        includes = '''
        # Fortran includes
        "lib/gcc/{include_prefix}*/finclude/**",'''.format(include_prefix = include_prefix)
        bin_gfortran = '        "bin/{binary_prefix}gfortran",'.format(binary_prefix = binary_prefix)
        xbin_gfortran = '        "xbin/gfortran",'
        f951 = '        "**/libexec/gcc/**/f951",'
        specs = '''        # Fortran spec files.
        "**/lib*/libgfortran.spec",
        "**/lib*/libgomp.spec",'''

    return dict(
        fortran_load = load_,
        fortran_toolchain = toolchain,
        fortran_includes = includes,
        fortran_bin_gfortran = bin_gfortran,
        fortran_xbin_gfortran = xbin_gfortran,
        fortran_f951 = f951,
        fortran_specs = specs,
    )

AVAILABLE_GCC_VERSIONS = {
    "12.5.0": {
        "aarch64": {
            "url": "https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-12.5.0-aarch64.tar.xz",
            "sha256": "87b5713d02329c10c376b78c4ba3e51fa37367a743c08d92b3be016136b7cf66",
        },
        "armv7": {
            "url": "https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-12.5.0-armv7.tar.xz",
            "sha256": "5c843f6d3f5988c7a617f9a618b1e56909e278dc7a3300511ff2e9aae7490e60",
        },
        "x86_64": {
            "url": "https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-12.5.0-x86_64.tar.xz",
            "sha256": "cefdd561cc2c8afc733f381267773caa7f21c082c6ccedbbbd5daf29fa11fc21",
        },
    },
    "13.4.0": {
        "aarch64": {
            "url": "https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-13.4.0-aarch64.tar.xz",
            "sha256": "3445a7839a2f6e47d808a3271ff283f8a538f74bdaadc860c39f8ce0523dc6d0",
        },
        "armv7": {
            "url": "https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-13.4.0-armv7.tar.xz",
            "sha256": "4f3e489e95451148214d49c52bea3e93b3621e2dac9a1797b8bac5730f5da744",
        },
        "x86_64": {
            "url": "https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-13.4.0-x86_64.tar.xz",
            "sha256": "436d4b327aa78aad448553a44f56b4b5770bd57cf93b1f7499ab618bf664b3fe",
        },
    },
    "14.3.0": {
        "aarch64": {
            "url": "https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-14.3.0-aarch64.tar.xz",
            "sha256": "152d4d8a9cd48c7a4b53a806617c082314958af1981474cabe64a79aa258f01d",
        },
        "armv7": {
            "url": "https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-14.3.0-armv7.tar.xz",
            "sha256": "81868f3b4c0cd673df4cf5cfd5b20230cee777dbf728cfaf6f62ac41cdf675c7",
        },
        "x86_64": {
            "url": "https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-14.3.0-x86_64.tar.xz",
            "sha256": "d375a2f4eec5e296b6c5b31b1b402087485ffd37456eec81f975675d45fcbb50",
        },
    },
    "15.2.0": {
        "aarch64": {
            "url": "https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-15.2.0-aarch64.tar.xz",
            "sha256": "f13873705f4e902d2087ad77393c6c7b4e972728eda545c9c31fa6c5f3f1e3ef",
        },
        "armv7": {
            "url": "https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-15.2.0-armv7.tar.xz",
            "sha256": "f0fe3f181b9c8fa460f91a585317ce61e0d3773e7265f7d3ba08df98502da882",
        },
        "x86_64": {
            "url": "https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-15.2.0-x86_64.tar.xz",
            "sha256": "38fb9eb5d646598ec97fd48e04ea2a76f9bc670e06bda339117a3633b1839b97",
        },
    },
    "16.1.0": {
        "aarch64": {
            "url": "https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-16.1.0-aarch64.tar.xz",
            "sha256": "da7f2f89d0a0d50fefb27fe509e5585ceac143676488db21c31a95838546ab4d",
        },
        "armv7": {
            "url": "https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-16.1.0-armv7.tar.xz",
            "sha256": "8062a002f1f91eb58da2836993955e361c02589144738c0f2974b29b45869459",
        },
        "x86_64": {
            "url": "https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-16.1.0-x86_64.tar.xz",
            "sha256": "abb64c0933abbe6bacae4ab6d02c93ba62284c17575d4b5f0a9be794fa9ed9cf",
        },
    },
    "16.2.0": {
        "aarch64": {
            "url": "https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-16.2.0-aarch64.tar.xz",
            "sha256": "1cd7733ba7494c989ca83435fffbf382b8dd6815f60894453cf391fe428c502d",
        },
        "armv7": {
            "url": "https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-16.2.0-armv7.tar.xz",
            "sha256": "313e135d50662973c6dbcd966e4851ba814957f20d114b0232fcb5909f6dfe15",
        },
        "x86_64": {
            "url": "https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-16.2.0-x86_64.tar.xz",
            "sha256": "a87db399a280acff7cba8c44e88e4f56d1d27e26647e3aa37ddbee0d3d6789b8",
        },
    },
}

DEFAULT_GCC_VERSION = "16.2.0"

_FEATURE_ATTRS = {
    "binary_prefix": attr.string(
        doc = "An explicit prefix used by each binary in bin/. Defaults to detecting the prefix from the extracted toolchain.",
        default = _AUTO_BINARY_PREFIX,
    ),
    "enable_fortran": attr.bool(
        doc = "Enable Fortran support in the toolchain (the default).",
        default = True,
    ),
    "extra_cflags": attr.string_list(
        doc = "Extra flags for compiling C.",
        default = [],
    ),
    "extra_cxxflags": attr.string_list(
        doc = "Extra flags for compiling C++.",
        default = [],
    ),
    "extra_fflags": attr.string_list(
        doc = "Extra flags for compiling Fortran, if enabled.",
        default = [],
    ),
    "extra_ldflags": attr.string_list(
        doc = "Extra flags for linking." +
              " %workspace% is rendered to the toolchain root path." +
              " See https://github.com/bazelbuild/bazel/blob/a48e246e/src/main/java/com/google/devtools/build/lib/rules/cpp/CcToolchainProviderHelper.java#L234-L254.",
        default = [],
    ),
    "extra_asmflags": attr.string_list(
        doc = "Extra flags for the assembly preprocessor.",
        default = [],
    ),
    "extra_enabled_features": attr.label_list(
        doc = ("Extra `cc_feature` features to add to this toolchain in an initially " +
               "enabled state. This attribute has limited integration with `cc_feature`, " +
               "and does not run additional correctness checks or handle things like `data` " +
               "files. This is only offered as a migration bridge for projects transitioning " +
               "to rule-based toolchain configurations, or sharing of simple argument sets " +
               "with older toolchains."),
        default = [],
    ),
    "extra_known_features": attr.label_list(
        doc = ("Extra `cc_feature` features to add to this toolchain in an initially " +
               "disabled state. This attribute has limited integration with `cc_feature`, " +
               "and does not run additional correctness checks or handle things like `data` " +
               "files. This is only offered as a migration bridge for projects transitioning " +
               "to rule-based toolchain configurations, or sharing of simple argument sets " +
               "with older toolchains."),
        default = [],
    ),
    "supports_param_files": attr.bool(
        doc = "Set `supports_param_files = 1` on the generated `cc_toolchain`," +
              " which lets Bazel pass linker arguments via an `@params` file." +
              " Enable this when link command lines for large targets overflow `ARG_MAX`" +
              " (e.g. `collect2: posix_spawn: Argument list too long`)." +
              " Off by default to preserve historical behavior.",
        default = False,
    ),
    "gcc_toolchain_workspace_name": attr.string(
        doc = "The name given to the gcc-toolchain repository, if the default was not used.",
        default = "gcc_toolchain",
    ),
    "gcc_version": attr.string(
        default = DEFAULT_GCC_VERSION,
        doc = "The version of GCC.",
    ),
    "gcc_versions": attr.string(
        default = json.encode(AVAILABLE_GCC_VERSIONS),
        doc = "A JSON dictionary of GCC versions to their download URLs and SHA256 hashes." +
              " The structure is {<gcc_version>: {<target_arch>: {url: <url>, sha256: <sha256>}}}.",
    ),
    "includes": attr.string_list(
        doc = "Extra includes for compiling C and C++." +
              " %workspace% is rendered to the toolchain root path." +
              " See https://github.com/bazelbuild/bazel/blob/a48e246e/src/main/java/com/google/devtools/build/lib/rules/cpp/CcToolchainProviderHelper.java#L234-L254.",
        default = [],
    ),
    "fincludes": attr.string_list(
        doc = "Extra includes for compiling Fortran, if enabled." +
              " %workspace% is rendered to the toolchain root path.",
        default = [],
    ),
    "target_arch": attr.string(
        doc = "The target architecture this toolchain produces. E.g. x86_64.",
        mandatory = True,
    ),
}

# Attributes of the `toolchain` declarations, which live in the hub rather than in the repository
# holding the compiler itself.
_TOOLCHAIN_DECLARATION_ATTRS = {
    "extra_target_compatible_with": attr.label_list(
        doc = "Additional constraint_values appended to target_compatible_with of the toolchain," +
              " on top of the values from the target_compatible_with attribute (including its defaults)." +
              " Unlike target_compatible_with, {target_arch} is not rendered.",
        mandatory = False,
    ),
    "extra_target_settings": attr.label_list(
        doc = "Additional config_settings appended to target_settings of the toolchain, on top of" +
              " the GCC version selection and the target_settings attribute." +
              " Unlike target_settings, {target_arch} is not rendered.",
        mandatory = False,
    ),
    "target_compatible_with": attr.string_list(
        default = [
            "@platforms//os:linux",
            "@platforms//cpu:{target_arch}",
        ],
        doc = "constraint_values passed to target_compatible_with of the toolchain. {target_arch} is rendered to the target_arch attribute value.",
        mandatory = False,
    ),
    "target_settings": attr.string_list(
        default = [],
        doc = "Additional config_settings passed to target_settings of the toolchain, on top of the GCC version selection. {target_arch} is rendered to the target_arch attribute value.",
        mandatory = False,
    ),
}

_PRIVATE_ATTRS = {
    "_aflplusplus_cmplog_enabled_setting": attr.label(
        default = Label("//toolchain:aflplusplus_cmplog_enabled"),
    ),
    "_aflplusplus_enabled_setting": attr.label(
        default = Label("//toolchain:aflplusplus_enabled"),
    ),
    "_aflplusplus_wrapper_sh_template": attr.label(
        default = Label("//toolchain:aflplusplus_wrapper.sh.tpl"),
    ),
    "_exec_configuration_setting": attr.label(
        default = Label("//toolchain:exec_configuration"),
    ),
    "_wrapper_sh_template": attr.label(
        default = Label("//toolchain:wrapper.sh.tpl"),
    ),
}

gcc_toolchain = repository_rule(
    _gcc_toolchain_impl,
    attrs = dicts.add(
        _FEATURE_ATTRS,
        _PRIVATE_ATTRS,
    ),
)

def _sanitize_version(gcc_version):
    return gcc_version.replace(".", "_")

def _gcc_toolchains_hub_impl(rctx):
    target_arch = rctx.attr.target_arch
    gcc_version_flag = str(rctx.attr._gcc_version_flag)

    target_compatible_with = [
        v.format(target_arch = target_arch)
        for v in rctx.attr.target_compatible_with
    ]
    target_compatible_with.extend([str(c) for c in rctx.attr.extra_target_compatible_with])

    extra_target_settings = [
        v.format(target_arch = target_arch)
        for v in rctx.attr.target_settings
    ]
    extra_target_settings.extend([str(c) for c in rctx.attr.extra_target_settings])

    toolchain_repos = rctx.attr.toolchain_repos
    default_gcc_version = rctx.attr.default_gcc_version
    if default_gcc_version not in toolchain_repos:
        fail("The default GCC version {} has no toolchain for {}.".format(default_gcc_version, target_arch))

    content = [_HUB_BUILD_FILE_HEADER]

    content.append('''config_setting(
    name = "_gcc_version_unset",
    flag_values = {{"{gcc_version_flag}": ""}},
)'''.format(gcc_version_flag = gcc_version_flag))

    for gcc_version in sorted(toolchain_repos.keys()):
        content.append('''config_setting(
    name = "_gcc_version_{suffix}",
    flag_values = {{"{gcc_version_flag}": "{gcc_version}"}},
)'''.format(
            suffix = _sanitize_version(gcc_version),
            gcc_version = gcc_version,
            gcc_version_flag = gcc_version_flag,
        ))

    # The default version is selected both when the flag is left at its empty default and when it
    # is set to that version explicitly.
    content.append('''selects.config_setting_group(
    name = "_gcc_version_default",
    match_any = [
        ":_gcc_version_unset",
        ":_gcc_version_{suffix}",
    ],
)'''.format(suffix = _sanitize_version(default_gcc_version)))

    for gcc_version in sorted(toolchain_repos.keys()):
        is_default = gcc_version == default_gcc_version
        suffix = "" if is_default else "_" + _sanitize_version(gcc_version)
        setting = ":_gcc_version_default" if is_default else ":_gcc_version_" + _sanitize_version(gcc_version)
        content.append(_HUB_TOOLCHAIN_TEMPLATE.format(
            suffix = suffix,
            target_compatible_with = target_compatible_with,
            target_settings = [setting] + extra_target_settings,
            toolchain_repo = toolchain_repos[gcc_version],
        ))
        if rctx.attr.enable_fortran:
            content.append(_HUB_FORTRAN_TOOLCHAIN_TEMPLATE.format(
                suffix = suffix,
                target_compatible_with = target_compatible_with,
                target_settings = [setting] + extra_target_settings,
                toolchain_repo = toolchain_repos[gcc_version],
                fortran_toolchain_type = str(rctx.attr._fortran_toolchain_type),
            ))

    # Keep the targets of the selected toolchain reachable under the hub name, so that labels like
    # @gcc_toolchain_x86_64//:libstdcxx keep resolving and follow the selected version.
    aliases = list(_HUB_ALIASED_TARGETS)
    if rctx.attr.enable_fortran:
        aliases.append("_fortran_toolchain")
    for target in aliases:
        actual = {
            ":_gcc_version_" + _sanitize_version(gcc_version): "@{}//:{}".format(toolchain_repo, target)
            for gcc_version, toolchain_repo in toolchain_repos.items()
            if gcc_version != default_gcc_version
        }
        actual["//conditions:default"] = "@{}//:{}".format(toolchain_repos[default_gcc_version], target)
        content.append('''alias(
    name = "{target}",
    actual = select({actual}),
)'''.format(target = target, actual = actual))

    rctx.file("BUILD.bazel", "\n\n".join(content) + "\n")

_gcc_toolchains_hub = repository_rule(
    _gcc_toolchains_hub_impl,
    attrs = dicts.add(
        _TOOLCHAIN_DECLARATION_ATTRS,
        {
            "default_gcc_version": attr.string(
                doc = "The GCC version used when the gcc_version flag is not set.",
                mandatory = True,
            ),
            "enable_fortran": attr.bool(
                doc = "Whether to declare the Fortran toolchains.",
                default = True,
            ),
            "target_arch": attr.string(
                doc = "The target architecture the toolchains produce. E.g. x86_64.",
                mandatory = True,
            ),
            "toolchain_repos": attr.string_dict(
                doc = "Maps each available GCC version to the repository holding its cc_toolchain.",
                mandatory = True,
            ),
            "_fortran_toolchain_type": attr.label(
                default = Label("//toolchain/fortran:toolchain_type"),
            ),
            "_gcc_version_flag": attr.label(
                default = Label("//toolchain:gcc_version"),
            ),
        },
    ),
)

_SHAREABLE_ATTRS = dicts.add(_FEATURE_ATTRS, _TOOLCHAIN_DECLARATION_ATTRS)

ATTRS_SHARED_WITH_MODULE_EXTENSION = {
    attr_name: _SHAREABLE_ATTRS[attr_name]
    for attr_name in [
        "gcc_version",
        "gcc_versions",
        "enable_fortran",
        "extra_cflags",
        "extra_cxxflags",
        "extra_ldflags",
        "extra_fflags",
        "extra_asmflags",
        "extra_enabled_features",
        "extra_known_features",
        "extra_target_compatible_with",
        "extra_target_settings",
        "supports_param_files",
    ]
}

def _render_tool_paths(rctx, path_prefix, binary_prefix):
    relative_tool_paths = {
        "ar": "{path_prefix}/bin/{binary_prefix}ar".format(
            path_prefix = path_prefix,
            binary_prefix = binary_prefix,
        ),
        "as": "{path_prefix}/bin/{binary_prefix}as".format(
            path_prefix = path_prefix,
            binary_prefix = binary_prefix,
        ),
        "cpp": "{path_prefix}/bin/{binary_prefix}cpp".format(
            path_prefix = path_prefix,
            binary_prefix = binary_prefix,
        ),
        "g++": "{path_prefix}/bin/{binary_prefix}g++".format(
            path_prefix = path_prefix,
            binary_prefix = binary_prefix,
        ),
        "gcc": "{path_prefix}/bin/{binary_prefix}gcc".format(
            path_prefix = path_prefix,
            binary_prefix = binary_prefix,
        ),
        "gcov": "{path_prefix}/bin/{binary_prefix}gcov".format(
            path_prefix = path_prefix,
            binary_prefix = binary_prefix,
        ),
        "gfortran": "{path_prefix}/bin/{binary_prefix}gfortran".format(
            path_prefix = path_prefix,
            binary_prefix = binary_prefix,
        ),
        "ld": "{path_prefix}/bin/{binary_prefix}ld".format(
            path_prefix = path_prefix,
            binary_prefix = binary_prefix,
        ),
        "nm": "{path_prefix}/bin/{binary_prefix}nm".format(
            path_prefix = path_prefix,
            binary_prefix = binary_prefix,
        ),
        "objcopy": "{path_prefix}/bin/{binary_prefix}objcopy".format(
            path_prefix = path_prefix,
            binary_prefix = binary_prefix,
        ),
        "objdump": "{path_prefix}/bin/{binary_prefix}objdump".format(
            path_prefix = path_prefix,
            binary_prefix = binary_prefix,
        ),
        "strip": "{path_prefix}/bin/{binary_prefix}strip".format(
            path_prefix = path_prefix,
            binary_prefix = binary_prefix,
        ),
    }

    path_env = ":".join([
        path.format(
            path_prefix = path_prefix,
        )
        for path in [
            # xbin first so that wrappers are found first in PATH when called
            # indirectly by other tools.
            "${{EXECROOT}}/{path_prefix}/xbin",
            "${{EXECROOT}}/{path_prefix}/bin",
        ]
    ])

    tool_paths = {}
    for name, tool_path in relative_tool_paths.items():
        wrapped_tool_path = paths.join("xbin", name)
        rctx.template(
            wrapped_tool_path,
            rctx.attr._wrapper_sh_template,
            substitutions = {
                "__PATH__": path_env,
                "__binary__": tool_path,
            },
            executable = True,
        )
        tool_paths[name] = wrapped_tool_path
    return tool_paths

def _render_aflplusplus_tool_paths(rctx, path_prefix):
    tool_paths = {}
    for compiler, afl_cc in _AFLPLUSPLUS_COMPILERS.items():
        for cmplog in [False, True]:
            name = "aflplusplus-{}{}".format("cmplog-" if cmplog else "", compiler)
            wrapped_tool_path = paths.join("xbin", name)
            rctx.template(
                wrapped_tool_path,
                rctx.attr._aflplusplus_wrapper_sh_template,
                substitutions = {
                    "__afl_cc__": paths.join(path_prefix, "bin", afl_cc.afl_cc),
                    "__afl_path__": paths.join(path_prefix, _AFLPLUSPLUS_HELPER_PATH),
                    "__cmplog__": "true" if cmplog else "false",
                    "__compiler__": paths.join(path_prefix, "xbin", compiler),
                    "__compiler_variable__": afl_cc.compiler_variable,
                },
                executable = True,
            )
            tool_paths[name] = wrapped_tool_path
    return tool_paths

def gcc_declare_toolchain(
        name,
        target_arch,
        **kwargs):
    """Declares a `gcc_toolchain` for every available GCC version.

    `name` is the hub repository holding the `toolchain` declarations. Each GCC version gets its
    own repository holding the `cc_toolchain`, fetched only when that version is selected through
    the `@gcc_toolchain//toolchain:gcc_version` flag.

    You should use `gcc_register_toolchain` unless you need to register toolchains manually,
    e.g. if you are consuming this repository as a Bzlmod dependency.

    Args:
        name: The name of the hub repository holding the toolchain declarations.
        target_arch: The target architecture of the toolchain.
        **kwargs: The extra arguments passed to `gcc_toolchain`. See `gcc_toolchain` for more info.
            The attributes of the `toolchain` declarations themselves are also accepted here,
            since they apply to the hub rather than to `gcc_toolchain`:

            `target_compatible_with`: constraint_values passed to `target_compatible_with` of the
            toolchain. `{target_arch}` is rendered to the `target_arch` argument value. Defaults to
            `["@platforms//os:linux", "@platforms//cpu:{target_arch}"]`.

            `extra_target_compatible_with`: Additional constraint_values appended to
            `target_compatible_with` of the toolchain, on top of the values from the
            `target_compatible_with` argument (including its defaults). Unlike
            `target_compatible_with`, `{target_arch}` is not rendered.

            `target_settings`: Additional config_settings passed to `target_settings` of the
            toolchain, on top of the GCC version selection. `{target_arch}` is rendered to the
            `target_arch` argument value.

            `extra_target_settings`: Additional config_settings appended to `target_settings` of
            the toolchain, on top of the GCC version selection and the `target_settings` argument.
            Unlike `target_settings`, `{target_arch}` is not rendered.
    """
    binary_prefix = kwargs.pop("binary_prefix", None)
    if binary_prefix == None:
        if target_arch not in _TRIPLE_BINARY_PREFIXES:
            fail("Unsupported target architecture: {}".format(target_arch))
        binary_prefix = _AUTO_BINARY_PREFIX

    default_gcc_version = kwargs.pop("gcc_version", DEFAULT_GCC_VERSION)
    gcc_versions = kwargs.pop("gcc_versions", json.encode(AVAILABLE_GCC_VERSIONS))
    enable_fortran = kwargs.pop("enable_fortran", True)
    extra_target_compatible_with = kwargs.pop("extra_target_compatible_with", [])
    target_compatible_with = kwargs.pop("target_compatible_with", None)
    target_settings = kwargs.pop("target_settings", [])
    extra_target_settings = kwargs.pop("extra_target_settings", [])

    # Left in kwargs so that the per-version repositories keep receiving it.
    repo_mapping = kwargs.get("repo_mapping", None)

    extra_cflags = kwargs.pop("extra_cflags", [])
    extra_cxxflags = kwargs.pop("extra_cxxflags", [])
    extra_fflags = kwargs.pop("extra_fflags", [])
    extra_ldflags = kwargs.pop("extra_ldflags", [])
    extra_asmflags = kwargs.pop("extra_asmflags", [])
    extra_enabled_features = kwargs.pop("extra_enabled_features", [])
    extra_known_features = kwargs.pop("extra_known_features", [])
    includes = kwargs.pop("includes", [])
    fincludes = kwargs.pop("fincludes", [])

    toolchain_repos = {}
    for gcc_version in json.decode(gcc_versions):
        toolchain_repo = "{}_{}".format(name, _sanitize_version(gcc_version))
        toolchain_repos[gcc_version] = toolchain_repo
        gcc_toolchain(
            name = toolchain_repo,
            binary_prefix = binary_prefix,
            enable_fortran = enable_fortran,
            extra_cflags = extra_cflags,
            extra_cxxflags = extra_cxxflags,
            extra_fflags = extra_fflags,
            extra_ldflags = extra_ldflags,
            extra_asmflags = extra_asmflags,
            extra_enabled_features = extra_enabled_features,
            extra_known_features = extra_known_features,
            includes = includes,
            fincludes = fincludes,
            gcc_version = gcc_version,
            gcc_versions = gcc_versions,
            target_arch = target_arch,
            **kwargs
        )

    hub_kwargs = {}

    # An explicitly empty target_compatible_with drops the default constraints, so only an omitted
    # one may fall back to the attribute default.
    if target_compatible_with != None:
        hub_kwargs["target_compatible_with"] = target_compatible_with

    # The hub BUILD file resolves @bazel_skylib, @platforms and @rules_cc as well, so it needs the
    # same repository mapping as the per-version repositories.
    if repo_mapping != None:
        hub_kwargs["repo_mapping"] = repo_mapping

    _gcc_toolchains_hub(
        name = name,
        default_gcc_version = default_gcc_version,
        enable_fortran = enable_fortran,
        extra_target_compatible_with = extra_target_compatible_with,
        extra_target_settings = extra_target_settings,
        target_arch = target_arch,
        target_settings = target_settings,
        toolchain_repos = toolchain_repos,
        **hub_kwargs
    )

def gcc_register_toolchain(
        name,
        target_arch,
        **kwargs):
    """Declares a `gcc_toolchain` for every available GCC version and registers all of them.

    Which one resolves is selected by the `@gcc_toolchain//toolchain:gcc_version` flag.

    Args:
        name: The name of the hub repository holding the toolchain declarations.
        target_arch: The target architecture of the toolchain.
        **kwargs: The extra arguments passed to `gcc_declare_toolchain`. See
            `gcc_declare_toolchain` for more info.
    """
    enable_fortran = kwargs.pop("enable_fortran", True)
    gcc_declare_toolchain(name, target_arch, enable_fortran = enable_fortran, **kwargs)
    native.register_toolchains("@{}//:all".format(name))

ARCHS = struct(
    aarch64 = "aarch64",
    armv7 = "armv7",
    x86_64 = "x86_64",
)

# The public targets of a toolchain repository, aliased by the hub so that they track the GCC
# version selected by the flag.
_HUB_ALIASED_TARGETS = ["_cc_toolchain"] + _AFLPLUSPLUS_TARGET_PROGRAMS + [
    "aflplusplus_compiler_files",
    "aflplusplus_dictionaries",
    "aflplusplus_driver",
    "aflplusplus_linker_files",
    "all_files",
    "ar",
    "ar_files",
    "as",
    "as_files",
    "cc_toolchain_config",
    "compiler_files",
    "coverage_files",
    "dwp_files",
    "gcc",
    "gcov",
    "include",
    "ld",
    "ld.bfd",
    "ld_files",
    "lib",
    "libasan",
    "liblsan",
    "libstdcxx",
    "libstdcxx_static",
    "libtsan",
    "libubsan",
    "linker_files",
    "lld_files",
    "nm",
    "objcopy",
    "objcopy_files",
    "objdump",
    "ranlib",
    "readelf",
    "strip",
    "strip_files",
]

_HUB_BUILD_FILE_HEADER = '''\
load("@bazel_skylib//lib:selects.bzl", "selects")

package(default_visibility = ["//visibility:public"])'''

_HUB_TOOLCHAIN_TEMPLATE = '''\
toolchain(
    name = "cc_toolchain{suffix}",
    exec_compatible_with = [
        "@platforms//os:linux",
        "@platforms//cpu:x86_64",
    ],
    target_compatible_with = {target_compatible_with},
    target_settings = {target_settings},
    toolchain = "@{toolchain_repo}//:_cc_toolchain",
    toolchain_type = "@rules_cc//cc:toolchain_type",
)'''

_HUB_FORTRAN_TOOLCHAIN_TEMPLATE = '''\
toolchain(
    name = "fortran_toolchain{suffix}",
    exec_compatible_with = [
        "@platforms//os:linux",
        "@platforms//cpu:x86_64",
    ],
    target_compatible_with = {target_compatible_with},
    target_settings = {target_settings},
    toolchain = "@{toolchain_repo}//:_fortran_toolchain",
    toolchain_type = "{fortran_toolchain_type}",
)'''

_TOOLCHAIN_BUILD_FILE_CONTENT = """\
load("@bazel_skylib//rules:native_binary.bzl", "native_binary")
load("@rules_cc//cc:defs.bzl", "cc_toolchain", "cc_library")
load("@{gcc_toolchain_workspace_name}//toolchain:cc_toolchain_config.bzl", "cc_toolchain_config")
{fortran_load}
load("//:tool_paths.bzl", "aflplusplus_tool_paths", "tool_paths")

package(default_visibility = ["//visibility:public"])

{fortran_toolchain}

cc_toolchain(
    name = "_cc_toolchain",
    all_files = ":all_files",
    ar_files = ":ar_files",
    as_files = ":as_files",
    compiler_files = ":compiler_files",
    dwp_files = ":dwp_files",
    linker_files = ":linker_files",
    objcopy_files = ":objcopy_files",
    strip_files = ":strip_files",
    coverage_files = ":coverage_files",
    supports_param_files = {supports_param_files},
    toolchain_config = ":cc_toolchain_config",
    toolchain_identifier = "gcc-toolchain",
)

cc_toolchain_config(
    name = "cc_toolchain_config",
    aflplusplus_cmplog_enabled = select({{
        "{aflplusplus_cmplog_enabled_setting}": True,
        "//conditions:default": False,
    }}),
    aflplusplus_enabled = select({{
        "{aflplusplus_enabled_setting}": True,
        "//conditions:default": False,
    }}),
    aflplusplus_tool_paths = aflplusplus_tool_paths,
    cxx_builtin_include_directories = {cxx_builtin_include_directories},
    enable_fortran = {enable_fortran},
    exec_configuration = select({{
        "{exec_configuration_setting}": True,
        "//conditions:default": False,
    }}),
    extra_cflags = {extra_cflags},
    extra_cxxflags = {extra_cxxflags},
    extra_fflags = {extra_fflags},
    extra_ldflags = {extra_ldflags},
    extra_asmflags = {extra_asmflags},
    extra_enabled_features = {extra_enabled_features},
    extra_known_features = {extra_known_features},
    tool_paths = tool_paths,
)

filegroup(
    name = "all_files",
    srcs = [
        ":ar_files",
        ":as_files",
        ":compiler_files",
        ":coverage_files",
        ":dwp_files",
        ":linker_files",
        ":objcopy_files",
        ":strip_files",
    ],
)

filegroup(
    name = "compiler_files",
    srcs = [
        ":aflplusplus_compiler_files",
        ":as_files",
        ":gcc",
        ":include",
    ],
    visibility = ["//visibility:public"],
)

filegroup(
    name = "linker_files",
    srcs = [
        ":aflplusplus_linker_files",
        ":ar",
        ":gcc",
        ":lib",
        ":ld_files",
        ":lld_files",
    ],
    visibility = ["//visibility:public"],
)

filegroup(
    name = "ld_files",
    srcs = [
        ":ld",
        ":ld.bfd",
        "xbin/ld",
    ],
    visibility = ["//visibility:public"],
)

filegroup(
    name = "lld_files",
    srcs = glob(["**/lld", "**/ld.lld"], allow_empty = True),
    visibility = ["//visibility:public"],
)

filegroup(
    name = "include",
    srcs = glob([
        # C includes
        "lib/gcc/{include_prefix}*/include/**",
        "lib/gcc/{include_prefix}*/include-fixed/**",
        "{include_prefix}include/**",
        "sysroot/usr/include/**",

        # C++ includes
        "{include_prefix}include/c++/*/**",
        "include/c++/*/**",
        "{include_prefix}include/c++/*/backward/**",
        "include/c++/*/backward/**",
{fortran_includes}
    ], allow_empty=True),
    visibility = ["//visibility:public"],
)

filegroup(
    name = "lib",
    srcs = glob(
        include = [
            "**/*.so",
            "**/*.so.*",
            "**/*.a",
            "**/*.la",
            "**/*.o",
            "**/*.lo",
        ],
        exclude = ["lib*/**/*python*/**"],
        allow_empty = True,
    ),
    visibility = ["//visibility:public"],
)

filegroup(
    name = "gcc",
    srcs = [
        "bin/{binary_prefix}cpp",
        "bin/{binary_prefix}g++",
        "bin/{binary_prefix}gcc",
{fortran_bin_gfortran}
        "xbin/cpp",
        "xbin/g++",
        "xbin/gcc",
{fortran_xbin_gfortran}
    ] + glob([
        "**/libexec/gcc/**/cc1plus",
        "**/libexec/gcc/**/cc1",
{fortran_f951}
        "**/libexec/gcc/**/collect2",
        "**/libexec/gcc/**/lto-wrapper",
        "**/libexec/gcc/**/lto1",
        # These shared objects are needed at runtime by GCC when linked dynamically to them.
        "lib/libgmp.so*",
        "lib/libmpc.so*",
        "lib/libmpfr.so*",
{fortran_specs}
    ], allow_empty=True),
    visibility = ["//visibility:public"],
)

# AFL++. The globs may be empty: the older archives do not ship it.
filegroup(
    name = "aflplusplus_compiler_files",
    srcs = glob(
        [
            "bin/afl-*",
            "{aflplusplus_helper_path}/*.so",
            "{aflplusplus_helper_path}/afl-compiler-rt*.o",
            "xbin/aflplusplus-*",
        ],
        allow_empty = True,
    ),
    visibility = ["//visibility:public"],
)

filegroup(
    name = "aflplusplus_linker_files",
    srcs = [":aflplusplus_compiler_files"] + glob(
        [
            "{aflplusplus_helper_path}/dynamic_list.txt",
            "{aflplusplus_helper_path}/libAFLDriver.a",
        ],
        allow_empty = True,
    ),
    visibility = ["//visibility:public"],
)

# The main() of the libFuzzer harnesses.
cc_library(
    name = "aflplusplus_driver",
    srcs = ["{aflplusplus_helper_path}/libAFLDriver.a"],
    visibility = ["//visibility:public"],
)

# Built for the target platform, where the fuzzing runs.
[
    native_binary(
        name = program,
        src = "sysroot/usr/bin/" + program,
        out = program,
        # Before AFL++ 5.0, afl-cmin is a script that runs the afl-showmap next to it.
        data = [":afl-showmap"] if program == "afl-cmin" else [],
        visibility = ["//visibility:public"],
    )
    for program in {aflplusplus_target_programs}
]

filegroup(
    name = "aflplusplus_dictionaries",
    srcs = glob(
        ["sysroot/usr/share/afl/dictionaries/**"],
        allow_empty = True,
    ),
    visibility = ["//visibility:public"],
)

# Binutils

filegroup(
    name = "ar_files",
    srcs = [
        ":ar",
        "xbin/ar",
    ],
    visibility = ["//visibility:public"],
)

filegroup(
    name = "as_files",
    srcs = [
        ":as",
        "xbin/as",
        ":gcc",
        "xbin/gcc",
    ],
    visibility = ["//visibility:public"],
)

filegroup(
    name = "dwp_files",
    srcs = [],
    visibility = ["//visibility:public"],
)

filegroup(
    name = "objcopy_files",
    srcs = [
        ":objcopy",
        "xbin/objcopy",
    ],
    visibility = ["//visibility:public"],
)

filegroup(
    name = "strip_files",
    srcs = [
        ":strip",
        "xbin/strip",
    ],
    visibility = ["//visibility:public"],
)

filegroup(
    name = "coverage_files",
    srcs = [
        ":gcov",
        "xbin/gcov",
    ],
    visibility = ["//visibility:public"],
)

[
    filegroup(
        name = bin,
        srcs = [
            "bin/{binary_prefix}" + bin,
        ],
        visibility = ["//visibility:public"],
    )
    for bin in [
        "ar",
        "as",
        "gcov",
        "ld",
        "ld.bfd",
        "nm",
        "objcopy",
        "objdump",
        "ranlib",
        "readelf",
        "strip",
    ]
]

cc_library(
    name = "libstdcxx",
    srcs = glob(
        include = ["**/libstdc++.so*"],
        exclude = ["**/*.py"],
    ),
    visibility = ["//visibility:public"],
)

cc_library(
    name = "libstdcxx_static",
    srcs = glob(["**/libstdc++.a"]),
    visibility = ["//visibility:public"],
)

filegroup(
    name = "libasan",
    srcs = glob([
        "**/lib*/libasan.so",
    ], allow_empty=True),
    visibility = ["//visibility:public"],
)

filegroup(
    name = "liblsan",
    srcs = glob([
        "**/lib*/liblsan.so",
    ], allow_empty=True),
    visibility = ["//visibility:public"],
)

filegroup(
    name = "libtsan",
    srcs = glob([
        "**/lib*/libtsan.so",
    ], allow_empty=True),
    visibility = ["//visibility:public"],
)

filegroup(
    name = "libubsan",
    srcs = glob([
        "**/lib*/libubsan.so",
    ], allow_empty=True),
    visibility = ["//visibility:public"],
)
"""
