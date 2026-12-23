// SPDX-License-Identifier: GPL-3.0-or-later
#include "dhsim/net/messages.hpp"

namespace dh::game {
namespace {

using dh::net::ByteWriter;

constexpr std::uint8_t kWaitingCode = 255;
constexpr std::uint8_t kNoPlace = 255;
constexpr std::size_t kMaxText = 100;       // bytes
constexpr double kFarthestImpact = 5.0;     // m from the middle of a car
constexpr double kStrongestImpact = 1.0e6;  // N*s

enum CarBits : std::uint8_t { kHolding = 1, kLapped = 2, kAlive = 4, kOnTrailer = 8, kDone = 16 };
enum InputBits : std::uint8_t { kHandbrake = 1, kReset = 2 };

std::uint8_t to_byte(double unit) {
    return static_cast<std::uint8_t>(std::lround(std::clamp(unit, 0.0, 1.0) * 255.0));
}
std::uint8_t signed_byte(int v) {
    return static_cast<std::uint8_t>(static_cast<std::int8_t>(std::clamp(v, -128, 127)));
}

// Reads on past the end give zeros and turn `ok` off, so a parser can read
// everything first and ask once.
class Reader {
public:
    explicit Reader(const Bytes& data) : in_(data.data(), data.size()) {}

    std::uint8_t u8() { return read<std::uint8_t>([&](auto& v) { return in_.u8(v); }); }
    std::uint16_t u16() { return read<std::uint16_t>([&](auto& v) { return in_.u16(v); }); }
    std::uint32_t u32() { return read<std::uint32_t>([&](auto& v) { return in_.u32(v); }); }
    int i8() { return static_cast<std::int8_t>(u8()); }
    double unit() { return u8() / 255.0; }
    // Only real numbers.
    double f32() {
        const float v = read<float>([&](auto& out) { return in_.f32(out); });
        return expect(std::isfinite(v)) ? static_cast<double>(v) : 0.0;
    }
    Vec3 vec3() {
        const double x = f32();
        const double y = f32();
        return {x, y, f32()};
    }
    std::string text() {
        std::string out(u8(), '\0');
        if (!expect(out.size() <= kMaxText)) {
            return {};
        }
        for (char& c : out) {
            c = static_cast<char>(u8());
        }
        return out;
    }
    bool expect(bool good) { return ok_ = ok_ && good; }
    bool ok() const { return ok_; }
    std::size_t left() const { return in_.remaining(); }
    // Nothing went wrong and nothing is left over.
    bool done() const { return ok_ && left() == 0; }

private:
    template <typename T, typename Read>
    T read(Read&& get) {
        T v{};
        return expect(ok_ && get(v)) ? v : T{};
    }

    dh::net::ByteReader in_;
    bool ok_ = true;
};

void put_text(ByteWriter& out, const std::string& text) {
    const std::size_t size = std::min(text.size(), kMaxText);
    out.u8(static_cast<std::uint8_t>(size));
    for (std::size_t i = 0; i < size; ++i) {
        out.u8(static_cast<std::uint8_t>(text[i]));
    }
}

void put_look(ByteWriter& out, const Look& look) {
    for (const double channel : {look.paint.r, look.paint.g, look.paint.b}) {
        out.u8(to_byte(channel));
    }
    out.u8(static_cast<std::uint8_t>(look.style));
    out.u8(static_cast<std::uint8_t>(look.number));
}

Look read_look(Reader& in) {
    Look look;
    look.paint.r = in.unit();
    look.paint.g = in.unit();
    look.paint.b = in.unit();
    look.style = in.u8();
    look.number = in.u8();
    return clean_look(look);
}

void put_vec3(ByteWriter& out, const Vec3& v) {
    out.f32(static_cast<float>(v.x));
    out.f32(static_cast<float>(v.y));
    out.f32(static_cast<float>(v.z));
}

std::uint8_t phase_code(Phase phase, double countdown) {
    switch (phase) {
        case Phase::Waiting:
            return kWaitingCode;
        case Phase::Countdown:
            return static_cast<std::uint8_t>(std::clamp(std::ceil(countdown * 10.0), 1.0, 254.0));
        default:
            return 0;
    }
}

}  // namespace

// --- Joining -------------------------------------------------------------------

Bytes write(const JoinRequest& join) {
    ByteWriter out;
    out.u8(kProtocolVersion);
    put_text(out, join.version);
    put_text(out, join.name);
    put_look(out, clean_look(join.look));
    return out.bytes();
}

std::optional<JoinRequest> parse_join(const Bytes& data) {
    Reader in(data);
    // The first byte is only ever compared here: a client with another
    // protocol also has another game version, and gets told so.
    in.u8();
    JoinRequest join;
    join.version = in.text();
    join.name = clean_name(in.text());
    join.look = read_look(in);
    return in.done() ? std::optional(join) : std::nullopt;
}

// --- Starting a round ------------------------------------------------------------

Bytes write_start(const RoundConfig& config) {
    ByteWriter out;
    out.u8(kProtocolVersion);
    out.u8(config.round_id);
    out.u8(static_cast<std::uint8_t>(config.contest));
    out.u8(static_cast<std::uint8_t>(config.layout));
    out.u8(static_cast<std::uint8_t>(config.paving));
    out.u32(config.seed);
    out.u32(static_cast<std::uint32_t>(config.local_peer));
    out.u8(static_cast<std::uint8_t>(config.cars.size()));
    for (const CarSpec& car : config.cars) {
        out.u8(car.human ? 1 : 0);
        out.u32(static_cast<std::uint32_t>(car.peer));
        put_text(out, car.name);
        put_look(out, car.look);
    }
    const std::size_t scores = std::min(config.scores.size(), static_cast<std::size_t>(kMaxScoreEntries));
    out.u8(static_cast<std::uint8_t>(scores));
    std::size_t written = 0;
    for (const auto& [key, points] : config.scores) {
        if (written++ == scores) {
            break;
        }
        put_text(out, key);
        out.u16(static_cast<std::uint16_t>(std::clamp(points, 0, kMaxScore)));
    }
    return out.bytes();
}

std::optional<RoundConfig> parse_start(const Bytes& data) {
    Reader in(data);
    RoundConfig config;
    config.mode = RoundConfig::Mode::Client;
    in.expect(in.u8() == kProtocolVersion);
    config.round_id = in.u8();
    const int contest = in.u8();
    const int layout = in.u8();
    const int paving = in.u8();
    in.expect(contest < static_cast<int>(Contest::Count) && layout < static_cast<int>(Layout::Count) &&
             paving < static_cast<int>(Paving::Count));
    config.contest = clean_choice<Contest>(contest);
    config.layout = clean_choice<Layout>(layout);
    config.paving = clean_choice<Paving>(paving);
    config.seed = in.u32();
    config.local_peer = static_cast<int>(in.u32() & 0x7FFFFFFFU);
    const int cars = in.u8();
    in.expect(cars >= 1 && cars <= kMaxCars);
    bool ours = false;
    for (int i = 0; i < cars && in.ok(); ++i) {
        CarSpec car;
        const int kind = in.u8();
        in.expect(kind <= 1);
        car.human = kind == 1;
        car.peer = static_cast<int>(in.u32() & 0x7FFFFFFFU);
        car.name = clean_name(in.text());
        car.look = read_look(in);
        ours = ours || (car.human && car.peer == config.local_peer);
        config.cars.push_back(car);
    }
    in.expect(ours);  // a round without a car for us isn't one we can play
    const int scores = in.u8();
    in.expect(scores <= kMaxScoreEntries);
    for (int i = 0; i < scores && in.ok(); ++i) {
        const std::string key = in.text();
        config.scores[key] = std::min<int>(in.u16(), kMaxScore);
    }
    return in.done() ? std::optional(config) : std::nullopt;
}

// --- The lobby -------------------------------------------------------------------

Bytes write(const LobbyInfo& lobby) {
    ByteWriter out;
    out.u8(kProtocolVersion);
    out.u8(static_cast<std::uint8_t>(lobby.contest));
    out.u8(static_cast<std::uint8_t>(lobby.layout));
    out.u8(static_cast<std::uint8_t>(lobby.paving));
    out.u8(static_cast<std::uint8_t>(std::clamp(lobby.bots, 0, kMaxCars)));
    const std::size_t players = std::min(lobby.players.size(), static_cast<std::size_t>(kMaxPlayers));
    out.u8(static_cast<std::uint8_t>(players));
    for (std::size_t i = 0; i < players; ++i) {
        put_text(out, lobby.players[i]);
    }
    return out.bytes();
}

std::optional<LobbyInfo> parse_lobby(const Bytes& data) {
    Reader in(data);
    in.expect(in.u8() == kProtocolVersion);
    LobbyInfo lobby;
    lobby.contest = clean_choice<Contest>(in.u8());
    lobby.layout = clean_choice<Layout>(in.u8(), kCircuitCount);
    lobby.paving = clean_choice<Paving>(in.u8());
    lobby.bots = std::min<int>(in.u8(), kMaxCars);
    const int players = in.u8();
    in.expect(players <= kMaxPlayers);
    for (int i = 0; i < players && in.ok(); ++i) {
        lobby.players.push_back(clean_name(in.text()));
    }
    return in.done() ? std::optional(lobby) : std::nullopt;
}

// --- Inputs --------------------------------------------------------------------

Bytes write_input(std::uint8_t round_id, const RemoteInput& input) {
    ByteWriter out;
    out.u8(round_id);
    out.u16(input.sequence);
    out.u8(to_byte(input.throttle));
    out.u8(to_byte(input.brake));
    out.u8(signed_byte(static_cast<int>(std::lround(std::clamp(input.steer, -1.0, 1.0) * 127.0))));
    out.u8(static_cast<std::uint8_t>((input.handbrake ? kHandbrake : 0) | (input.reset ? kReset : 0)));
    out.u8(signed_byte(input.gear));
    return out.bytes();
}

std::optional<RemoteInput> parse_input(const Bytes& data, std::uint8_t round_id) {
    Reader in(data);
    in.expect(in.u8() == round_id);
    RemoteInput input;
    input.sequence = in.u16();
    input.throttle = in.unit();
    input.brake = in.unit();
    input.steer = std::max(in.i8() / 127.0, -1.0);
    const std::uint8_t flags = in.u8();
    input.handbrake = (flags & kHandbrake) != 0;
    input.reset = (flags & kReset) != 0;
    input.gear = in.i8();  // Vehicle::set_gear_request takes only real gears
    return in.done() ? std::optional(input) : std::nullopt;
}

// --- Impacts -------------------------------------------------------------------

Bytes write_impact(std::uint8_t round_id, const Round::CarImpact& impact) {
    ByteWriter out;
    out.u8(round_id);
    out.u8(static_cast<std::uint8_t>(impact.car));
    put_vec3(out, impact.impact.point);
    put_vec3(out, impact.impact.normal);
    out.f32(static_cast<float>(impact.impact.impulse));
    out.f32(static_cast<float>(impact.impact.damage));
    return out.bytes();
}

std::optional<Round::CarImpact> parse_impact(const Bytes& data, std::uint8_t round_id, int car_count) {
    Reader in(data);
    in.expect(in.u8() == round_id);
    Round::CarImpact out;
    out.car = in.u8();
    in.expect(out.car < car_count);
    const Vec3 point = in.vec3();
    out.impact.point = point * std::min(1.0, kFarthestImpact / std::max(point.length(), 1e-6));
    out.impact.normal = in.vec3().normalized();
    out.impact.impulse = std::clamp(in.f32(), 0.0, kStrongestImpact);
    out.impact.damage = std::clamp(in.f32(), 0.0, 1000.0);
    return in.done() ? std::optional(out) : std::nullopt;
}

// --- Snapshots -----------------------------------------------------------------

Bytes write(const Snapshot& s, std::uint8_t round_id) {
    ByteWriter out;
    out.u8(kProtocolVersion);
    out.u8(round_id);
    out.u32(s.tick);
    out.u16(s.acknowledged);
    out.u8(phase_code(s.phase, s.countdown));
    out.f32(static_cast<float>(s.result.truck_laps));
    out.u8(s.result.finished ? 1 : 0);
    out.u8(signed_byte(s.result.winner));
    out.u8(signed_byte(s.result.second));
    const std::size_t cars = s.result.cars.size();
    out.u8(static_cast<std::uint8_t>(cars));
    std::vector<std::uint8_t> place(cars, kNoPlace);
    for (std::size_t i = 0; i < s.result.order.size(); ++i) {
        place[static_cast<std::size_t>(s.result.order[i])] = static_cast<std::uint8_t>(i);
    }
    for (std::size_t i = 0; i < cars; ++i) {
        const Standing& c = s.result.cars[i];
        out.u8(to_byte(c.progress));
        out.u8(static_cast<std::uint8_t>((c.holding ? kHolding : 0) | (c.lapped ? kLapped : 0) | (s.alive[i] ? kAlive : 0) |
                                         (s.on_trailer[i] ? kOnTrailer : 0) | (c.done ? kDone : 0)));
        out.u8(place[i]);
    }
    out.u8(s.damage.empty() ? 0 : 1);
    for (const DamageState& state : s.damage) {
        for (const std::uint8_t zone : state) {
            out.u8(zone);
        }
    }
    Bytes bytes = out.bytes();
    const Bytes bodies = dh::net::encode_bodies(s.bodies);
    bytes.insert(bytes.end(), bodies.begin(), bodies.end());
    return bytes;
}

std::optional<Snapshot> parse_snapshot(const Bytes& data, std::uint8_t round_id, int car_count, int body_count) {
    Reader in(data);
    in.expect(in.u8() == kProtocolVersion);
    in.expect(in.u8() == round_id);
    Snapshot s;
    s.tick = in.u32();
    s.acknowledged = in.u16();
    const std::uint8_t phase = in.u8();
    s.phase = phase == kWaitingCode ? Phase::Waiting : phase == 0 ? Phase::Racing : Phase::Countdown;
    s.countdown = s.phase == Phase::Countdown ? phase / 10.0 : 0.0;
    s.result.truck_laps = in.f32();
    s.result.finished = in.u8() != 0;
    s.result.winner = in.i8();
    s.result.second = in.i8();
    in.expect(s.result.winner >= -1 && s.result.winner < car_count && s.result.second >= -1 && s.result.second < car_count);
    if (!in.expect(in.u8() == car_count)) {
        return std::nullopt;
    }
    std::vector<int> at_place(static_cast<std::size_t>(car_count), -1);
    for (int id = 0; id < car_count; ++id) {
        Standing c;
        c.progress = in.unit();
        const std::uint8_t bits = in.u8();
        c.holding = (bits & kHolding) != 0;
        c.lapped = (bits & kLapped) != 0;
        c.done = (bits & kDone) != 0;
        s.result.cars.push_back(c);
        s.alive.push_back((bits & kAlive) != 0);
        s.on_trailer.push_back((bits & kOnTrailer) != 0);
        const std::uint8_t place = in.u8();
        if (place != kNoPlace && in.expect(place < car_count)) {
            at_place[place] = id;
        }
    }
    for (const int id : at_place) {
        if (id >= 0) {
            s.result.order.push_back(id);
        }
    }
    if (in.u8() != 0) {
        s.damage.resize(static_cast<std::size_t>(car_count));
        for (DamageState& state : s.damage) {
            for (std::uint8_t& zone : state) {
                zone = in.u8();
            }
        }
    }
    if (!in.ok()) {
        return std::nullopt;
    }
    auto bodies = dh::net::decode_bodies(data.data() + (data.size() - in.left()), in.left());
    if (!bodies || static_cast<int>(bodies->size()) != body_count) {
        return std::nullopt;
    }
    s.bodies = std::move(*bodies);
    return s;
}

}  // namespace dh::game
