#include "internal.h"

#define EQ_H 132
#define RACK_H 130
#define OPTIONS_H 214
#define ROW_H 24

static const uint8_t dither4[4][4] = { { 0, 8, 2, 10 }, { 12, 4, 14, 6 }, { 3, 11, 1, 9 }, { 15, 7, 13, 5 } };

/* ---------- layout ---------- */

static int margin(const SKSkin *s) { return s->g[SK_COMPACT] != 0 || s->g[SK_BACKGROUND] == 2 ? 0 : SK_MARGIN; }

static int app_count(const SKSkin *s)
{
    int n = (int)s->g[SK_APP_COUNT];
    return n < 0 ? 0 : n > SK_MAX_APPS ? SK_MAX_APPS : n;
}

static int visible_rows(const SKSkin *s)
{
    int most = s->g[SK_COMPACT] != 0 ? 6 : 4, least = s->g[SK_COMPACT] != 0 ? 2 : 3, n = app_count(s);
    return n < least ? least : n > most ? most : n;
}

static int mixer_height(const SKSkin *s) { return 14 + 3 + visible_rows(s) * ROW_H + 24; }

int sk_width(const SKSkin *s) { return SK_INNER + 2 * margin(s); }

int sk_height(const SKSkin *s)
{
    int m = margin(s);
    if (s->g[SK_COMPACT] != 0) return mixer_height(s) + 36;
    if (s->options) return 2 * m + SK_HEAD_H + OPTIONS_H;
    if (sk_open_app(s) >= 0) return 2 * m + SK_HEAD_H + 14 + EQ_H + RACK_H;
    return 2 * m + SK_HEAD_H + mixer_height(s);
}

/* ---------- the head ---------- */

static const uint32_t green[7] = { 0xe8ffb0, 0xb4f040, 0x80d414, 0x58b00c, 0x3a8c08, 0x226404, 0x103c02 };

static int profile(int y)      /* half width of the skull, row by row */
{
    static const uint8_t at[][2] = { {0,14}, {3,32}, {8,47}, {16,58}, {28,64}, {44,66}, {58,63}, {72,59},
                                     {84,52}, {96,45}, {108,38}, {118,30}, {128,21}, {134,13}, {137,5} };
    for (size_t i = 1; i < sizeof at / sizeof at[0]; i++)
        if (y <= at[i][0])
            return at[i - 1][1] + (at[i][1] - at[i - 1][1]) * (y - at[i - 1][0]) / (at[i][0] - at[i - 1][0]);
    return 0;
}

static void plastic(Canvas *c, int x, int y, float light)
{
    int t = (int)(light * 16.0f * 6.0f);
    if (t < 0) t = 0;
    int level = t / 16 + (t % 16 > dither4[y & 3][x & 3] ? 1 : 0);
    g_pixel(c, x, y, green[level > 6 ? 6 : level]);
}

static void skull(Canvas *c, int cx, int top)
{
    for (int j = 0; j < 137; j++) {
        int half = profile(j);
        for (int i = -half; i <= half; i++) {
            float nx = (float)i / (float)(half + 1), ny = (float)(j - 30) / 110.0f;
            float light = (nx + 0.35f) * (nx + 0.35f) * 0.55f + (ny > 0 ? ny * 0.55f : -ny * 0.9f) + 0.12f;
            float rim = __builtin_fabsf(nx);
            if (rim > 0.82f) light += (rim - 0.82f) * 2.6f;
            plastic(c, cx + i, top + j, light);
        }
        /* A one pixel outline, closing over the changes of width. */
        int next = j < 136 ? profile(j + 1) : 0, prev = j > 0 ? profile(j - 1) : 0;
        int inner = next < prev ? next : prev;
        for (int i = (inner < half ? inner : half - 1) + 1; i <= half; i++) {
            g_pixel(c, cx - i, top + j, 0x061800);
            g_pixel(c, cx + i, top + j, 0x061800);
        }
        g_pixel(c, cx - half, top + j, 0x061800);
        g_pixel(c, cx + half, top + j, 0x061800);
    }
    for (int i = -profile(0); i <= profile(0); i++) g_pixel(c, cx + i, top, 0x061800);
    /* hard specular streaks */
    for (int i = 0; i < 26; i++) { g_pixel(c, cx - 30 + i, top + 3 + (i < 6 ? 6 - i : 0) / 2, 0xffffff); }
    g_fill(c, cx - 38, top + 9, 7, 1, 0xffffff);
    g_fill(c, cx - 41, top + 11, 3, 2, 0xffffff);
}

/* An angular moulded pod with chamfered corners. */
static void pod(Canvas *c, int x, int y, int w, int h)
{
    const int cut = 13;
    for (int j = 0; j < h; j++) {
        int inset = j < cut ? cut - j : j >= h - cut ? cut - (h - 1 - j) : 0;
        for (int i = inset; i < w - inset; i++) {
            float nx = (float)(i - w / 3) / (float)w, ny = (float)(j - h / 4) / (float)h;
            plastic(c, x + i, y + j, nx * nx * 1.6f + ny * ny * 0.9f + (ny > 0 ? ny * 0.5f : 0) + 0.1f);
        }
        for (int t = 0; t < (j == 0 || j == h - 1 ? w - 2 * inset : 1); t++) {
            g_pixel(c, x + inset + t, y + j, 0x061800);
            g_pixel(c, x + w - 1 - inset - t, y + j, 0x061800);
        }
        if (j > 1 && j < h - 2) g_pixel(c, x + inset + 1, y + j, 0xd8ff80);
    }
    g_fill(c, x + cut + 2, y + 2, w - 2 * cut - 12, 1, 0xffffff);
}

static void speaker(Canvas *c, int cx, int cy, int r, double push, int frame)
{
    static const uint32_t chrome[5] = { 0xffffff, 0xd4d6e0, 0x9ca0b0, 0x686c7c, 0x3c3e4c };
    static const uint32_t cone[5] = { 0x6c6c74, 0x4c4c54, 0x34343c, 0x202028, 0x101016 };
    static const uint32_t dome[4] = { 0xffffff, 0xa8aab8, 0x585c6c, 0x2c2e38 };
    g_disc(c, cx, cy, r + 1, 0x061800);
    g_ball(c, cx, cy, r, chrome, 5);
    g_disc(c, cx, cy, r - 3, 0x08080c);
    int bump = push > 0.55 ? 2 : push > 0.2 ? 1 : 0;       /* three frames, like a sprite */
    if (bump && (frame & 1)) bump--;
    g_ball(c, cx, cy, r - 6 + bump, cone, 5);
    for (int ring = r - 9 + bump; ring > 5; ring -= 3)
        for (int a = -ring; a <= ring; a++) {
            int b = (int)__builtin_sqrtf((float)(ring * ring - a * a));
            g_pixel(c, cx + a, cy - b, 0x505058);
            g_pixel(c, cx + a, cy + b, 0x0c0c10);
        }
    g_ball(c, cx, cy, r / 4 + bump, dome, 4);
    for (int i = 0; i < 4; i++)      /* screws */
        g_fill(c, cx + (i & 1 ? r - 3 : -r + 1), cy + (i & 2 ? r - 3 : -r + 1), 2, 2, 0x20242c);
}

static float band_range(const float *bands, int from, int to)
{
    float sum = 0;
    for (int i = from; i < to; i++) sum += bands[i];
    return sum / (float)(to - from);
}

/* Slanted almond eyes. The glow follows the sound and the glint follows the volume. */
static void eye(SKSkin *s, Canvas *c, int cx, int cy, int side, float level, bool shut)
{
    for (int j = -13; j <= 13; j++) {
        for (int i = -19; i <= 19; i++) {
            float u = 0.91f * (float)i + 0.41f * (float)j * (float)side;
            float v = -0.41f * (float)i * (float)side + 0.91f * (float)j;
            float ry = shut ? 1.6f : 9.5f;
            float d = u * u / (19.0f * 19.0f) + v * v / (ry * ry);
            if (d > 1.0f) continue;
            uint32_t color = 0x030a02;
            if (d > 0.72f) color = 0x0c2800;
            else if (!shut && d < level * 0.8f) color = d < level * 0.35f ? 0xb0ff00 : 0x3c7c00;
            g_pixel(c, cx + i, cy + j, color);
        }
    }
    if (shut) return;
    int glint = (int)((s->g[SK_MASTER] - 0.5) * 12);
    g_fill(c, cx - 8 + glint, cy - 5, 5, 3, 0xffffff);
    g_pixel(c, cx - 2 + glint, cy - 5, 0xffffff);
    g_fill(c, cx + 5 + glint, cy + 2, 2, 2, 0xb8d8a8);
}

static const char *const ufo[] = {
    ".....bbb.....", "....bcccb....", "..aaaaaaaaa..", "aadaadaadaada", ".aaaaaaaaaaa.", "...a.....a...",
};

static void sparkle(Canvas *c, int x, int y, int frame)
{
    static const int reach[4] = { 0, 1, 3, 1 };
    int r = reach[frame & 3];
    g_pixel(c, x, y, 0xffffff);
    for (int i = 1; i <= r; i++) {
        g_pixel(c, x - i, y, 0xffffff); g_pixel(c, x + i, y, 0xffffff);
        g_pixel(c, x, y - i, 0xffffff); g_pixel(c, x, y + i, 0xffffff);
    }
}

static void marquee(SKSkin *s, Canvas *c, int x, int y, int chars, uint32_t color)
{
    char text[400] = "";
    for (int i = 0; i < app_count(s); i++) {
        if (s->a[i][SK_A_PLAYING] == 0 || s->a[i][SK_A_MUTE] != 0) continue;
        s_cat(text, text[0] ? " + " : "NOW PLAYING: ", sizeof text);
        s_cat(text, s->app_name[i], sizeof text);
    }
    if (!text[0]) s_copy(text, s->g[SK_LOADING] != 0 ? "SCANNING..." : "NOTHING IS PLAYING", sizeof text);
    int length = 0;
    while (text[length]) length++;
    char shown[48];
    if (chars > 40) chars = 40;
    s_cat(text, "  ***  ", sizeof text);
    int loop = 0;
    while (text[loop]) loop++;
    int start = length > chars && s->g[SK_ANIM] > 0 ? (int)(s->g[SK_TIME] * 6) % loop : 0;
    for (int i = 0; i < chars; i++)
        shown[i] = length > chars ? text[(start + i) % loop] : i < length ? text[i] : ' ';
    shown[chars] = 0;
    g_caps(c, x, y, shown, color);
}

static void volume_text(const SKSkin *s, char *out)
{
    if (s->g[SK_HAS_VOLUME] == 0) { s_copy(out, "---", 8); return; }
    int v = s->g[SK_MASTER_MUTE] != 0 ? 0 : (int)(s->g[SK_MASTER] * 100 + 0.5);
    out[0] = v >= 100 ? '1' : ' ';
    out[1] = v >= 10 ? (char)('0' + v / 10 % 10) : ' ';
    out[2] = (char)('0' + v % 10);
    out[3] = 0;
}

static void head(SKSkin *s, Canvas *c, int x, int y)
{
    int cx = x + 137;
    int frame = (int)(s->g[SK_TIME] * 12);
    bool moving = s->g[SK_ANIM] > 0;
    const float *bands = s->bands[SK_MAX_APPS];
    float low = moving ? band_range(bands, 0, 6) : 0, high = moving ? band_range(bands, 10, SK_BANDS) : 0;
    float level = moving ? band_range(bands, 0, SK_BANDS) * 1.5f : 0;
    int playing = 0, effects = 0;
    for (int i = 0; i < app_count(s); i++) {
        playing += s->a[i][SK_A_PLAYING] != 0 && s->a[i][SK_A_MUTE] == 0;
        effects += s->a[i][SK_A_FX_ACTIVE] != 0;
    }

    ui_add(s, W_DRAG, x + 72, y, 131, SK_HEAD_H, DO_NOTHING, 0, -1, 0, "Volume Mixer");
    ui_add(s, W_DRAG, x + 2, y + 18, 72, 116, DO_NOTHING, 0, -1, 1, "Left speaker");
    ui_add(s, W_DRAG, x + 201, y + 18, 72, 116, DO_NOTHING, 0, -1, 2, "Right speaker");

    /* antennae */
    for (int side = -1; side <= 1; side += 2) {
        int bx = cx + side * 34, tx = cx + side * 66, ty = y + 5;
        for (int t = -1; t <= 1; t++) {
            g_line(c, bx, y + 14 + t, cx + side * 52, y + 3 + t, t == -1 ? 0xb4f040 : t == 0 ? 0x58b00c : 0x103c02);
            g_line(c, cx + side * 52, y + 3 + t, tx, ty + t, t == -1 ? 0xb4f040 : t == 0 ? 0x58b00c : 0x103c02);
        }
        bool lit = playing > (side > 0 ? 1 : 0) && (!moving || (frame / 3 + (side > 0)) % 2 == 0);
        g_disc(c, tx, ty, 4, 0x20061e);
        g_disc(c, tx, ty, 3, lit ? 0xff40f0 : 0x702068);
        g_fill(c, tx - 2, ty - 2, 2, 2, lit ? 0xffffff : 0xb070a8);
    }

    /* struts, then the pods over them */
    for (int side = 0; side < 2; side++) {
        int sx = side ? x + 192 : x + 68;
        for (int j = 0; j < 30; j++)
            for (int i = 0; i < 16; i++) plastic(c, sx + i, y + 56 + j, 0.15f + (float)(j % 10) * 0.06f);
        g_fill(c, sx, y + 56, 16, 1, 0x061800);
        g_fill(c, sx, y + 85, 16, 1, 0x061800);
    }
    for (int side = 0; side < 2; side++) {
        int px = side ? x + 201 : x + 2;
        pod(c, px, y + 18, 72, 116);
        speaker(c, px + 36, y + 63, 24, side ? high * 1.6f : low, frame);
        speaker(c, px + 36, y + 110, 18, side ? high : low * 1.4f, frame + 1);
        ui_led(c, px + 9, y + 85, playing > side, 0xff40f0);
        g_micro(c, px + 58, y + 85, side ? "R" : "L", 0x061800);
    }
    g_micro(c, x + 25, y + 30, "HI-FI 3D", 0x0c2800);

    /* window keys live on the right pod */
    Button mini = { .x = x + 222, .y = y + 24, .w = 13, .h = 11, .act = DO_COMMAND, .key = SK_C_MINIMISE,
                    .app = -1, .label = "-", .name = "Minimise", .tip = true };
    ui_button(s, c, mini);
    mini.x = x + 238; mini.key = SK_C_CLOSE; mini.label = "X"; mini.name = "Close";
    ui_button(s, c, mini);

    skull(c, cx, y);

    /* the forehead screen */
    int sx = x + 90, sy = y + 16;
    g_frame(c, sx - 3, sy - 3, 100, 52, 0x061800);
    g_bevel(c, sx - 2, sy - 2, 98, 50, 0x226404, 0xe8ffb0);
    g_fill(c, sx - 1, sy - 1, 96, 48, 0x000000);
    g_micro(c, cx - g_micro_width("VOLUME MIXER") / 2, y + 7, "VOLUME MIXER", 0x061800);
    char volume[8];
    volume_text(s, volume);
    g_digits(c, sx + 2, sy + 2, volume, 0x40ff40, 0x0c280c);
    g_micro(c, sx + 4, sy + 20, s->g[SK_MASTER_MUTE] != 0 ? "MUTE" : "VOL", s->g[SK_MASTER_MUTE] != 0 ? 0xff5040 : 0x20a0a0);
    double dt = s->g[SK_TIME] - s->peak_time;
    if (dt < 0 || dt > 0.5) dt = 0.05;
    s->peak_time = s->g[SK_TIME];
    for (int i = 0; i < SK_BANDS; i++) {
        float v = s->g[SK_VISUALISERS] != 0 ? bands[i] : 0;
        s->peaks[i] -= (float)dt * 0.6f;
        if (s->peaks[i] < v) s->peaks[i] = v;
        int bar = (int)(v * 22 + 0.5f), bx = sx + 37 + i * 3;
        for (int j = 0; j < bar; j++)
            g_fill(c, bx, sy + 23 - j, 2, 1, j > 17 ? 0xff3020 : j > 11 ? 0xffd020 : 0x30e030);
        if (s->peaks[i] > 0.04f) g_fill(c, bx, sy + 23 - (int)(s->peaks[i] * 22), 2, 1, 0xc8c8d8);
    }
    for (int i = 0; i < 94; i += 2) g_pixel(c, sx + i, sy + 26, 0x2850a0);
    g_micro(c, sx + 3, sy + 29, "KBPS", 0x2090d0);
    g_micro(c, sx + 22, sy + 29, "192", 0x40ff40);
    g_micro(c, sx + 40, sy + 29, "STEREO", playing ? 0x40ff40 : 0x184818);
    g_micro(c, sx + 71, sy + 29, effects ? "FX ON" : "FX --", effects ? 0xff40f0 : 0x501850);
    marquee(s, c, sx + 2, sy + 37, 15, 0x40ff40);
    for (int j = 0; j < 46; j += 3)      /* scan lines and a glass reflection */
        for (int i = 0; i < 94; i++) g_blend(c, sx + i, sy + j, 0x000000, 60);
    for (int j = 0; j < 18; j++)
        for (int i = 0; i < 30 - j; i++) g_blend(c, sx + i, sy + j, 0xffffff, 20);
    if (moving && s->g[SK_ANIM] > 0.5) {      /* a visitor crosses the screen now and then */
        double cycle = s->g[SK_TIME] - 14.0 * (int)(s->g[SK_TIME] / 14.0);
        if (cycle > 10 && cycle < 13) {
            static const uint32_t palette[4] = { 0x40e0ff, 0xc0ffff, 0x2080c0, 0xff40f0 };
            int old0 = c->cx0, old1 = c->cx1;
            c->cx0 = sx; c->cx1 = sx + 94;
            g_sprite(c, sx - 14 + (int)((cycle - 10) * 36), sy + 4 + ((frame / 2) & 1) * 2, ufo, 6, palette);
            c->cx0 = old0; c->cx1 = old1;
        }
    }

    /* eyes, which wink when clicked and blink on their own */
    double blink = s->g[SK_TIME] - 4.3 * (int)(s->g[SK_TIME] / 4.3);
    bool muted = s->g[SK_MASTER_MUTE] != 0;
    eye(s, c, cx - 29, y + 77, 1, level, muted || (moving && blink < 0.12));
    eye(s, c, cx + 29, y + 77, -1, level, muted || (moving && blink < 0.12) || s->g[SK_TIME] < s->wink_until);
    for (int side = -1; side <= 1; side += 2)
        ui_add(s, W_BUTTON, cx + side * 29 - 16, y + 70, 32, 15, DO_WINK, 0, -1, side, "Wink")->focusable = 0;

    /* volume */
    char percent[10];
    ui_percent(percent, s->g[SK_MASTER], sizeof percent);
    if (s->g[SK_HAS_VOLUME] != 0) {
        ui_well(c, cx - 39, y + 90, 78, 13, 0x0c2800);
        ui_slider(s, c, cx - 37, y + 92, 74, 9, SK_MASTER, -1, s->g[SK_MASTER], 0, 1, 1, false, "Output volume", percent);
        ui_paint_hslider(c, cx - 37, y + 92, 74, s->g[SK_MASTER], 0);
    } else {
        g_micro(c, cx - g_micro_width("NO VOLUME CONTROL") / 2, y + 94, "NO VOLUME CONTROL", 0x061800);
    }

    Button key = { .y = y + 106, .w = 17, .h = 13, .act = DO_SET, .app = -1, .tip = true };
    key.x = cx - 35; key.key = SK_MASTER_MUTE; key.value = muted ? 0 : 1; key.label = "<)";
    key.name = muted ? "Unmute output" : "Mute output"; key.lit = muted; key.disabled = s->g[SK_HAS_MUTE] == 0;
    ui_button(s, c, key);
    key.disabled = false;
    key.x = cx - 17; key.act = DO_COMMAND; key.key = SK_C_MOVE_MODE; key.value = s->g[SK_MOVE_MODE] == 0 ? 1 : 0;
    key.label = "DVD"; key.name = s->g[SK_MOVE_MODE] == 0 ? "Stop bouncing" : "Bounce around the screen";
    key.lit = s->g[SK_MOVE_MODE] == 0; key.disabled = s->g[SK_REDUCE_MOTION] != 0;
    ui_button(s, c, key);
    key.disabled = false;
    key.x = cx + 1; key.act = DO_MENU; key.key = MENU_MOVE; key.value = 0; key.label = "MOV";
    key.name = "Window movement"; key.lit = s->menu == MENU_MOVE;
    ui_button(s, c, key);
    key.x = cx + 19; key.w = 16; key.act = DO_OPTIONS; key.key = 0; key.label = "OPT"; key.name = "Options";
    key.lit = s->options != 0;
    ui_button(s, c, key);

    for (int i = 0; i < 4; i++) g_fill(c, cx - 12 + i, y + 123 + i * 3, 24 - i * 2, 1, 0x103c02);

    if (moving) {
        static const int spots[5][2] = { {24, 24}, {250, 46}, {92, 9}, {204, 130}, {12, 104} };
        for (int i = 0; i < 5; i++) {
            int phase = (frame / 2 + i * 7) % 29;
            if (phase < 4) sparkle(c, x + spots[i][0], y + spots[i][1], phase);
        }
    }
}

/* ---------- the application list ---------- */

static void default_icon(Canvas *c, int x, int y, int index)
{
    static const uint32_t tint[5] = { 0xff50b0, 0x30d0ff, 0xffd020, 0x60ff60, 0xff8030 };
    g_fill(c, x + 1, y + 1, 14, 14, tint[index % 5]);
    g_bevel(c, x + 1, y + 1, 14, 14, 0xffffff, 0x303040);
    g_fill(c, x + 9, y + 3, 2, 8, 0x101028);
    g_fill(c, x + 11, y + 3, 2, 2, 0x101028);
    g_fill(c, x + 5, y + 9, 5, 4, 0x101028);
}

static void icon(SKSkin *s, Canvas *c, int x, int y, int app)
{
    if (!s->has_icon[app]) { default_icon(c, x, y, app); return; }
    for (int j = 0; j < 16; j++)
        for (int i = 0; i < 16; i++) {
            const uint8_t *p = &s->icon[app][(j * 16 + i) * 4];
            if (p[3] > 20)      /* reduced to the colours of the period */
                g_blend(c, x + i, y + j, ((uint32_t)(p[0] & 0xe0) << 16) | ((uint32_t)(p[1] & 0xe0) << 8) | (p[2] & 0xc0),
                        p[3]);
        }
}

static void small_key(SKSkin *s, Canvas *c, int x, int y, int w, const char *label, const char *name, int act,
                      int key, int app, double value, bool lit)
{
    Button b = { .x = x, .y = y, .w = w, .h = 13, .act = act, .key = key, .app = app, .value = value,
                 .label = label, .name = name, .lit = lit, .tip = true };
    ui_button(s, c, b);
}

static void title_key(SKSkin *s, Canvas *c, int x, int y, const char *label, const char *name, double value)
{
    Button b = { .x = x, .y = y, .w = 10, .h = 9, .act = DO_CLOSE_FX, .app = -1, .value = value, .label = label,
                 .name = name, .tip = true };
    ui_button(s, c, b);
}

static void app_row(SKSkin *s, Canvas *c, int x, int y, int i, bool compact)
{
    bool muted = s->a[i][SK_A_MUTE] != 0, playing = s->a[i][SK_A_PLAYING] != 0;
    uint32_t ink = muted ? 0x7080a0 : playing ? 0x60ff60 : 0xffffff;
    if (i & 1) g_fill(c, x, y, 253, ROW_H, 0x0a1c58);
    ui_add(s, W_BLOCK, x, y, 253, ROW_H, DO_NOTHING, 0, i, 0, s->app_name[i]);
    icon(s, c, x + 3, y + 4, i);
    char number[6];
    s_int(number, i + 1, sizeof number);
    s_cat(number, ".", sizeof number);
    g_micro(c, x + 23, y + 4, number, 0x80a8e0);
    int old = c->cx1;
    c->cx1 = x + 148;
    g_text(c, x + 34, y + 3, s->app_name[i], ink);
    c->cx1 = old;
    for (int b = 0; b < 16; b++) {
        float v = s->g[SK_VISUALISERS] != 0 ? s->bands[i][b + 1] : 0;
        int bar = (int)(v * 8 + 0.5f);
        g_fill(c, x + 152 + b * 3, y + 10, 2, 1, 0x284090);
        for (int j = 0; j < bar; j++) g_fill(c, x + 152 + b * 3, y + 10 - j, 2, 1, j > 5 ? 0xff4030 : 0x40ff90);
    }
    char percent[10], name[SK_NAME + 8];
    ui_percent(percent, s->a[i][SK_A_VOLUME], sizeof percent);
    s_copy(name, s->app_name[i], sizeof name);
    s_cat(name, " volume", sizeof name);
    ui_slider(s, c, x + 23, y + 13, 153, 9, SK_A_VOLUME, i, s->a[i][SK_A_VOLUME], 0, 1, 1, false, name, percent);
    ui_paint_hslider(c, x + 23, y + 13, 153, s->a[i][SK_A_VOLUME], 0);
    g_caps(c, x + 204 - (s->a[i][SK_A_VOLUME] >= 0.995 ? 4 : s->a[i][SK_A_VOLUME] >= 0.095 ? 3 : 2) * 6,
           y + 14, percent, muted ? 0x7080a0 : 0x40ffd0);
    s_copy(name, muted ? "Unmute " : "Mute ", sizeof name);
    s_cat(name, s->app_name[i], sizeof name);
    small_key(s, c, x + (compact ? 221 : 210), y + 5, compact ? 26 : 17, "<)", name, DO_SET_APP,
              SK_A_MUTE, i, muted ? 0 : 1, muted);
    if (!compact) {
        s_copy(name, "Effects for ", sizeof name);
        s_cat(name, s->app_name[i], sizeof name);
        small_key(s, c, x + 231, y + 5, 19, "FX", name, DO_OPEN_FX, 0, i, 0, s->a[i][SK_A_FX_ACTIVE] != 0);
    }
}

static int wrap_text(Canvas *c, int x, int y, int width, const char *text, uint32_t color)
{
    char line[96];
    int length = 0, lines = 0;
    const char *p = text;
    while (*p) {
        char word[48];
        int n = 0;
        while (*p == ' ') p++;
        while (*p && *p != ' ' && n < 47) word[n++] = *p++;
        word[n] = 0;
        if (!n) break;
        char trial[96];
        s_copy(trial, line[0] && length ? line : "", sizeof trial);
        if (length) s_cat(trial, " ", sizeof trial);
        s_cat(trial, word, sizeof trial);
        if (length && g_text_width(trial) > width) {
            g_text(c, x, y + lines++ * 10, line, color);
            s_copy(line, word, sizeof line);
        } else {
            s_copy(line, trial, sizeof line);
        }
        length = 1;
    }
    if (length) g_text(c, x, y + lines++ * 10, line, color);
    return lines * 10;
}

static void windows_title(SKSkin *s, Canvas *c, int x, int y, int w, const char *title)
{
    ui_add(s, W_DRAG, x, y, w, 14, DO_NOTHING, 0, -1, 3, title);
    for (int i = 0; i < w; i++) g_fill(c, x + i, y, 1, 13, g_mix(0x000080, 0x1084d0, i * 256 / w));
    g_text(c, x + 4, y + 3, title, 0xffffff);
}

static void warning(SKSkin *s, Canvas *c, int x, int y, int w)
{
    bool blocked = s->g[SK_CAPTURE] == 3;
    if (!blocked && s->error[0] == 0) return;
    ui_add(s, W_BLOCK, x, y, w, 68, DO_NOTHING, 0, -1, 0, "Warning");
    g_fill(c, x + 3, y + 3, w, 68, 0x000018);
    g_fill(c, x, y, w, 68, 0xd4d0c8);
    g_bevel(c, x, y, w, 68, 0xffffff, 0x404040);
    windows_title(s, c, x + 2, y + 2, w - 4, "Warning");
    static const char *const sign[] = { "......a......", ".....aba.....", ".....aba.....", "....abcba....",
        "....abcba....", "...abbcbba...", "...abbcbba...", "..abbbbbbba..", "..abbbcbbba..", ".abbbbbbbbba.",
        ".aaaaaaaaaaa." };
    static const uint32_t palette[3] = { 0x000000, 0xffd800, 0x202020 };
    g_sprite(c, x + 7, y + 22, sign, 11, palette);
    wrap_text(c, x + 26, y + 19, w - 32,
              blocked ? "Can't hear app audio, so nothing has been changed. Allow audio recording in Privacy & Security, then reopen."
                      : s->error, 0x000000);
    Button b = { .x = x + w - 66, .y = y + 52, .w = 60, .h = 13, .act = DO_COMMAND, .key = SK_C_RETRY, .app = -1,
                 .label = "TRY AGAIN", .name = "Try again" };
    ui_button(s, c, b);
    if (blocked) {
        b.x -= 76; b.w = 72; b.key = SK_C_PRIVACY; b.label = "OPEN SETTINGS"; b.name = "Open privacy settings";
        ui_button(s, c, b);
    }
}

static const char *const dancer[2][9] = {
    { "..aaaaa..", ".aaaaaaa.", "aabbabbaa", "aabbabbaa", ".aaaaaaa.", "..aaaaa..", ".a.aaa.a.", "a..a.a..a", "..aa.aa.." },
    { "..aaaaa..", ".aaaaaaa.", "aabbabbaa", "aabbabbaa", "aaaaaaaaa", "a.aaaaa.a", "...aaa...", "..a...a..", ".aa...aa." },
};

static void mixer(SKSkin *s, Canvas *c, int x, int y, bool compact)
{
    int rows = visible_rows(s), count = app_count(s), height = mixer_height(s);
    ui_window(c, x, y, SK_INNER, height);
    ui_titlebar(s, c, x, y, SK_INNER, compact ? "VOLUME MIXER" : "APPLICATIONS");

    int lx = x + 6, ly = y + 17, lh = rows * ROW_H;
    ui_well(c, lx - 1, ly - 1, 265, lh + 2, 0x061040);
    if (s->scroll > count - rows) s->scroll = count - rows;
    if (s->scroll < 0) s->scroll = 0;
    int cx0 = c->cx0, cy0 = c->cy0, cx1 = c->cx1, cy1 = c->cy1;
    c->cx0 = lx; c->cy0 = ly; c->cx1 = lx + 253; c->cy1 = ly + lh;
    for (int i = s->scroll; i < count && i < s->scroll + rows; i++)
        app_row(s, c, lx, ly + (i - s->scroll) * ROW_H, i, compact);
    c->cx0 = cx0; c->cy0 = cy0; c->cx1 = cx1; c->cy1 = cy1;
    if (count == 0) {
        g_caps(c, lx + 46, ly + lh / 2 - 8, s->g[SK_LOADING] != 0 ? "SCANNING FOR AUDIO..." : "  PLAYLIST IS EMPTY  ", 0x60ff60);
        g_micro(c, lx + 62, ly + lh / 2 + 6, "APPS APPEAR HERE WHEN THEY PLAY", 0x80a8e0);
    }

    /* scroll bar, with the arrow buttons of the period */
    int bx = lx + 254, range = count > rows ? count - rows : 0, track = lh - 18;
    g_fill(c, bx, ly, 9, lh, 0x202848);
    for (int down = 0; down < 2; down++) {
        int ay = down ? ly + lh - 9 : ly;
        Widget *w = ui_add(s, range ? W_BUTTON : W_BLOCK, bx, ay, 9, 9, DO_SCROLL, 0, -1, down ? 1 : -1,
                           down ? "Scroll down" : "Scroll up");
        bool pressed = range && ui_pressed(s, w);
        g_fill(c, bx, ay, 9, 9, 0xc0c4d4);
        g_bevel(c, bx, ay, 9, 9, pressed ? 0x40445c : 0xffffff, pressed ? 0xffffff : 0x40445c);
        for (int i = 0; i < 3; i++)
            g_fill(c, bx + 4 - i, down ? ay + 5 - i : ay + 3 + i, 1 + 2 * i, 1, range ? 0x101028 : 0x808498);
    }
    int thumb = range ? track * rows / count : track;
    if (thumb < 8) thumb = 8;
    int ty = ly + 9 + (range ? (track - thumb) * s->scroll / range : 0);
    g_fill(c, bx, ty, 9, thumb, 0xc0c4d4);
    g_bevel(c, bx, ty, 9, thumb, 0xffffff, 0x40445c);
    for (int i = -2; i <= 2; i += 2) g_fill(c, bx + 2, ty + thumb / 2 + i, 5, 1, 0x40445c);

    int by = ly + lh + 5;
    bool all = count > 0;
    for (int i = 0; i < count; i++) all = all && s->a[i][SK_A_MUTE] != 0;
    if (compact) {
        small_key(s, c, x + 6, by, 38, "MIXER", "Open the mixer", DO_COMMAND, SK_C_OPEN_MIXER, -1, 0, false);
        small_key(s, c, x + 47, by, 48, "BOUNCE!", "Open the mixer and bounce", DO_COMMAND, SK_C_MOVE_MODE, -1, 0, false);
        small_key(s, c, x + 98, by, 48, "OPTIONS", "Options", DO_OPTIONS, 0, -1, 0, false);
        small_key(s, c, x + 232, by, 37, "QUIT", "Quit Volume Mixer", DO_COMMAND, SK_C_QUIT, -1, 0, false);
    } else {
        small_key(s, c, x + 6, by, 42, all ? "UNMUTE" : "MUTE ALL", all ? "Unmute every app" : "Mute every app",
                  DO_COMMAND, SK_C_MUTE_ALL, -1, all ? 0 : 1, false);
        bool sure = s->confirm_cmd == SK_C_RESET_VOLUMES && s->g[SK_TIME] <= s->confirm_until;
        small_key(s, c, x + 50, by, 34, sure ? "SURE?" : "RESET", "Reset every app to 100%", DO_COMMAND,
                  SK_C_RESET_VOLUMES, -1, 0, sure);
        if (s->g[SK_OTHER_COUNT] > 0)
            small_key(s, c, x + 86, by, 26, "ADD", "Add an application", DO_MENU, MENU_ADD, -1, 0, s->menu == MENU_ADD);
        int device = (int)s->g[SK_DEVICE];
        ui_dropdown(s, c, x + 115, by, 108, s->g[SK_HAS_OUTPUT] != 0 && device >= 0 && device < 16 ? s->device_name[device] : "No output",
                    MENU_DEVICE, -1, "Output device");
        int beat = 0;
        for (int i = 0; i < count; i++) beat += s->a[i][SK_A_PLAYING] != 0 && s->a[i][SK_A_MUTE] == 0;
        int pose = beat && s->g[SK_ANIM] > 0 ? (int)(s->g[SK_TIME] * 5) & 1 : 0;
        static const uint32_t palette[2] = { 0x30c020, 0x000000 };
        g_sprite(c, x + 228, by + 2, dancer[pose], 9, palette);
        g_micro(c, x + 241, by + 1, s->g[SK_CAPTURE] == 2 ? "LIVE" : s->g[SK_CAPTURE] == 1 ? "WAIT" : "IDLE", 0x101028);
        char n[12];
        s_int(n, count, sizeof n);
        s_cat(n, " APPS", sizeof n);
        g_micro(c, x + 241, by + 7, n, 0x101028);
    }
    warning(s, c, x + 16, ly + 2, 243);
}

/* ---------- effects ---------- */

static void effects_title(const SKSkin *s, int app, const char *what, char *out, int size)
{
    s_copy(out, s->app_name[app], 22);
    s_cat(out, " ", size);
    s_cat(out, what, size);
}

static void percent_knob(SKSkin *s, Canvas *c, int cx, int y, int app, int key, double def, const char *name)
{
    char text[10];
    ui_percent(text, s->a[app][key], sizeof text);
    ui_knob(s, c, cx, y, key, app, s->a[app][key], 0, 1, def, false, name, text);
}

static void decimal(char *out, double v, int size)     /* one decimal place */
{
    int tenths = (int)((v < 0 ? -v : v) * 10 + 0.5);
    char number[12];
    s_copy(out, v < 0 && tenths ? "-" : "", size);
    s_int(number, tenths / 10, sizeof number);
    s_cat(out, number, size);
    s_cat(out, ".", size);
    s_int(number, tenths % 10, sizeof number);
    s_cat(out, number, size);
}

static const int eq_frequency[SK_EQ] = { 60, 170, 310, 600, 1000, 3000, 6000, 12000, 14000, 16000 };

static void frequency_text(char *out, double hz, int size)
{
    if (hz >= 1000) {
        if (hz - (int)(hz / 1000) * 1000 < 50) s_int(out, (int)(hz / 1000), size);
        else decimal(out, hz / 1000, size);
        s_cat(out, "K", size);
    } else {
        s_int(out, (int)(hz + 0.5), size);
    }
}

static void equaliser(SKSkin *s, Canvas *c, int x, int y, int app)
{
    char title[64], text[20];
    ui_window(c, x, y, SK_INNER, EQ_H);
    effects_title(s, app, "EQUALIZER", title, sizeof title);
    ui_titlebar(s, c, x, y, SK_INNER, title);
    title_key(s, c, x + 260, y + 3, "X", "Close effects", 0);

    bool on = s->a[app][SK_EQ_ON] != 0, bypass = s->a[app][SK_A_BYPASS] != 0;
    Button b = { .x = x + 8, .y = y + 18, .w = 26, .h = 13, .act = DO_SET_APP, .key = SK_EQ_ON, .app = app,
                 .value = on ? 0 : 1, .label = "ON", .name = "Equaliser power", .lit = on, .led = true };
    ui_button(s, c, b);
    b.x = x + 36; b.w = 36; b.key = SK_A_BYPASS; b.value = bypass ? 0 : 1; b.label = "BYPASS";
    b.name = "Bypass all effects"; b.lit = bypass; b.led = false;
    ui_button(s, c, b);

    ui_well(c, x + 78, y + 17, 143, 19, 0x000018);
    for (int i = 1; i < 143 - 2; i += 2) g_pixel(c, x + 78 + i, y + 26, 0x3050a0);
    int previous = -1;
    for (int i = 0; i < 141; i++) {
        float db = s->curve[i * (SK_CURVE - 1) / 140];
        if (db > 18) db = 18;
        if (db < -18) db = -18;
        int py = y + 26 - (int)(db * 8.0f / 18.0f);
        uint32_t color = db > 6 ? 0xff5030 : db < -6 ? 0x30a0ff : 0x60ff60;
        g_line(c, x + 79 + i, previous < 0 ? py : previous, x + 79 + i, py, color);
        previous = py;
    }
    small_key(s, c, x + 225, y + 20, 42, "PRESETS", "Equaliser presets", DO_MENU, MENU_EQ_PRESETS, app, 0,
              s->menu == MENU_EQ_PRESETS);

    int top = y + 40, h = 60;
    g_micro(c, x + 27, top + 2, "+12", 0x101028);
    g_micro(c, x + 31, top + h / 2 - 2, "0", 0x101028);
    g_micro(c, x + 27, top + h - 7, "-12", 0x101028);
    ui_percent(text, 0, sizeof text);
    decimal(text, s->a[app][SK_EQ_PRE], sizeof text);
    s_cat(text, "dB", sizeof text);
    ui_slider(s, c, x + 9, top, 13, h, SK_EQ_PRE, app, s->a[app][SK_EQ_PRE], -12, 12, 0, false, "Preamp", text);
    ui_paint_vslider(c, x + 9, top, h, (s->a[app][SK_EQ_PRE] + 12) / 24);
    g_micro(c, x + 7, top + h + 3, "PREAMP", 0x101028);
    for (int i = 0; i < SK_EQ; i++) {
        int bx = x + 47 + i * 22;
        double gain = s->a[app][SK_EQ_GAIN0 + i];
        char name[24], freq[10];
        frequency_text(freq, s->a[app][SK_EQ_FREQ0 + i], sizeof freq);
        s_copy(name, freq, sizeof name);
        s_cat(name, " Hz gain", sizeof name);
        decimal(text, gain, sizeof text);
        s_cat(text, "dB", sizeof text);
        ui_slider(s, c, bx, top, 13, h, SK_EQ_GAIN0 + i, app, gain, -12, 12, 0, false, name, text);
        ui_paint_vslider(c, bx, top, h, (gain + 12) / 24);
        int w = g_micro_width(freq);
        Widget *label = ui_add(s, W_BUTTON, bx - 3, top + h + 1, 19, 9, DO_BAND, 0, -1, 0, name);
        label->id = ui_id(s, W_BUTTON, DO_BAND, i, -1, 99);
        label->focusable = 0;
        if (i == s->eq_band) g_fill(c, bx + 6 - w / 2 - 2, top + h + 2, w + 4, 7, 0x001040);
        g_micro(c, bx + 7 - w / 2 - 1, top + h + 3, freq, i == s->eq_band ? 0x60ff60 : 0x101028);
    }
    /* Touching a band selects it for the frequency and width controls below. */
    for (int i = 0; i < SK_EQ; i++) {
        int bx = x + 47 + i * 22;
        if (s->active_id != 0 && s->mouse_x >= bx - 3 && s->mouse_x < bx + 16 && s->mouse_y >= top && s->mouse_y < top + h + 10)
            s->eq_band = i;
        for (int w = 0; w < s->widget_count; w++)
            if (s->widgets[w].id == s->focus_id && s->widgets[w].key == SK_EQ_GAIN0 + i) s->eq_band = i;
    }

    int band = s->eq_band < 0 || s->eq_band >= SK_EQ ? 0 : s->eq_band;
    double freq = s->a[app][SK_EQ_FREQ0 + band], q = s->a[app][SK_EQ_Q0 + band];
    int fy = y + 116;
    g_micro(c, x + 8, fy + 2, "FREQ", 0x101028);
    frequency_text(text, freq, sizeof text);
    ui_slider(s, c, x + 26, fy, 62, 9, SK_EQ_FREQ0 + band, app, freq, 20, 18000, eq_frequency[band], true, "Band frequency", text);
    ui_paint_hslider(c, x + 26, fy, 62, ui_position(freq, 20, 18000, true), 1);
    g_micro(c, x + 96, fy + 2, "WIDTH", 0x101028);
    decimal(text, q, sizeof text);
    ui_slider(s, c, x + 118, fy, 56, 9, SK_EQ_Q0 + band, app, q, 0.3, 8, 1.2, true, "Band width", text);
    ui_paint_hslider(c, x + 118, fy, 56, ui_position(q, 0.3, 8, true), 1);
    g_micro(c, x + 184, fy + 2, "WET", 0x101028);
    ui_percent(text, s->a[app][SK_EQ_MIX], sizeof text);
    ui_slider(s, c, x + 199, fy, 66, 9, SK_EQ_MIX, app, s->a[app][SK_EQ_MIX], 0, 1, 1, false, "Equaliser mix", text);
    ui_paint_hslider(c, x + 199, fy, 66, s->a[app][SK_EQ_MIX], 1);
}

static void rack(SKSkin *s, Canvas *c, int x, int y, int app)
{
    static const char *const tabs[3] = { "REVERB", "DELAY", "DISTORT" };
    static const char *const shortname[4] = { "EQ", "REV", "DLY", "DST" };
    static const int power[4] = { SK_EQ_ON, SK_RV_ON, SK_DL_ON, SK_DS_ON };
    char title[64], text[20];
    ui_window(c, x, y, SK_INNER, RACK_H);
    effects_title(s, app, "EFFECTS", title, sizeof title);
    ui_titlebar(s, c, x, y, SK_INNER, title);

    int tab = s->fx_tab < 0 || s->fx_tab > 2 ? 0 : s->fx_tab;
    bool bypass = s->a[app][SK_A_BYPASS] != 0;
    for (int i = 0; i < 3; i++) {
        Button b = { .x = x + 7 + i * 52, .y = y + 17, .w = 51, .h = 14, .act = DO_TAB, .app = -1, .value = i,
                     .label = tabs[i], .name = tabs[i] };
        ui_add(s, W_BUTTON, b.x, b.y, b.w, b.h, DO_TAB, 0, -1, i, tabs[i]);
        g_frame(c, b.x, b.y, b.w, b.h, 0x14141e);
        g_fill(c, b.x + 1, b.y + 1, b.w - 2, b.h - (i == tab ? 1 : 2), i == tab ? 0xd0d2de : 0x8c90a6);
        g_bevel(c, b.x + 1, b.y + 1, b.w - 2, b.h - (i == tab ? 0 : 2), 0xffffff, 0x54586c);
        ui_led(c, b.x + 6, b.y + 5, s->a[app][power[i + 1]] != 0, 0x30ff50);
        g_micro(c, b.x + 14, b.y + 5, tabs[i], 0x101028);
    }
    bool on = s->a[app][power[tab + 1]] != 0;
    Button toggle = { .x = x + 216, .y = y + 17, .w = 51, .h = 14, .act = DO_SET_APP, .key = power[tab + 1],
                      .app = app, .value = on ? 0 : 1, .label = on ? "ON" : "OFF", .name = tabs[tab], .lit = on,
                      .led = true };
    ui_button(s, c, toggle);
    ui_well(c, x + 6, y + 31, 263, 61, 0xb0b4c6);
    g_brushed(c, x + 7, y + 32, 261, 59, 0xc0c3d2);

    int ky = y + 37;
    if (tab == 0) {
        percent_knob(s, c, x + 36, ky, app, SK_RV_ROOM, 0.5, "ROOM");
        double decay = s->a[app][SK_RV_DECAY];
        decimal(text, decay, sizeof text); s_cat(text, "S", sizeof text);
        ui_knob(s, c, x + 87, ky, SK_RV_DECAY, app, decay, 0.2, 10, 1.8, true, "DECAY", text);
        percent_knob(s, c, x + 138, ky, app, SK_RV_DAMP, 0.4, "DAMPING");
        s_int(text, (int)(s->a[app][SK_RV_PRE] + 0.5), sizeof text); s_cat(text, "MS", sizeof text);
        ui_knob(s, c, x + 189, ky, SK_RV_PRE, app, s->a[app][SK_RV_PRE], 0, 200, 20, false, "PRE-DELAY", text);
        percent_knob(s, c, x + 240, ky, app, SK_RV_MIX, 0.25, "WET");
    } else if (tab == 1) {
        static const double beats[5] = { 1, 0.75, 0.5, 1.0 / 3, 0.25 };
        static const char *const names[5] = { "1/4", "1/8.", "1/8", "1/8T", "1/16" };
        bool sync = s->a[app][SK_DL_SYNC] != 0;
        int division = (int)s->a[app][SK_DL_DIVISION];
        if (division < 0 || division > 4) division = 0;
        ui_check(s, c, x + 13, y + 38, "Sync", SK_DL_SYNC, sync, false);
        Widget *check = &s->widgets[s->widget_count - 1];
        check->act = DO_SET_APP; check->app = app;
        if (sync) ui_dropdown(s, c, x + 12, y + 52, 40, names[division], MENU_DIVISION, app, "Note length");
        double ms = sync && s->a[app][SK_DL_BPM] > 0 ? 60000 / s->a[app][SK_DL_BPM] * beats[division] : s->a[app][SK_DL_TIME];
        if (ms > 2000) ms = 2000;
        ui_well(c, x + 10, y + 70, 46, 17, 0x001028);
        char readout[12];
        s_int(readout, (int)(ms + 0.5), sizeof readout);
        g_caps(c, x + 13, y + 75, readout, 0xffa030);
        g_micro(c, x + 44, y + 76, "MS", 0xffa030);
        if (sync) {
            s_int(text, (int)(s->a[app][SK_DL_BPM] + 0.5), sizeof text);
            ui_knob(s, c, x + 92, ky, SK_DL_BPM, app, s->a[app][SK_DL_BPM], 40, 240, 120, false, "BPM", text);
        } else {
            s_int(text, (int)(ms + 0.5), sizeof text); s_cat(text, "MS", sizeof text);
            ui_knob(s, c, x + 92, ky, SK_DL_TIME, app, s->a[app][SK_DL_TIME], 20, 2000, 320, true, "TIME", text);
        }
        ui_percent(text, s->a[app][SK_DL_FEEDBACK], sizeof text);
        ui_knob(s, c, x + 160, ky, SK_DL_FEEDBACK, app, s->a[app][SK_DL_FEEDBACK], 0, 0.95, 0.35, false, "FEEDBACK", text);
        percent_knob(s, c, x + 228, ky, app, SK_DL_MIX, 0.25, "WET");
    } else {
        static const char *const modes[4] = { "WARM", "CLIP", "FOLD", "CRUSH" };
        for (int i = 0; i < 4; i++) {
            Button m = { .x = x + 11, .y = y + 35 + i * 14, .w = 44, .h = 13, .act = DO_SET_APP, .key = SK_DS_MODE,
                         .app = app, .value = i, .label = modes[i], .name = modes[i], .led = true,
                         .lit = (int)s->a[app][SK_DS_MODE] == i, .led_color = 0xff4060 };
            ui_button(s, c, m);
        }
        percent_knob(s, c, x + 87, ky, app, SK_DS_DRIVE, 0.35, "DRIVE");
        percent_knob(s, c, x + 138, ky, app, SK_DS_TONE, 0.6, "TONE");
        percent_knob(s, c, x + 189, ky, app, SK_DS_LEVEL, 0.7, "OUTPUT");
        percent_knob(s, c, x + 240, ky, app, SK_DS_MIX, 1, "WET");
    }

    /* the chain, in the order the sound passes through it */
    g_micro(c, x + 8, y + 99, "CHAIN", 0x101028);
    int selected = s->chain_sel >= 0 && s->chain_sel < 4 ? s->chain_sel : 0;
    for (int slot = 0; slot < 4; slot++) {
        int kind = (int)s->a[app][SK_A_ORDER0 + slot];
        if (kind < 0 || kind > 3) kind = slot;
        int bx = x + 31 + slot * 43;
        Widget *w = ui_add(s, W_BUTTON, bx, y + 95, 36, 13, DO_BAND, 0, -1, kind, shortname[kind]);
        w->id = ui_id(s, W_BUTTON, DO_BAND, kind, -1, 7);
        ui_well(c, bx, y + 95, 36, 13, kind == selected ? 0x001880 : 0x101828);
        ui_led(c, bx + 3, y + 99, s->a[app][power[kind]] != 0 && !bypass, 0x30ff50);
        g_micro(c, bx + 11, y + 99, shortname[kind], kind == selected ? 0xffffff : 0x80a0c0);
        if (slot < 3) g_micro(c, bx + 38, y + 99, ">", 0x101028);
    }
    small_key(s, c, x + 210, y + 95, 27, "<", "Move selected effect earlier", DO_COMMAND, SK_C_MOVE_EFFECT_UP, app, selected, false);
    small_key(s, c, x + 240, y + 95, 27, ">", "Move selected effect later", DO_COMMAND, SK_C_MOVE_EFFECT_DOWN, app, selected, false);

    int by = y + 112;
    small_key(s, c, x + 8, by, 46, "PRESETS", "Effect presets", DO_MENU, MENU_PRESETS, app, 0, s->menu == MENU_PRESETS);
    small_key(s, c, x + 57, by, 30, "SAVE", "Save this rack as a preset", DO_COMMAND, SK_C_SAVE_PRESET, app, 0, false);
    small_key(s, c, x + 90, by, 58, "RESET THIS", "Reset this effect", DO_COMMAND, SK_C_RESET_EFFECT, app, tab + 1, false);
    small_key(s, c, x + 151, by, 34, "RST EQ", "Reset the equaliser", DO_COMMAND, SK_C_RESET_EFFECT, app, 0, false);
    small_key(s, c, x + 188, by, 40, "CLEAR", "Reset the whole rack", DO_COMMAND, SK_C_RESET_RACK, app, 0, false);
    bool active = s->a[app][SK_A_FX_ACTIVE] != 0;
    ui_well(c, x + 231, by, 36, 13, 0x001028);
    g_micro(c, x + 235, by + 4, bypass ? "BYPASS" : active ? "ACTIVE" : "  DRY", active ? 0x60ff60 : 0x6080a0);
}

/* ---------- options ---------- */

static void trackbar(SKSkin *s, Canvas *c, int y, int x, const char *label, int key, double lo, double hi, double def)
{
    double v = s->g[key];
    char text[10];
    ui_percent(text, ui_position(v, lo, hi, false), sizeof text);
    g_text(c, x + 12, y + 1, label, 0x000000);
    ui_slider(s, c, x + 112, y, 140, 9, key, -1, v, lo, hi, def, false, label, text);
    ui_paint_hslider(c, x + 112, y, 140, ui_position(v, lo, hi, false), 2);
}

static void win_button(SKSkin *s, Canvas *c, int x, int y, int w, const char *label, int act, int key, double value, bool down)
{
    Widget *widget = ui_add(s, W_BUTTON, x, y, w, 13, act, key, -1, value, label);
    bool pressed = ui_pressed(s, widget) || down;
    g_frame(c, x, y, w, 13, 0x000000);
    g_fill(c, x + 1, y + 1, w - 2, 11, 0xd4d0c8);
    g_bevel(c, x + 1, y + 1, w - 2, 11, pressed ? 0x808080 : 0xffffff, pressed ? 0xffffff : 0x808080);
    g_text(c, x + (w - g_text_width(label)) / 2 + pressed, y + 3 + pressed, label, 0x000000);
}

static void options(SKSkin *s, Canvas *c, int x, int y)
{
    static const char *const tabs[4] = { "Looks", "Movement", "Audio", "General" };
    ui_add(s, W_BLOCK, x, y, SK_INNER, OPTIONS_H, DO_NOTHING, 0, -1, 0, "Options");
    g_fill(c, x, y, SK_INNER, OPTIONS_H, 0xd4d0c8);
    g_frame(c, x, y, SK_INNER, OPTIONS_H, 0x000000);
    g_bevel(c, x + 1, y + 1, SK_INNER - 2, OPTIONS_H - 2, 0xffffff, 0x808080);
    windows_title(s, c, x + 3, y + 3, SK_INNER - 6, "Volume Mixer Options");
    win_button(s, c, x + SK_INNER - 16, y + 4, 11, "x", DO_CLOSE_OPTIONS, 0, 0, false);

    int tab = s->option_tab < 0 || s->option_tab > 3 ? 0 : s->option_tab;
    int tx = x + 7;
    for (int i = 0; i < 4; i++) {
        int w = g_text_width(tabs[i]) + 14, up = i == tab ? 2 : 0;
        ui_add(s, W_BUTTON, tx, y + 20, w, 14, DO_OPTION_TAB, 0, -1, i, tabs[i]);
        g_fill(c, tx, y + 22 - up, w, 12 + up, 0xd4d0c8);
        g_fill(c, tx + 1, y + 21 - up, w - 2, 1, 0xffffff);
        g_fill(c, tx, y + 22 - up, 1, 12 + up, 0xffffff);
        g_fill(c, tx + w - 1, y + 22 - up, 1, 12 + up, 0x404040);
        g_text(c, tx + 7, y + 25 - up, tabs[i], 0x000000);
        tx += w;
    }
    g_fill(c, x + 5, y + 34, SK_INNER - 10, 1, 0xffffff);

    int ry = y + 42;
    bool reduce = s->g[SK_REDUCE_MOTION] != 0;
    if (tab == 0) {
        g_text(c, x + 12, ry + 3, "Background", 0x000000);
        int bg = (int)s->g[SK_BACKGROUND];
        ui_dropdown(s, c, x + 117, ry, 110, bg == 1 ? "My picture" : bg == 2 ? "None" : "Blue sky", MENU_BACKGROUND, -1, "Background");
        ry += 18;
        win_button(s, c, x + 10, ry, 94, "Choose picture...", DO_COMMAND, SK_C_CHOOSE_PICTURE, 0, false);
        win_button(s, c, x + 108, ry, 66, "Restore sky", DO_COMMAND, SK_C_RESTORE_BACKGROUND, 0, false);
        win_button(s, c, x + 180, ry, 36, "Fill", DO_SET, SK_BG_FIT, 0, s->g[SK_BG_FIT] == 0);
        win_button(s, c, x + 218, ry, 36, "Fit", DO_SET, SK_BG_FIT, 1, s->g[SK_BG_FIT] == 1);
        ry += 18; trackbar(s, c, ry, x, "Position across", SK_BG_X, -1, 1, 0);
        ry += 13; trackbar(s, c, ry, x, "Position down", SK_BG_Y, -1, 1, 0);
        ry += 13; trackbar(s, c, ry, x, "Dimming", SK_BG_DIM, 0, 0.75, 0);
        ry += 17;
        g_text(c, x + 12, ry + 3, "Player size", 0x000000);
        int size = (int)s->g[SK_SIZE];
        ui_dropdown(s, c, x + 117, ry, 110, size == 0 ? "Normal" : size == 1 ? "Large (x1.5)" : "Double size", MENU_SIZE, -1, "Player size");
        ry += 19; ui_check(s, c, x + 12, ry, "Visualisers", SK_VISUALISERS, s->g[SK_VISUALISERS] != 0, false);
        ry += 14; ui_check(s, c, x + 12, ry, "Animate apps I haven't changed", SK_LISTEN_ALL, s->g[SK_LISTEN_ALL] != 0, s->g[SK_VISUALISERS] == 0);
        g_text(c, x + 25, ry + 11, "(macOS shows its recording light)", 0x606060);
    } else if (tab == 1) {
        g_text(c, x + 12, ry + 3, "Window", 0x000000);
        int mode = (int)s->g[SK_MOVE_MODE];
        ui_dropdown(s, c, x + 117, ry, 110, mode == 0 ? "Bounce around" : mode == 1 ? "Float when thrown" : "Stay put", MENU_MOVE, -1, "Window movement");
        ry += 19; ui_check(s, c, x + 12, ry, "Bounce when the mixer opens", SK_BOUNCE_ON_OPEN, s->g[SK_BOUNCE_ON_OPEN] != 0, reduce);
        ry += 14; ui_check(s, c, x + 12, ry, "Floaty \"on ice\" movement when dragged", SK_FLOATY, s->g[SK_FLOATY] != 0, reduce);
        ry += 14; ui_check(s, c, x + 12, ry, "Hold still under the pointer", SK_HOLD, s->g[SK_HOLD] != 0, reduce);
        ry += 18; trackbar(s, c, ry, x, "Movement speed", SK_MOVE_INTENSITY, 0, 1, 0.45);
        ry += 15; trackbar(s, c, ry, x, "Animation amount", SK_ANIM_INTENSITY, 0, 1, 1);
        ry += 18; ui_check(s, c, x + 12, ry, "Pixel fireworks", SK_FIREWORKS, s->g[SK_FIREWORKS] != 0, reduce);
        ry += 14; ui_check(s, c, x + 12, ry, "Click sparks", SK_SPARKS, s->g[SK_SPARKS] != 0, reduce);
        if (reduce) g_text(c, x + 12, ry + 18, "Reduce Motion is on in macOS.", 0x800000);
    } else if (tab == 2) {
        g_text(c, x + 12, ry + 3, "Output", 0x000000);
        int device = (int)s->g[SK_DEVICE];
        ui_dropdown(s, c, x + 62, ry, 195, device >= 0 && device < 16 ? s->device_name[device] : "No output", MENU_DEVICE, -1, "Output device");
        ry += 19; ui_check(s, c, x + 12, ry, "Remember app volumes", SK_REMEMBER_VOLUMES, s->g[SK_REMEMBER_VOLUMES] != 0, false);
        ry += 13; ui_check(s, c, x + 12, ry, "Remember app effects", SK_REMEMBER_EFFECTS, s->g[SK_REMEMBER_EFFECTS] != 0, false);
        ry += 13; ui_check(s, c, x + 12, ry, "Add new apps automatically", SK_AUTO_ADD, s->g[SK_AUTO_ADD] != 0, false);
        ry += 16;
        bool sure_v = s->confirm_cmd == SK_C_RESET_VOLUMES && s->g[SK_TIME] <= s->confirm_until;
        bool sure_e = s->confirm_cmd == SK_C_RESET_ALL_EFFECTS && s->g[SK_TIME] <= s->confirm_until;
        win_button(s, c, x + 12, ry, 118, sure_v ? "Click again to reset" : "Reset all volumes", DO_COMMAND, SK_C_RESET_VOLUMES, 0, false);
        win_button(s, c, x + 136, ry, 118, sure_e ? "Click again to reset" : "Reset all effects", DO_COMMAND, SK_C_RESET_ALL_EFFECTS, 0, false);
        ry += 17;
        win_button(s, c, x + 10, ry, 66, "Audio test", DO_COMMAND, SK_C_AUDIO_TEST, 0, s->g[SK_TESTING] != 0);
        win_button(s, c, x + 79, ry, 106, "Copy diagnostics", DO_COMMAND, SK_C_COPY_DIAGNOSTICS, 0, false);
        win_button(s, c, x + 188, ry, 68, "Privacy...", DO_COMMAND, SK_C_PRIVACY, 0, false);
        ry += 17;
        int capture = (int)s->g[SK_CAPTURE];
        g_text(c, x + 12, ry, capture == 2 ? "App audio access: working" : capture == 3 ? "App audio access: BLOCKED"
               : capture == 1 ? "App audio access: checking..." : "App audio access: not in use", 0x000000);
        ui_well(c, x + 10, ry + 10, 254, 34, 0xffffff);
        wrap_text(c, x + 14, ry + 14, 244, s->message[0] ? s->message : "No driver needed: this uses audio taps built into macOS.", 0x000000);
    } else {
        ui_check(s, c, x + 12, ry, "Launch at login", SK_LOGIN, s->g[SK_LOGIN] != 0, false);
        ry += 14; ui_check(s, c, x + 12, ry, "Start minimised to the menu bar", SK_START_MINIMISED, s->g[SK_START_MINIMISED] != 0, false);
        ry += 20; win_button(s, c, x + 12, ry, 110, "Reset looks", DO_COMMAND, SK_C_RESET_LOOKS, 0, false);
        ry += 17; win_button(s, c, x + 12, ry, 110, "Quit Volume Mixer", DO_COMMAND, SK_C_QUIT, 0, false);
        ry += 26;
        wrap_text(c, x + 12, ry, 250, s->message, 0x800000);
        g_text(c, x + 12, y + OPTIONS_H - 22, "Volume Mixer 2.0 - no kernel extensions,", 0x606060);
        g_text(c, x + 12, y + OPTIONS_H - 12, "no virtual audio driver.", 0x606060);
    }
}

/* The outline that used to fly from a button to the window it opened. */
static void zoom(SKSkin *s, Canvas *c, int x, int y, int w, int h)
{
    double age = s->g[SK_TIME] - s->zoom_start;
    if (s->g[SK_ANIM] <= 0 || age < 0 || age >= 0.24) return;
    int step = (int)(age / 0.04) + 1;
    for (int ghost = 0; ghost < 3; ghost++) {
        int k = step - ghost;
        if (k < 0) break;
        int gx = s->zoom_x + (x - s->zoom_x) * k / 6, gy = s->zoom_y + (y - s->zoom_y) * k / 6;
        int gw = w * k / 6, gh = h * k / 6;
        if (gw < 2 || gh < 2) continue;
        g_frame(c, gx, gy, gw, gh, 0x000000);
        g_dotted(c, gx + 1, gy + 1, gw - 2, gh - 2, 0xffffff);
    }
}

void screens_draw(SKSkin *s, Canvas *c)
{
    int m = margin(s), x = m, y = m;
    if (s->g[SK_COMPACT] != 0) {
        ui_window(c, x, y, SK_INNER, sk_height(s));
        mixer(s, c, x, 0, true);
        int my = mixer_height(s);
        g_micro(c, 8, my + 5, "OUTPUT", 0x101028);
        char percent[10];
        ui_percent(percent, s->g[SK_MASTER], sizeof percent);
        bool muted = s->g[SK_MASTER_MUTE] != 0;
        if (s->g[SK_HAS_VOLUME] != 0) {
            ui_slider(s, c, 36, my + 3, 196, 9, SK_MASTER, -1, s->g[SK_MASTER], 0, 1, 1, false, "Output volume", percent);
            ui_paint_hslider(c, 36, my + 3, 196, s->g[SK_MASTER], 0);
        }
        small_key(s, c, 238, my + 2, 30, "<)", muted ? "Unmute output" : "Mute output", DO_SET,
                  SK_MASTER_MUTE, -1, muted ? 0 : 1, muted);
        int device = (int)s->g[SK_DEVICE];
        ui_dropdown(s, c, 6, my + 18, 263, device >= 0 && device < 16 ? s->device_name[device] : "No output", MENU_DEVICE, -1, "Output device");
        return;
    }
    head(s, c, x, y);
    y += SK_HEAD_H;
    int app = sk_open_app(s);
    if (s->options) {
        options(s, c, x, y);
        zoom(s, c, x, y, SK_INNER, OPTIONS_H);
    } else if (app >= 0) {
        ui_window(c, x, y, SK_INNER, 14);      /* the list, rolled up like a window blind */
        ui_titlebar(s, c, x, y, SK_INNER, "APPLICATIONS");
        title_key(s, c, x + 260, y + 3, "+", "Back to the application list", 1);
        equaliser(s, c, x, y + 14, app);
        rack(s, c, x, y + 14 + EQ_H, app);
        zoom(s, c, x, y + 14, SK_INNER, EQ_H + RACK_H);
    } else {
        mixer(s, c, x, y, false);
    }
}

void sk_render(SKSkin *s, uint8_t *rgba)
{
    Canvas c = { rgba, sk_width(s), sk_height(s), 0, 0, 0, 0 };
    c.cx1 = c.w;
    c.cy1 = c.h;
    for (int i = 0; i < c.w * c.h * 4; i++) rgba[i] = 0;
    if (s->open_uid >= 0 && sk_open_app(s) < 0) s->open_uid = -1;
    s->widget_count = 0;
    screens_draw(s, &c);
    ui_draw_menu(s, &c);
    ui_draw_tooltip(s, &c);
    for (int i = 0; i < s->widget_count; i++) {      /* keyboard focus, marked as Windows did */
        const Widget *w = &s->widgets[i];
        if (w->id == s->focus_id && w->focusable && w->role != SK_ROLE_MENUITEM) {
            g_dotted(&c, w->x - 1, w->y - 1, w->w + 2, w->h + 2, 0xffffff);
            g_dotted(&c, w->x, w->y - 1, w->w + 2, w->h + 2, 0x000000);
        }
    }
}
