// SPDX-License-Identifier: GPL-3.0-or-later
#include "dhsim/view/hud.hpp"

namespace dh::game {
namespace {

constexpr double kMphPerMps = 2.23694;
constexpr double kShiftLightRpm = 4300.0;
constexpr double kGoSeconds = 1.0;
constexpr std::size_t kLeaders = 4;
constexpr std::size_t kStandingRows = 8;

std::string join(const std::vector<std::string>& items, const char* between) {
    std::string out;
    for (const std::string& item : items) {
        out += out.empty() ? item : between + item;
    }
    return out;
}

std::string percent(double share) {
    return std::to_string(std::lround(share * 100.0)) + "%";
}

std::string ordinal(std::size_t place) {
    constexpr std::array<const char*, 3> kFirst{"1st", "2nd", "3rd"};
    return place < kFirst.size() ? kFirst[place] : std::to_string(place + 1) + "th";
}

class Writer {
public:
    Writer(const Match& match, const HudContext& context)
        : match_(match), round_(match.round()), context_(context), me_(round_.player_id()), result_(round_.result()),
          mine_(result_.cars[static_cast<std::size_t>(me_)]) {}

    Hud write() {
        center();
        corner();
        switch (round_.config().contest) {
            case Contest::Race:
                race();
                break;
            case Contest::Derby:
                derby();
                break;
            default:
                hill();
                break;
        }
        if (!round_.car(me_).alive()) {
            wrecked();
        }
        if (result_.finished) {
            banner();
        }
        dashboard();
        return std::move(hud_);
    }

private:
    std::string name(int id) const { return id == me_ ? "You" : round_.car_name(id); }
    bool is_host() const { return round_.config().mode == RoundConfig::Mode::Host; }

    void center() {
        if (round_.phase() == Phase::Waiting) {
            const std::vector<std::string> loading = match_.still_loading();
            hud_.center = "Waiting for " + (loading.empty() ? "players" : join(loading, ", ")) + "...";
        } else if (round_.phase() == Phase::Countdown) {
            hud_.center = std::to_string(static_cast<int>(std::ceil(round_.countdown())));
            hud_.center_is_big = true;
        } else if (match_.seconds_racing() < kGoSeconds) {
            hud_.center = "GO!";
            hud_.center_is_big = true;
        }
        std::string prompt;
        if (match_.is_quiet(context_.now_ms)) {
            prompt = "Connection trouble: waiting for the host...";
        }
        if (context_.leaving) {
            prompt = is_host() ? "Press Esc again to take everyone to the lobby" : "Press Esc again to leave";
        } else if (context_.restarting) {
            prompt = "Press Enter again to restart the round";
        }
        if (!prompt.empty()) {
            hud_.center = prompt;
            hud_.center_is_big = false;
        }
    }

    void corner() {
        constexpr std::array<const char*, 3> kContests{"King of the hill", "Race", "Demolition derby"};
        constexpr std::array<const char*, 3> kDrivers{"calm", "twitchy", "lead foot"};
        const Contest contest = round_.config().contest;
        hud_.corner = contest == Contest::Hill
                          ? std::string("Truck driver: ") + kDrivers[static_cast<std::size_t>(round_.personality())]
                          : kContests[static_cast<std::size_t>(contest)];
        if (round_.is_client()) {
            hud_.corner += "\nPing: " + std::to_string(std::lround(match_.ping_ms())) + " ms";
        } else if (!context_.waiting_to_join.empty()) {
            hud_.corner += "\n" + join(context_.waiting_to_join, ", ") + " waiting to join: press Enter twice to start a new round";
        }
    }

    void race() {
        std::vector<std::string> names;
        for (std::size_t i = 0; i < std::min(result_.order.size(), kLeaders); ++i) {
            names.push_back(std::to_string(i + 1) + ". " + name(result_.order[i]));
        }
        hud_.leaders = join(names, "   ");
        const auto mine = std::find(result_.order.begin(), result_.order.end(), me_);
        const auto place = static_cast<std::size_t>(mine - result_.order.begin());
        if (mine == result_.order.end()) {
            hud_.status = std::to_string(RaceRules::kLaps) + " laps";
        } else if (mine_.done) {
            hud_.status = "Finished " + ordinal(place) + "!";
        } else {
            hud_.status = ordinal(place) + " of " + std::to_string(round_.car_count());
            if (!round_.placed().empty()) {
                hud_.status += ": the winner is home, finish quickly!";
            }
        }
        const int lap = std::clamp(static_cast<int>(mine_.progress * RaceRules::kLaps) + 1, 1, RaceRules::kLaps);
        hud_.lap = "Lap " + std::to_string(lap) + " / " + std::to_string(RaceRules::kLaps);
    }

    void derby() {
        int running = 0;
        for (int id = 0; id < round_.car_count(); ++id) {
            running += round_.car(id).alive() ? 1 : 0;
        }
        hud_.leaders = std::to_string(running) + " of " + std::to_string(round_.car_count()) + " still running";
        const double left = mine_.progress * DerbyRules::kHitSeconds;
        if (round_.phase() == Phase::Racing && left <= DerbyRules::kWarningSeconds && !result_.finished) {
            hud_.status = "HIT SOMEBODY! Out in " + std::to_string(static_cast<int>(std::ceil(left))) + " s";
            hud_.meter = left / DerbyRules::kWarningSeconds;
        } else {
            hud_.status = "Last car running wins!";
        }
    }

    void hill() {
        std::vector<std::string> riders;
        for (int id = 0; id < round_.car_count(); ++id) {
            const Standing& s = result_.cars[static_cast<std::size_t>(id)];
            if (s.holding) {
                riders.push_back(name(id) + " " + percent(s.progress));
            }
        }
        hud_.leaders = "On the trailer: " + (riders.empty() ? "nobody" : join(riders, ", "));
        if (mine_.holding) {
            hud_.status = "ON THE TRAILER! Hold on!";
            hud_.meter = mine_.progress;
        } else {
            hud_.status = mine_.lapped ? "LAPPED: pass the truck!" : "Get on the trailer!";
        }
    }

    void wrecked() {
        hud_.status = "WRECKED";
        hud_.meter.reset();
        const int id = match_.watched() - match_.body_of_car(0);
        if (id != me_) {
            hud_.status += ": watching " + (id < 0 ? "the trailer" : name(id)) + " (left/right to switch)";
        }
    }

    void banner() {
        const int winner = result_.winner;
        hud_.banner = winner < 0 ? "No winner" : winner == me_ ? "YOU WIN!" : name(winner) + " wins";
        const std::vector<int> places = round_.placed();
        for (std::size_t place = 1; place < std::min<std::size_t>(places.size(), 3); ++place) {
            hud_.banner += "\n" + ordinal(place) + ": " + name(places[place]);
        }
        hud_.banner += "\n\nStandings" + standings() + "\n\n" +
                       (round_.is_client() ? "Waiting for the host to start the next round" : "Press Enter / X to go again");
    }

    std::string standings() const {
        const Scores totals = round_.standings();
        std::vector<std::pair<int, int>> rows;  // points, car
        for (int id = 0; id < round_.car_count(); ++id) {
            const auto found = totals.find(score_key(round_.config().cars[static_cast<std::size_t>(id)]));
            rows.emplace_back(found == totals.end() ? 0 : found->second, id);
        }
        std::stable_sort(rows.begin(), rows.end(), [](const auto& a, const auto& b) { return a.first > b.first; });
        std::string out;
        for (std::size_t i = 0; i < std::min(rows.size(), kStandingRows); ++i) {
            out += "\n" + name(rows[i].second) + "  " + std::to_string(rows[i].first);
        }
        return out;
    }

    void dashboard() {
        const Vehicle& car = round_.car(me_);
        const dh::vehicle::VehicleTelemetry& engine = car.sim().telemetry();
        hud_.speed_mph = static_cast<int>(std::lround(std::fabs(car.forward_speed()) * kMphPerMps));
        hud_.gear = engine.gear < 0 ? "R" : engine.gear == 0 ? "N" : std::to_string(engine.gear);
        hud_.rpm = engine.engine_rpm;
        hud_.shift_up = car.input().gear != dh::vehicle::kAutomatic && engine.engine_rpm > kShiftLightRpm;
        const dh::damage::DamageModel& damage = car.damage();
        hud_.parts = {{{"ENGINE", damage.health(dh::damage::kEngine)},
                       {"RADIATOR", damage.health(dh::damage::kRadiator)},
                       {"FRONT", damage.health(dh::damage::kFront)},
                       {"REAR", damage.health(dh::damage::kRear)},
                       {"LEFT", damage.health(dh::damage::kLeft)},
                       {"RIGHT", damage.health(dh::damage::kRight)}}};
    }

    const Match& match_;
    const Round& round_;
    const HudContext& context_;
    int me_;
    const Result& result_;
    const Standing& mine_;
    Hud hud_;
};

}  // namespace

Hud describe(const Match& match, const HudContext& context) {
    return Writer(match, context).write();
}

}  // namespace dh::game
