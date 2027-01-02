// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <atomic>
#include <condition_variable>
#include <functional>
#include <mutex>
#include <thread>
#include <vector>

namespace dh {

// A few threads that help the caller through a short list of independent
// jobs, many times a second.
//
// The caller does jobs as well and never waits for a helper that hasn't
// started: with every core busy elsewhere it just does them all itself. (The
// engine's own worker threads can't promise that: they may all be waiting for
// the very thread that asks for help.)
class Crew {
public:
    explicit Crew(int helpers);
    ~Crew();
    Crew(const Crew&) = delete;
    Crew& operator=(const Crew&) = delete;

    // Calls job(0) to job(count - 1), each once and in no particular order, and
    // returns when all are done. One run at a time; jobs mustn't throw.
    void run(int count, const std::function<void(int)>& job);

private:
    void help();
    static void take_jobs(const std::function<void(int)>& job, int count, std::atomic<int>& next);

    std::mutex mutex_;
    std::condition_variable wake_;
    std::condition_variable idle_;
    const std::function<void(int)>* job_ = nullptr;  // null between runs
    int count_ = 0;
    int run_ = 0;      // so a helper joins each run once
    int helping_ = 0;  // helpers in the current run
    bool closing_ = false;
    std::atomic<int> next_{0};
    std::vector<std::thread> threads_;
};

}  // namespace dh
