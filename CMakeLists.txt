# Demo Hill native build: pure C++ core + Godot GDExtension.
# SPDX-License-Identifier: GPL-3.0-or-later
cmake_minimum_required(VERSION 3.22)
project(demohill LANGUAGES CXX)

option(DH_BUILD_TESTS "Build native unit tests" ON)
option(DH_BUILD_EXTENSION "Build the Godot GDExtension" ON)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

if(MSVC)
    set(DH_WARNINGS /W4 /WX)
else()
    set(DH_WARNINGS -Wall -Wextra -Wpedantic -Wshadow -Wconversion -Werror)
endif()

add_subdirectory(native/core)

if(DH_BUILD_TESTS AND NOT CMAKE_CROSSCOMPILING)
    enable_testing()
endif()

if(DH_BUILD_EXTENSION)
    # Pin the GDExtension API to the Godot version the project ships with.
    set(GODOTCPP_API_VERSION "4.8" CACHE STRING "Godot API version targeted by godot-cpp")
    # Treat godot-cpp headers as system headers so our -Werror only covers our code.
    set(GODOTCPP_SYSTEM_HEADERS ON CACHE BOOL "")
    add_subdirectory(thirdparty/godot-cpp EXCLUDE_FROM_ALL)
    add_subdirectory(native/link)
    add_subdirectory(native/extension)
endif()

if(DH_BUILD_TESTS AND NOT CMAKE_CROSSCOMPILING)
    add_subdirectory(native/core/tests)
endif()
