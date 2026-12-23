// SPDX-License-Identifier: GPL-3.0-or-later
#include "dhsim/round/round.hpp"

#include <numeric>

namespace dh::game {
namespace {

constexpr double kCountdownSeconds = 3.0;
constexpr double kWaitForPlayersSeconds = 30.0;
constexpr double kResetCooldown = 2.0;

// The truck starts just behind the grid, as if it had already done most of a
// lap: everyone has to go round and catch it.
constexpr double kTruckStart = 22.0;  // m
constexpr int kGridColumns = 4;
constexpr double kGridLateral = 3.2;
constexpr double kGridRow = 8.0;
constexpr double kDropHeight = 0.8;

constexpr double kRigLength = 26.0;  // truck, tongue, deck and ramp, m
constexpr int kRespawnTries = 12;
constexpr double kRespawnStep = 7.0;
constexpr double kRespawnHeight = 1.0;
constexpr double kDerbyHitReach = 7.0;  // m between centres: two car lengths, nearly

using Mode = RoundConfig::Mode;

RoundConfig tidy(RoundConfig config) {
    if (config.contest == Contest::Derby) {
        config.layout = Layout::Arena;
    }
    if (config.cars.empty()) {
        config.cars.push_back({true, config.local_peer, "You", {}});
    }
    config.cars.resize(std::min(config.cars.size(), static_cast<std::size_t>(kMaxCars)));
    return config;
}

}  // namespace

Round::Round(RoundConfig config)
    : config_(tidy(std::move(config))), track_(config_.layout, config_.paving), world_(make_jolt_world()),
      countdown_(kCountdownSeconds), derby_(static_cast<int>(config_.cars.size())) {
    phase_ = config_.mode == Mode::Offline ? Phase::Countdown : Phase::Waiting;
    track_.build(*world_);
    for (std::size_t i = 0; i < config_.cars.size(); ++i) {
        if (config_.cars[i].human && config_.cars[i].peer == config_.local_peer) {
            player_id_ = static_cast<int>(i);
        }
    }
    // Host and clients have to draw the same numbers in the same order here,
    // or their cars end up in different places on the grid.
    Random random(config_.seed);
    Random bot_random(random.next());
    if (config_.contest == Contest::Hill) {
        spawn_rig(random);
    }
    std::vector<int> slots(config_.cars.size());
    std::iota(slots.begin(), slots.end(), 0);
    random.shuffle(slots);
    seats_.resize(config_.cars.size());
    // Bots keep a reference to these lists, so they mustn't move.
    cars_.reserve(config_.cars.size());
    for (std::size_t i = 0; i < config_.cars.size(); ++i) {
        spawn_car(static_cast<int>(i), start_place(slots[i]), bot_random);
    }
    start_laps();
    update_result();
}

Round::~Round() = default;

// --- Setting up ----------------------------------------------------------------

void Round::spawn_rig(Random& random) {
    rig_ = std::make_unique<Rig>(*world_, track_.transform_at(kTruckStart));
    personality_ = static_cast<Personality>(random.between_int(0, static_cast<int>(Personality::Count) - 1));
    const std::uint32_t truck_seed = random.next();
    bodies_ = {&rig_->truck(), &rig_->trailer()};
    traffic_ = bodies_;
    if (is_client()) {
        world_->set_kinematic(rig_->truck().body(), true);
        world_->set_kinematic(rig_->trailer().body(), true);
    } else {
        truck_driver_ = std::make_unique<TruckDriver>(*rig_, track_, truck_seed, personality_);
    }
}

void Round::spawn_car(int id, const Transform& place, Random& bot_random) {
    const CarSpec& spec = config_.cars[static_cast<std::size_t>(id)];
    const bool local = id == player_id_ && spec.human;
    VehicleDesc desc = sedan();
    desc.damage = !is_client();  // the host owns damage
    desc.body.can_sleep = !spec.human;
    cars_.push_back(std::make_unique<Vehicle>(*world_, desc, place.moved({0.0, kDropHeight, 0.0})));
    Vehicle* vehicle = cars_.back().get();
    bodies_.push_back(vehicle);
    car_list_.push_back(vehicle);
    traffic_.push_back(vehicle);
    if (local) {
        if (config_.autopilot) {
            add_bot(id);
        }
    } else if (is_client()) {
        world_->set_kinematic(vehicle->body(), true);
    } else if (spec.human) {
        seats_[static_cast<std::size_t>(id)].remote.emplace();
    } else {
        add_bot(id);
        tune_bot(id, bot_random);
    }
}

void Round::add_bot(int id) {
    std::unique_ptr<Bot>& bot = seats_[static_cast<std::size_t>(id)].bot;
    switch (config_.contest) {
        case Contest::Race:
            bot = std::make_unique<Racer>(car(id), track_, traffic_);
            break;
        case Contest::Derby:
            bot = std::make_unique<DerbyBot>(car(id), track_, traffic_, config_.seed + static_cast<std::uint32_t>(id));
            break;
        default:
            bot = std::make_unique<Chaser>(car(id), track_, traffic_, *rig_);
            break;
    }
}

void Round::tune_bot(int id, Random& random) {
    Bot& driver = *bot(id);
    driver.aggression = random.between(0.2, 1.0);
    const double side = random.side();
    // A spread of lines, mostly in and around the packed groove.
    driver.favourite_lane = random.between(-5.0, 3.0);
    const double skill = random.between(0.88, 1.04);
    if (config_.contest == Contest::Hill) {
        static_cast<Chaser&>(driver).charge_side = side;
    } else if (config_.contest == Contest::Race) {
        static_cast<Racer&>(driver).skill = skill;
    }
}

// Ahead of the truck on the hill, behind the line for a race, round the edge
// facing the middle for a derby.
Transform Round::start_place(int slot) {
    if (config_.contest == Contest::Race) {
        return grid_place(track_.lap_length() - 6.0, slot);
    }
    if (config_.contest == Contest::Derby) {
        const Transform edge = track_.transform_at(track_.lap_length() * (slot + 0.5) / static_cast<double>(config_.cars.size()), 5.0);
        return {edge.origin, Quat::facing(-edge.rotation.right(), kUp)};
    }
    const double head_start = std::clamp(config_.truck_head_start, 0.05, 0.95);
    return grid_place((fraction(rig_->truck(), rig_->front_bumper()) - head_start) * track_.lap_length(), slot);
}

Transform Round::grid_place(double front_row, int slot) {
    const int row = slot / kGridColumns;
    const int column = slot % kGridColumns;
    const int columns = std::min(kGridColumns, static_cast<int>(config_.cars.size()) - row * kGridColumns);
    return track_.transform_at(front_row - row * kGridRow, (column - (columns - 1) * 0.5) * kGridLateral);
}

// Laps are counted from the start line; on the hill everyone starts on the
// lead lap, most of a lap behind the truck.
void Round::start_laps() {
    double lead = 0.0;
    if (rig_ != nullptr) {
        lead = fraction(rig_->truck(), rig_->front_bumper());
        truck_laps_.reset(lead);
    }
    for (std::size_t i = 0; i < cars_.size(); ++i) {
        seats_[i].laps.reset(lead - wrap(lead - fraction(*cars_[i], cars_[i]->position()), 1.0));
    }
}

// --- Running -------------------------------------------------------------------

void Round::tick() {
    before_step();
    world_->step(kTickSeconds);
}

void Round::before_step() {
    update_phase();
    if (phase_ == Phase::Racing) {
        if (!is_client()) {
            update_rules();
        }
        drive();
    } else {
        hold_still();
    }
    for (Vehicle* vehicle : bodies_) {
        vehicle->tick(kTickSeconds);
    }
    if (!is_client()) {
        collect_impacts();
        update_result();
    }
}

void Round::update_phase() {
    if (is_client()) {
        return;
    }
    if (phase_ == Phase::Waiting) {
        waited_ += kTickSeconds;
        if (everyone_ready_ || waited_ >= kWaitForPlayersSeconds) {
            phase_ = Phase::Countdown;
        }
    } else if (phase_ == Phase::Countdown) {
        countdown_ -= kTickSeconds;
        if (countdown_ <= 0.0) {
            countdown_ = 0.0;
            phase_ = Phase::Racing;
        }
    }
}

void Round::set_phase(Phase phase, double countdown) {
    phase_ = phase;
    countdown_ = countdown;
}

// Handbrake only: holding the foot brake at a stop selects reverse.
void Round::hold_still() {
    for (Vehicle* vehicle : bodies_) {
        vehicle->set_input(0.0, 0.0, 0.0, true);
    }
}

void Round::drive() {
    if (truck_driver_ != nullptr) {
        const int before = truck_driver_->recoveries();
        truck_driver_->tick(kTickSeconds, car_list_);
        if (truck_driver_->recoveries() != before) {
            jumps_.insert(jumps_.end(), bodies_.begin(), bodies_.end());
        }
    }
    for (int id = 0; id < car_count(); ++id) {
        Seat& seat = seats_[static_cast<std::size_t>(id)];
        seat.reset_wait = std::max(seat.reset_wait - kTickSeconds, 0.0);
        if (seat.bot != nullptr) {
            seat.bot->tick(kTickSeconds);
            if (seat.bot->take_stuck() && !is_client()) {
                respawn(id);
            }
        } else if (seat.remote) {
            seat.remote->tick(kTickSeconds, car(id));
        } else if (id == player_id_) {
            player_driver_.tick(kTickSeconds, car(id));
        }
    }
}

void Round::update_rules() {
    std::vector<bool> alive;
    std::vector<double> totals;
    for (std::size_t i = 0; i < cars_.size(); ++i) {
        seats_[i].laps.update(fraction(*cars_[i], cars_[i]->position()));
        alive.push_back(cars_[i]->alive());
        totals.push_back(seats_[i].laps.total());
    }
    if (config_.contest == Contest::Hill) {
        truck_laps_.update(fraction(rig_->truck(), rig_->front_bumper()));
        std::vector<dh::rules::CarStatus> status;
        for (int id = 0; id < car_count(); ++id) {
            const auto i = static_cast<std::size_t>(id);
            status.push_back({id, alive[i], totals[i], rig_->carries(car(id))});
        }
        hill_.update(truck_laps_.total(), status);
        feed_chasers();
    } else if (config_.contest == Contest::Race) {
        race_.update(kTickSeconds, alive, totals);
        for (int id = 0; id < car_count(); ++id) {
            if (bot(id) != nullptr) {
                static_cast<Racer*>(bot(id))->finished = race_.has_finished(id);
            }
        }
    } else {
        std::vector<double> health;
        for (const Vehicle* vehicle : car_list_) {
            health.push_back(vehicle->damage().health(dh::damage::kEngine));
        }
        for (const int id : derby_.update(kTickSeconds, alive, health)) {
            stop_engine(id);
        }
    }
}

void Round::update_result() {
    result_.truck_laps = truck_laps_.total();
    result_.cars.assign(cars_.size(), {});
    for (int id = 0; id < car_count(); ++id) {
        Standing& s = result_.cars[static_cast<std::size_t>(id)];
        switch (config_.contest) {
            case Contest::Race:
                s.progress = race_.progress(id);
                s.done = race_.has_finished(id);
                break;
            case Contest::Derby:
                s.progress = derby_.progress(id);
                s.done = derby_.is_out(id);
                break;
            default:
                s.progress = hill_.hold_progress(id);
                s.holding = hill_.is_holding(id);
                s.lapped = dh::is_lapped(seats_[static_cast<std::size_t>(id)].laps.total(), truck_laps_.total());
                break;
        }
    }
    if (config_.contest == Contest::Hill) {
        result_.finished = hill_.finished();
        result_.winner = hill_.winner();
        result_.second = hill_.second();
        result_.order.clear();
        for (const int id : {result_.winner, result_.second}) {
            if (id >= 0) {
                result_.order.push_back(id);
            }
        }
        return;
    }
    const bool race = config_.contest == Contest::Race;
    result_.finished = race ? race_.finished() : derby_.finished();
    result_.order = race ? race_.order() : derby_.order();
    const std::vector<int> places = placed();
    result_.winner = places.empty() ? -1 : places[0];
    result_.second = places.size() < 2 ? -1 : places[1];
}

std::vector<int> Round::placed() const {
    std::vector<int> places;
    for (const int id : result_.order) {
        const bool counts = config_.contest == Contest::Hill || (config_.contest == Contest::Derby && result_.finished) ||
                            (config_.contest == Contest::Race && result_.cars[static_cast<std::size_t>(id)].done);
        if (counts) {
            places.push_back(id);
        }
    }
    return places;
}

// Tells each bot how close someone else is to winning.
void Round::feed_chasers() {
    for (int id = 0; id < car_count(); ++id) {
        if (bot(id) == nullptr) {
            continue;
        }
        Chaser& chaser = *static_cast<Chaser*>(bot(id));
        chaser.threat = 0.0;
        chaser.threat_car = nullptr;
        for (int other = 0; other < car_count(); ++other) {
            if (other != id && hill_.is_holding(other) && hill_.hold_progress(other) > chaser.threat) {
                chaser.threat = hill_.hold_progress(other);
                chaser.threat_car = &car(other);
            }
        }
        chaser.lapped = dh::is_lapped(seats_[static_cast<std::size_t>(id)].laps.total(), truck_laps_.total());
    }
}

void Round::collect_impacts() {
    for (int id = 0; id < car_count(); ++id) {
        for (const Impact& impact : car(id).take_impacts()) {
            if (bot(id) != nullptr) {
                bot(id)->on_impact(impact);
            }
            // A dent counts as a derby hit for everyone in it: nobody has to
            // work out whose fault it was.
            const bool near_another = std::any_of(car_list_.begin(), car_list_.end(), [&](const Vehicle* other) {
                return other != &car(id) && other->position().distance_to(car(id).position()) < kDerbyHitReach;
            });
            if (impact.damage > 0.0 && near_another) {
                derby_.note_hit(id);
            }
            impacts_.push_back({id, impact});
        }
        if (car(id).take_destroyed()) {
            wrecks_.push_back(id);
        }
    }
}

// Out of time in the derby: the officials wave the car off.
void Round::stop_engine(int id) {
    DamageState state = car(id).damage_state();
    state[dh::damage::kEngine] = 0;
    car(id).set_damage_state(state);
    wrecks_.push_back(id);
}

// --- Players elsewhere ------------------------------------------------------------

bool Round::receive(int peer, const RemoteInput& input) {
    for (int id = 0; id < car_count(); ++id) {
        Seat& seat = seats_[static_cast<std::size_t>(id)];
        if (!seat.remote || config_.cars[static_cast<std::size_t>(id)].peer != peer) {
            continue;
        }
        if (seat.remote->receive(input) && input.reset && seat.reset_wait <= 0.0 && phase_ == Phase::Racing) {
            seat.reset_wait = kResetCooldown;
            respawn(id);
        }
        return true;
    }
    return false;
}

std::uint16_t Round::last_sequence(int peer) const {
    for (std::size_t i = 0; i < seats_.size(); ++i) {
        if (seats_[i].remote && config_.cars[i].peer == peer) {
            return seats_[i].remote->last_sequence();
        }
    }
    return 0;
}

// --- Putting cars back --------------------------------------------------------------

void Round::put_down(Vehicle& vehicle, const Transform& place) {
    vehicle.place(place.moved({0.0, kRespawnHeight, 0.0}));
    vehicle.reset_dynamics();
    note_jump(vehicle);
}

void Round::respawn(int id) {
    Vehicle& vehicle = car(id);
    if (!vehicle.alive()) {
        return;
    }
    if (id == player_id_) {
        player_driver_.reset();
    }
    if (config_.contest == Contest::Derby) {
        right_car(vehicle);
        return;
    }
    double here = track_.where(vehicle.body(), vehicle.position()).along;
    if (rig_ != nullptr) {
        const double front = track_.where(rig_->truck().body(), rig_->front_bumper()).along;
        if (wrap(front - here, track_.lap_length()) < kRigLength + 6.0) {
            here = front - kRigLength - 14.0;
        }
    }
    // Step back along the track until the spot is clear of others, so a
    // pile-up doesn't put cars on top of each other.
    const double lateral = id % 2 == 0 ? 4.0 : -4.0;
    double along = here;
    double across = lateral;
    for (int i = 0; i < kRespawnTries; ++i) {
        const double at = here - i * kRespawnStep;
        const double side = i % 2 == 0 ? lateral : -lateral;
        if (!world_->overlaps_moving_body(track_.transform_at(at, side).moved({0.0, 1.0, 0.0}), {1.3, 0.7, 2.75}, vehicle.body())) {
            along = at;
            across = side;
            break;
        }
    }
    track_.place(vehicle.body(), along);
    put_down(vehicle, track_.transform_at(along, across));
}

// Nobody gets towed out of trouble in a derby, but a car that's on its side,
// on its roof or hung up on something gets tipped back.
void Round::right_car(Vehicle& vehicle) {
    const auto grounded = std::count_if(vehicle.wheels().begin(), vehicle.wheels().end(), [](const Wheel& w) { return w.in_contact; });
    const bool on_its_wheels = grounded >= 3 && vehicle.transform().rotation.up().y > 0.5;
    if (vehicle.velocity().length() > 2.0 || on_its_wheels) {
        return;
    }
    Vec3 nose = vehicle.transform().rotation.forward().flat();
    if (nose.length() < 0.1) {
        nose = {0.0, 0.0, -1.0};
    }
    const Spot at = track_.locate(vehicle.position());
    const double half = track_.half_width() - 2.0;
    put_down(vehicle, {track_.point_at(at.along, std::clamp(at.lateral, -half, half)), Quat::facing(nose, kUp)});
}

}  // namespace dh::game
