// SPDX-License-Identifier: GPL-3.0-or-later
#include "dh/rules/hill_rules.hpp"

#include <algorithm>
#include <cmath>

#include "dh/lap_progress.hpp"

namespace dh::rules {

HillRules::HillRules(double hold_laps) : hold_laps_(hold_laps > 0.0 ? hold_laps : 1.0), needed_(hold_laps_) {}

void HillRules::reset() {
    boarded_at_.clear();
    finished_ = false;
    winner_ = -1;
    second_ = -1;
    truck_total_ = 0.0;
    needed_ = hold_laps_;
}

void HillRules::update(double truck_total, const std::vector<CarStatus>& cars) {
    if (finished_ || cars.empty() || !std::isfinite(truck_total)) {
        return;
    }
    truck_total_ = truck_total;

    bool anyone_alive = false;
    for (const CarStatus& car : cars) {
        anyone_alive = anyone_alive || car.alive;
        const bool eligible = car.alive && car.on_trailer && std::isfinite(car.lap_total) &&
                              !dh::is_lapped(car.lap_total, truck_total);
        if (!eligible) {
            boarded_at_.erase(car.id);
        } else if (boarded_at_.find(car.id) == boarded_at_.end()) {
            boarded_at_[car.id] = truck_total;
        }
    }

    if (!anyone_alive) {
        finished_ = true;
        boarded_at_.clear();
        return;
    }

    const auto ranked = holders();
    if (!ranked.empty() && ranked.front().first >= needed_) {
        finish(ranked);
    }
}

std::vector<std::pair<double, int>> HillRules::holders() const {
    std::vector<std::pair<double, int>> ranked;
    for (const auto& [id, boarded] : boarded_at_) {
        ranked.emplace_back(truck_total_ - boarded, id);
    }
    std::sort(ranked.begin(), ranked.end(), [](const auto& a, const auto& b) {
        return a.first != b.first ? a.first > b.first : a.second < b.second;
    });
    return ranked;
}

void HillRules::finish(const std::vector<std::pair<double, int>>& ranked) {
    finished_ = true;
    winner_ = !ranked.empty() ? ranked[0].second : -1;
    second_ = ranked.size() > 1 ? ranked[1].second : -1;
}

void HillRules::shorten(double hold_laps) {
    if (std::isfinite(hold_laps) && hold_laps > 0.0) {
        needed_ = std::min(needed_, hold_laps);
    }
}

void HillRules::call_time() {
    if (!finished_) {
        finish(holders());
    }
}

double HillRules::hold_progress(int id) const {
    const auto it = boarded_at_.find(id);
    if (it == boarded_at_.end()) {
        return finished_ && id == winner_ ? 1.0 : 0.0;
    }
    return std::clamp((truck_total_ - it->second) / needed_, 0.0, 1.0);
}

bool HillRules::is_holding(int id) const {
    return boarded_at_.find(id) != boarded_at_.end();
}

}  // namespace dh::rules
