/*
 * Real-time audio callback. Runs on Core Audio's IO thread:
 * no allocation, no locks, no Objective-C, no Swift.
 */
#include "render.h"

#include <math.h>
#include <string.h>

static uint32_t bits_from_float(float f) { uint32_t b; memcpy(&b, &f, sizeof b); return b; }
static float float_from_bits(uint32_t b) { float f; memcpy(&f, &b, sizeof f); return f; }

void mx_render_init(MXRender *r, double sample_rate, uint32_t tap_buffers,
                    uint32_t left_channel, uint32_t right_channel, bool audible)
{
    if (sample_rate < 8000.0) sample_rate = 48000.0;
    atomic_store(&r->target_gain_bits, bits_from_float(1.0f));
    atomic_store(&r->peak_bits, bits_from_float(0.0f));
    atomic_store(&r->heard_signal, false);
    atomic_store(&r->chain, (MXChain *)NULL);
    for (uint32_t i = 0; i < MX_SCOPE_SIZE; i++) atomic_store(&r->scope[i], 0u);
    atomic_store(&r->scope_position, 0u);
    r->gain = 1.0f;
    /* One-pole smoothing with a time constant of about 10 ms. */
    r->ramp = (float)(1.0 - exp(-1.0 / (0.010 * sample_rate)));
    r->tap_buffers = tap_buffers == 0 ? 1 : tap_buffers;
    r->left_channel = left_channel;
    r->right_channel = right_channel;
    r->audible = audible;
}

void mx_render_set_gain(MXRender *r, float gain, bool immediately)
{
    if (!(gain >= 0.0f)) gain = 0.0f;   /* also catches NaN */
    if (gain > 1.0f) gain = 1.0f;
    atomic_store(&r->target_gain_bits, bits_from_float(gain));
    if (immediately) r->gain = gain;    /* only safe while the device is stopped */
}

float mx_render_take_peak(MXRender *r)
{
    return float_from_bits(atomic_exchange(&r->peak_bits, bits_from_float(0.0f)));
}

bool mx_render_take_signal(MXRender *r)
{
    return atomic_exchange(&r->heard_signal, false);
}

void mx_render_copy_scope(MXRender *r, float *out, uint32_t count)
{
    if (count > MX_SCOPE_SIZE) count = MX_SCOPE_SIZE;
    uint32_t end = atomic_load_explicit(&r->scope_position, memory_order_acquire);
    for (uint32_t i = 0; i < count; i++) {
        uint32_t index = (end - count + i) % MX_SCOPE_SIZE;
        out[i] = float_from_bits(atomic_load_explicit(&r->scope[index], memory_order_relaxed));
    }
}

/* Finds output channel `index`, counting across all buffers. */
static float *output_channel(AudioBufferList *list, uint32_t index, uint32_t *stride, uint32_t *frames)
{
    for (uint32_t i = 0; i < list->mNumberBuffers; i++) {
        AudioBuffer *b = &list->mBuffers[i];
        if (index < b->mNumberChannels) {
            if (b->mData == NULL) return NULL;
            *stride = b->mNumberChannels;
            *frames = b->mDataByteSize / (uint32_t)(sizeof(float) * b->mNumberChannels);
            return (float *)b->mData + index;
        }
        index -= b->mNumberChannels;
    }
    return NULL;
}

OSStatus mx_ioproc(AudioObjectID device, const AudioTimeStamp *now,
                   const AudioBufferList *input, const AudioTimeStamp *input_time,
                   AudioBufferList *output, const AudioTimeStamp *output_time,
                   void *context)
{
    (void)device; (void)now; (void)input_time; (void)output_time;
    MXRender *r = (MXRender *)context;

    uint32_t output_channels = 0;
    if (output != NULL) {
        for (uint32_t i = 0; i < output->mNumberBuffers; i++) {
            AudioBuffer *b = &output->mBuffers[i];
            output_channels += b->mNumberChannels;
            if (b->mData != NULL) memset(b->mData, 0, b->mDataByteSize);
        }
    }

    if (input == NULL || input->mNumberBuffers < r->tap_buffers) return 0;

    /* The aggregate lists the output device's own inputs first; tap streams come last. */
    const AudioBuffer *first = &input->mBuffers[input->mNumberBuffers - r->tap_buffers];
    if (first->mData == NULL || first->mNumberChannels == 0) return 0;

    uint32_t frames = first->mDataByteSize / (uint32_t)(sizeof(float) * first->mNumberChannels);
    const float *left_in = (const float *)first->mData;
    const float *right_in = first->mNumberChannels > 1 ? left_in + 1 : left_in;
    uint32_t in_stride = first->mNumberChannels;

    if (r->tap_buffers > 1) {
        const AudioBuffer *second = first + 1;
        if (second->mData != NULL) {
            right_in = (const float *)second->mData;
            uint32_t other = second->mDataByteSize / (uint32_t)sizeof(float);
            if (other < frames) frames = other;
        }
    }

    float *left_out = NULL, *right_out = NULL;
    uint32_t left_stride = 0, right_stride = 0;
    bool mono = output_channels == 1;

    if (r->audible && output_channels > 0) {
        uint32_t l = r->left_channel < output_channels ? r->left_channel : 0;
        uint32_t rr = r->right_channel < output_channels ? r->right_channel : (mono ? 0 : 1);
        uint32_t available = 0;
        left_out = output_channel(output, l, &left_stride, &available);
        if (left_out != NULL && available < frames) frames = available;
        if (!mono) {
            right_out = output_channel(output, rr, &right_stride, &available);
            if (right_out != NULL && available < frames) frames = available;
        }
    }

    float target = float_from_bits(atomic_load_explicit(&r->target_gain_bits, memory_order_relaxed));
    float gain = r->gain;
    float peak = 0.0f;
    bool signal = false;
    MXChain *chain = r->audible ? atomic_load_explicit(&r->chain, memory_order_acquire) : NULL;
    uint32_t position = atomic_load_explicit(&r->scope_position, memory_order_relaxed);

    /* Work in small blocks so the scratch space lives on the stack. */
    float block_left[256], block_right[256];
    for (uint32_t start = 0; start < frames; start += 256) {
        uint32_t n = frames - start < 256 ? frames - start : 256;
        for (uint32_t i = 0; i < n; i++) {
            float a = left_in[(start + i) * in_stride];
            float b = right_in[(start + i) * in_stride];
            if (a != 0.0f || b != 0.0f) signal = true;
            block_left[i] = a;
            block_right[i] = b;
        }

        /* Effects first, then volume, so muting also silences reverb and echo tails. */
        if (chain != NULL) mx_chain_process(chain, block_left, block_right, n);

        for (uint32_t i = 0; i < n; i++) {
            uint32_t f = start + i;
            gain += (target - gain) * r->ramp;
            if (fabsf(target - gain) < 1.0e-4f) gain = target;
            float a = block_left[i] * gain;
            float b = block_right[i] * gain;

            float magnitude = fmaxf(fabsf(a), fabsf(b));
            if (magnitude > peak) peak = magnitude;
            atomic_store_explicit(&r->scope[position % MX_SCOPE_SIZE],
                                  bits_from_float(0.5f * (a + b)), memory_order_relaxed);
            position++;

            if (mono) {
                if (left_out != NULL) left_out[f * left_stride] = 0.5f * (a + b);
            } else {
                if (left_out != NULL) left_out[f * left_stride] = a;
                if (right_out != NULL) right_out[f * right_stride] = b;
            }
        }
    }
    atomic_store_explicit(&r->scope_position, position, memory_order_release);

    r->gain = gain;
    if (signal) atomic_store_explicit(&r->heard_signal, true, memory_order_relaxed);
    if (peak > float_from_bits(atomic_load_explicit(&r->peak_bits, memory_order_relaxed))) {
        atomic_store_explicit(&r->peak_bits, bits_from_float(peak), memory_order_relaxed);
    }
    return 0;
}
