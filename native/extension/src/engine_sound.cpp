// SPDX-License-Identifier: GPL-3.0-or-later
#include "engine_sound.hpp"

#include <algorithm>

#include <godot_cpp/classes/audio_server.hpp>
#include <godot_cpp/core/class_db.hpp>

using namespace godot;

namespace dh {

Ref<AudioStreamPlayback> DHEngineSound::_instantiate_playback() const {
    Ref<DHEngineSoundPlayback> playback;
    playback.instantiate();
    playback->setup(Ref<DHEngineSound>(const_cast<DHEngineSound*>(this)));
    return playback;
}

void DHEngineSound::_bind_methods() {
    ClassDB::bind_method(D_METHOD("set_rpm", "rpm"), &DHEngineSound::set_rpm);
    ClassDB::bind_method(D_METHOD("get_rpm"), &DHEngineSound::get_rpm);
    ClassDB::bind_method(D_METHOD("set_throttle", "throttle"), &DHEngineSound::set_throttle);
    ClassDB::bind_method(D_METHOD("get_throttle"), &DHEngineSound::get_throttle);
    ClassDB::bind_method(D_METHOD("set_roughness", "roughness"), &DHEngineSound::set_roughness);
    ClassDB::bind_method(D_METHOD("get_roughness"), &DHEngineSound::get_roughness);

    ClassDB::bind_method(D_METHOD("set_cylinders", "value"), &DHEngineSound::set_cylinders);
    ClassDB::bind_method(D_METHOD("get_cylinders"), &DHEngineSound::get_cylinders);
    ClassDB::bind_method(D_METHOD("set_voice_seed", "value"), &DHEngineSound::set_voice_seed);
    ClassDB::bind_method(D_METHOD("get_voice_seed"), &DHEngineSound::get_voice_seed);
    ClassDB::bind_method(D_METHOD("set_whine", "hz", "level"), &DHEngineSound::set_whine);
    ClassDB::bind_method(D_METHOD("get_whine_hz"), &DHEngineSound::get_whine_hz);
    ClassDB::bind_method(D_METHOD("get_whine_level"), &DHEngineSound::get_whine_level);
    ClassDB::bind_method(D_METHOD("set_header_length", "value"), &DHEngineSound::set_header_length);
    ClassDB::bind_method(D_METHOD("get_header_length"), &DHEngineSound::get_header_length);
    ClassDB::bind_method(D_METHOD("set_pipe_length", "value"), &DHEngineSound::set_pipe_length);
    ClassDB::bind_method(D_METHOD("get_pipe_length"), &DHEngineSound::get_pipe_length);
    ClassDB::bind_method(D_METHOD("set_muffler_length", "value"), &DHEngineSound::set_muffler_length);
    ClassDB::bind_method(D_METHOD("get_muffler_length"), &DHEngineSound::get_muffler_length);
    ClassDB::bind_method(D_METHOD("set_muffler_ratio", "value"), &DHEngineSound::set_muffler_ratio);
    ClassDB::bind_method(D_METHOD("get_muffler_ratio"), &DHEngineSound::get_muffler_ratio);
    ClassDB::bind_method(D_METHOD("set_muffler_hz", "value"), &DHEngineSound::set_muffler_hz);
    ClassDB::bind_method(D_METHOD("get_muffler_hz"), &DHEngineSound::get_muffler_hz);
    ClassDB::bind_method(D_METHOD("set_tail_length", "value"), &DHEngineSound::set_tail_length);
    ClassDB::bind_method(D_METHOD("get_tail_length"), &DHEngineSound::get_tail_length);
    ClassDB::bind_method(D_METHOD("set_leak", "value"), &DHEngineSound::set_leak);
    ClassDB::bind_method(D_METHOD("get_leak"), &DHEngineSound::get_leak);
    ClassDB::bind_method(D_METHOD("set_intake", "value"), &DHEngineSound::set_intake);
    ClassDB::bind_method(D_METHOD("get_intake"), &DHEngineSound::get_intake);
    ClassDB::bind_method(D_METHOD("set_idle_rpm", "value"), &DHEngineSound::set_idle_rpm);
    ClassDB::bind_method(D_METHOD("get_idle_rpm"), &DHEngineSound::get_idle_rpm);
    ClassDB::bind_method(D_METHOD("set_redline_rpm", "value"), &DHEngineSound::set_redline_rpm);
    ClassDB::bind_method(D_METHOD("get_redline_rpm"), &DHEngineSound::get_redline_rpm);
    ClassDB::bind_method(D_METHOD("set_lope", "value"), &DHEngineSound::set_lope);
    ClassDB::bind_method(D_METHOD("get_lope"), &DHEngineSound::get_lope);
    ClassDB::bind_method(D_METHOD("set_clatter", "value"), &DHEngineSound::set_clatter);
    ClassDB::bind_method(D_METHOD("get_clatter"), &DHEngineSound::get_clatter);
    ClassDB::bind_method(D_METHOD("set_diesel", "value"), &DHEngineSound::set_diesel);
    ClassDB::bind_method(D_METHOD("get_diesel"), &DHEngineSound::get_diesel);
    ClassDB::bind_method(D_METHOD("set_gearing", "value"), &DHEngineSound::set_gearing);
    ClassDB::bind_method(D_METHOD("get_gearing"), &DHEngineSound::get_gearing);

    ADD_PROPERTY(PropertyInfo(Variant::INT, "cylinders", PROPERTY_HINT_ENUM, "4:4,5:5,6:6,8:8"), "set_cylinders", "get_cylinders");
    ADD_PROPERTY(PropertyInfo(Variant::INT, "voice_seed"), "set_voice_seed", "get_voice_seed");
    ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "header_length", PROPERTY_HINT_RANGE, "0.1,2,0.01,suffix:m"), "set_header_length", "get_header_length");
    ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "pipe_length", PROPERTY_HINT_RANGE, "0.1,5,0.01,suffix:m"), "set_pipe_length", "get_pipe_length");
    ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "muffler_length", PROPERTY_HINT_RANGE, "0.05,2,0.01,suffix:m"), "set_muffler_length", "get_muffler_length");
    ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "muffler_ratio", PROPERTY_HINT_RANGE, "1,10,0.1"), "set_muffler_ratio", "get_muffler_ratio");
    ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "muffler_hz", PROPERTY_HINT_RANGE, "200,8000,1,suffix:Hz"), "set_muffler_hz", "get_muffler_hz");
    ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "tail_length", PROPERTY_HINT_RANGE, "0.1,4,0.01,suffix:m"), "set_tail_length", "get_tail_length");
    ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "leak", PROPERTY_HINT_RANGE, "0,1,0.01"), "set_leak", "get_leak");
    ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "intake", PROPERTY_HINT_RANGE, "0,1,0.01"), "set_intake", "get_intake");
    ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "idle_rpm"), "set_idle_rpm", "get_idle_rpm");
    ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "redline_rpm"), "set_redline_rpm", "get_redline_rpm");
    ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "lope", PROPERTY_HINT_RANGE, "0,1,0.01"), "set_lope", "get_lope");
    ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "clatter", PROPERTY_HINT_RANGE, "0,1,0.01"), "set_clatter", "get_clatter");
    ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "diesel", PROPERTY_HINT_RANGE, "0,1,0.01"), "set_diesel", "get_diesel");
    ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "gearing", PROPERTY_HINT_RANGE, "0.5,2,0.01"), "set_gearing", "get_gearing");
}

void DHEngineSoundPlayback::setup(const Ref<DHEngineSound>& stream) {
    stream_ = stream;
}

void DHEngineSoundPlayback::_start(double from_pos) {
    (void)from_pos;
    if (stream_.is_valid() && !synth_) {
        // Built here, on the main thread, so the audio thread never allocates.
        synth_ = std::make_unique<EngineSynth>(stream_->voice(), AudioServer::get_singleton()->get_mix_rate());
        scratch_.assign(8192, 0.0f);
    }
    playing_ = true;
}

int32_t DHEngineSoundPlayback::_mix(AudioFrame* buffer, float rate_scale, int32_t frames) {
    if (!playing_ || !synth_ || stream_.is_null()) {
        for (int32_t i = 0; i < frames; ++i) {
            buffer[i].left = 0.0f;
            buffer[i].right = 0.0f;
        }
        return frames;
    }
    // Doppler (and pitch_scale) arrive as rate_scale: apply it to the engine
    // speed so pulses bunch up while the exhaust's resonances stay put.
    // Clamped, so a camera cut (a huge apparent speed) can't make it scream.
    const double doppler = std::clamp(static_cast<double>(rate_scale), 0.8, 1.25);
    synth_->set_rpm(stream_->get_rpm() * stream_->get_gearing() * doppler);
    synth_->set_throttle(stream_->get_throttle());
    synth_->set_roughness(stream_->get_roughness());
    synth_->set_whine(stream_->get_whine_hz() * doppler, stream_->get_whine_level());
    int32_t done = 0;
    while (done < frames) {
        const int32_t chunk = std::min<int32_t>(frames - done, static_cast<int32_t>(scratch_.size()));
        synth_->render(scratch_.data(), chunk);
        for (int32_t i = 0; i < chunk; ++i) {
            buffer[done + i].left = scratch_[static_cast<std::size_t>(i)];
            buffer[done + i].right = scratch_[static_cast<std::size_t>(i)];
        }
        done += chunk;
    }
    return frames;
}

}  // namespace dh
