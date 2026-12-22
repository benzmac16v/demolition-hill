// SPDX-License-Identifier: GPL-3.0-or-later
// Development tool: renders a scripted drive through EngineSynth to a WAV
// file, for listening and for comparing spectra with real recordings.
//   dh_engine_render out.wav [cylinders] [muffler_hz] [rasp] [pipe_m] [seed] [brightness_hz] [body_hz] [lope] [clatter] [gearing]
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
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
        std::fprintf(stderr, "usage: %s out.wav [cylinders] [muffler_hz] [rasp] [pipe_m] [seed] [brightness_hz] [body_hz] [lope] [clatter] [gearing]\n", argv[0]);
        return 2;
    }
    dh::EngineVoice voice;
    if (argc > 2) voice.cylinders = std::atoi(argv[2]);
    if (argc > 3) voice.muffler_hz = std::atof(argv[3]);
    if (argc > 4) voice.rasp = std::atof(argv[4]);
    if (argc > 5) voice.pipe_length_m = std::atof(argv[5]);
    if (argc > 6) voice.seed = static_cast<std::uint32_t>(std::atoi(argv[6]));
    if (argc > 7) voice.brightness_hz = std::atof(argv[7]);
    if (argc > 8) voice.body_hz = std::atof(argv[8]);
    if (argc > 9) voice.lope = std::atof(argv[9]);
    if (argc > 10) voice.clatter = std::atof(argv[10]);
    const double gearing = argc > 11 ? std::atof(argv[11]) : 1.0;
    voice.redline_rpm *= gearing;
    const int rate = 44100;
    dh::EngineSynth synth(voice, rate);
    // Idle, two blips, a full-throttle pull, lift off, cruise.
    const Step script[] = {
        {3.0, 700, 700, 0.0},   {0.35, 700, 2600, 1.0},  {0.9, 2600, 750, 0.0},
        {0.35, 750, 3200, 1.0}, {1.2, 3200, 720, 0.0},   {1.0, 720, 720, 0.0},
        {4.0, 900, 4800, 1.0},  {2.0, 4800, 1800, 0.0},  {3.0, 2200, 2400, 0.35},
    };
    std::vector<float> out;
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
    write_wav(argv[1], out, rate);
    return 0;
}
