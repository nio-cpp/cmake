# nio-cpp/cmake

CMake helpers of the [nio](https://github.com/nio-cpp) libraries. A library downloads them by itself.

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
