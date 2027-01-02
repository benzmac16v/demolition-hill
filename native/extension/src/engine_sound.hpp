// SPDX-License-Identifier: GPL-3.0-or-later
// DHEngineSound: an AudioStream that synthesizes one engine in real time
// (dh::EngineSynth). Assign it to an AudioStreamPlayer3D and feed it rpm,
// throttle and roughness every frame from gameplay code:
//
//   var sound := DHEngineSound.new()
//   sound.cylinders = 8
//   player.stream = sound
//   player.play()
//   sound.set_rpm(rpm)
//
// Voice properties take effect when playback starts.
#pragma once

#include <atomic>
#include <memory>
#include <vector>

#include <godot_cpp/classes/audio_stream.hpp>
#include <godot_cpp/classes/audio_stream_playback.hpp>

#include "dh/audio/engine_synth.hpp"

namespace dh {

class DHEngineSound : public godot::AudioStream {
    GDCLASS(DHEngineSound, godot::AudioStream)

public:
    godot::Ref<godot::AudioStreamPlayback> _instantiate_playback() const override;
    godot::String _get_stream_name() const override { return "DHEngineSound"; }
    double _get_length() const override { return 0.0; }
    bool _is_monophonic() const override { return true; }

    // Live controls, safe to call while the audio thread mixes.
    void set_rpm(double rpm) { rpm_.store(static_cast<float>(rpm)); }
    double get_rpm() const { return rpm_.load(); }
    void set_throttle(double throttle) { throttle_.store(static_cast<float>(throttle)); }
    double get_throttle() const { return throttle_.load(); }
    void set_roughness(double roughness) { roughness_.store(static_cast<float>(roughness)); }
    double get_roughness() const { return roughness_.load(); }

    // Gear whine for the followed car: tooth-mesh frequency and level 0..1.
    void set_whine(double hz, double level) {
        whine_hz_.store(static_cast<float>(hz));
        whine_.store(static_cast<float>(level));
    }
    double get_whine_hz() const { return whine_hz_.load(); }
    double get_whine_level() const { return whine_.load(); }

    void set_cylinders(int value) { voice_.cylinders = value; }
    int get_cylinders() const { return voice_.cylinders; }
    void set_voice_seed(int value) { voice_.seed = static_cast<std::uint32_t>(value); }
    int get_voice_seed() const { return static_cast<int>(voice_.seed); }
    void set_header_length(double value) { voice_.header_length_m = value; }
    double get_header_length() const { return voice_.header_length_m; }
    void set_pipe_length(double value) { voice_.pipe_length_m = value; }
    double get_pipe_length() const { return voice_.pipe_length_m; }
    void set_muffler_length(double value) { voice_.muffler_length_m = value; }
    double get_muffler_length() const { return voice_.muffler_length_m; }
    void set_muffler_ratio(double value) { voice_.muffler_ratio = value; }
    double get_muffler_ratio() const { return voice_.muffler_ratio; }
    void set_muffler_hz(double value) { voice_.muffler_hz = value; }
    double get_muffler_hz() const { return voice_.muffler_hz; }
    void set_tail_length(double value) { voice_.tail_length_m = value; }
    double get_tail_length() const { return voice_.tail_length_m; }
    void set_leak(double value) { voice_.leak = value; }
    double get_leak() const { return voice_.leak; }
    void set_intake(double value) { voice_.intake = value; }
    double get_intake() const { return voice_.intake; }
    void set_idle_rpm(double value) { voice_.idle_rpm = value; }
    double get_idle_rpm() const { return voice_.idle_rpm; }
    void set_redline_rpm(double value) { voice_.redline_rpm = value; }
    double get_redline_rpm() const { return voice_.redline_rpm; }

    void set_lope(double value) { voice_.lope = value; }
    double get_lope() const { return voice_.lope; }
    void set_clatter(double value) { voice_.clatter = value; }
    double get_clatter() const { return voice_.clatter; }
    void set_diesel(double value) { voice_.diesel = value; }
    double get_diesel() const { return voice_.diesel; }
    void set_gearing(double value) { gearing_ = value; }
    double get_gearing() const { return gearing_; }

    const EngineVoice& voice() const { return voice_; }

protected:
    static void _bind_methods();

private:
    EngineVoice voice_;
    // This car's revs relative to the simulated drivetrain: a shorter or taller
    // final drive. Set before playing.
    double gearing_ = 1.0;
    std::atomic<float> rpm_{0.0f};
    std::atomic<float> throttle_{0.0f};
    std::atomic<float> roughness_{0.0f};
    std::atomic<float> whine_hz_{0.0f};
    std::atomic<float> whine_{0.0f};
};

class DHEngineSoundPlayback : public godot::AudioStreamPlayback {
    GDCLASS(DHEngineSoundPlayback, godot::AudioStreamPlayback)

public:
    void setup(const godot::Ref<DHEngineSound>& stream);

    void _start(double from_pos) override;
    void _stop() override { playing_ = false; }
    bool _is_playing() const override { return playing_; }
    int32_t _mix(godot::AudioFrame* buffer, float rate_scale, int32_t frames) override;

protected:
    static void _bind_methods() {}

private:
    godot::Ref<DHEngineSound> stream_;
    std::unique_ptr<EngineSynth> synth_;
    std::vector<float> scratch_;
    bool playing_ = false;
};

}  // namespace dh
