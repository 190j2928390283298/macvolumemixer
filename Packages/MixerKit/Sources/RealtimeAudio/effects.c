/*
 * The effect chain. mx_chain_process runs on the audio thread: it must not allocate,
 * lock, log or call anything that might. Coefficients are computed on the control thread
 * and handed over through a lock-free triple buffer.
 */
#include "MixerEffects.h"

#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

#define PI_F 3.14159265358979f
#define COMBS 8
#define ALLPASSES 4
#define SUB_BLOCK 32
#define DIRTY 4u
#define MAX_DELAY_SECONDS 2.0
#define MAX_PREDELAY_SECONDS 0.2
#define MAX_ROOM_SCALE 1.5

static const uint32_t comb_base[COMBS] = { 1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617 };
static const uint32_t allpass_base[ALLPASSES] = { 556, 441, 341, 225 };
static const uint32_t stereo_spread = 23;

typedef struct { float b0, b1, b2, a1, a2; } Biquad;

typedef struct {
    uint32_t order[MX_FX_COUNT];
    float mix[MX_FX_COUNT];             /* 0 when disabled or bypassed */
    Biquad eq[MX_EQ_BANDS];
    float preamp;
    uint32_t comb_length[2][COMBS];
    float comb_feedback[2][COMBS];
    float damping;
    uint32_t predelay;
    float delay_samples;
    float delay_feedback;
    uint32_t dist_mode;
    float dist_gain;
    float dist_tone;                    /* one-pole coefficient */
    float dist_level;
    float crush_steps;
    uint32_t crush_hold;
} Compiled;

typedef struct { float *data; uint32_t size, position; float filter; } Line;

struct MXChain {
    double sample_rate;

    /* Triple buffer: `back` is the writer's, `front` the audio thread's. */
    Compiled slot[3];
    _Atomic uint32_t middle;
    uint32_t back, front;

    /* Everything below belongs to the audio thread. */
    uint32_t order[MX_FX_COUNT];
    float mix[MX_FX_COUNT];
    int dirty[MX_FX_COUNT];
    float ramp;
    float switch_gain;

    Biquad eq[MX_EQ_BANDS];
    float eq_state[2][MX_EQ_BANDS][2];
    float preamp;

    Line comb[2][COMBS];
    Line allpass[2][ALLPASSES];
    Line predelay;

    float *delay[2];
    uint32_t delay_size, delay_position, delay_filled;
    float delay_time, delay_feedback;

    float tone_state[2];
    float crush_held[2];
    uint32_t crush_count;
    float dist_gain, dist_level, dist_tone;

    float *memory;
};

static float clampf(float v, float lo, float hi)
{
    if (!(v >= lo)) return lo;          /* also catches NaN */
    return v > hi ? hi : v;
}

static float quiet(float v) { return fabsf(v) < 1.0e-18f ? 0.0f : v; }

void mx_params_default(MXEffectParams *p)
{
    static const float frequencies[MX_EQ_BANDS] =
        { 60, 170, 310, 600, 1000, 3000, 6000, 12000, 14000, 16000 };
    memset(p, 0, sizeof *p);
    for (uint32_t i = 0; i < MX_FX_COUNT; i++) p->order[i] = i;
    for (int i = 0; i < MX_EQ_BANDS; i++) {
        p->bands[i].frequency = frequencies[i];
        p->bands[i].q = 1.2f;
    }
    p->eq_mix = 1.0f;
    p->reverb_room = 0.5f;
    p->reverb_decay_s = 1.8f;
    p->reverb_damping = 0.4f;
    p->reverb_predelay_ms = 20.0f;
    p->reverb_mix = 0.25f;
    p->delay_ms = 320.0f;
    p->delay_feedback = 0.35f;
    p->delay_mix = 0.25f;
    p->dist_mode = MX_DIST_SOFT;
    p->dist_drive = 0.35f;
    p->dist_tone = 0.6f;
    p->dist_level = 0.7f;
    p->dist_mix = 1.0f;
}

static Biquad peaking(const MXEQBand *band, double sample_rate)
{
    Biquad q = { 1, 0, 0, 0, 0 };
    float gain = clampf(band->gain_db, -12.0f, 12.0f);
    if (fabsf(gain) < 0.01f) return q;
    float frequency = clampf(band->frequency, 20.0f, (float)(sample_rate * 0.45));
    float a = powf(10.0f, gain / 40.0f);
    float w = 2.0f * PI_F * frequency / (float)sample_rate;
    float alpha = sinf(w) / (2.0f * clampf(band->q, 0.3f, 8.0f));
    float a0 = 1.0f + alpha / a;
    q.b0 = (1.0f + alpha * a) / a0;
    q.b1 = -2.0f * cosf(w) / a0;
    q.b2 = (1.0f - alpha * a) / a0;
    q.a1 = q.b1;
    q.a2 = (1.0f - alpha / a) / a0;
    return q;
}

static void compile(const MXEffectParams *p, double sample_rate, Compiled *c)
{
    memset(c, 0, sizeof *c);

    /* Accept the order only if it is a real permutation. */
    uint32_t seen = 0;
    for (int i = 0; i < MX_FX_COUNT; i++) if (p->order[i] < MX_FX_COUNT) seen |= 1u << p->order[i];
    for (uint32_t i = 0; i < MX_FX_COUNT; i++)
        c->order[i] = seen == (1u << MX_FX_COUNT) - 1u ? p->order[i] : i;

    const float mixes[MX_FX_COUNT] = { p->eq_mix, p->reverb_mix, p->delay_mix, p->dist_mix };
    for (int i = 0; i < MX_FX_COUNT; i++)
        c->mix[i] = (p->bypass || !p->enabled[i]) ? 0.0f : clampf(mixes[i], 0.0f, 1.0f);

    for (int i = 0; i < MX_EQ_BANDS; i++) c->eq[i] = peaking(&p->bands[i], sample_rate);
    c->preamp = powf(10.0f, clampf(p->eq_preamp_db, -12.0f, 12.0f) / 20.0f);

    double scale = sample_rate / 44100.0;
    double room = 0.6 + 0.9 * (double)clampf(p->reverb_room, 0.0f, 1.0f);
    float decay = clampf(p->reverb_decay_s, 0.2f, 10.0f);
    for (int ch = 0; ch < 2; ch++) {
        for (int i = 0; i < COMBS; i++) {
            uint32_t length = (uint32_t)((comb_base[i] + (ch ? stereo_spread : 0)) * scale * room);
            if (length < 1) length = 1;
            c->comb_length[ch][i] = length;
            float fb = powf(10.0f, -3.0f * (float)length / (decay * (float)sample_rate));
            c->comb_feedback[ch][i] = clampf(fb, 0.0f, 0.98f);
        }
    }
    c->damping = 0.7f * clampf(p->reverb_damping, 0.0f, 1.0f);
    c->predelay = (uint32_t)(clampf(p->reverb_predelay_ms, 0.0f, 200.0f) * 0.001f * (float)sample_rate);

    c->delay_samples = clampf(p->delay_ms, 1.0f, 2000.0f) * 0.001f * (float)sample_rate;
    c->delay_feedback = clampf(p->delay_feedback, 0.0f, 0.95f);

    float drive = clampf(p->dist_drive, 0.0f, 1.0f);
    c->dist_mode = p->dist_mode <= MX_DIST_CRUSH ? p->dist_mode : MX_DIST_SOFT;
    c->dist_gain = powf(10.0f, drive * 32.0f / 20.0f);
    float cutoff = 500.0f * powf(36.0f, clampf(p->dist_tone, 0.0f, 1.0f));
    cutoff = clampf(cutoff, 500.0f, (float)(sample_rate * 0.45));
    c->dist_tone = 1.0f - expf(-2.0f * PI_F * cutoff / (float)sample_rate);
    c->dist_level = clampf(p->dist_level, 0.0f, 1.0f);
    c->crush_steps = powf(2.0f, 12.0f - 10.0f * drive);
    c->crush_hold = 1u + (uint32_t)(drive * 14.0f * (float)(sample_rate / 48000.0));
}

static void reset_line(Line *line)
{
    memset(line->data, 0, line->size * sizeof(float));
    line->position = 0;
    line->filter = 0.0f;
}

static void reset_effect(MXChain *x, uint32_t effect)
{
    switch (effect) {
    case MX_FX_EQ:
        memset(x->eq_state, 0, sizeof x->eq_state);
        break;
    case MX_FX_REVERB:
        for (int ch = 0; ch < 2; ch++) {
            for (int i = 0; i < COMBS; i++) reset_line(&x->comb[ch][i]);
            for (int i = 0; i < ALLPASSES; i++) reset_line(&x->allpass[ch][i]);
        }
        reset_line(&x->predelay);
        break;
    case MX_FX_DELAY:
        /* Forgetting how much was written is O(1); clearing two seconds of audio is not. */
        x->delay_filled = 0;
        x->delay_position = 0;
        break;
    default:
        x->tone_state[0] = x->tone_state[1] = 0.0f;
        x->crush_held[0] = x->crush_held[1] = 0.0f;
        x->crush_count = 0;
        break;
    }
    x->dirty[effect] = 0;
}

MXChain *mx_chain_create(double sample_rate)
{
    if (!(sample_rate >= 8000.0 && sample_rate <= 768000.0)) sample_rate = 48000.0;
    MXChain *x = calloc(1, sizeof *x);
    if (x == NULL) return NULL;
    x->sample_rate = sample_rate;

    double scale = sample_rate / 44100.0;
    uint32_t comb_size[2][COMBS], allpass_size[2][ALLPASSES];
    size_t total = 0;
    for (int ch = 0; ch < 2; ch++) {
        uint32_t spread = ch ? stereo_spread : 0;
        for (int i = 0; i < COMBS; i++) {
            comb_size[ch][i] = (uint32_t)((comb_base[i] + spread) * scale * MAX_ROOM_SCALE) + 2;
            total += comb_size[ch][i];
        }
        for (int i = 0; i < ALLPASSES; i++) {
            allpass_size[ch][i] = (uint32_t)((allpass_base[i] + spread) * scale) + 1;
            total += allpass_size[ch][i];
        }
    }
    uint32_t predelay_size = (uint32_t)(MAX_PREDELAY_SECONDS * sample_rate) + 2;
    x->delay_size = (uint32_t)(MAX_DELAY_SECONDS * sample_rate) + 4;
    total += predelay_size + 2u * (size_t)x->delay_size;

    x->memory = calloc(total, sizeof(float));
    if (x->memory == NULL) { free(x); return NULL; }

    float *next = x->memory;
    for (int ch = 0; ch < 2; ch++) {
        for (int i = 0; i < COMBS; i++) {
            x->comb[ch][i].data = next; x->comb[ch][i].size = comb_size[ch][i]; next += comb_size[ch][i];
        }
        for (int i = 0; i < ALLPASSES; i++) {
            x->allpass[ch][i].data = next; x->allpass[ch][i].size = allpass_size[ch][i]; next += allpass_size[ch][i];
        }
    }
    x->predelay.data = next; x->predelay.size = predelay_size; next += predelay_size;
    x->delay[0] = next; next += x->delay_size;
    x->delay[1] = next;

    MXEffectParams defaults;
    mx_params_default(&defaults);
    compile(&defaults, sample_rate, &x->slot[0]);
    x->slot[1] = x->slot[0];
    x->slot[2] = x->slot[0];
    x->front = 0;
    x->back = 1;
    atomic_store(&x->middle, 2u);

    for (uint32_t i = 0; i < MX_FX_COUNT; i++) x->order[i] = i;
    memcpy(x->eq, x->slot[0].eq, sizeof x->eq);
    x->preamp = x->slot[0].preamp;
    x->delay_time = x->slot[0].delay_samples;
    x->delay_feedback = x->slot[0].delay_feedback;
    x->dist_gain = x->slot[0].dist_gain;
    x->dist_level = x->slot[0].dist_level;
    x->dist_tone = x->slot[0].dist_tone;
    x->switch_gain = 1.0f;
    x->ramp = (float)(1.0 - exp(-1.0 / (0.010 * sample_rate)));
    return x;
}

void mx_chain_destroy(MXChain *x)
{
    if (x == NULL) return;
    free(x->memory);
    free(x);
}

void mx_chain_set_params(MXChain *x, const MXEffectParams *p)
{
    if (x == NULL || p == NULL) return;
    compile(p, x->sample_rate, &x->slot[x->back]);
    x->back = atomic_exchange_explicit(&x->middle, x->back | DIRTY, memory_order_acq_rel) & 3u;
}

static void process_eq(MXChain *x, const Compiled *c, float *io[2], uint32_t n, const float *mix)
{
    /* Glide the coefficients. The stable region for (a1, a2) is convex, so every step is stable. */
    for (int b = 0; b < MX_EQ_BANDS; b++) {
        Biquad *q = &x->eq[b];
        const Biquad *t = &c->eq[b];
        q->b0 += (t->b0 - q->b0) * 0.25f;
        q->b1 += (t->b1 - q->b1) * 0.25f;
        q->b2 += (t->b2 - q->b2) * 0.25f;
        q->a1 += (t->a1 - q->a1) * 0.25f;
        q->a2 += (t->a2 - q->a2) * 0.25f;
    }
    x->preamp += (c->preamp - x->preamp) * 0.25f;

    for (int ch = 0; ch < 2; ch++) {
        float wet[SUB_BLOCK];
        for (uint32_t i = 0; i < n; i++) wet[i] = io[ch][i] * x->preamp;
        for (int b = 0; b < MX_EQ_BANDS; b++) {
            const Biquad q = x->eq[b];
            float s1 = x->eq_state[ch][b][0], s2 = x->eq_state[ch][b][1];
            for (uint32_t i = 0; i < n; i++) {
                float in = wet[i];
                float out = q.b0 * in + s1;
                s1 = q.b1 * in - q.a1 * out + s2;
                s2 = q.b2 * in - q.a2 * out;
                wet[i] = out;
            }
            x->eq_state[ch][b][0] = quiet(s1);
            x->eq_state[ch][b][1] = quiet(s2);
        }
        for (uint32_t i = 0; i < n; i++) io[ch][i] += (wet[i] - io[ch][i]) * mix[i];
    }
}

static float run_comb(Line *line, uint32_t length, float input, float feedback, float damping)
{
    if (line->position >= length) line->position = 0;
    float out = line->data[line->position];
    line->filter = quiet(out * (1.0f - damping) + line->filter * damping);
    line->data[line->position] = input + line->filter * feedback;
    line->position++;
    return out;
}

static float run_allpass(Line *line, float input)
{
    float held = line->data[line->position];
    float out = held - input;
    line->data[line->position] = quiet(input + held * 0.5f);
    if (++line->position >= line->size) line->position = 0;
    return out;
}

static void process_reverb(MXChain *x, const Compiled *c, float *io[2], uint32_t n, const float *mix)
{
    Line *pre = &x->predelay;
    for (uint32_t i = 0; i < n; i++) {
        float input = (io[0][i] + io[1][i]) * 0.015f;
        pre->data[pre->position] = input;
        uint32_t read = (pre->position + pre->size - (c->predelay % pre->size)) % pre->size;
        input = pre->data[read];
        if (++pre->position >= pre->size) pre->position = 0;

        for (int ch = 0; ch < 2; ch++) {
            float sum = 0.0f;
            for (int k = 0; k < COMBS; k++)
                sum += run_comb(&x->comb[ch][k], c->comb_length[ch][k], input,
                                c->comb_feedback[ch][k], c->damping);
            for (int k = 0; k < ALLPASSES; k++) sum = run_allpass(&x->allpass[ch][k], sum);
            io[ch][i] += (sum * 1.1f - io[ch][i]) * mix[i];
        }
    }
}

static void process_delay(MXChain *x, const Compiled *c, float *io[2], uint32_t n, const float *mix)
{
    float glide = x->ramp * 0.2f;     /* about 50 ms: a tape-style slide when the time changes */
    for (uint32_t i = 0; i < n; i++) {
        x->delay_time += (c->delay_samples - x->delay_time) * glide;
        x->delay_feedback += (c->delay_feedback - x->delay_feedback) * x->ramp;

        float time = clampf(x->delay_time, 1.0f, (float)(x->delay_size - 3));
        uint32_t whole = (uint32_t)time;
        float fraction = time - (float)whole;
        uint32_t first = (x->delay_position + x->delay_size - whole) % x->delay_size;
        uint32_t second = (first + x->delay_size - 1) % x->delay_size;

        for (int ch = 0; ch < 2; ch++) {
            float a = whole <= x->delay_filled ? x->delay[ch][first] : 0.0f;
            float b = whole + 1 <= x->delay_filled ? x->delay[ch][second] : 0.0f;
            float wet = a + (b - a) * fraction;
            x->delay[ch][x->delay_position] = quiet(io[ch][i] + wet * x->delay_feedback);
            io[ch][i] += (wet - io[ch][i]) * mix[i];
        }
        if (++x->delay_position >= x->delay_size) x->delay_position = 0;
        if (x->delay_filled < x->delay_size) x->delay_filled++;
    }
}

static float shape(uint32_t mode, float v)
{
    switch (mode) {
    case MX_DIST_HARD: return clampf(v, -0.7f, 0.7f);
    case MX_DIST_FOLD: return sinf(v * 0.5f * PI_F);
    default:           return tanhf(v);
    }
}

static void process_distortion(MXChain *x, const Compiled *c, float *io[2], uint32_t n, const float *mix)
{
    for (uint32_t i = 0; i < n; i++) {
        x->dist_gain += (c->dist_gain - x->dist_gain) * x->ramp;
        x->dist_level += (c->dist_level - x->dist_level) * x->ramp;
        x->dist_tone += (c->dist_tone - x->dist_tone) * x->ramp;
        int take = x->crush_count == 0;
        if (++x->crush_count >= c->crush_hold) x->crush_count = 0;

        for (int ch = 0; ch < 2; ch++) {
            float wet;
            if (c->dist_mode == MX_DIST_CRUSH) {
                if (take) x->crush_held[ch] = roundf(io[ch][i] * c->crush_steps) / c->crush_steps;
                wet = x->crush_held[ch];
            } else {
                wet = shape(c->dist_mode, io[ch][i] * x->dist_gain);
            }
            x->tone_state[ch] = quiet(x->tone_state[ch] + (wet - x->tone_state[ch]) * x->dist_tone);
            wet = x->tone_state[ch] * x->dist_level;
            io[ch][i] += (wet - io[ch][i]) * mix[i];
        }
    }
}

/* Leaves everything below 0.95 alone and keeps the rest under full scale. */
static float limit(float v)
{
    if (!isfinite(v)) return 0.0f;
    float magnitude = fabsf(v);
    if (magnitude <= 0.95f) return v;
    return copysignf(0.95f + 0.05f * tanhf((magnitude - 0.95f) / 0.05f), v);
}

void mx_chain_process(MXChain *x, float *left, float *right, uint32_t frames)
{
    if (x == NULL || left == NULL || right == NULL) return;
    if (atomic_load_explicit(&x->middle, memory_order_relaxed) & DIRTY)
        x->front = atomic_exchange_explicit(&x->middle, x->front, memory_order_acq_rel) & 3u;
    const Compiled *c = &x->slot[x->front];

    for (uint32_t done = 0; done < frames; done += SUB_BLOCK) {
        uint32_t n = frames - done < SUB_BLOCK ? frames - done : SUB_BLOCK;
        float *io[2] = { left + done, right + done };

        int active = 0;
        for (int e = 0; e < MX_FX_COUNT; e++) {
            if (x->mix[e] != 0.0f || c->mix[e] != 0.0f) active = 1;
            else if (x->dirty[e]) reset_effect(x, (uint32_t)e);
        }

        int reorder = memcmp(x->order, c->order, sizeof x->order) != 0;
        if (!active) {
            memcpy(x->order, c->order, sizeof x->order);
            x->switch_gain = 1.0f;
            continue;                  /* untouched samples */
        }

        for (int slot = 0; slot < MX_FX_COUNT; slot++) {
            uint32_t e = x->order[slot];
            float target = c->mix[e];
            if (x->mix[e] == 0.0f && target == 0.0f) continue;

            float mix[SUB_BLOCK];
            float value = x->mix[e];
            for (uint32_t i = 0; i < n; i++) {
                value += (target - value) * x->ramp;
                if (fabsf(target - value) < 1.0e-3f) value = target;
                mix[i] = value;
            }
            x->mix[e] = value;
            x->dirty[e] = 1;

            switch (e) {
            case MX_FX_EQ:     process_eq(x, c, io, n, mix); break;
            case MX_FX_REVERB: process_reverb(x, c, io, n, mix); break;
            case MX_FX_DELAY:  process_delay(x, c, io, n, mix); break;
            default:           process_distortion(x, c, io, n, mix); break;
            }
        }

        /* Reordering dips the level for a few milliseconds instead of clicking. */
        float step = (float)(1.0 / (0.005 * x->sample_rate));
        for (uint32_t i = 0; i < n; i++) {
            if (reorder) x->switch_gain = x->switch_gain > step ? x->switch_gain - step : 0.0f;
            else if (x->switch_gain < 1.0f) x->switch_gain = x->switch_gain + step < 1.0f ? x->switch_gain + step : 1.0f;
            io[0][i] = limit(io[0][i]) * x->switch_gain;
            io[1][i] = limit(io[1][i]) * x->switch_gain;
        }
        if (reorder && x->switch_gain == 0.0f) memcpy(x->order, c->order, sizeof x->order);
    }
}

float mx_eq_response_db(const MXEffectParams *p, double sample_rate, float frequency)
{
    if (p == NULL || !(sample_rate > 0)) return 0.0f;
    float w = 2.0f * PI_F * frequency / (float)sample_rate;
    float c1 = cosf(w), s1 = -sinf(w), c2 = cosf(2 * w), s2 = -sinf(2 * w);
    float preamp = powf(10.0f, clampf(p->eq_preamp_db, -12.0f, 12.0f) / 20.0f);
    float re = preamp, im = 0.0f;
    for (int i = 0; i < MX_EQ_BANDS; i++) {
        Biquad q = peaking(&p->bands[i], sample_rate);
        float nr = q.b0 + q.b1 * c1 + q.b2 * c2, ni = q.b1 * s1 + q.b2 * s2;
        float dr = 1.0f + q.a1 * c1 + q.a2 * c2, di = q.a1 * s1 + q.a2 * s2;
        float d = dr * dr + di * di;
        float hr = (nr * dr + ni * di) / d, hi = (ni * dr - nr * di) / d;
        float r = re * hr - im * hi;
        im = re * hi + im * hr;
        re = r;
    }
    float mix = clampf(p->eq_mix, 0.0f, 1.0f);
    re = 1.0f - mix + mix * re;
    im = mix * im;
    return 10.0f * log10f(re * re + im * im + 1.0e-12f);
}
