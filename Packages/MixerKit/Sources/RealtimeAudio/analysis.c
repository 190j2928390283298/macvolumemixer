/* Spectrum for the visualisers. Runs on the engine's queue, never on the audio thread. */
#include "MixerEffects.h"

#include <math.h>
#include <string.h>

#define MAX_FFT 2048

static void fft(float *re, float *im, uint32_t n)
{
    for (uint32_t i = 1, j = 0; i < n; i++) {
        uint32_t bit = n >> 1;
        for (; j & bit; bit >>= 1) j ^= bit;
        j |= bit;
        if (i < j) {
            float t = re[i]; re[i] = re[j]; re[j] = t;
            t = im[i]; im[i] = im[j]; im[j] = t;
        }
    }
    for (uint32_t length = 2; length <= n; length <<= 1) {
        float angle = -6.28318530718f / (float)length;
        float step_re = cosf(angle), step_im = sinf(angle);
        for (uint32_t start = 0; start < n; start += length) {
            float wr = 1.0f, wi = 0.0f;
            for (uint32_t k = 0; k < length / 2; k++) {
                uint32_t a = start + k, b = a + length / 2;
                float tr = re[b] * wr - im[b] * wi;
                float ti = re[b] * wi + im[b] * wr;
                re[b] = re[a] - tr; im[b] = im[a] - ti;
                re[a] += tr; im[a] += ti;
                float next = wr * step_re - wi * step_im;
                wi = wr * step_im + wi * step_re;
                wr = next;
            }
        }
    }
}

void mx_spectrum(const float *samples, uint32_t count, double sample_rate,
                 float *bands, uint32_t band_count)
{
    if (bands == NULL || band_count == 0) return;
    memset(bands, 0, band_count * sizeof *bands);
    if (samples == NULL || count < 64 || count > MAX_FFT || (count & (count - 1)) || !(sample_rate > 0)) return;

    float re[MAX_FFT], im[MAX_FFT];
    for (uint32_t i = 0; i < count; i++) {
        float window = 0.5f - 0.5f * cosf(6.28318530718f * (float)i / (float)(count - 1));
        re[i] = samples[i] * window;
        im[i] = 0.0f;
    }
    fft(re, im, count);

    float low = 40.0f, high = 16000.0f;
    float bin_width = (float)sample_rate / (float)count;
    uint32_t half = count / 2;
    for (uint32_t b = 0; b < band_count; b++) {
        float f0 = low * powf(high / low, (float)b / (float)band_count);
        float f1 = low * powf(high / low, (float)(b + 1) / (float)band_count);
        uint32_t first = (uint32_t)(f0 / bin_width + 0.5f);
        uint32_t last = (uint32_t)(f1 / bin_width + 0.5f);
        if (first < 1) first = 1;
        if (last <= first) last = first + 1;
        float peak = 0.0f;
        for (uint32_t k = first; k < last && k < half; k++) {
            float magnitude = sqrtf(re[k] * re[k] + im[k] * im[k]) * 4.0f / (float)count;
            if (magnitude > peak) peak = magnitude;
        }
        float db = 20.0f * log10f(peak + 1.0e-9f);
        float level = (db + 60.0f) / 60.0f;      /* -60 dBFS ... 0 dBFS */
        bands[b] = level < 0.0f ? 0.0f : level > 1.0f ? 1.0f : level;
    }
}
