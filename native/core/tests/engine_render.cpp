// SPDX-License-Identifier: GPL-3.0-or-later
// Development tool: renders a scripted drive through EngineSynth to a WAV
// file, for listening and for comparing spectra with real recordings.
//   dh_engine_render out.wav [name=value ...], names as in EngineVoice, plus
//   gearing, roughness and rpm + throttle (a steady ten seconds instead).
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <map>
#include <string>
#include <vector>

#include "dh/audio/engine_synth.hpp"

namespace {

struct Step {
    double seconds, rpm_from, rpm_to, throttle;
};

void write_wav(const char* path, const std::vector<float>& samples, int rate) {
    FILE* f = std::fopen(path, "wb");
    if (f == nullptr) {
        std::perror(path);
        std::exit(1);
    }
    const std::uint32_t data_bytes = static_cast<std::uint32_t>(samples.size() * 2);
    auto u32 = [&](std::uint32_t v) { std::fwrite(&v, 4, 1, f); };
    auto u16 = [&](std::uint16_t v) { std::fwrite(&v, 2, 1, f); };
    std::fwrite("RIFF", 1, 4, f);
    u32(36 + data_bytes);
    std::fwrite("WAVEfmt ", 1, 8, f);
    u32(16);
    u16(1);
    u16(1);
    u32(static_cast<std::uint32_t>(rate));
    u32(static_cast<std::uint32_t>(rate * 2));
    u16(2);
    u16(16);
    std::fwrite("data", 1, 4, f);
    u32(data_bytes);
    for (float s : samples) {
        const auto v = static_cast<std::int16_t>(std::lround(s * 32000.0f));
        std::fwrite(&v, 2, 1, f);
    }
    std::fclose(f);
}

}  // namespace

int main(int argc, char** argv) {
    if (argc < 2) {
        std::fprintf(stderr, "usage: %s out.wav [name=value ...]\n", argv[0]);
        return 2;
    }
    std::map<std::string, double> given;
    for (int i = 2; i < argc; ++i) {
        const std::string word = argv[i];
        const auto equals = word.find('=');
        if (equals != std::string::npos) {
            given[word.substr(0, equals)] = std::atof(word.c_str() + equals + 1);
        }
    }
    auto value = [&](const char* name, double otherwise) { return given.count(name) != 0 ? given[name] : otherwise; };
    dh::EngineVoice voice;
    voice.cylinders = static_cast<int>(value("cylinders", voice.cylinders));
    voice.seed = static_cast<std::uint32_t>(value("seed", voice.seed));
    voice.header_length_m = value("header_length", voice.header_length_m);
    voice.pipe_length_m = value("pipe_length", voice.pipe_length_m);
    voice.muffler_length_m = value("muffler_length", voice.muffler_length_m);
    voice.muffler_ratio = value("muffler_ratio", voice.muffler_ratio);
    voice.muffler_hz = value("muffler_hz", voice.muffler_hz);
    voice.tail_length_m = value("tail_length", voice.tail_length_m);
    voice.leak = value("leak", voice.leak);
    voice.lope = value("lope", voice.lope);
    voice.clatter = value("clatter", voice.clatter);
    voice.intake = value("intake", voice.intake);
    voice.diesel = value("diesel", voice.diesel);
    const double gearing = value("gearing", 1.0);
    voice.redline_rpm = value("redline_rpm", voice.redline_rpm * gearing);
    const int rate = 44100;
    dh::EngineSynth synth(voice, rate);
    // Idle, two blips, a full-throttle pull, lift off, cruise.
    std::vector<Step> script = {
        {3.0, 700, 700, 0.0},   {0.35, 700, 2600, 1.0},  {0.9, 2600, 750, 0.0},
        {0.35, 750, 3200, 1.0}, {1.2, 3200, 720, 0.0},   {1.0, 720, 720, 0.0},
        {4.0, 900, 4800, 1.0},  {2.0, 4800, 1800, 0.0},  {3.0, 2200, 2400, 0.35},
    };
    if (given.count("rpm") != 0) {
        script = {{10.0, given["rpm"], given["rpm"], value("throttle", 0.0)}};
    }
    synth.set_roughness(value("roughness", 0.0));
    std::vector<float> out;
    const auto began = std::chrono::steady_clock::now();
    const int block = 256;
    float buf[block];
    for (const Step& s : script) {
        const int blocks = static_cast<int>(s.seconds * rate / block);
        for (int b = 0; b < blocks; ++b) {
            const double t = static_cast<double>(b) / blocks;
            synth.set_rpm((s.rpm_from + (s.rpm_to - s.rpm_from) * t) * gearing);
            synth.set_throttle(s.throttle);
            synth.render(buf, block);
            out.insert(out.end(), buf, buf + block);
        }
    }
    const std::chrono::duration<double> took = std::chrono::steady_clock::now() - began;
    std::printf("%s: %.2f%% of a core\n", argv[1], 100.0 * took.count() * rate / static_cast<double>(out.size()));
    write_wav(argv[1], out, rate);
    return 0;
}
