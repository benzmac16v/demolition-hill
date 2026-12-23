// SPDX-License-Identifier: GPL-3.0-or-later
// One round of any of the events:
//   Hill  - the AI truck tows a trailer round the track; ride it for a lap.
//   Race  - laps of the track, first home wins.
//   Derby - last car running in the arena wins.
//
// A round is alone on this machine (Offline), runs the show for others (Host)
// or shows and predicts what a host runs (Client; see net/client.hpp).
#pragma once

#include <array>
#include <memory>
#include <optional>
#include <utility>
#include <vector>

#include "dh/lap_progress.hpp"
#include "dh/rules/hill_rules.hpp"
#include "dhsim/bots/bot.hpp"
#include "dhsim/bots/truck_driver.hpp"
#include "dhsim/round/drivers.hpp"
#include "dhsim/round/session.hpp"
#include "dhsim/rules/contests.hpp"

namespace dh::game {

constexpr double kTickSeconds = 1.0 / 120.0;

struct RoundConfig {
    enum class Mode { Offline, Host, Client };
    Mode mode = Mode::Offline;
    Contest contest = Contest::Hill;
    Layout layout = Layout::Oval;  // a derby is always in the arena
    Paving paving = Paving::Dirt;
    std::uint32_t seed = 1;
    std::uint8_t round_id = 0;  // which of the session's rounds, in every packet
    std::vector<CarSpec> cars;  // car ids are places in this list
    Scores scores;              // before this round
    int local_peer = kHostPeer;
    // A computer drives the local player's car too (tests, demo mode).
    bool autopilot = false;
    // How much of a lap the field starts behind the truck.
    double truck_head_start = 0.9;
};

enum class Phase { Waiting, Countdown, Racing };

// How things stand, however they got here: worked out by the host, read from
// its snapshots by a client.
struct Standing {
    double progress = 0.0;  // 0..1 of the lap aboard, the race, or the time left to hit somebody
    bool holding = false;   // riding, with it counting
    bool lapped = false;
    bool done = false;      // home in the race, or out of the derby
};
struct Result {
    bool finished = false;
    int winner = -1;
    int second = -1;
    std::vector<int> order;  // best first; on the hill only those with a place
    std::vector<Standing> cars;
    double truck_laps = 0.0;
};

class Round {
public:
    explicit Round(RoundConfig config);
    ~Round();
    Round(const Round&) = delete;
    Round& operator=(const Round&) = delete;

    // One step of kTickSeconds: before_step(), then World::step.
    void tick();
    // Everything but the physics step, for those with more to do before it.
    void before_step();

    // --- What's in it ---
    const RoundConfig& config() const { return config_; }
    bool is_client() const { return config_.mode == RoundConfig::Mode::Client; }
    World& world() { return *world_; }
    Track& track() { return track_; }
    Rig* rig() { return rig_.get(); }  // only on the hill
    const Rig* rig() const { return rig_.get(); }
    int car_count() const { return static_cast<int>(cars_.size()); }
    Vehicle& car(int id) { return *cars_[static_cast<std::size_t>(id)]; }
    const Vehicle& car(int id) const { return *cars_[static_cast<std::size_t>(id)]; }
    int player_id() const { return player_id_; }
    Vehicle& player() { return car(player_id_); }
    PlayerDriver& player_driver() { return player_driver_; }
    // The truck and trailer if there are any, then the cars: the order bodies
    // have in a snapshot.
    const std::vector<Vehicle*>& bodies() const { return bodies_; }
    Personality personality() const { return personality_; }
    const TruckDriver* truck_driver() const { return truck_driver_.get(); }
    Bot* bot(int id) { return seats_[static_cast<std::size_t>(id)].bot.get(); }

    // --- How it's going ---
    Phase phase() const { return phase_; }
    double countdown() const { return countdown_; }
    const Result& result() const { return result_; }
    // Those with a place to show for it, first place first.
    std::vector<int> placed() const;
    // Session points, this round's included.
    Scores standings() const { return with_result(config_.scores, config_.contest, config_.cars, placed()); }
    const std::string& car_name(int id) const { return config_.cars[static_cast<std::size_t>(id)].name; }

    // --- Things that happened since the last call ---
    struct CarImpact {
        int car = 0;
        Impact impact;
    };
    std::vector<CarImpact> take_impacts() { return std::exchange(impacts_, {}); }
    std::vector<int> take_wrecks() { return std::exchange(wrecks_, {}); }
    // Cars and rigs that were moved, not driven: don't blend from where they were.
    std::vector<const Vehicle*> take_jumps() { return std::exchange(jumps_, {}); }

    // --- Doing things to it ---
    // Puts a car back on the track, or behind the trailer if the rig is in the
    // way. In the derby it's only put back on its wheels.
    void respawn(int id);
    // Host: everyone has loaded the round, so the countdown can start.
    void set_everyone_ready(bool ready) { everyone_ready_ = ready; }
    // Host: an input from a player elsewhere. False if it's not theirs to give.
    bool receive(int peer, const RemoteInput& input);
    std::uint16_t last_sequence(int peer) const;
    // Client: what the host says.
    void set_phase(Phase phase, double countdown);
    void set_result(Result result) { result_ = std::move(result); }
    // Client: a crash the host told us about.
    void add_impact(int id, const Impact& impact) { impacts_.push_back({id, impact}); }
    void note_jump(const Vehicle& vehicle) { jumps_.push_back(&vehicle); }

private:
    struct Seat {
        std::unique_ptr<Bot> bot;
        std::optional<RemoteDriver> remote;
        dh::LapProgress laps;
        double reset_wait = 0.0;  // s before a remote player may ask again
    };

    void spawn_rig(Random& random);
    void spawn_car(int id, const Transform& place, Random& bot_random);
    void add_bot(int id);
    void tune_bot(int id, Random& random);
    void start_laps();
    Transform start_place(int slot);
    Transform grid_place(double front_row, int slot);

    void update_phase();
    void update_rules();
    void update_result();
    void feed_chasers();
    void drive();
    void hold_still();
    void collect_impacts();
    void stop_engine(int id);
    void put_down(Vehicle& car, const Transform& place);
    void right_car(Vehicle& car);
    double fraction(const Vehicle& vehicle, const Vec3& point) { return track_.lap_fraction(vehicle.body(), point); }

    RoundConfig config_;
    Track track_;
    std::unique_ptr<World> world_;
    std::unique_ptr<Rig> rig_;
    std::vector<std::unique_ptr<Vehicle>> cars_;
    std::vector<Vehicle*> bodies_;      // rig and cars
    std::vector<Vehicle*> car_list_;    // cars only
    std::vector<Vehicle*> traffic_;     // everything bots have to look out for
    std::vector<Seat> seats_;
    std::unique_ptr<TruckDriver> truck_driver_;
    Personality personality_ = Personality::Calm;
    PlayerDriver player_driver_;
    int player_id_ = 0;

    Phase phase_ = Phase::Countdown;
    double countdown_;
    double waited_ = 0.0;
    bool everyone_ready_ = false;

    dh::rules::HillRules hill_;
    RaceRules race_;
    DerbyRules derby_;
    dh::LapProgress truck_laps_;
    Result result_;

    std::vector<CarImpact> impacts_;
    std::vector<int> wrecks_;
    std::vector<const Vehicle*> jumps_;
};

}  // namespace dh::game
