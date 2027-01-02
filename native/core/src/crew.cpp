// SPDX-License-Identifier: GPL-3.0-or-later
#include "dh/crew.hpp"

namespace dh {

Crew::Crew(int helpers) {
    for (int i = 0; i < helpers; ++i) {
        threads_.emplace_back([this] { help(); });
    }
}

Crew::~Crew() {
    {
        const std::lock_guard<std::mutex> lock(mutex_);
        closing_ = true;
    }
    wake_.notify_all();
    for (std::thread& thread : threads_) {
        thread.join();
    }
}

void Crew::take_jobs(const std::function<void(int)>& job, int count, std::atomic<int>& next) {
    for (int i = next.fetch_add(1); i < count; i = next.fetch_add(1)) {
        job(i);
    }
}

void Crew::run(int count, const std::function<void(int)>& job) {
    if (threads_.empty() || count < 2) {
        for (int i = 0; i < count; ++i) {
            job(i);
        }
        return;
    }
    {
        const std::lock_guard<std::mutex> lock(mutex_);
        job_ = &job;
        count_ = count;
        next_.store(0);
        ++run_;
    }
    wake_.notify_all();
    take_jobs(job, count, next_);
    // Nobody can join any more; whoever did is on their last job.
    std::unique_lock<std::mutex> lock(mutex_);
    job_ = nullptr;
    idle_.wait(lock, [this] { return helping_ == 0; });
}

void Crew::help() {
    int last_run = 0;
    std::unique_lock<std::mutex> lock(mutex_);
    while (true) {
        wake_.wait(lock, [&] { return closing_ || (job_ != nullptr && run_ != last_run); });
        if (closing_) {
            return;
        }
        last_run = run_;
        const std::function<void(int)>& job = *job_;
        const int count = count_;
        ++helping_;
        lock.unlock();
        take_jobs(job, count, next_);
        lock.lock();
        if (--helping_ == 0) {
            idle_.notify_one();
        }
    }
}

}  // namespace dh
