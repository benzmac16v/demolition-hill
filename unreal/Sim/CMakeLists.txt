# SPDX-License-Identifier: GPL-3.0-or-later
# dh_game: the whole game without an engine, so it can be built and tested
# without Unreal. Unreal compiles the same sources through its own build tool.
#
#   cmake -S unreal/Sim -B build/unreal-sim -G Ninja -DCMAKE_BUILD_TYPE=Release
#   cmake --build build/unreal-sim -j6 && ctest --test-dir build/unreal-sim
cmake_minimum_required(VERSION 3.22)
project(demohill_unreal_sim LANGUAGES CXX)

option(DH_SIM_TESTS "Build the unit tests" ON)
option(DH_SIM_COVERAGE "Measure test coverage (gcc or clang)" OFF)
set(DH_JOLT_DIR "" CACHE PATH "Unpacked Jolt 5.6.0 (default: download it)")

if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
    set(CMAKE_BUILD_TYPE Release)
endif()
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
if(MSVC)
    set(DH_WARNINGS /W4 /WX)
else()
    set(DH_WARNINGS -Wall -Wextra -Wpedantic -Wshadow -Wconversion -Werror)
endif()

# --- Jolt Physics (MIT), the version Godot 4.8 ships ---
if(NOT DH_JOLT_DIR)
    include(FetchContent)
    FetchContent_Declare(jolt_source
        URL https://github.com/jrouwe/JoltPhysics/archive/refs/tags/v5.6.0.tar.gz
        URL_HASH SHA256=6e069ee0172478cc78182047aac87e5310ba14a67a53348ae14cc37801fd3f8e
        SOURCE_SUBDIR none)  # its own CMake files aren't used
    FetchContent_MakeAvailable(jolt_source)
    set(DH_JOLT_DIR ${jolt_source_SOURCE_DIR})
endif()
file(GLOB_RECURSE jolt_sources CONFIGURE_DEPENDS ${DH_JOLT_DIR}/Jolt/*.cpp)
list(FILTER jolt_sources EXCLUDE REGEX "/Jolt/(Compute|Renderer|Shaders)/")
add_library(dh_jolt STATIC ${jolt_sources})
target_include_directories(dh_jolt SYSTEM PUBLIC ${DH_JOLT_DIR})
target_compile_features(dh_jolt PUBLIC cxx_std_20)
if(NOT MSVC)
    # Unreal's own baseline for 64-bit PCs.
    target_compile_options(dh_jolt PUBLIC -msse4.2 -mpopcnt PRIVATE -w)
endif()

add_subdirectory(${CMAKE_CURRENT_SOURCE_DIR}/../../native/core ${CMAKE_CURRENT_BINARY_DIR}/core)

file(GLOB_RECURSE sim_sources CONFIGURE_DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/src/*.cpp)
add_library(dh_game STATIC ${sim_sources})
target_include_directories(dh_game PUBLIC include)
target_link_libraries(dh_game PUBLIC dh_core PRIVATE dh_jolt)
target_compile_options(dh_game PRIVATE ${DH_WARNINGS})
if(NOT MSVC)
    # Unreal builds without either, so nothing here may need them.
    target_compile_options(dh_game PRIVATE -fno-exceptions -fno-rtti)
endif()
if(DH_SIM_COVERAGE)
    target_compile_options(dh_game PRIVATE --coverage -O0 -fno-inline)
    target_link_options(dh_game PUBLIC --coverage)
endif()

if(DH_SIM_TESTS AND NOT CMAKE_CROSSCOMPILING)
    enable_testing()
    add_subdirectory(tests)
endif()
