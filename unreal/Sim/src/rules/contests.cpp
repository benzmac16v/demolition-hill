// SPDX-License-Identifier: GPL-3.0-or-later
#include "dhsim/rules/contests.hpp"

#include <algorithm>

namespace dh::game {
namespace {

bool contains(const std::vector<int>& list, int id) {
    return std::find(list.begin(), list.end(), id) != list.end();
}

bool valid(int id, std::size_t count) {
    return id >= 0 && static_cast<std::size_t>(id) < count;
}

}  // namespace

void RaceRules::update(double dt, const std::vector<bool>& alive, const std::vector<double>& totals) {
    if (finished_) {
        return;
    }
    totals_ = totals;
    const int count = static_cast<int>(std::min(alive.size(), totals.size()));
    const auto total = [&](int id) { return totals[static_cast<std::size_t>(id)]; };
    std::vector<int> crossed;
    for (int id = 0; id < count; ++id) {
        if (alive[static_cast<std::size_t>(id)] && total(id) >= laps_ && !has_finished(id)) {
            crossed.push_back(id);
        }
    }
    // Over the line on the same tick: whoever got further.
    std::stable_sort(crossed.begin(), crossed.end(), [&](int a, int b) { return total(a) > total(b); });
    finishers_.insert(finishers_.end(), crossed.begin(), crossed.end());
    if (!finishers_.empty()) {
        grace_ -= dt;
    }
    bool racing = false;
    for (int id = 0; id < count; ++id) {
        racing = racing || (alive[static_cast<std::size_t>(id)] && !has_finished(id));
    }
    finished_ = !racing || grace_ <= 0.0;
}

bool RaceRules::has_finished(int id) const {
    return contains(finishers_, id);
}

double RaceRules::time_left() const {
    return std::max(grace_, 0.0);
}

double RaceRules::progress(int id) const {
    return valid(id, totals_.size()) ? std::clamp(totals_[static_cast<std::size_t>(id)] / laps_, 0.0, 1.0) : 0.0;
}

std::vector<int> RaceRules::order() const {
    std::vector<int> all = finishers_;
    const auto home = static_cast<std::ptrdiff_t>(all.size());
    for (int id = 0; id < static_cast<int>(totals_.size()); ++id) {
        if (!has_finished(id)) {
            all.push_back(id);
        }
    }
    std::stable_sort(all.begin() + home, all.end(), [&](int a, int b) {
        return totals_[static_cast<std::size_t>(a)] > totals_[static_cast<std::size_t>(b)];
    });
    return all;
}

void DerbyRules::note_hit(int id) {
    if (valid(id, since_hit_.size())) {
        since_hit_[static_cast<std::size_t>(id)] = 0.0;
    }
}

std::vector<int> DerbyRules::update(double dt, const std::vector<bool>& alive, const std::vector<double>& health) {
    std::vector<int> timed_out;
    if (finished_) {
        return timed_out;
    }
    std::vector<int> gone;
    const std::size_t count = std::min({since_hit_.size(), alive.size(), health.size()});
    for (std::size_t i = 0; i < count; ++i) {
        const int id = static_cast<int>(i);
        if (is_out(id)) {
            continue;
        }
        since_hit_[i] += dt;
        const bool late = since_hit_[i] >= kHitSeconds;
        if (alive[i] && late) {
            timed_out.push_back(id);
        }
        if (!alive[i] || late) {
            gone.push_back(id);
        }
    }
    std::stable_sort(gone.begin(), gone.end(), [&](int a, int b) {
        return health[static_cast<std::size_t>(a)] < health[static_cast<std::size_t>(b)];
    });
    out_.insert(out_.end(), gone.begin(), gone.end());
    // Alone in the ring there's nobody to beat: drive until it dies.
    finished_ = since_hit_.size() - out_.size() <= (since_hit_.size() > 1 ? 1U : 0U);
    return timed_out;
}

bool DerbyRules::is_out(int id) const {
    return contains(out_, id);
}

double DerbyRules::progress(int id) const {
    return valid(id, since_hit_.size()) ? std::clamp(1.0 - since_hit_[static_cast<std::size_t>(id)] / kHitSeconds, 0.0, 1.0) : 1.0;
}

bool DerbyRules::is_warned(int id) const {
    return !is_out(id) && progress(id) * kHitSeconds <= kWarningSeconds;
}

std::vector<int> DerbyRules::order() const {
    std::vector<int> all;
    for (int id = 0; id < static_cast<int>(since_hit_.size()); ++id) {
        if (!is_out(id)) {
            all.push_back(id);
        }
    }
    all.insert(all.end(), out_.rbegin(), out_.rend());
    return all;
}

}  // namespace dh::game
