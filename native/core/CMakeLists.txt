# SPDX-License-Identifier: GPL-3.0-or-later
# dh_core: engine-independent simulation and rules code. No Godot headers here,
# so everything in it can be unit tested without the engine.
add_library(dh_core STATIC
    src/crew.cpp
    src/lap_progress.cpp
    src/track/track_path.cpp
    src/track/ground_cover.cpp
    src/vehicle/surface.cpp
    src/vehicle/ruts.cpp
    src/vehicle/tire.cpp
    src/vehicle/suspension.cpp
    src/vehicle/drivetrain.cpp
    src/vehicle/steering.cpp
    src/vehicle/wheel.cpp
    src/vehicle/vehicle_sim.cpp
    src/rules/hill_rules.cpp
    src/damage/damage_model.cpp
    src/damage/crush.cpp
    src/damage/crumple.cpp
    src/damage/top_crush.cpp
    src/net/snapshot_codec.cpp
    src/audio/engine_synth.cpp
)
target_include_directories(dh_core PUBLIC include)
target_compile_options(dh_core PRIVATE ${DH_WARNINGS})
find_package(Threads REQUIRED)
target_link_libraries(dh_core PUBLIC Threads::Threads)
set_target_properties(dh_core PROPERTIES POSITION_INDEPENDENT_CODE ON)
# A pile-up crushes tens of thousands of vertices while everyone watches, and
# unoptimised that takes four times as long: enough to miss frames in a
# development build that a release never misses.
if(NOT MSVC)
    # The same for the ground cover: seconds of a round's loading.
    set_source_files_properties(src/damage/crush.cpp src/track/ground_cover.cpp src/track/track_path.cpp PROPERTIES COMPILE_OPTIONS "$<$<CONFIG:Debug>:-O2>")
endif()
