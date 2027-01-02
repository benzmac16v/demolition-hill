# SPDX-License-Identifier: GPL-3.0-or-later
# Thin Godot binding layer over dh_core. Output lands in game/bin/.
add_library(demohill SHARED
    src/register_types.cpp
    src/lap_progress_node.cpp
    src/ground_map.cpp
    src/ground_cover_node.cpp
    src/track_path_node.cpp
    src/vehicle_body.cpp
    src/vehicle_crumple.cpp
    src/vehicle_soft_tires.cpp
    src/hill_rules_node.cpp
    src/snapshot_codec_node.cpp
    src/engine_sound.cpp
    src/internet_link.cpp
    src/quit.cpp
    src/crush_node.cpp
    src/ray_mesh_node.cpp
)
if(NOT MSVC)  # see native/core/CMakeLists.txt
    set_source_files_properties(src/crush_node.cpp PROPERTIES COMPILE_OPTIONS "$<$<CONFIG:Debug>:-O2>")
endif()
target_link_libraries(demohill PRIVATE dh_core dh_link godot-cpp)
target_compile_options(demohill PRIVATE ${DH_WARNINGS})
if(APPLE)
    # The one function Godot looks up; see native/link/CMakeLists.txt.
    target_link_options(demohill PRIVATE "LINKER:-exported_symbol,_demohill_library_init")
endif()

get_target_property(GODOTCPP_SUFFIX godot-cpp GODOTCPP_SUFFIX)
set(DH_OUTPUT_DIR "${PROJECT_SOURCE_DIR}/game/bin")

set_target_properties(demohill PROPERTIES
    CXX_VISIBILITY_PRESET ${GODOTCPP_SYMBOL_VISIBILITY}
    POSITION_INDEPENDENT_CODE ON
    BUILD_RPATH_USE_ORIGIN ON
    LINK_SEARCH_START_STATIC ON
    LINK_SEARCH_END_STATIC ON
    LIBRARY_OUTPUT_DIRECTORY "$<1:${DH_OUTPUT_DIR}>"
    RUNTIME_OUTPUT_DIRECTORY "$<1:${DH_OUTPUT_DIR}>"
    PDB_OUTPUT_DIRECTORY "$<1:${DH_OUTPUT_DIR}>"
    PREFIX "lib"
    OUTPUT_NAME "demohill${GODOTCPP_SUFFIX}"
)
