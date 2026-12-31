/* Drives the skin through its public interface, the way the Mac app does. */
#include "SkinKit.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static SKSkin *s;
static uint8_t *frame;

static void setup(int apps)
{
    s = sk_init(s);
    static const char *const names[] = { "Spotify", "Google Chrome", "Discord", "Music", "A Very Long Application Name Indeed" };
    sk_set(s, SK_APP_COUNT, apps);
    sk_set(s, SK_MASTER, 0.7);
    sk_set(s, SK_HAS_VOLUME, 1);
    sk_set(s, SK_HAS_MUTE, 1);
    sk_set(s, SK_HAS_OUTPUT, 1);
    sk_set(s, SK_DEVICE_COUNT, 2);
    sk_set_text(s, SK_T_DEVICE, 0, "MacBook Speakers");
    sk_set_text(s, SK_T_DEVICE, 1, "Headphones");
    sk_set(s, SK_EQ_PRESETS, 2);
    sk_set_text(s, SK_T_EQ_PRESET, 0, "Flat");
    sk_set_text(s, SK_T_EQ_PRESET, 1, "Bass Boost");
    sk_set(s, SK_FACTORY_PRESETS, 1);
    sk_set_text(s, SK_T_FACTORY_PRESET, 0, "Cathedral");
    sk_set(s, SK_VISUALISERS, 1);
    sk_set(s, SK_ANIM, 1);
    sk_set(s, SK_ANIM_INTENSITY, 1);
    sk_set(s, SK_BOUNCE_ON_OPEN, 1);
    sk_set(s, SK_TIME, 10);
    float bands[SK_BANDS];
    for (int b = 0; b < SK_BANDS; b++) bands[b] = 0.2f + 0.04f * (float)(b % 9);
    sk_set_bands(s, -1, bands);
    for (int i = 0; i < apps; i++) {
        sk_set_text(s, SK_T_APP, i, names[i % 5]);
        sk_set_app(s, i, SK_A_UID, 100 + i);
        sk_set_app(s, i, SK_A_VOLUME, 1.0 - 0.1 * (i % 5));
        sk_set_app(s, i, SK_A_PLAYING, 1);
        for (int k = 0; k < 4; k++) sk_set_app(s, i, SK_A_ORDER0 + k, k);
        for (int k = 0; k < SK_EQ; k++) {
            sk_set_app(s, i, SK_EQ_FREQ0 + k, 100 * (k + 1));
            sk_set_app(s, i, SK_EQ_Q0 + k, 1.2);
        }
        sk_set_app(s, i, SK_DL_TIME, 320);
        sk_set_app(s, i, SK_DL_BPM, 120);
        sk_set_app(s, i, SK_RV_DECAY, 1.8);
        sk_set_bands(s, i, bands);
    }
}

static void render(void)
{
    assert(sk_width(s) > 0 && sk_width(s) <= 520 && sk_height(s) > 0 && sk_height(s) <= 640);
    sk_render(s, frame);
}

static void save(const char *directory, const char *name)
{
    if (directory == NULL) return;
    char path[512];
    snprintf(path, sizeof path, "%s/%s.ppm", directory, name);
    FILE *f = fopen(path, "wb");
    assert(f != NULL);
    int w = sk_width(s), h = sk_height(s);
    fprintf(f, "P6\n%d %d\n255\n", w, h);
    for (int i = 0; i < w * h; i++) {
        const uint8_t *p = frame + i * 4;
        uint8_t back[3] = { 0x30, 0x60, 0xc0 };
        for (int k = 0; k < 3; k++) fputc(p[3] ? p[k] : back[k], f);
    }
    fclose(f);
}

static int find(const char *label)
{
    for (int i = 0; i < sk_accessible_count(s); i++) {
        SKAccessible a;
        if (sk_accessible(s, i, &a) && strcmp(a.label, label) == 0) return i;
    }
    return -1;
}

static void drain(void)
{
    SKAction a;
    while (sk_next_action(s, &a)) { }
}

static bool next_of(int type, SKAction *out)
{
    while (sk_next_action(s, out))
        if (out->type == type) return true;
    return false;
}

/* A real click in the middle of the control with this label. */
static void click(const char *label)
{
    int i = find(label);
    if (i < 0) { fprintf(stderr, "no control called '%s'\n", label); exit(1); }
    SKAccessible a;
    sk_accessible(s, i, &a);
    int x = a.x + a.width / 2, y = a.y + a.height / 2;
    sk_pointer(s, SK_DOWN, x, y);
    sk_pointer(s, SK_UP, x, y);
    render();
}

int main(int argc, char **argv)
{
    const char *out = argc > 1 ? argv[1] : NULL;
    s = malloc(sk_size());
    frame = malloc(520 * 640 * 4);
    SKAction a;

    setup(3);
    render();
    save(out, "main");
    assert(find("Output volume") >= 0 && find("Spotify volume") >= 0 && find("Effects for Discord") >= 0);

    /* Dragging a slider to each end reports the extremes, bracketed by begin and end. */
    SKAccessible box;
    sk_accessible(s, find("Google Chrome volume"), &box);
    drain();
    sk_pointer(s, SK_DOWN, box.x + box.width / 2, box.y + box.height / 2);
    assert(next_of(SK_ACT_BEGIN, &a) && a.key == SK_A_VOLUME && a.app == 1);
    sk_pointer(s, SK_DRAG, -50, box.y);
    assert(next_of(SK_ACT_SET_APP, &a));
    while (next_of(SK_ACT_SET_APP, &a)) { }
    sk_pointer(s, SK_DRAG, 900, box.y);
    assert(next_of(SK_ACT_SET_APP, &a) && a.app == 1 && a.value == 1.0);
    sk_pointer(s, SK_UP, 900, box.y);
    assert(next_of(SK_ACT_END, &a) && a.key == SK_A_VOLUME);

    render();
    click("Mute Spotify");
    assert(next_of(SK_ACT_SET_APP, &a) && a.key == SK_A_MUTE && a.app == 0 && a.value == 1);
    click("Mute output");
    assert(next_of(SK_ACT_SET, &a) && a.key == SK_MASTER_MUTE && a.value == 1);

    /* Resetting every volume has to be asked for twice. */
    click("Reset every app to 100%");
    assert(!next_of(SK_ACT_COMMAND, &a));
    click("Reset every app to 100%");
    assert(next_of(SK_ACT_COMMAND, &a) && a.key == SK_C_RESET_VOLUMES);

    /* The effects windows belong to the app whose button was pressed. */
    drain();
    click("Effects for Discord");
    assert(sk_open_app(s) == 2);
    sk_set(s, SK_TIME, 11);
    render();
    save(out, "effects");
    click("Equaliser power");
    assert(next_of(SK_ACT_SET_APP, &a) && a.key == SK_EQ_ON && a.app == 2 && a.value == 1);
    click("DELAY");
    save(out, "delay");
    click("DISTORT");
    save(out, "distortion");
    click("Move selected effect earlier");
    assert(next_of(SK_ACT_COMMAND, &a) && a.key == SK_C_MOVE_EFFECT_UP && a.app == 2);
    click("Equaliser presets");
    assert(sk_menu_open(s));
    save(out, "preset-menu");
    click("Bass Boost");
    assert(next_of(SK_ACT_COMMAND, &a) && a.key == SK_C_EQ_PRESET && a.app == 2 && a.value == 1);
    assert(!sk_menu_open(s));
    assert(sk_key(s, SK_KEY_ESCAPE));
    render();
    assert(sk_open_app(s) == -1);

    click("Options");
    sk_set(s, SK_TIME, 12);
    render();
    save(out, "options-looks");
    click("Movement");
    save(out, "options-movement");
    click("Audio");
    save(out, "options-audio");
    click("General");
    click("Launch at login");
    assert(next_of(SK_ACT_SET, &a) && a.key == SK_LOGIN && a.value == 1);
    assert(sk_key(s, SK_KEY_ESCAPE));

    /* Keyboard only: tab to the output volume and nudge it. */
    render();
    drain();
    bool nudged = false;
    for (int i = 0; i < 40 && !nudged; i++) {
        sk_key(s, SK_KEY_TAB);
        render();
        sk_key(s, SK_KEY_MORE);
        if (next_of(SK_ACT_SET, &a) && a.key == SK_MASTER) nudged = a.value > 0.7;
        drain();
    }
    assert(nudged);

    /* The capture warning covers the list and offers a way out. */
    sk_set(s, SK_CAPTURE, 3);
    render();
    save(out, "blocked");
    click("Open privacy settings");
    assert(next_of(SK_ACT_COMMAND, &a) && a.key == SK_C_PRIVACY);

    setup(0);
    sk_set(s, SK_MOVE_MODE, 2);
    render();
    save(out, "empty");

    setup(5);
    sk_set(s, SK_COMPACT, 1);
    render();
    save(out, "menubar");
    click("Options");
    assert(next_of(SK_ACT_COMMAND, &a) && a.key == SK_C_OPEN_OPTIONS);

    /* Nothing the pointer or keyboard can do may read or write out of bounds. */
    setup(SK_MAX_APPS);
    unsigned seed = 1;
    for (int step = 0; step < 40000; step++) {
        seed = seed * 1103515245u + 12345u;
        unsigned r = seed >> 8;
        sk_set(s, SK_TIME, step * 0.05);
        if (step % 977 == 0) sk_set(s, SK_APP_COUNT, (int)(r % (SK_MAX_APPS + 1)));
        if (step % 1301 == 0) sk_set(s, SK_COMPACT, r % 5 == 0);
        if (step % 613 == 0) sk_set(s, SK_CAPTURE, r % 4);
        int x = (int)(r % 320) - 10, y = (int)((r / 320) % 520) - 10;
        switch (seed % 11) {
        case 0: case 1: case 2: sk_pointer(s, SK_DOWN, x, y); sk_pointer(s, SK_UP, x, y); break;
        case 3: sk_pointer(s, SK_DOWN, x, y); sk_pointer(s, SK_DRAG, y, x); sk_pointer(s, SK_UP, y, x); break;
        case 4: sk_pointer(s, SK_CONTEXT, x, y); break;
        case 5: sk_pointer(s, SK_MOVE, x, y); break;
        case 6: sk_wheel(s, x, y, (r & 1) ? 1 : -1); break;
        case 7: sk_key(s, 1 + (int)(r % 6)); break;
        case 8: sk_accessible_press(s, (int)(r % 60)); break;
        case 9: sk_accessible_step(s, (int)(r % 60), (r & 1) ? 1 : -1); break;
        default: sk_pointer(s, SK_DOUBLE, x, y); sk_pointer(s, SK_UP, x, y); break;
        }
        if (step % 3 == 0) render();
        while (sk_next_action(s, &a)) assert(a.app >= -1 && a.app < SK_MAX_APPS);
    }
    free(s);
    free(frame);
    puts("skin tests passed");
    return 0;
}
