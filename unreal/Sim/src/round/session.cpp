// SPDX-License-Identifier: GPL-3.0-or-later
#include "dhsim/round/session.hpp"

#include <array>
#include <set>

namespace dh::game {
namespace {

constexpr std::array<const char*, 15> kBotNames{"Rusty", "Dent",  "Bondo",  "Hoss",  "Junior", "Scrap", "Tex",  "Moose",
                                                "Gravel", "Lugnut", "Sparky", "Cooter", "Duke",  "Patch", "Boomer"};
constexpr int kMaxBots = static_cast<int>(kBotNames.size());
constexpr const char* kDefaultName = "Driver";

const std::vector<int>& points_for(Contest contest) {
    static const std::vector<int> hill{2, 1};
    static const std::vector<int> others{3, 2, 1};
    return contest == Contest::Hill ? hill : others;
}

// The characters of a string, each as its own UTF-8 bytes. Broken bytes,
// overlong forms and surrogates are dropped.
std::vector<std::string> characters(std::string_view text) {
    std::vector<std::string> out;
    for (std::size_t i = 0; i < text.size();) {
        const auto lead = static_cast<unsigned char>(text[i]);
        const std::size_t size = lead < 0x80 ? 1 : lead >= 0xF0 && lead < 0xF5 ? 4 : lead >= 0xE0 ? 3 : lead >= 0xC2 ? 2 : 0;
        if (size == 0 || lead >= 0xF5 || i + size > text.size()) {
            ++i;
            continue;
        }
        std::uint32_t code = size == 1 ? lead : lead & (0x7FU >> size);
        bool good = true;
        for (std::size_t k = 1; k < size; ++k) {
            const auto next = static_cast<unsigned char>(text[i + k]);
            good = good && (next & 0xC0) == 0x80;
            code = (code << 6) | (next & 0x3FU);
        }
        good = good && !(size == 3 && (code < 0x800 || (code >= 0xD800 && code <= 0xDFFF))) &&
               !(size == 4 && (code < 0x10000 || code > 0x10FFFF));
        if (!good) {
            ++i;
            continue;
        }
        const bool control = code < 32 || (code >= 127 && code < 160);
        // Marks that turn the text round could garble everyone else's screen.
        const bool turns_text = (code >= 0x202A && code <= 0x202E) || (code >= 0x2066 && code <= 0x2069);
        if (!control && !turns_text) {
            out.emplace_back(text.substr(i, size));
        }
        i += size;
    }
    return out;
}

std::string joined(const std::vector<std::string>& chars, std::size_t limit) {
    std::size_t first = 0;
    while (first < chars.size() && chars[first] == " ") {
        ++first;
    }
    std::size_t last = std::min(chars.size(), first + limit);
    while (last > first && chars[last - 1] == " ") {
        --last;
    }
    std::string out;
    for (std::size_t i = first; i < last; ++i) {
        out += chars[i];
    }
    return out;
}

double clean_channel(double v) {
    return std::isfinite(v) ? std::clamp(v, 0.0, 1.0) : 1.0;
}

Color from_hsv(double h, double s, double v) {
    const auto channel = [&](double shift) {
        const double k = wrap(shift + h * 6.0, 6.0);
        return v - v * s * std::clamp(std::min(k, 4.0 - k), 0.0, 1.0);
    };
    return {channel(5.0), channel(3.0), channel(1.0)};
}

}  // namespace

std::string clean_name(std::string_view raw) {
    const std::string name = joined(characters(raw), kMaxNameLength);
    return name.empty() ? kDefaultName : name;
}

Look clean_look(const Look& raw) {
    return {{clean_channel(raw.paint.r), clean_channel(raw.paint.g), clean_channel(raw.paint.b)},
            std::clamp(raw.style, 0, kStyleCount - 1),
            std::clamp(raw.number, 0, kMaxNumber)};
}

std::string score_key(const CarSpec& car) {
    return (car.human ? "p:" : "bot:") + car.name;
}

Scores with_result(const Scores& base, Contest contest, const std::vector<CarSpec>& cars, const std::vector<int>& placed) {
    Scores result = base;
    const std::vector<int>& points = points_for(contest);
    for (std::size_t place = 0; place < std::min(placed.size(), points.size()); ++place) {
        const int id = placed[place];
        if (id >= 0 && id < static_cast<int>(cars.size())) {
            result[score_key(cars[static_cast<std::size_t>(id)])] += points[place];
        }
    }
    return result;
}

Roster::Refusal Roster::join(int peer, std::string_view name, const Look& look, std::string_view version) {
    // Physics and packets both have to match, so only the same version may join.
    if (version != version_) {
        return Refusal::WrongVersion;
    }
    if (!has(peer) && players_.size() >= static_cast<std::size_t>(kMaxPlayers)) {
        return Refusal::Full;
    }
    players_[peer] = {unique_name(name, peer), clean_look(look)};
    return Refusal::None;
}

std::string Roster::unique_name(std::string_view wanted, int peer) const {
    const auto taken = [&](const std::string& name) {
        return std::any_of(players_.begin(), players_.end(),
                           [&](const auto& entry) { return entry.first != peer && entry.second.name == name; });
    };
    const std::string name = clean_name(wanted);
    std::string candidate = name;
    for (int n = 2; taken(candidate); ++n) {
        candidate = joined(characters(name), kMaxNameLength - 3) + " " + std::to_string(n);
    }
    return candidate;
}

std::vector<CarSpec> entry_list(const Roster& roster, int bots, Random& random) {
    std::vector<CarSpec> cars;
    std::set<int> numbers;
    for (const auto& [peer, player] : roster.players()) {
        cars.push_back({true, peer, player.name, player.look});
        numbers.insert(player.look.number);
    }
    for (int i = 0; i < std::clamp(bots, 0, kMaxBots) && static_cast<int>(cars.size()) < kMaxCars; ++i) {
        CarSpec bot;
        bot.name = kBotNames[static_cast<std::size_t>(i)];
        do {
            bot.look.number = random.between_int(1, kMaxNumber);
        } while (!numbers.insert(bot.look.number).second);
        const double hue = random.unit();
        const double saturation = random.between(0.3, 0.8);
        bot.look.paint = from_hsv(hue, saturation, random.between(0.25, 0.7));
        bot.look.style = random.between_int(0, kStyleCount - 1);
        cars.push_back(bot);
    }
    return cars;
}

}  // namespace dh::game
