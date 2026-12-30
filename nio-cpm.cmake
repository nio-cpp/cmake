# Helpers which add the dependencies of the nio libraries from sources and answer find_package() for them,
# so the libraries stay as is. CPM.cmake has to be included before.
include_guard(GLOBAL)

if(NOT COMMAND CPMAddPackage)
    message(FATAL_ERROR "nio-cpm.cmake needs CPM.cmake: include it first")
endif()

set(NIO_DEPS_TAG main CACHE STRING "Git tag of the nio libraries")
set(NIO_GITHUB_URL https://github.com/nio-cpp CACHE STRING "Base URL of the nio repositories")

define_property(GLOBAL PROPERTY NIO_PROVIDED_COMPONENTS) # "<package>:<component>"

# Makes find_package(<package>) succeed for a package which is already added: a config in the redirects
# directory is found before any installed one. Works without a dependency provider, so a consumer may have its own
function(_nio_provide_package package)
    if(NOT package)
        return()
    endif()
    string(TOLOWER ${package} lower)
    set(config "${CMAKE_FIND_PACKAGE_REDIRECTS_DIR}/${lower}-config.cmake")
    if(EXISTS "${config}" OR EXISTS "${CMAKE_FIND_PACKAGE_REDIRECTS_DIR}/${package}Config.cmake")
        return()
    endif()
    file(WRITE "${config}" "set(${package}_FOUND TRUE)
get_property(_nio_components GLOBAL PROPERTY NIO_PROVIDED_COMPONENTS)
foreach(_nio_component IN LISTS ${package}_FIND_COMPONENTS)
    if(\"${package}:\${_nio_component}\" IN_LIST _nio_components)
        set(${package}_\${_nio_component}_FOUND TRUE)
    endif()
endforeach()
")
endfunction()

# Called by the groups for themselves: the package and the components it provides
function(nio_group_provide package)
    _nio_provide_package(${package})
    foreach(component IN LISTS ARGN)
        set_property(GLOBAL APPEND PROPERTY NIO_PROVIDED_COMPONENTS "${package}:${component}")
    endforeach()
endfunction()

# Targets of `dir` and its subdirectories
function(_nio_targets_in dir out)
    get_property(targets DIRECTORY ${dir} PROPERTY BUILDSYSTEM_TARGETS)
    get_property(subdirs DIRECTORY ${dir} PROPERTY SUBDIRECTORIES)
    foreach(subdir IN LISTS subdirs)
        _nio_targets_in(${subdir} more)
        list(APPEND targets ${more})
    endforeach()
    set(${out} ${targets} PARENT_SCOPE)
endfunction()

# The libraries log file and line (NIO_LOG_WITH_SOURCE), so __FILE__ of a package starts from its name:
# a path in the CPM cache contains a hash. Targets of the package already exist; the ones created later
# (this project) take the flag from the directory.
function(_nio_map_source_path name dir)
    if(NOT CMAKE_CXX_COMPILER_ID MATCHES "GNU|Clang")
        return()
    endif()
    set(flag "-fmacro-prefix-map=${dir}/=${name}/")
    add_compile_options(${flag})
    _nio_targets_in(${dir} targets)
    foreach(target IN LISTS targets)
        get_target_property(type ${target} TYPE)
        if(type MATCHES "^(STATIC|SHARED|MODULE|OBJECT)_LIBRARY$|^EXECUTABLE$")
            target_compile_options(${target} PRIVATE ${flag})
        endif()
    endforeach()
endfunction()

# A nio library <name> from ${NIO_GITHUB_URL}/<name>.git, built from sources (package nio-<name>)
function(nio_add_internal name)
    cmake_parse_arguments(ARG "" "TAG" "OPTIONS;COMPONENTS" ${ARGN})
    # added by the consumer under another name ("gh:nio-cpp/core" names the package "core")
    if(TARGET nio::${name})
        nio_group_provide(nio-${name} ${ARG_COMPONENTS})
        return()
    endif()
    if(NOT ARG_TAG)
        set(ARG_TAG ${NIO_DEPS_TAG})
    endif()
    CPMAddPackage(
        NAME nio-${name}
        GIT_REPOSITORY ${NIO_GITHUB_URL}/${name}.git
        GIT_TAG ${ARG_TAG}
        OPTIONS ${ARG_OPTIONS}
    )
    _nio_map_source_path(nio-${name} ${nio-${name}_SOURCE_DIR})
    nio_group_provide(nio-${name} ${ARG_COMPONENTS})
endfunction()

# A third-party library. With TARGET the sources are only downloaded, and an INTERFACE (no SOURCES) or STATIC
# library with an alias is declared here, the one the nio libraries expect. Without TARGET the package is added as is
function(nio_add_external name)
    cmake_parse_arguments(ARG "" "PACKAGE;TARGET;LIB_NAME" "INCLUDE_DIRS;SOURCES;COMPILE_FEATURES;COMPILE_DEFINITIONS" ${ARGN})
    if(ARG_TARGET AND TARGET ${ARG_TARGET})
        # already declared, by the consumer or by another nio library
    elseif(NOT ARG_TARGET)
        CPMAddPackage(
            NAME ${name}
            ${ARG_UNPARSED_ARGUMENTS}
        )
    else()
        CPMAddPackage(
            NAME ${name}
            DOWNLOAD_ONLY YES
            ${ARG_UNPARSED_ARGUMENTS}
        )
        if(NOT ARG_LIB_NAME)
            set(ARG_LIB_NAME ${name})
        endif()
        set(include_dirs)
        foreach(dir IN LISTS ARG_INCLUDE_DIRS)
            list(APPEND include_dirs "${${name}_SOURCE_DIR}/${dir}")
        endforeach()
        if(ARG_SOURCES)
            set(sources)
            foreach(source IN LISTS ARG_SOURCES)
                list(APPEND sources "${${name}_SOURCE_DIR}/${source}")
            endforeach()
            add_library(${ARG_LIB_NAME} STATIC ${sources})
            set(scope PUBLIC)
        else()
            add_library(${ARG_LIB_NAME} INTERFACE)
            set(scope INTERFACE)
        endif()
        # SYSTEM: warnings of third-party headers must not break -Werror of the nio libraries
        target_include_directories(${ARG_LIB_NAME} SYSTEM ${scope} ${include_dirs})
        if(ARG_COMPILE_FEATURES)
            target_compile_features(${ARG_LIB_NAME} ${scope} ${ARG_COMPILE_FEATURES})
        endif()
        if(ARG_COMPILE_DEFINITIONS)
            target_compile_definitions(${ARG_LIB_NAME} ${scope} ${ARG_COMPILE_DEFINITIONS})
        endif()
        add_library(${ARG_TARGET} ALIAS ${ARG_LIB_NAME})
    endif()
    _nio_provide_package("${ARG_PACKAGE}")
endfunction()

# Boost headers and libraries from the official cmake release
function(nio_add_boost version hash)
    if(TARGET Boost::headers)
        _nio_provide_package(Boost)
        return()
    endif()
    # Boost is configured once, by whichever library comes first: take what any of them needs
    set(components intrusive json)
    set(BOOST_INCLUDE_LIBRARIES ${components})
    set(BOOST_ENABLE_MPI OFF)
    nio_add_external(Boost
        PACKAGE Boost
        URL https://github.com/boostorg/boost/releases/download/boost-${version}/boost-${version}-cmake.tar.xz
        URL_HASH SHA256=${hash}
        OPTIONS "BOOST_SKIP_INSTALL_RULES ON"
    )
    # the nio libraries link only Boost::headers, but include headers of other Boost libraries (boost/intrusive/..):
    # without this such includes are silently found in a system Boost, if there is one
    foreach(component IN LISTS components)
        target_link_libraries(boost_headers INTERFACE Boost::${component})
    endforeach()
endfunction()

# The dependencies of the nio libraries by name: the only place with their sources and versions.
# A library lists the direct ones in its cmake/deps.cmake. Archives are pinned to a commit and checked by SHA256:
# a tag can be moved to other sources.
function(nio_require)
    foreach(name IN LISTS ARGN)
        if(NOT COMMAND _nio_require_${name})
            message(FATAL_ERROR "nio_require: unknown dependency '${name}'")
        endif()
        cmake_language(CALL _nio_require_${name})
    endforeach()
endfunction()

function(_nio_require_anyany)
    nio_add_external(anyany
        PACKAGE anyany
        VERSION 1.2.2
        URL https://github.com/kelbon/AnyAny/archive/06189afc510f32124bd0b38f7a2f2244e493a023.tar.gz
        URL_HASH SHA256=eb0178b1fb4beb493869e184c3ff9cbf3681c7cb43ad63b74a14a1f34363eeb9
        TARGET anyany::anyanylib
        LIB_NAME anyanylib
        INCLUDE_DIRS include
        COMPILE_FEATURES cxx_std_20
    )
endfunction()

function(_nio_require_clinok)
    nio_add_external(clinok
        PACKAGE clinok
        VERSION 2.0.4
        URL https://github.com/kelbon/clinok/archive/61d186a78595700661df7a1d75c08f649096435c.tar.gz
        URL_HASH SHA256=fa0650cf49cc159b43cb31314e3d9c3ac9a9d1d2857e70bb08d9d15f7a6aaf33
        TARGET clinok::clinoklib
        LIB_NAME clinoklib
        INCLUDE_DIRS include
        SOURCES src/clinok/utils.cpp
        COMPILE_FEATURES cxx_std_20
    )
endfunction()

function(_nio_require_kelcoro)
    nio_add_external(kelcoro
        PACKAGE kelcoro
        VERSION 1.4.11
        URL https://github.com/kelbon/kelcoro/archive/f30fa59f934aaa5346b51ad5342aa87a6795ea69.tar.gz
        URL_HASH SHA256=99c0b01f870a5a15f753b30e912d0ec7df2780eaa0f77c3aeee3c034a169ad47
        TARGET kelcoro::kelcorolib
        LIB_NAME kelcorolib
        INCLUDE_DIRS include
    )
endfunction()

function(_nio_require_pfr_non_boost)
    nio_add_external(pfr_non_boost
        PACKAGE pfr-non-boost
        VERSION 2.3.2
        URL https://github.com/apolukhin/pfr_non_boost/archive/b1a9798677adc191e21dd7904fb42cbe2f2889a7.tar.gz
        URL_HASH SHA256=1b5f1195db247cf67df411d089bb7de4871c672e007575dfae9dca05b6d4c34a
        TARGET pfr::pfr-non-boost
        LIB_NAME pfr-non-boost
        INCLUDE_DIRS include
    )
endfunction()

function(_nio_require_boost)
    nio_add_boost(1.90.0 aca59f889f0f32028ad88ba6764582b63c916ce5f77b31289ad19421a96c555f)
endfunction()

# openssl-cmake does not support the GNU-like Clang of Windows: it falls back to gmake, which cannot read the
# makefile OpenSSL generates there. Build with the tools of Visual Studio instead, the ABI is the same
function(_nio_openssl_msvc source)
    find_program(NIO_OPENSSL_PERL perl REQUIRED)
    execute_process(
        COMMAND "$ENV{ProgramFiles\(x86\)}/Microsoft Visual Studio/Installer/vswhere.exe" -latest -products *
                -find VC/Auxiliary/Build/vcvarsall.bat
        OUTPUT_VARIABLE vcvarsall
        OUTPUT_STRIP_TRAILING_WHITESPACE
        COMMAND_ERROR_IS_FATAL ANY
    )
    if(CMAKE_SYSTEM_PROCESSOR STREQUAL "ARM64")
        set(arch arm64)
        set(platform VC-WIN64-ARM)
    else()
        set(arch x64)
        set(platform VC-WIN64A)
    endif()
    set(debug "")
    if(CMAKE_BUILD_TYPE STREQUAL "Debug")
        set(debug --debug) # the debug runtime, as the rest of the build
    endif()

    set(dir "${CMAKE_BINARY_DIR}/openssl")
    set(crypto "${dir}/libcrypto.lib")
    set(ssl "${dir}/libssl.lib")
    file(MAKE_DIRECTORY "${dir}/include")
    file(WRITE "${dir}/build.bat" "@call \"${vcvarsall}\" ${arch} || exit /b 1
cd /d \"${dir}\" || exit /b 1
\"${NIO_OPENSSL_PERL}\" \"${source}/Configure\" ${platform} no-shared no-tests no-docs ${debug} || exit /b 1
nmake /nologo /S build_libs
")
    add_custom_command(OUTPUT "${crypto}" "${ssl}" COMMAND "${dir}/build.bat" COMMENT "Building OpenSSL" VERBATIM)
    add_custom_target(nio-openssl-build DEPENDS "${crypto}" "${ssl}")

    add_library(OpenSSL::Crypto STATIC IMPORTED GLOBAL)
    set_target_properties(OpenSSL::Crypto PROPERTIES
        IMPORTED_LOCATION "${crypto}"
        INTERFACE_INCLUDE_DIRECTORIES "${dir}/include;${source}/include"
        INTERFACE_LINK_LIBRARIES "ws2_32;gdi32;advapi32;crypt32;user32;bcrypt"
    )
    add_library(OpenSSL::SSL STATIC IMPORTED GLOBAL)
    set_target_properties(OpenSSL::SSL PROPERTIES
        IMPORTED_LOCATION "${ssl}"
        INTERFACE_LINK_LIBRARIES OpenSSL::Crypto
    )
    add_dependencies(OpenSSL::Crypto nio-openssl-build)
    add_dependencies(OpenSSL::SSL nio-openssl-build)

    # for find_package(OpenSSL)
    set(OPENSSL_INCLUDE_DIR "${dir}/include" CACHE PATH "Built by nio" FORCE)
    set(OPENSSL_CRYPTO_LIBRARY "${crypto}" CACHE FILEPATH "Built by nio" FORCE)
    set(OPENSSL_SSL_LIBRARY "${ssl}" CACHE FILEPATH "Built by nio" FORCE)
endfunction()

# OpenSSL from sources through jimmy-park/openssl-cmake, which needs CMake 3.25. The sources are downloaded here:
# with a directory in OPENSSL_SOURCE the wrapper downloads nothing by itself
function(_nio_require_openssl)
    if(NOT OPENSSL_SOURCE AND NOT TARGET OpenSSL::SSL)
        CPMAddPackage(
            NAME openssl-sources
            VERSION 4.0.4
            URL https://github.com/openssl/openssl/releases/download/openssl-4.0.4/openssl-4.0.4.tar.gz
            URL_HASH SHA256=88224ea8adb1e1802465e2c9095decc7ab8b44b55b9bcf734745bfc2acfa4cd2
            DOWNLOAD_ONLY YES
        )
        set(OPENSSL_SOURCE ${openssl-sources_SOURCE_DIR})
    endif()
    if(WIN32 AND NOT MSVC AND NOT MINGW)
        if(NOT TARGET OpenSSL::SSL)
            _nio_openssl_msvc("${OPENSSL_SOURCE}")
        endif()
        _nio_provide_package(OpenSSL)
        return()
    endif()
    nio_add_external(openssl-cmake
        PACKAGE OpenSSL
        VERSION 4.1.0
        URL https://github.com/jimmy-park/openssl-cmake/archive/fe48f6a4c68fe65f69ee76061c90c6705316ff21.tar.gz
        URL_HASH SHA256=778c2c68e4fc7ef65eab5f057cb6261ddb943eae76453cf95729a491018bd7fc
    )
endfunction()

function(_nio_require_benchmark)
    nio_add_external(benchmark
        PACKAGE benchmark
        VERSION 1.9.5
        URL https://github.com/google/benchmark/archive/192ef10025eb2c4cdd392bc502f0c852196baa48.tar.gz
        URL_HASH SHA256=f82705a2726d8f6cdcda274b841f6314dbfc6f731cdda06c946f310ec1cc3ad9
        OPTIONS
            "BENCHMARK_ENABLE_TESTING OFF"
            "BENCHMARK_ENABLE_INSTALL OFF"
    )
endfunction()

function(_nio_require_googletest)
    nio_add_external(googletest
        PACKAGE GTest
        VERSION 1.14.0
        URL https://github.com/google/googletest/archive/f8d7d77c06936315286eb55f8de22cd23c188571.tar.gz
        URL_HASH SHA256=7ff5db23de232a39cbb5c9f5143c355885e30ac596161a6b9fc50c4538bfbf01
        OPTIONS
            "INSTALL_GTEST OFF"
            "BUILD_GMOCK OFF"
    )
endfunction()

# A nio library as a dependency of another one: without its tests, benchmarks, examples and install rules
function(_nio_require_library name)
    nio_add_internal(${name} COMPONENTS ${_nio_components_${name}}
        OPTIONS
            "NIO_ENABLE_TESTING OFF"
            "NIO_ENABLE_BENCHS OFF"
            "NIO_ENABLE_EXAMPLES OFF"
            "NIO_ENABLE_INSTALL OFF"
    )
endfunction()

function(_nio_require_core)
    _nio_require_library(core)
endfunction()

function(_nio_require_io)
    _nio_require_library(io)
endfunction()

function(_nio_require_formats)
    _nio_require_library(formats)
endfunction()

# For a consumer with its own dependency provider: call it from the provider, it handles find_package() of the nio
# libraries and leaves every other package alone. NIO_DEPS_TAG and NIO_GITHUB_URL choose what is fetched.
#
#   macro(my_provider method package_name)
#       nio_provide(${method} ${package_name} ${ARGN})
#       ...
#   endmacro()
set(_nio_components_core base os cli CACHE INTERNAL "")
set(_nio_components_io "" CACHE INTERNAL "")
set(_nio_components_formats json CACHE INTERNAL "")
set(_nio_components_net tls http ws wg CACHE INTERNAL "")
macro(nio_provide method package_name)
    if("${method}" STREQUAL "FIND_PACKAGE" AND "${package_name}" MATCHES "^nio-(core|io|formats|net)$")
        set(_nio_library ${CMAKE_MATCH_1})
        nio_add_internal(${_nio_library} COMPONENTS ${_nio_components_${_nio_library}})
        set(${package_name}_FOUND TRUE)
        cmake_parse_arguments(_nio_args "REQUIRED;QUIET" "" "COMPONENTS;OPTIONAL_COMPONENTS" ${ARGN})
        foreach(_nio_component IN LISTS _nio_args_COMPONENTS _nio_args_OPTIONAL_COMPONENTS)
            if(_nio_component IN_LIST _nio_components_${_nio_library})
                set(${package_name}_${_nio_component}_FOUND TRUE)
            endif()
        endforeach()
    endif()
endmacro()
