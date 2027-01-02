// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <godot_cpp/classes/object.hpp>

namespace dh {

// Closing the game while the engine still compiles shaders, as it does all
// through the very first load.
//
// Godot 4.8 compiles pipelines in the background as low priority tasks. To
// close, it waits for those of every material it frees, one after the other.
// Then it can hang if some still wait for their turn: it wakes every worker
// thread to hear that it's idle, but one that sees tasks waiting says nothing
// and sleeps again, and nobody wakes it after the last of them
// (WorkerThreadPool::exit_languages_threads).
class DHQuit : public godot::Object {
    GDCLASS(DHQuit, godot::Object)

public:
    // Waits until no background task is left. If that takes long it ends the
    // process here, with exit code 0: what has been compiled is on disk
    // already, and the system takes the rest back. So call it when everything
    // has been saved, and nothing has been freed yet.
    static void finish_tasks();

protected:
    static void _bind_methods();
};

}  // namespace dh
