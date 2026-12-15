<!-- Generated with Stardoc: http://skydoc.bazel.build -->

This module provides the definitions for registering a GCC toolchain for C and C++.


<a id="gcc_toolchain"></a>

## gcc_toolchain

<pre>
gcc_toolchain(<a href="#gcc_toolchain-name">name</a>, <a href="#gcc_toolchain-binary_prefix">binary_prefix</a>, <a href="#gcc_toolchain-enable_fortran">enable_fortran</a>, <a href="#gcc_toolchain-extra_asmflags">extra_asmflags</a>, <a href="#gcc_toolchain-extra_cflags">extra_cflags</a>, <a href="#gcc_toolchain-extra_cxxflags">extra_cxxflags</a>,
              <a href="#gcc_toolchain-extra_enabled_features">extra_enabled_features</a>, <a href="#gcc_toolchain-extra_fflags">extra_fflags</a>, <a href="#gcc_toolchain-extra_known_features">extra_known_features</a>, <a href="#gcc_toolchain-extra_ldflags">extra_ldflags</a>, <a href="#gcc_toolchain-fincludes">fincludes</a>,
              <a href="#gcc_toolchain-gcc_toolchain_workspace_name">gcc_toolchain_workspace_name</a>, <a href="#gcc_toolchain-gcc_version">gcc_version</a>, <a href="#gcc_toolchain-gcc_versions">gcc_versions</a>, <a href="#gcc_toolchain-includes">includes</a>, <a href="#gcc_toolchain-repo_mapping">repo_mapping</a>,
              <a href="#gcc_toolchain-supports_param_files">supports_param_files</a>, <a href="#gcc_toolchain-target_arch">target_arch</a>, <a href="#gcc_toolchain-target_libc">target_libc</a>)
</pre>



**ATTRIBUTES**


| Name  | Description | Type | Mandatory | Default |
| :------------- | :------------- | :------------- | :------------- | :------------- |
| <a id="gcc_toolchain-name"></a>name |  A unique name for this repository.   | <a href="https://bazel.build/concepts/labels#target-names">Name</a> | required |  |
| <a id="gcc_toolchain-binary_prefix"></a>binary_prefix |  An explicit prefix used by each binary in bin/. Defaults to detecting the prefix from the extracted toolchain.   | String | optional | <code>"auto"</code> |
| <a id="gcc_toolchain-enable_fortran"></a>enable_fortran |  Enable Fortran support in the toolchain (the default).   | Boolean | optional | <code>True</code> |
| <a id="gcc_toolchain-extra_asmflags"></a>extra_asmflags |  Extra flags for the assembly preprocessor.   | List of strings | optional | <code>[]</code> |
| <a id="gcc_toolchain-extra_cflags"></a>extra_cflags |  Extra flags for compiling C.   | List of strings | optional | <code>[]</code> |
| <a id="gcc_toolchain-extra_cxxflags"></a>extra_cxxflags |  Extra flags for compiling C++.   | List of strings | optional | <code>[]</code> |
| <a id="gcc_toolchain-extra_enabled_features"></a>extra_enabled_features |  Extra <code>cc_feature</code> features to add to this toolchain in an initially enabled state. This attribute has limited integration with <code>cc_feature</code>, and does not run additional correctness checks or handle things like <code>data</code> files. This is only offered as a migration bridge for projects transitioning to rule-based toolchain configurations, or sharing of simple argument sets with older toolchains.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional | <code>[]</code> |
| <a id="gcc_toolchain-extra_fflags"></a>extra_fflags |  Extra flags for compiling Fortran, if enabled.   | List of strings | optional | <code>[]</code> |
| <a id="gcc_toolchain-extra_known_features"></a>extra_known_features |  Extra <code>cc_feature</code> features to add to this toolchain in an initially disabled state. This attribute has limited integration with <code>cc_feature</code>, and does not run additional correctness checks or handle things like <code>data</code> files. This is only offered as a migration bridge for projects transitioning to rule-based toolchain configurations, or sharing of simple argument sets with older toolchains.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional | <code>[]</code> |
| <a id="gcc_toolchain-extra_ldflags"></a>extra_ldflags |  Extra flags for linking. %workspace% is rendered to the toolchain root path. See https://github.com/bazelbuild/bazel/blob/a48e246e/src/main/java/com/google/devtools/build/lib/rules/cpp/CcToolchainProviderHelper.java#L234-L254.   | List of strings | optional | <code>[]</code> |
| <a id="gcc_toolchain-fincludes"></a>fincludes |  Extra includes for compiling Fortran, if enabled. %workspace% is rendered to the toolchain root path.   | List of strings | optional | <code>[]</code> |
| <a id="gcc_toolchain-gcc_toolchain_workspace_name"></a>gcc_toolchain_workspace_name |  The name given to the gcc-toolchain repository, if the default was not used.   | String | optional | <code>"gcc_toolchain"</code> |
| <a id="gcc_toolchain-gcc_version"></a>gcc_version |  The version of GCC.   | String | optional | <code>"16.2.0"</code> |
| <a id="gcc_toolchain-gcc_versions"></a>gcc_versions |  A JSON dictionary of GCC versions to their download URLs and SHA256 hashes. The structure is {&lt;gcc_version&gt;: {&lt;target_arch&gt;: {url: &lt;url&gt;, sha256: &lt;sha256&gt;}}}.   | String | optional | <code>"{"12.5.0":{"aarch64":{"sha256":"87b5713d02329c10c376b78c4ba3e51fa37367a743c08d92b3be016136b7cf66","url":"https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-12.5.0-aarch64.tar.xz"},"armv7":{"sha256":"5c843f6d3f5988c7a617f9a618b1e56909e278dc7a3300511ff2e9aae7490e60","url":"https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-12.5.0-armv7.tar.xz"},"x86_64":{"sha256":"cefdd561cc2c8afc733f381267773caa7f21c082c6ccedbbbd5daf29fa11fc21","url":"https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-12.5.0-x86_64.tar.xz"}},"13.4.0":{"aarch64":{"sha256":"3445a7839a2f6e47d808a3271ff283f8a538f74bdaadc860c39f8ce0523dc6d0","url":"https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-13.4.0-aarch64.tar.xz"},"armv7":{"sha256":"4f3e489e95451148214d49c52bea3e93b3621e2dac9a1797b8bac5730f5da744","url":"https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-13.4.0-armv7.tar.xz"},"x86_64":{"sha256":"436d4b327aa78aad448553a44f56b4b5770bd57cf93b1f7499ab618bf664b3fe","url":"https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-13.4.0-x86_64.tar.xz"}},"14.3.0":{"aarch64":{"sha256":"152d4d8a9cd48c7a4b53a806617c082314958af1981474cabe64a79aa258f01d","url":"https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-14.3.0-aarch64.tar.xz"},"armv7":{"sha256":"81868f3b4c0cd673df4cf5cfd5b20230cee777dbf728cfaf6f62ac41cdf675c7","url":"https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-14.3.0-armv7.tar.xz"},"x86_64":{"sha256":"d375a2f4eec5e296b6c5b31b1b402087485ffd37456eec81f975675d45fcbb50","url":"https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-14.3.0-x86_64.tar.xz"}},"15.2.0":{"aarch64":{"sha256":"f13873705f4e902d2087ad77393c6c7b4e972728eda545c9c31fa6c5f3f1e3ef","url":"https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-15.2.0-aarch64.tar.xz"},"armv7":{"sha256":"f0fe3f181b9c8fa460f91a585317ce61e0d3773e7265f7d3ba08df98502da882","url":"https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-15.2.0-armv7.tar.xz"},"x86_64":{"sha256":"38fb9eb5d646598ec97fd48e04ea2a76f9bc670e06bda339117a3633b1839b97","url":"https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-15.2.0-x86_64.tar.xz"}},"16.1.0":{"aarch64":{"sha256":"da7f2f89d0a0d50fefb27fe509e5585ceac143676488db21c31a95838546ab4d","url":"https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-16.1.0-aarch64.tar.xz"},"armv7":{"sha256":"8062a002f1f91eb58da2836993955e361c02589144738c0f2974b29b45869459","url":"https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-16.1.0-armv7.tar.xz"},"x86_64":{"sha256":"abb64c0933abbe6bacae4ab6d02c93ba62284c17575d4b5f0a9be794fa9ed9cf","url":"https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-16.1.0-x86_64.tar.xz"}},"16.2.0":{"aarch64":{"sha256":"1cd7733ba7494c989ca83435fffbf382b8dd6815f60894453cf391fe428c502d","url":"https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-16.2.0-aarch64.tar.xz"},"armv7":{"sha256":"313e135d50662973c6dbcd966e4851ba814957f20d114b0232fcb5909f6dfe15","url":"https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-16.2.0-armv7.tar.xz"},"x86_64":{"sha256":"a87db399a280acff7cba8c44e88e4f56d1d27e26647e3aa37ddbee0d3d6789b8","url":"https://github.com/f0rmiga/gcc-builds/releases/download/14122026/gcc-toolchain-16.2.0-x86_64.tar.xz"}}}"</code> |
| <a id="gcc_toolchain-includes"></a>includes |  Extra includes for compiling C and C++. %workspace% is rendered to the toolchain root path. See https://github.com/bazelbuild/bazel/blob/a48e246e/src/main/java/com/google/devtools/build/lib/rules/cpp/CcToolchainProviderHelper.java#L234-L254.   | List of strings | optional | <code>[]</code> |
| <a id="gcc_toolchain-repo_mapping"></a>repo_mapping |  A dictionary from local repository name to global repository name. This allows controls over workspace dependency resolution for dependencies of this repository.&lt;p&gt;For example, an entry <code>"@foo": "@bar"</code> declares that, for any time this repository depends on <code>@foo</code> (such as a dependency on <code>@foo//some:target</code>, it should actually resolve that dependency within globally-declared <code>@bar</code> (<code>@bar//some:target</code>).   | <a href="https://bazel.build/rules/lib/dict">Dictionary: String -> String</a> | required |  |
| <a id="gcc_toolchain-supports_param_files"></a>supports_param_files |  Set <code>supports_param_files = 1</code> on the generated <code>cc_toolchain</code>, which lets Bazel pass linker arguments via an <code>@params</code> file. Enable this when link command lines for large targets overflow <code>ARG_MAX</code> (e.g. <code>collect2: posix_spawn: Argument list too long</code>). Off by default to preserve historical behavior.   | Boolean | optional | <code>False</code> |
| <a id="gcc_toolchain-target_arch"></a>target_arch |  The target architecture this toolchain produces. E.g. x86_64.   | String | required |  |
| <a id="gcc_toolchain-target_libc"></a>target_libc |  The libc name and version reported in the cc toolchain identity. E.g. glibc_2.28.   | String | optional | <code>"local"</code> |


<a id="gcc_declare_toolchain"></a>

## gcc_declare_toolchain

<pre>
gcc_declare_toolchain(<a href="#gcc_declare_toolchain-name">name</a>, <a href="#gcc_declare_toolchain-target_arch">target_arch</a>, <a href="#gcc_declare_toolchain-kwargs">kwargs</a>)
</pre>

Declares a `gcc_toolchain` for every available GCC version.

`name` is the hub repository holding the `toolchain` declarations. Each GCC version gets its
own repository holding the `cc_toolchain`, fetched only when that version is selected through
the `@gcc_toolchain//toolchain:gcc_version` flag.

You should use `gcc_register_toolchain` unless you need to register toolchains manually,
e.g. if you are consuming this repository as a Bzlmod dependency.


**PARAMETERS**


| Name  | Description | Default Value |
| :------------- | :------------- | :------------- |
| <a id="gcc_declare_toolchain-name"></a>name |  The name of the hub repository holding the toolchain declarations.   |  none |
| <a id="gcc_declare_toolchain-target_arch"></a>target_arch |  The target architecture of the toolchain.   |  none |
| <a id="gcc_declare_toolchain-kwargs"></a>kwargs |  The extra arguments passed to <code>gcc_toolchain</code>. See <code>gcc_toolchain</code> for more info. The attributes of the <code>toolchain</code> declarations themselves are also accepted here, since they apply to the hub rather than to <code>gcc_toolchain</code>:<br><br><code>target_compatible_with</code>: constraint_values passed to <code>target_compatible_with</code> of the toolchain. <code>{target_arch}</code> is rendered to the <code>target_arch</code> argument value. Defaults to <code>["@platforms//os:linux", "@platforms//cpu:{target_arch}"]</code>.<br><br><code>extra_target_compatible_with</code>: Additional constraint_values appended to <code>target_compatible_with</code> of the toolchain, on top of the values from the <code>target_compatible_with</code> argument (including its defaults). Unlike <code>target_compatible_with</code>, <code>{target_arch}</code> is not rendered.<br><br><code>target_settings</code>: Additional config_settings passed to <code>target_settings</code> of the toolchain, on top of the GCC version selection. <code>{target_arch}</code> is rendered to the <code>target_arch</code> argument value.<br><br><code>extra_target_settings</code>: Additional config_settings appended to <code>target_settings</code> of the toolchain, on top of the GCC version selection and the <code>target_settings</code> argument. Unlike <code>target_settings</code>, <code>{target_arch}</code> is not rendered.   |  none |


<a id="gcc_register_toolchain"></a>

## gcc_register_toolchain

<pre>
gcc_register_toolchain(<a href="#gcc_register_toolchain-name">name</a>, <a href="#gcc_register_toolchain-target_arch">target_arch</a>, <a href="#gcc_register_toolchain-kwargs">kwargs</a>)
</pre>

Declares a `gcc_toolchain` for every available GCC version and registers all of them.

Which one resolves is selected by the `@gcc_toolchain//toolchain:gcc_version` flag.


**PARAMETERS**


| Name  | Description | Default Value |
| :------------- | :------------- | :------------- |
| <a id="gcc_register_toolchain-name"></a>name |  The name of the hub repository holding the toolchain declarations.   |  none |
| <a id="gcc_register_toolchain-target_arch"></a>target_arch |  The target architecture of the toolchain.   |  none |
| <a id="gcc_register_toolchain-kwargs"></a>kwargs |  The extra arguments passed to <code>gcc_declare_toolchain</code>. See <code>gcc_declare_toolchain</code> for more info.   |  none |


