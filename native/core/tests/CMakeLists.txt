# SPDX-License-Identifier: GPL-3.0-or-later
include(FetchContent)
FetchContent_Declare(
    doctest
    URL https://github.com/doctest/doctest/archive/refs/tags/v2.5.3.tar.gz
    DOWNLOAD_EXTRACT_TIMESTAMP ON
)
set(DOCTEST_NO_INSTALL ON CACHE BOOL "" FORCE)
FetchContent_MakeAvailable(doctest)

add_executable(dh_core_tests
    test_main.cpp
    test_crew.cpp
    test_lap_progress.cpp
    test_track_path.cpp
    test_ground_cover.cpp
    test_vehicle_components.cpp
    test_vehicle_dynamics.cpp
    test_ruts.cpp
    test_hill_rules.cpp
    test_damage_model.cpp
    test_snapshot_codec.cpp
    test_engine_synth.cpp
    test_crush.cpp
    test_crumple.cpp
    test_monster_truck.cpp
)
target_link_libraries(dh_core_tests PRIVATE dh_core doctest::doctest)
target_compile_options(dh_core_tests PRIVATE ${DH_WARNINGS})
add_test(NAME dh_core_tests COMMAND dh_core_tests)

# Development tool: renders a scripted drive to a WAV (see engine_render.cpp).
add_executable(dh_engine_render engine_render.cpp)
target_link_libraries(dh_engine_render PRIVATE dh_core)
target_compile_options(dh_engine_render PRIVATE ${DH_WARNINGS})
