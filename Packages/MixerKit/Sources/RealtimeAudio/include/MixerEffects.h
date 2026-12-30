/*
 * Per-application effects: EQ, reverb, delay and distortion, plus spectrum analysis.
 * One MXChain belongs to exactly one tap session, so apps never share DSP state.
 */
#pragma once

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define MX_EQ_BANDS 10
#define MX_FX_COUNT 4

enum { MX_FX_EQ = 0, MX_FX_REVERB = 1, MX_FX_DELAY = 2, MX_FX_DISTORTION = 3 };
enum { MX_DIST_SOFT = 0, MX_DIST_HARD = 1, MX_DIST_FOLD = 2, MX_DIST_CRUSH = 3 };

typedef struct {
    float frequency;   /* Hz */
    float gain_db;     /* -12 ... 12 */
    float q;           /* 0.3 ... 8 */
} MXEQBand;

typedef struct {
    uint32_t bypass;
    uint32_t order[MX_FX_COUNT];     /* a permutation of MX_FX_* */
    uint32_t enabled[MX_FX_COUNT];   /* indexed by MX_FX_* */

    MXEQBand bands[MX_EQ_BANDS];
    float eq_preamp_db;              /* -12 ... 12 */
    float eq_mix;                    /* 0 ... 1 */

    float reverb_room;               /* 0 ... 1 */
    float reverb_decay_s;            /* 0.2 ... 10 */
    float reverb_damping;            /* 0 ... 1 */
    float reverb_predelay_ms;        /* 0 ... 200 */
    float reverb_mix;

    float delay_ms;                  /* 1 ... 2000 */
    float delay_feedback;            /* 0 ... 0.95 */
    float delay_mix;

    uint32_t dist_mode;
    float dist_drive;                /* 0 ... 1 */
    float dist_tone;                 /* 0 (dark) ... 1 (bright) */
    float dist_level;                /* 0 ... 1 */
    float dist_mix;
} MXEffectParams;

typedef struct MXChain MXChain;

/* Everything disabled, EQ flat, sensible starting values. */
void mx_params_default(MXEffectParams *params);

/* Allocates every buffer up front. Returns NULL if memory is exhausted. */
MXChain *mx_chain_create(double sample_rate);
void mx_chain_destroy(MXChain *chain);

/* Control thread only (one caller at a time). Never blocks the audio thread. */
void mx_chain_set_params(MXChain *chain, const MXEffectParams *params);

/* Audio thread only. In place, no allocation, no locks. Bit-exact when nothing is enabled. */
void mx_chain_process(MXChain *chain, float *left, float *right, uint32_t frames);

/* Magnitude of the EQ stage (preamp, bands and mix) at `frequency`, for drawing the curve. */
float mx_eq_response_db(const MXEffectParams *params, double sample_rate, float frequency);

/*
 * Log-spaced spectrum, 40 Hz to 16 kHz, each band scaled to 0...1.
 * `count` must be a power of two no larger than 2048. Not for the audio thread.
 */
void mx_spectrum(const float *samples, uint32_t count, double sample_rate,
                 float *bands, uint32_t band_count);

#ifdef __cplusplus
}
#endif
