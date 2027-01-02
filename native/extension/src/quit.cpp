// SPDX-License-Identifier: GPL-3.0-or-later
#include "quit.hpp"

#include <algorithm>
#include <chrono>
#include <condition_variable>
#include <cstdio>
#include <cstdlib>
#include <mutex>
#include <vector>

#include <godot_cpp/classes/display_server.hpp>
#include <godot_cpp/classes/os.hpp>
#include <godot_cpp/classes/project_settings.hpp>
#include <godot_cpp/classes/worker_thread_pool.hpp>
#include <godot_cpp/core/class_db.hpp>

#ifdef _WIN32
#ifndef NOMINMAX
#define NOMINMAX
#endif
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#endif

using namespace godot;

namespace dh {
namespace {

// Players shouldn't have to wait for a window that's closed already.
constexpr std::chrono::milliseconds PATIENCE{500};

// Tasks that each hold a low priority thread until all of them have one. Then
// nothing else is running at low priority, and nothing is waiting.
struct Roll {
    std::mutex lock;
    std::condition_variable changed;
    int missing = 0;

    static void answer(void *roll) {
        Roll *self = static_cast<Roll *>(roll);
        std::unique_lock<std::mutex> held(self->lock);
        self->missing--;
        self->changed.notify_all();
        self->changed.wait(held, [self] { return self->missing <= 0; });
    }
};

// As many as WorkerThreadPool::init allows at once, rounded the same way.
int low_priority_threads() {
    const ProjectSettings *settings = ProjectSettings::get_singleton();
    int threads = settings->get_setting("threading/worker_pool/max_threads", -1);
    if (threads < 0) {
        threads = OS::get_singleton()->get_processor_count();
    }
    const float share = settings->get_setting("threading/worker_pool/low_priority_thread_ratio", 0.3);
    return threads < 2 ? 0 : std::clamp(static_cast<int>(static_cast<float>(threads) * share), 1, threads - 1);
}

[[noreturn]] void end_process() {
    std::fflush(nullptr);
#ifdef _WIN32
    TerminateProcess(GetCurrentProcess(), 0);
#endif
    std::_Exit(0);
}

}  // namespace

void DHQuit::_bind_methods() {
    godot::ClassDB::bind_static_method("DHQuit", D_METHOD("finish_tasks"), &DHQuit::finish_tasks);
}

void DHQuit::finish_tasks() {
    WorkerThreadPool *pool = WorkerThreadPool::get_singleton();
    const int count = low_priority_threads();
    if (pool == nullptr || count == 0) {
        return;
    }
    Roll roll;
    roll.missing = count;
    std::vector<int64_t> tasks;
    for (int i = 0; i < count; i++) {
        tasks.push_back(pool->add_native_task(&Roll::answer, &roll, false, "Quit"));
    }
    {
        std::unique_lock<std::mutex> held(roll.lock);
        const auto all_here = [&roll] { return roll.missing <= 0; };
        // Without a picture there's little to compile, and the tests' exit
        // code matters; a restart only happens if the engine closes itself.
        const bool must_wait = DisplayServer::get_singleton()->get_name() == "headless" ||
            OS::get_singleton()->is_restart_on_exit_set();
        if (must_wait) {
            roll.changed.wait(held, all_here);
        } else if (!roll.changed.wait_for(held, PATIENCE, all_here)) {
            end_process();
        }
    }
    for (const int64_t task : tasks) {
        pool->wait_for_task_completion(task);
    }
}

}  // namespace dh
