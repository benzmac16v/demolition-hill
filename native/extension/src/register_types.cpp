// SPDX-License-Identifier: GPL-3.0-or-later
#include <gdextension_interface.h>

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/godot.hpp>

#include "lap_progress_node.hpp"
#include "crush_node.hpp"
#include "engine_sound.hpp"
#include "hill_rules_node.hpp"
#include "ground_cover_node.hpp"
#include "ground_map.hpp"
#include "internet_link.hpp"
#include "quit.hpp"
#include "ray_mesh_node.hpp"
#include "snapshot_codec_node.hpp"
#include "track_path_node.hpp"
#include "vehicle_body.hpp"

using namespace godot;

namespace {

void initialize_demohill(ModuleInitializationLevel level) {
    if (level != MODULE_INITIALIZATION_LEVEL_SCENE) {
        return;
    }
    GDREGISTER_CLASS(dh::DHLapProgress);
    GDREGISTER_CLASS(dh::DHTrackPath);
    GDREGISTER_CLASS(dh::DHGroundMap);
    GDREGISTER_CLASS(dh::DHGroundCover);
    GDREGISTER_CLASS(dh::DHVehicle);
    GDREGISTER_CLASS(dh::DHHillRules);
    GDREGISTER_CLASS(dh::DHSnapshotCodec);
    GDREGISTER_CLASS(dh::DHCrush);
    GDREGISTER_CLASS(dh::DHRayMesh);
    GDREGISTER_CLASS(dh::DHEngineSound);
    GDREGISTER_CLASS(dh::DHEngineSoundPlayback);
    GDREGISTER_CLASS(dh::DHInternetLink);
    GDREGISTER_ABSTRACT_CLASS(dh::DHQuit);
}

void uninitialize_demohill(ModuleInitializationLevel level) {
    if (level == MODULE_INITIALIZATION_LEVEL_SCENE) {
        dh::DHInternetLink::finish_closing();
        dh::DHVehicle::dismiss_crew();
    }
}

}  // namespace

extern "C" {
GDExtensionBool GDE_EXPORT demohill_library_init(
    GDExtensionInterfaceGetProcAddress get_proc_address,
    GDExtensionClassLibraryPtr library,
    GDExtensionInitialization *r_initialization) {
    GDExtensionBinding::InitObject init_obj(get_proc_address, library, r_initialization);
    init_obj.register_initializer(initialize_demohill);
    init_obj.register_terminator(uninitialize_demohill);
    init_obj.register_shutdown_callback(dh::DHQuit::finish_tasks);
    init_obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
    return init_obj.init();
}
}
