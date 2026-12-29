# SPDX-License-Identifier: GPL-3.0-or-later
# dh_core: engine-independent simulation and rules code. No Godot headers here,
# so everything in it can be unit tested without the engine.
add_library(dh_core STATIC
    src/lap_progress.cpp
    src/track/track_path.cpp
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
    src/net/snapshot_codec.cpp
    src/audio/engine_synth.cpp
)
target_include_directories(dh_core PUBLIC include)
target_compile_options(dh_core PRIVATE ${DH_WARNINGS})
set_target_properties(dh_core PROPERTIES POSITION_INDEPENDENT_CODE ON)
