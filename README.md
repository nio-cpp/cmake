<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/nio-cpp/logo/main/svg/nio-logo-dark-transparent.svg">
    <img alt="nio" src="https://raw.githubusercontent.com/nio-cpp/logo/main/svg/nio-logo-light-transparent.svg" height="88">
  </picture>
</p>

<h3 align="center">nio-cmake</h3>

<p align="center">CMake helpers of the nio libraries</p>

<p align="center">
  <img alt="CMake 3.24+" src="https://img.shields.io/badge/CMake-3.24%2B-A3A3A3">
  <img alt="Linux, macOS, Windows" src="https://img.shields.io/badge/Linux%20%7C%20macOS%20%7C%20Windows-22C55E">
  <img alt="MIT or Apache 2.0" src="https://img.shields.io/badge/license-MIT%20%7C%20Apache--2.0-FBBF24">
</p>

## What it is

A [nio](https://github.com/nio-cpp) library downloads these helpers by itself.

| File | What it is |
|---|---|
| `nio-cpm.cmake` | dependencies with their versions, `find_package()` of the nio libraries |

## Own dependency provider

Include [CPM.cmake](https://github.com/cpm-cmake/CPM.cmake) first, then take the nio libraries from `nio_provide()`:

```cmake
CPMAddPackage(NAME nio-cmake GIT_REPOSITORY https://github.com/nio-cpp/cmake.git GIT_TAG main DOWNLOAD_ONLY YES)
include(${nio-cmake_SOURCE_DIR}/nio-cpm.cmake)

macro(my_provider method package_name)
    nio_provide(${method} ${package_name} ${ARGN})
endmacro()

cmake_language(SET_DEPENDENCY_PROVIDER my_provider SUPPORTED_METHODS FIND_PACKAGE)
```

Complete projects are in [nio-cpp/examples](https://github.com/nio-cpp/examples).
