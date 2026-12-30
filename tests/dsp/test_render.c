#include <math.h>
#include <stdio.h>
#include <string.h>

#include "render.h"

#define FRAMES 4800

static int failures = 0;
#define CHECK(cond) do { if (!(cond)) { printf("FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

static float tap[FRAMES * 2], left[FRAMES], right[FRAMES], mic[FRAMES], out[FRAMES * 4];

static int near(float a, float b) { return fabsf(a - b) < 0.002f; }

static void fill(void)
{
    for (int f = 0; f < FRAMES; f++) {
        tap[2 * f] = 0.8f; tap[2 * f + 1] = -0.4f;
        left[f] = 0.8f; right[f] = -0.4f; mic[f] = 0.9f;
    }
    for (int i = 0; i < FRAMES * 4; i++) out[i] = 123.0f;   /* garbage that must be cleared */
}

static void run(MXRender *r, AudioBufferList *in, AudioBufferList *o)
{
    mx_ioproc(1, NULL, in, NULL, o, NULL, r);
}

int main(void)
{
    MXRender r;
    AudioBufferList in = { 1, { { 2, sizeof tap, tap } } };
    AudioBufferList o = { 1, { { 2, sizeof(float) * FRAMES * 2, out } } };
    int last = (FRAMES - 1) * 2;

    /* Unity gain copies the tap. */
    fill(); mx_render_init(&r, 48000, 1, 0, 1, true); run(&r, &in, &o);
    CHECK(near(out[last], 0.8f)); CHECK(near(out[last + 1], -0.4f));
    CHECK(near(mx_render_take_peak(&r), 0.8f)); CHECK(mx_render_take_peak(&r) == 0.0f);
    CHECK(mx_render_take_signal(&r)); CHECK(!mx_render_take_signal(&r));

    /* Gain changes ramp: no jump on the first sample, settled by 100 ms. */
    fill(); mx_render_set_gain(&r, 0.25f, false); run(&r, &in, &o);
    CHECK(out[0] > 0.79f); CHECK(near(out[last], 0.2f)); CHECK(near(out[last + 1], -0.1f));

    /* Mute reaches exact silence but still detects signal. */
    fill(); mx_render_set_gain(&r, 0.0f, false); run(&r, &in, &o);
    fill(); run(&r, &in, &o);
    for (int i = 0; i < FRAMES * 2; i++) if (out[i] != 0.0f) { CHECK(!"muted output not silent"); break; }
    CHECK(mx_render_take_signal(&r));

    /* Probe mode never writes to the output. */
    fill(); mx_render_init(&r, 48000, 1, 0, 1, false); run(&r, &in, &o);
    CHECK(out[0] == 0.0f && out[last] == 0.0f); CHECK(mx_render_take_signal(&r));

    /* Silence is not a signal. */
    memset(tap, 0, sizeof tap); run(&r, &in, &o); CHECK(!mx_render_take_signal(&r));

    /* A headset microphone listed before the tap is ignored. */
    fill();
    AudioBufferList with_mic = { 2, { { 1, sizeof mic, mic }, { 2, sizeof tap, tap } } };
    mx_render_init(&r, 48000, 1, 0, 1, true); run(&r, &with_mic, &o);
    CHECK(near(out[0], 0.8f)); CHECK(near(out[1], -0.4f));

    /* Disabled microphone stream (NULL data) is harmless. */
    fill(); with_mic.mBuffers[0].mData = NULL; run(&r, &with_mic, &o); CHECK(near(out[0], 0.8f));

    /* Non-interleaved tap. */
    fill();
    AudioBufferList split = { 2, { { 1, sizeof left, left }, { 1, sizeof right, right } } };
    mx_render_init(&r, 48000, 2, 0, 1, true); run(&r, &split, &o);
    CHECK(near(out[0], 0.8f)); CHECK(near(out[1], -0.4f));

    /* Mono output averages left and right. */
    fill();
    AudioBufferList mono = { 1, { { 1, sizeof(float) * FRAMES, out } } };
    mx_render_init(&r, 48000, 1, 0, 1, true); run(&r, &in, &mono);
    CHECK(near(out[0], 0.2f));

    /* Four-channel interface, preferred stereo pair 3+4. */
    fill();
    AudioBufferList quad = { 1, { { 4, sizeof out, out } } };
    mx_render_init(&r, 48000, 1, 2, 3, true); run(&r, &in, &quad);
    CHECK(out[0] == 0.0f && out[1] == 0.0f); CHECK(near(out[2], 0.8f)); CHECK(near(out[3], -0.4f));

    /* Short output buffer: never write past the end. */
    fill();
    AudioBufferList small = { 1, { { 2, sizeof(float) * 16, out } } };
    mx_render_init(&r, 48000, 1, 0, 1, true); run(&r, &in, &small);
    CHECK(out[16] == 123.0f);

    /* Missing input must not crash and must output silence. */
    fill(); run(&r, NULL, &o); CHECK(out[0] == 0.0f);

    /* Out-of-range gains are clamped. */
    mx_render_set_gain(&r, 5.0f, true); CHECK(r.gain == 1.0f);
    mx_render_set_gain(&r, -1.0f, true); CHECK(r.gain == 0.0f);
    mx_render_set_gain(&r, NAN, true); CHECK(r.gain == 0.0f);

    /* An effect chain changes a controlled session but never a probe. */
    MXEffectParams params; mx_params_default(&params);
    params.enabled[MX_FX_DISTORTION] = 1;
    MXChain *chain = mx_chain_create(48000);
    mx_chain_set_params(chain, &params);
    fill(); mx_render_init(&r, 48000, 1, 0, 1, true); atomic_store(&r.chain, chain); run(&r, &in, &o);
    CHECK(!near(out[last], 0.8f));
    fill(); mx_render_set_gain(&r, 0.0f, true); run(&r, &in, &o);
    CHECK(out[last] == 0.0f);                       /* mute silences effects too */
    fill(); mx_render_init(&r, 48000, 1, 0, 1, false); atomic_store(&r.chain, chain); run(&r, &in, &o);
    CHECK(out[last] == 0.0f);
    float scope[8]; mx_render_copy_scope(&r, scope, 8);
    CHECK(near(scope[7], 0.2f));                    /* listen-only still feeds the visualiser */
    mx_chain_destroy(chain);

    printf(failures ? "%d failure(s)\n" : "DSP tests passed\n", failures);
    return failures ? 1 : 0;
}
