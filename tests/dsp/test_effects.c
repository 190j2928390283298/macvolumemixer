#include <math.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "MixerEffects.h"

#define RATE 48000
#define N (RATE * 4)

static int failures = 0;
#define CHECK(cond) do { if (!(cond)) { printf("FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

static float L[N], R[N], A[N], B[N];

static void sine(float *x, float frequency, float amplitude, int n)
{
    for (int i = 0; i < n; i++) x[i] = amplitude * sinf(6.2831853f * frequency * (float)i / RATE);
}

static float rms(const float *x, int from, int to)
{
    double sum = 0;
    for (int i = from; i < to; i++) sum += (double)x[i] * x[i];
    return (float)sqrt(sum / (to - from));
}

static void run(MXChain *c, float *l, float *r, int n, int block)
{
    for (int i = 0; i < n; i += block)
        mx_chain_process(c, l + i, r + i, (uint32_t)(n - i < block ? n - i : block));
}

static int finite_and_bounded(const float *x, int n, float bound)
{
    for (int i = 0; i < n; i++) if (!isfinite(x[i]) || fabsf(x[i]) > bound) return 0;
    return 1;
}

static MXChain *chain_with(MXEffectParams *p)
{
    MXChain *c = mx_chain_create(RATE);
    mx_chain_set_params(c, p);
    return c;
}

static void test_passthrough(void)
{
    MXEffectParams p; mx_params_default(&p);
    MXChain *c = chain_with(&p);
    sine(L, 440, 1.0f, N); sine(R, 613, 1.0f, N);
    memcpy(A, L, sizeof L); memcpy(B, R, sizeof R);
    run(c, L, R, N, 512);
    CHECK(memcmp(L, A, sizeof L) == 0 && memcmp(R, B, sizeof R) == 0);

    /* Enabled but bypassed is also untouched. */
    for (int i = 0; i < MX_FX_COUNT; i++) p.enabled[i] = 1;
    p.bypass = 1;
    mx_chain_set_params(c, &p);
    run(c, L, R, N, 512);
    CHECK(memcmp(L, A, sizeof L) == 0);
    mx_chain_destroy(c);
}

static void test_isolation(void)
{
    MXEffectParams dry, wet; mx_params_default(&dry); mx_params_default(&wet);
    wet.enabled[MX_FX_REVERB] = 1; wet.enabled[MX_FX_DISTORTION] = 1; wet.reverb_mix = 0.8f;
    MXChain *one = chain_with(&wet), *two = chain_with(&dry);
    sine(L, 440, 0.5f, N); sine(R, 440, 0.5f, N); sine(A, 440, 0.5f, N); sine(B, 440, 0.5f, N);
    static float reference[N]; sine(reference, 440, 0.5f, N);
    for (int i = 0; i < N; i += 512) {          /* interleaved, as two IO threads would */
        mx_chain_process(one, L + i, R + i, 512);
        mx_chain_process(two, A + i, B + i, 512);
    }
    CHECK(memcmp(A, reference, sizeof A) == 0);
    CHECK(memcmp(L, reference, sizeof L) != 0);
    mx_chain_destroy(one); mx_chain_destroy(two);
}

static void test_eq(void)
{
    MXEffectParams p; mx_params_default(&p);
    p.enabled[MX_FX_EQ] = 1;
    p.bands[4].gain_db = 9;                     /* 1 kHz */
    p.bands[4].q = 1.0f;
    CHECK(fabsf(mx_eq_response_db(&p, RATE, 1000) - 9) < 0.05f);
    CHECK(fabsf(mx_eq_response_db(&p, RATE, 60)) < 0.5f);
    float frequencies[] = { 100, 1000, 2500, 8000 };
    for (int k = 0; k < 4; k++) {
        MXChain *c = chain_with(&p);
        sine(L, frequencies[k], 0.1f, RATE); sine(R, frequencies[k], 0.1f, RATE);
        run(c, L, R, RATE, 480);
        float measured = 20 * log10f(rms(L, RATE / 2, RATE) / (0.1f / sqrtf(2)));
        CHECK(fabsf(measured - mx_eq_response_db(&p, RATE, frequencies[k])) < 0.2f);
        mx_chain_destroy(c);
    }
    /* Extreme settings stay stable and below full scale. */
    for (int i = 0; i < MX_EQ_BANDS; i++) { p.bands[i].gain_db = 12; p.bands[i].q = 8; }
    p.eq_preamp_db = 12;
    MXChain *c = chain_with(&p);
    sine(L, 1000, 1.0f, N); sine(R, 60, 1.0f, N);
    run(c, L, R, N, 512);
    CHECK(finite_and_bounded(L, N, 1.0001f) && finite_and_bounded(R, N, 1.0001f));
    mx_chain_destroy(c);
}

static void test_delay(void)
{
    MXEffectParams p; mx_params_default(&p);
    p.enabled[MX_FX_DELAY] = 1;
    p.delay_ms = 100; p.delay_feedback = 0.5f; p.delay_mix = 0.5f;
    MXChain *c = chain_with(&p);
    memset(L, 0, sizeof L); memset(R, 0, sizeof R);
    run(c, L, R, RATE, 512);                    /* let time and mix settle */
    memset(L, 0, sizeof L); memset(R, 0, sizeof R);
    L[0] = 0.8f;
    run(c, L, R, RATE, 512);
    int echo = 4800;
    float first = 0, second = 0;
    for (int i = echo - 2; i <= echo + 2; i++) first += L[i];
    for (int i = 2 * echo - 3; i <= 2 * echo + 3; i++) second += L[i];
    CHECK(fabsf(L[0] - 0.4f) < 0.01f);          /* dry half */
    CHECK(fabsf(first - 0.4f) < 0.01f);         /* first echo */
    CHECK(fabsf(second - 0.2f) < 0.01f);        /* fed back once */
    CHECK(rms(R, 0, RATE) == 0);                /* channels stay separate */
    mx_chain_destroy(c);
}

/* Disabling then re-enabling must not replay old audio. */
static void test_delay_forgets(void)
{
    MXEffectParams p; mx_params_default(&p);
    p.enabled[MX_FX_DELAY] = 1; p.delay_ms = 500; p.delay_mix = 1; p.delay_feedback = 0.9f;
    MXChain *c = chain_with(&p);
    sine(L, 300, 0.8f, RATE); sine(R, 300, 0.8f, RATE);
    run(c, L, R, RATE, 512);
    p.enabled[MX_FX_DELAY] = 0; mx_chain_set_params(c, &p);
    memset(L, 0, sizeof L); memset(R, 0, sizeof R);
    run(c, L, R, RATE, 512);
    p.enabled[MX_FX_DELAY] = 1; mx_chain_set_params(c, &p);
    memset(L, 0, sizeof L); memset(R, 0, sizeof R);
    run(c, L, R, N, 512);
    CHECK(rms(L, 0, N) == 0);
    mx_chain_destroy(c);
}

static float measure_rt60(float decay)
{
    MXEffectParams p; mx_params_default(&p);
    p.enabled[MX_FX_REVERB] = 1; p.reverb_mix = 1; p.reverb_decay_s = decay;
    p.reverb_damping = 0; p.reverb_predelay_ms = 0;
    MXChain *c = chain_with(&p);
    memset(L, 0, sizeof L); memset(R, 0, sizeof R);
    run(c, L, R, RATE, 512);
    memset(L, 0, sizeof L); memset(R, 0, sizeof R);
    unsigned seed = 1;
    for (int i = 0; i < RATE / 2; i++) { seed = seed * 1103515245u + 12345u; L[i] = R[i] = ((seed >> 16) & 1023) / 2048.0f - 0.25f; }
    run(c, L, R, N, 512);
    int burst_end = RATE / 2;
    float start = 20 * log10f(rms(L, burst_end + 2400, burst_end + 7200));
    float later = 20 * log10f(rms(L, burst_end + 26400, burst_end + 31200));
    CHECK(finite_and_bounded(L, N, 1.0001f));
    float wet = rms(L, RATE / 4, burst_end) / 0.1443f;   /* noise input is -17 dBFS RMS */
    printf("reverb wet/dry level at %.1f s: %.2f\n", decay, wet);
    CHECK(wet < 1.6f && wet > 0.3f);  /* not wildly louder than the source */
    mx_chain_destroy(c);
    return 60.0f * 0.5f / (start - later);
}

static void test_reverb(void)
{
    float shorter = measure_rt60(1.0f), longer = measure_rt60(3.0f);
    printf("reverb RT60: asked 1.0 s got %.2f, asked 3.0 s got %.2f\n", shorter, longer);
    CHECK(shorter > 0.65f && shorter < 1.4f);
    CHECK(longer > 2.0f && longer < 4.0f);
}

static void test_distortion(void)
{
    for (uint32_t mode = 0; mode <= MX_DIST_CRUSH; mode++) {
        MXEffectParams p; mx_params_default(&p);
        p.enabled[MX_FX_DISTORTION] = 1; p.dist_mode = mode; p.dist_drive = 1; p.dist_level = 1;
        MXChain *c = chain_with(&p);
        sine(L, 440, 0.5f, RATE); sine(R, 440, 0.5f, RATE); sine(A, 440, 0.5f, RATE);
        run(c, L, R, RATE, 512);
        CHECK(finite_and_bounded(L, RATE, 1.0001f));
        float difference = 0;
        for (int i = RATE / 2; i < RATE; i++) difference += fabsf(L[i] - A[i]);
        CHECK(difference / (RATE / 2) > 0.02f);
        mx_chain_destroy(c);
    }
}

static void test_order(void)
{
    MXEffectParams p; mx_params_default(&p);
    p.enabled[MX_FX_DISTORTION] = 1; p.enabled[MX_FX_DELAY] = 1;
    MXChain *one = chain_with(&p);
    p.order[0] = MX_FX_DISTORTION; p.order[1] = MX_FX_DELAY; p.order[2] = MX_FX_EQ; p.order[3] = MX_FX_REVERB;
    MXChain *two = chain_with(&p);
    sine(L, 220, 0.6f, RATE); sine(R, 220, 0.6f, RATE); sine(A, 220, 0.6f, RATE); sine(B, 220, 0.6f, RATE);
    run(one, L, R, RATE, 512); run(two, A, B, RATE, 512);
    float difference = 0;
    for (int i = RATE / 2; i < RATE; i++) difference += fabsf(L[i] - A[i]);
    CHECK(difference > 1.0f);
    mx_chain_destroy(one); mx_chain_destroy(two);
}

/* Odd block sizes, random and hostile parameters, at several sample rates. */
static void test_fuzz(void)
{
    double rates[] = { 8000, 44100, 96000, 192000, -1 };
    srand(7);
    for (int r = 0; r < 5; r++) {
        MXChain *c = mx_chain_create(rates[r]);
        for (int round = 0; round < 120; round++) {
            MXEffectParams p;
            float *f = (float *)p.bands;
            mx_params_default(&p);
            for (int i = 0; i < MX_EQ_BANDS * 3; i++) f[i] = (float)(rand() % 40000 - 2000);
            for (int i = 0; i < MX_FX_COUNT; i++) { p.enabled[i] = rand() % 2; p.order[i] = (uint32_t)(rand() % 5); }
            if (rand() % 2) for (uint32_t i = 0; i < MX_FX_COUNT; i++) p.order[i] = (i + (uint32_t)r) % MX_FX_COUNT;
            p.reverb_room = (rand() % 300 - 100) / 100.0f; p.reverb_decay_s = (float)(rand() % 40 - 5);
            p.reverb_predelay_ms = (float)(rand() % 900 - 100); p.reverb_mix = NAN;
            if (rand() % 2) p.reverb_mix = 1;
            p.delay_ms = (float)(rand() % 9000 - 100); p.delay_feedback = 7; p.delay_mix = 1;
            p.dist_mode = (uint32_t)(rand() % 9); p.dist_drive = (rand() % 300 - 100) / 100.0f;
            p.eq_preamp_db = INFINITY;
            mx_chain_set_params(c, &p);
            int n = rand() % 2000 + 1;
            for (int i = 0; i < n; i++) L[i] = R[i] = (rand() % 2001 - 1000) / 1000.0f;
            mx_chain_process(c, L, R, (uint32_t)n);
            CHECK(finite_and_bounded(L, n, 1.0001f) && finite_and_bounded(R, n, 1.0001f));
        }
        mx_chain_destroy(c);
    }
}

static _Atomic int stop;
static void *writer(void *context)
{
    MXChain *c = context;
    MXEffectParams p; mx_params_default(&p);
    unsigned k = 0;
    while (!atomic_load(&stop)) {
        k++;
        for (int i = 0; i < MX_FX_COUNT; i++) p.enabled[i] = (k >> i) & 1u;
        p.delay_ms = (float)(k % 900); p.reverb_room = (k % 100) / 100.0f;
        p.bands[k % MX_EQ_BANDS].gain_db = (float)(k % 25) - 12;
        mx_chain_set_params(c, &p);
    }
    return NULL;
}

/* Run under -fsanitize=thread to check the hand-off between threads. */
static void test_threads(void)
{
    MXChain *c = mx_chain_create(RATE);
    pthread_t thread;
    pthread_create(&thread, NULL, writer, c);
    for (int i = 0; i < 1500; i++) {
        sine(L, 500, 0.5f, 256); sine(R, 500, 0.5f, 256);
        mx_chain_process(c, L, R, 256);
        CHECK(finite_and_bounded(L, 256, 1.0001f));
    }
    atomic_store(&stop, 1);
    pthread_join(thread, NULL);
    mx_chain_destroy(c);
}

static void test_spectrum(void)
{
    float bands[16];
    sine(L, 1000, 0.8f, 1024);
    mx_spectrum(L, 1024, RATE, bands, 16);
    int loudest = 0;
    for (int i = 1; i < 16; i++) if (bands[i] > bands[loudest]) loudest = i;
    float low = 40 * powf(400, loudest / 16.0f), high = 40 * powf(400, (loudest + 1) / 16.0f);
    CHECK(low <= 1050 && high >= 950);
    CHECK(bands[loudest] > 0.8f);
    memset(L, 0, sizeof L);
    mx_spectrum(L, 1024, RATE, bands, 16);
    for (int i = 0; i < 16; i++) CHECK(bands[i] == 0);
    mx_spectrum(L, 1000, RATE, bands, 16);     /* not a power of two: ignored */
}

int main(void)
{
    test_passthrough();
    test_isolation();
    test_eq();
    test_delay();
    test_delay_forgets();
    test_reverb();
    test_distortion();
    test_order();
    test_fuzz();
    test_threads();
    test_spectrum();
    printf(failures ? "%d failure(s)\n" : "Effect tests passed\n", failures);
    return failures ? 1 : 0;
}
