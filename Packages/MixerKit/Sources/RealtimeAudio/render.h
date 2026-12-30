#pragma once

#include <stdatomic.h>
#include <stdbool.h>
#include <stdint.h>

#ifdef MX_STUB_COREAUDIO
#include "coreaudio_stub.h"   /* used only by tests/dsp, which also run off macOS */
#else
#include <CoreAudio/CoreAudio.h>
#endif

/* State shared with the real-time thread. Only atomics cross threads. */
typedef struct {
    _Atomic uint32_t target_gain_bits;
    _Atomic uint32_t peak_bits;
    _Atomic bool heard_signal;

    /* Owned by the audio thread once the device is running. */
    float gain;
    float ramp;

    /* Constant after mx_render_init. */
    uint32_t tap_buffers;   /* 1 = interleaved tap, 2 = one buffer per channel */
    uint32_t left_channel;  /* 0-based output channel indices */
    uint32_t right_channel;
    bool audible;
} MXRender;

void mx_render_init(MXRender *r, double sample_rate, uint32_t tap_buffers,
                    uint32_t left_channel, uint32_t right_channel, bool audible);
void mx_render_set_gain(MXRender *r, float gain, bool immediately);
float mx_render_take_peak(MXRender *r);
bool mx_render_take_signal(MXRender *r);

OSStatus mx_ioproc(AudioObjectID device, const AudioTimeStamp *now,
                   const AudioBufferList *input, const AudioTimeStamp *input_time,
                   AudioBufferList *output, const AudioTimeStamp *output_time,
                   void *context);
