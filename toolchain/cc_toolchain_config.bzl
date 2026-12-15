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

"""This module provides the cc_toolchain_config rule.
"""

load("@rules_cc//cc:action_names.bzl", "ACTION_NAMES")
load(
    "@rules_cc//cc:cc_toolchain_config_lib.bzl",
    "action_config",
    "env_entry",
    "env_set",
    "feature",
    "feature_set",
    "flag_group",
    "flag_set",
    "tool",
    "tool_path",
    "with_feature_set",
)
load("@rules_cc//cc/common:cc_common.bzl", "cc_common")
load("@rules_cc//cc/toolchains:cc_toolchain_config_info.bzl", "CcToolchainConfigInfo")
load("@rules_cc//cc/toolchains:feature_injection.bzl", "FeatureInfo", "convert_feature")
load("//toolchain/fortran:action_names.bzl", FORTRAN_ACTION_NAMES = "ACTION_NAMES")

base_compile_actions = [
    ACTION_NAMES.c_compile,
    ACTION_NAMES.cpp_compile,
    ACTION_NAMES.linkstamp_compile,
    ACTION_NAMES.assemble,
    ACTION_NAMES.preprocess_assemble,
    ACTION_NAMES.cpp_header_parsing,
    ACTION_NAMES.cpp_module_compile,
    ACTION_NAMES.cpp_module_codegen,
    ACTION_NAMES.clif_match,
    ACTION_NAMES.lto_backend,
]

base_cpp_compile_actions = [
    ACTION_NAMES.cpp_compile,
    ACTION_NAMES.linkstamp_compile,
    ACTION_NAMES.cpp_header_parsing,
    ACTION_NAMES.cpp_module_compile,
    ACTION_NAMES.cpp_module_codegen,
    ACTION_NAMES.clif_match,
]

preprocessor_compile_actions = [
    ACTION_NAMES.c_compile,
    ACTION_NAMES.cpp_compile,
    ACTION_NAMES.linkstamp_compile,
    ACTION_NAMES.preprocess_assemble,
    ACTION_NAMES.cpp_header_parsing,
    ACTION_NAMES.cpp_module_compile,
    ACTION_NAMES.clif_match,
]

codegen_compile_actions = [
    ACTION_NAMES.c_compile,
    ACTION_NAMES.cpp_compile,
    ACTION_NAMES.linkstamp_compile,
    ACTION_NAMES.assemble,
    ACTION_NAMES.preprocess_assemble,
    ACTION_NAMES.cpp_module_codegen,
    ACTION_NAMES.lto_backend,
]

base_link_actions = [
    ACTION_NAMES.cpp_link_executable,
    ACTION_NAMES.cpp_link_dynamic_library,
    ACTION_NAMES.cpp_link_nodeps_dynamic_library,
]

# What the action configs of Bazel imply, for the ones of this toolchain that replace them.
compile_action_implies = [
    "legacy_compile_flags",
    "user_compile_flags",
    "sysroot",
    "unfiltered_compile_flags",
    "compiler_input_flags",
    "compiler_output_flags",
]

link_executable_action_implies = [
    "strip_debug_symbols",
    "linkstamps",
    "output_execpath_flags",
    "runtime_library_search_directories",
    "library_search_directories",
    "libraries_to_link",
    "force_pic_flags",
    "user_link_flags",
    "legacy_link_flags",
    "linker_param_file",
    "fission_support",
    "sysroot",
]

link_dynamic_library_action_implies = [
    "build_interface_libraries",
    "dynamic_library_linker_tool",
    "strip_debug_symbols",
    "shared_flag",
    "linkstamps",
    "output_execpath_flags",
    "runtime_library_search_directories",
    "library_search_directories",
    "libraries_to_link",
    "user_link_flags",
    "legacy_link_flags",
    "linker_param_file",
    "fission_support",
    "sysroot",
]

# The actions that run through afl-cc with the AFL++ features. afl-cc only defines its macros for
# C++ when it runs g++.
aflplusplus_actions = [
    struct(
        action_names = [ACTION_NAMES.c_compile],
        aflplusplus_compiler = "gcc",
        implies = compile_action_implies,
    ),
    struct(
        action_names = [
            ACTION_NAMES.cpp_compile,
            ACTION_NAMES.linkstamp_compile,
            ACTION_NAMES.cpp_header_parsing,
            ACTION_NAMES.cpp_module_compile,
            ACTION_NAMES.cpp_module_codegen,
        ],
        aflplusplus_compiler = "g++",
        implies = compile_action_implies,
    ),
    struct(
        action_names = [ACTION_NAMES.cpp_link_executable],
        aflplusplus_compiler = "gcc",
        implies = link_executable_action_implies,
    ),
    struct(
        action_names = [
            ACTION_NAMES.cpp_link_dynamic_library,
            ACTION_NAMES.cpp_link_nodeps_dynamic_library,
        ],
        aflplusplus_compiler = "gcc",
        implies = link_dynamic_library_action_implies,
    ),
]

aflplusplus_action_names = [
    action_name
    for actions in aflplusplus_actions
    for action_name in actions.action_names
]

lto_index_actions = [
    ACTION_NAMES.lto_index_for_executable,
    ACTION_NAMES.lto_index_for_dynamic_library,
    ACTION_NAMES.lto_index_for_nodeps_dynamic_library,
]

def _base_only(base, *_):
    return base

def _base_and_fortran(base, *fortran):
    return base + list(fortran)

def _compiler_tools(compiler, aflplusplus_compiler, tool_paths, aflplusplus_tool_paths):
    tools = [tool(path = tool_paths[compiler])]
    if not aflplusplus_tool_paths:
        return tools

    # Bazel takes the first tool whose features are all enabled.
    return [
        tool(
            path = aflplusplus_tool_paths["aflplusplus-cmplog-" + aflplusplus_compiler],
            with_features = [with_feature_set(features = ["aflplusplus-cmplog"])],
        ),
        tool(
            path = aflplusplus_tool_paths["aflplusplus-" + aflplusplus_compiler],
            with_features = [with_feature_set(features = ["aflplusplus"])],
        ),
    ] + tools

def _impl(ctx):
    cxx_builtin_include_directories = ctx.attr.cxx_builtin_include_directories
    tool_paths = ctx.attr.tool_paths
    enable_fortran = ctx.attr.enable_fortran
    fortran_extend = _base_and_fortran if enable_fortran else _base_only
    extra_cflags = ctx.attr.extra_cflags
    extra_cxxflags = ctx.attr.extra_cxxflags
    extra_fflags = ctx.attr.extra_fflags
    extra_ldflags = ctx.attr.extra_ldflags
    extra_asmflags = ctx.attr.extra_asmflags
    extra_known_features = ctx.attr.extra_known_features
    extra_enabled_features = ctx.attr.extra_enabled_features

    # The tools of the build are not what is being fuzzed, so their toolchain has no AFL++.
    aflplusplus_tool_paths = {} if ctx.attr.exec_configuration else ctx.attr.aflplusplus_tool_paths

    action_configs = [
        action_config(
            action_name = action_name,
            implies = actions.implies,
            tools = _compiler_tools(
                "gcc",
                actions.aflplusplus_compiler,
                tool_paths,
                aflplusplus_tool_paths,
            ),
        )
        for actions in aflplusplus_actions
        for action_name in actions.action_names
    ]

    action_configs.append(action_config(
        action_name = "objcopy_embed_data",
        enabled = True,
        tools = [tool(path = tool_paths.get("objcopy"))],
    ))

    default_link_flags_feature = feature(
        name = "default_link_flags",
        enabled = True,
        flag_sets = [
            flag_set(
                actions = fortran_extend(base_link_actions, FORTRAN_ACTION_NAMES.fortran_link_executable),
                flag_groups = [
                    flag_group(
                        flags = [
                            "-Wl,-z,relro,-z,now",
                            "-pass-exit-codes",
                            "-lm",
                            "-ldl",
                            "-lrt",
                            "-pthread",
                        ],
                    ),
                ],
            ),
            flag_set(
                actions = fortran_extend(base_link_actions, FORTRAN_ACTION_NAMES.fortran_link_executable),
                flag_groups = [flag_group(flags = ["-Wl,--gc-sections"])],
                with_features = [with_feature_set(features = ["opt"])],
            ),
        ],
    )

    linker_lld_feature = feature(
        name = "linker-lld",
        enabled = False,
        flag_sets = [
            flag_set(
                actions = fortran_extend(base_link_actions, FORTRAN_ACTION_NAMES.fortran_link_executable) + lto_index_actions,
                flag_groups = [flag_group(flags = ["-fuse-ld=lld"])],
            ),
        ],
    )

    unfiltered_compile_flags_feature = feature(
        name = "unfiltered_compile_flags",
        enabled = True,
        flag_sets = [
            flag_set(
                actions = base_compile_actions,
                flag_groups = [
                    flag_group(
                        flags = [
                            "-no-canonical-prefixes",
                            "-fno-canonical-system-headers",
                            "-Wno-builtin-macro-redefined",
                        ],
                    ),
                ],
            ),
        ],
    )

    redacted_dates_feature = feature(
        name = "redacted_dates",
        enabled = True,
        flag_sets = [
            flag_set(
                actions = fortran_extend(base_compile_actions, FORTRAN_ACTION_NAMES.fortran_compile),
                flag_groups = [
                    flag_group(
                        flags = [
                            "-D__DATE__=\"redacted\"",
                            "-D__TIMESTAMP__=\"redacted\"",
                            "-D__TIME__=\"redacted\"",
                        ],
                    ),
                ],
            ),
        ],
    )

    supports_pic_feature = feature(
        name = "supports_pic",
        enabled = True,
    )

    fortran_compile_flags_feature = feature(
        name = "fortran_compile_flags",
        enabled = True,
    )

    static_libgfortran_feature = feature(name = "static_libgfortran")

    fortran_link_flags_feature = feature(
        name = "fortran_link_flags",
        enabled = True,
        flag_sets = [
            flag_set(
                actions = [FORTRAN_ACTION_NAMES.fortran_link_executable],
                flag_groups = [
                    flag_group(
                        flags = ["-static-libgfortran"],
                    ),
                ],
                with_features = [
                    with_feature_set(
                        features = ["static_libgfortran"],
                    ),
                ],
            ),
        ],
    )

    # Bazel enables the "coverage" feature on every action whenever code coverage is being
    # collected, but rules_cc's legacy gcc_coverage_map_format feature only attaches --coverage to
    # the C/C++ link actions. A fortran_binary that links coverage-instrumented C/C++ objects
    # therefore fails to link with undefined references to __gcov_init, __gcov_exit and
    # __gcov_merge_add, so the flag has to be mirrored onto the Fortran link action.
    #
    # Only the link action is covered. Instrumenting fortran-compile would additionally need
    # rules_fortran to declare the .gcno outputs and report them through InstrumentedFilesInfo;
    # without that, -ftest-coverage would emit undeclared outputs that Bazel discards, so the
    # Fortran sources themselves stay uninstrumented.
    fortran_coverage_feature = feature(
        name = "fortran_coverage",
        enabled = True,
        flag_sets = [
            flag_set(
                actions = [FORTRAN_ACTION_NAMES.fortran_link_executable],
                flag_groups = [
                    flag_group(
                        flags = ["--coverage"],
                    ),
                ],
                with_features = [
                    with_feature_set(
                        features = ["coverage"],
                    ),
                ],
            ),
        ],
    )

    if enable_fortran:
        action_configs.append(action_config(
            action_name = FORTRAN_ACTION_NAMES.fortran_compile,
            enabled = True,
            tools = _compiler_tools("gfortran", "gfortran", tool_paths, aflplusplus_tool_paths),
        ))

        action_configs.append(action_config(
            action_name = FORTRAN_ACTION_NAMES.fortran_link_executable,
            enabled = True,
            tools = _compiler_tools("gfortran", "gfortran", tool_paths, aflplusplus_tool_paths),
        ))

        action_configs.append(action_config(
            action_name = FORTRAN_ACTION_NAMES.fortran_archive,
            enabled = True,
            tools = [tool(path = tool_paths.get("ar"))],
        ))

    default_compile_flags_feature = feature(
        name = "default_compile_flags",
        enabled = True,
        flag_sets = [
            flag_set(
                actions = fortran_extend(base_compile_actions, FORTRAN_ACTION_NAMES.fortran_compile),
                flag_groups = [
                    flag_group(
                        flags = [
                            "-fstack-protector",
                            "-Wall",
                            "-Wunused-but-set-parameter",
                            "-Wno-free-nonheap-object",
                            "-fno-omit-frame-pointer",
                        ],
                    ),
                ],
            ),
            flag_set(
                actions = fortran_extend(base_compile_actions, FORTRAN_ACTION_NAMES.fortran_compile),
                flag_groups = [
                    flag_group(
                        flags = [
                            "-U_FORTIFY_SOURCE",
                            "-D_FORTIFY_SOURCE=1",
                        ],
                    ),
                ],
                with_features = [with_feature_set(features = ["opt"])],
            ),
            flag_set(
                actions = fortran_extend(base_compile_actions, FORTRAN_ACTION_NAMES.fortran_compile),
                flag_groups = [flag_group(flags = ["-g"])],
                with_features = [with_feature_set(features = ["dbg"])],
            ),
            flag_set(
                actions = fortran_extend(base_compile_actions, FORTRAN_ACTION_NAMES.fortran_compile),
                flag_groups = [
                    flag_group(
                        flags = [
                            "-g0",
                            "-O2",
                            "-DNDEBUG",
                            "-ffunction-sections",
                            "-fdata-sections",
                        ],
                    ),
                ],
                with_features = [with_feature_set(features = ["opt"])],
            ),
            flag_set(
                actions = base_cpp_compile_actions + [ACTION_NAMES.lto_backend],
                flag_groups = [flag_group(flags = ["-std=c++17"])],
            ),
        ],
    )

    sanitizers = [
        struct(
            name = "asan",
            cflags = [
                "-fsanitize=address",
                "-DADDRESS_SANITIZER",
                "-g",
                "-fno-omit-frame-pointer",
            ],
            ldflags = [
                "-fsanitize=address",
            ],
        ),
        struct(
            name = "lsan",
            cflags = [
                "-fsanitize=leak",
                "-g",
                "-fno-omit-frame-pointer",
            ],
            ldflags = [
                "-fsanitize=leak",
            ],
        ),
        struct(
            name = "tsan",
            cflags = [
                "-fsanitize=thread",
                "-g",
                "-fno-omit-frame-pointer",
            ],
            ldflags = [
                "-fsanitize=thread",
            ],
        ),
        struct(
            name = "ubsan",
            cflags = [
                "-fsanitize=undefined",
                "-g",
                "-fno-omit-frame-pointer",
            ],
            ldflags = [
                "-fsanitize=undefined",
            ],
        ),
    ]

    sanitizers_features = [
        _sanitizer_feature(sanitizer, fortran_extend)
        for sanitizer in sanitizers
    ]

    # These select the afl-cc wrappers as the tools of the action configs. They repeat what the
    # wrappers export because Bazel does not rerun a compile action when only its tool changes.
    aflplusplus_features = []
    if not ctx.attr.exec_configuration:
        aflplusplus_features = [
            feature(
                name = "aflplusplus",
                enabled = ctx.attr.aflplusplus_enabled or ctx.attr.aflplusplus_cmplog_enabled,
                env_sets = [env_set(
                    actions = aflplusplus_action_names,
                    env_entries = [
                        env_entry(key = "AFL_DONT_OPTIMIZE", value = "1"),
                        env_entry(key = "AFL_QUIET", value = "1"),
                    ],
                )],
            ),
            # Requires instead of implies, for -aflplusplus to turn both off.
            feature(
                name = "aflplusplus-cmplog",
                enabled = ctx.attr.aflplusplus_cmplog_enabled,
                env_sets = [env_set(
                    actions = aflplusplus_action_names,
                    env_entries = [env_entry(key = "AFL_GCC_CMPLOG", value = "1")],
                )],
                requires = [feature_set(features = ["aflplusplus"])],
            ),
        ]

    include_paths_feature = feature(
        name = "include_paths",
        enabled = True,
        flag_sets = [
            flag_set(
                actions = [
                    ACTION_NAMES.preprocess_assemble,
                    ACTION_NAMES.linkstamp_compile,
                    ACTION_NAMES.c_compile,
                    ACTION_NAMES.cpp_compile,
                    ACTION_NAMES.cpp_header_parsing,
                    ACTION_NAMES.cpp_module_compile,
                    ACTION_NAMES.clif_match,
                    ACTION_NAMES.objc_compile,
                    ACTION_NAMES.objcpp_compile,
                ],
                flag_groups = [
                    flag_group(
                        flags = ["-iquote", "%{quote_include_paths}"],
                        iterate_over = "quote_include_paths",
                    ),
                    flag_group(
                        flags = ["-I%{include_paths}"],
                        iterate_over = "include_paths",
                    ),
                    flag_group(
                        flags = ["-isystem", "%{system_include_paths}"],
                        iterate_over = "system_include_paths",
                    ),
                ],
            ),
        ],
    )

    library_search_directories_feature = feature(
        name = "library_search_directories",
        flag_sets = [
            flag_set(
                actions = fortran_extend(base_link_actions, FORTRAN_ACTION_NAMES.fortran_link_executable) + lto_index_actions,
                flag_groups = [
                    flag_group(
                        flags = ["-L%{library_search_directories}"],
                        iterate_over = "library_search_directories",
                        expand_if_available = "library_search_directories",
                    ),
                ],
            ),
        ],
    )

    opt_feature = feature(name = "opt")

    supports_dynamic_linker_feature = feature(
        name = "supports_dynamic_linker",
        enabled = True,
    )

    objcopy_embed_flags_feature = feature(
        name = "objcopy_embed_flags",
        enabled = True,
        flag_sets = [
            flag_set(
                actions = ["objcopy_embed_data"],
                flag_groups = [flag_group(flags = ["-I", "binary"])],
            ),
        ],
    )

    dbg_feature = feature(name = "dbg")

    user_compile_flags_feature = feature(
        name = "user_compile_flags",
        enabled = True,
        flag_sets = [
            flag_set(
                actions = fortran_extend(base_compile_actions, FORTRAN_ACTION_NAMES.fortran_compile),
                flag_groups = [
                    flag_group(
                        flags = ["%{user_compile_flags}"],
                        iterate_over = "user_compile_flags",
                        expand_if_available = "user_compile_flags",
                    ),
                ],
            ),
        ],
    )

    extra_cflags_feature = feature(
        name = "extra_cflags",
        enabled = True,
        flag_sets = [
            flag_set(
                actions = [ACTION_NAMES.c_compile],
                flag_groups = [flag_group(flags = extra_cflags)],
            ),
        ] if len(extra_cflags) > 0 else [],
    )

    extra_cxxflags_feature = feature(
        name = "extra_cxxflags",
        enabled = True,
        flag_sets = [
            flag_set(
                actions = [ACTION_NAMES.cpp_compile],
                flag_groups = [flag_group(flags = extra_cxxflags)],
            ),
        ] if len(extra_cxxflags) > 0 else [],
    )

    extra_fflags_feature = feature(
        name = "extra_fflags",
        enabled = True,
        flag_sets = [
            flag_set(
                actions = [FORTRAN_ACTION_NAMES.fortran_compile],
                flag_groups = [flag_group(flags = extra_fflags)],
            ),
        ] if len(extra_fflags) > 0 else [],
    )

    extra_ldflags_feature = feature(
        name = "extra_ldflags",
        enabled = True,
        flag_sets = [
            flag_set(
                actions = fortran_extend(base_link_actions, FORTRAN_ACTION_NAMES.fortran_link_executable),
                flag_groups = [flag_group(flags = extra_ldflags)],
            ),
        ] if len(extra_ldflags) > 0 else [],
    )

    extra_asmflags_feature = feature(
        name = "extra_asmflags",
        enabled = True,
        flag_sets = [
            flag_set(
                actions = [ACTION_NAMES.preprocess_assemble],
                flag_groups = [flag_group(flags = extra_asmflags)],
            ),
        ] if len(extra_asmflags) > 0 else [],
    )

    sysroot_feature = feature(
        name = "sysroot",
        enabled = True,
        flag_sets = [
            flag_set(
                actions = fortran_extend(
                    [
                        ACTION_NAMES.preprocess_assemble,
                        ACTION_NAMES.linkstamp_compile,
                        ACTION_NAMES.c_compile,
                        ACTION_NAMES.cpp_compile,
                        ACTION_NAMES.cpp_header_parsing,
                        ACTION_NAMES.cpp_module_compile,
                        ACTION_NAMES.cpp_module_codegen,
                        ACTION_NAMES.lto_backend,
                        ACTION_NAMES.clif_match,
                    ] + base_link_actions + lto_index_actions,
                    FORTRAN_ACTION_NAMES.fortran_compile,
                    FORTRAN_ACTION_NAMES.fortran_link_executable,
                ),
                flag_groups = [
                    flag_group(
                        flags = ["--sysroot", "%{sysroot}"],
                        expand_if_available = "sysroot",
                    ),
                ],
            ),
        ],
    )

    features = fortran_extend(
        [
            default_compile_flags_feature,
            include_paths_feature,
            library_search_directories_feature,
            default_link_flags_feature,
            linker_lld_feature,
            supports_dynamic_linker_feature,
            supports_pic_feature,
            objcopy_embed_flags_feature,
            opt_feature,
            dbg_feature,
            user_compile_flags_feature,
            sysroot_feature,
            unfiltered_compile_flags_feature,
            redacted_dates_feature,
            extra_cflags_feature,
            extra_cxxflags_feature,
            extra_ldflags_feature,
            extra_asmflags_feature,
        ],
        fortran_compile_flags_feature,
        static_libgfortran_feature,
        fortran_link_flags_feature,
        fortran_coverage_feature,
        extra_fflags_feature,
    ) + sanitizers_features + aflplusplus_features

    extra_rules_based_features = depset(extra_enabled_features + extra_known_features)
    features.extend([convert_feature(extra_feature[FeatureInfo], enabled = extra_feature in extra_enabled_features) for extra_feature in extra_rules_based_features.to_list()])

    return [
        cc_common.create_cc_toolchain_config_info(
            abi_libc_version = "local",
            abi_version = "local",
            action_configs = action_configs,
            artifact_name_patterns = [],
            cc_target_os = None,
            compiler = "gcc",
            ctx = ctx,
            cxx_builtin_include_directories = cxx_builtin_include_directories,
            features = features,
            host_system_name = "local",
            make_variables = [],
            target_cpu = "local",
            target_libc = "local",
            target_system_name = "local",
            tool_paths = [
                tool_path(name = name, path = path)
                for name, path in tool_paths.items()
            ],
            toolchain_identifier = "local_linux",
        ),
    ]

cc_toolchain_config = rule(
    implementation = _impl,
    attrs = {
        "aflplusplus_cmplog_enabled": attr.bool(mandatory = True),
        "aflplusplus_enabled": attr.bool(mandatory = True),
        "aflplusplus_tool_paths": attr.string_dict(mandatory = True),
        "cxx_builtin_include_directories": attr.string_list(mandatory = True),
        "enable_fortran": attr.bool(mandatory = True),
        "exec_configuration": attr.bool(mandatory = True),
        "extra_cflags": attr.string_list(mandatory = True),
        "extra_cxxflags": attr.string_list(mandatory = True),
        "extra_enabled_features": attr.label_list(mandatory = True),
        "extra_known_features": attr.label_list(mandatory = True),
        "extra_fflags": attr.string_list(mandatory = True),
        "extra_ldflags": attr.string_list(mandatory = True),
        "extra_asmflags": attr.string_list(mandatory = True),
        "tool_paths": attr.string_dict(mandatory = True),
    },
    provides = [CcToolchainConfigInfo],
)

def _sanitizer_feature(sanitizer, fortran_extend):
    feature_sets = [with_feature_set(
        features = [sanitizer.name],
    )]
    return feature(
        name = sanitizer.name,
        flag_sets = [
            flag_set(
                actions = fortran_extend(base_compile_actions, FORTRAN_ACTION_NAMES.fortran_compile),
                flag_groups = [
                    flag_group(
                        flags = sanitizer.cflags,
                    ),
                ],
                with_features = feature_sets,
            ),
            flag_set(
                actions = fortran_extend(base_link_actions, FORTRAN_ACTION_NAMES.fortran_link_executable),
                flag_groups = [
                    flag_group(
                        flags = sanitizer.ldflags,
                    ),
                ],
                with_features = feature_sets,
            ),
        ],
    )
