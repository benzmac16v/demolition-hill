# SPDX-License-Identifier: GPL-3.0-or-later
include(FetchContent)
FetchContent_Declare(doctest
    URL https://github.com/doctest/doctest/archive/refs/tags/v2.5.3.tar.gz
    DOWNLOAD_EXTRACT_TIMESTAMP ON)
set(DOCTEST_NO_INSTALL ON CACHE BOOL "" FORCE)
FetchContent_MakeAvailable(doctest)

# One program per test file, so they run side by side.
file(GLOB test_sources CONFIGURE_DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/test_*.cpp)
foreach(source ${test_sources})
    get_filename_component(name ${source} NAME_WE)
    add_executable(${name} ${source} main.cpp)
    target_link_libraries(${name} PRIVATE dh_game doctest::doctest)
    target_compile_options(${name} PRIVATE ${DH_WARNINGS})
    add_test(NAME ${name} COMMAND ${name})
endforeach()

add_executable(bench_round bench_round.cpp)
target_link_libraries(bench_round PRIVATE dh_game)
target_compile_options(bench_round PRIVATE ${DH_WARNINGS})
