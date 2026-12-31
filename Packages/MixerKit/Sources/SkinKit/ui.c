#include "internal.h"

size_t sk_size(void) { return sizeof(SKSkin); }

SKSkin *sk_init(void *memory)
{
    SKSkin *s = memory;
    for (size_t i = 0; i < sizeof *s; i++) ((volatile uint8_t *)memory)[i] = 0;
    s->open_uid = -1;
    s->eq_band = 4;
    s->mouse_x = s->mouse_y = -1;
    s->zoom_start = -10;
    s->g[SK_ANIM] = 1;
    s->g[SK_SIZE] = 2;
    return s;
}

/* ---------- the host describes the mixer ---------- */

static double sane(double v) { return v >= -1e12 && v <= 1e12 ? v : 0; }

void sk_set(SKSkin *s, int key, double value)
{
    if (key >= 0 && key < SK_GLOBAL_KEYS) s->g[key] = sane(value);
}

void sk_set_app(SKSkin *s, int app, int key, double value)
{
    if (app >= 0 && app < SK_MAX_APPS && key >= 0 && key < SK_APP_KEYS) s->a[app][key] = sane(value);
}

double sk_get_app(const SKSkin *s, int app, int key)
{
    return app >= 0 && app < SK_MAX_APPS && key >= 0 && key < SK_APP_KEYS ? s->a[app][key] : 0;
}

void sk_set_text(SKSkin *s, int kind, int index, const char *utf8)
{
    if (index < 0) return;
    switch (kind) {
    case SK_T_APP: if (index < SK_MAX_APPS) s_copy(s->app_name[index], utf8, SK_NAME); break;
    case SK_T_OTHER: if (index < SK_MAX_APPS) s_copy(s->other_name[index], utf8, SK_NAME); break;
    case SK_T_DEVICE: if (index < 16) s_copy(s->device_name[index], utf8, SK_NAME); break;
    case SK_T_USER_PRESET: if (index < 16) s_copy(s->user_preset[index], utf8, SK_NAME); break;
    case SK_T_EQ_PRESET: if (index < 12) s_copy(s->eq_preset[index], utf8, SK_NAME); break;
    case SK_T_FACTORY_PRESET: if (index < 8) s_copy(s->factory_preset[index], utf8, SK_NAME); break;
    case SK_T_MESSAGE: s_copy(s->message, utf8, (int)sizeof s->message); break;
    case SK_T_ERROR: s_copy(s->error, utf8, (int)sizeof s->error); break;
    default: break;
    }
}

static float unit_or_zero(float v) { return v >= 0 ? v > 1 ? 1 : v : 0; }

void sk_set_bands(SKSkin *s, int app, const float *bands)
{
    int row = app < 0 ? SK_MAX_APPS : app;
    if (row > SK_MAX_APPS) return;
    for (int i = 0; i < SK_BANDS; i++) s->bands[row][i] = unit_or_zero(bands[i]);
}

void sk_set_curve(SKSkin *s, const float *decibels)
{
    for (int i = 0; i < SK_CURVE; i++) s->curve[i] = (float)sane(decibels[i]);
}

void sk_set_icon(SKSkin *s, int app, const uint8_t *rgba16)
{
    if (app < 0 || app >= SK_MAX_APPS) return;
    s->has_icon[app] = rgba16 != NULL;
    if (rgba16 != NULL)
        for (int i = 0; i < 16 * 16 * 4; i++) s->icon[app][i] = rgba16[i];
}

int sk_open_app(const SKSkin *s) { return ui_app_index(s, s->open_uid); }

void sk_show_options(SKSkin *s, bool show)
{
    s->options = show;
    s->menu = MENU_NONE;
}

int ui_app_index(const SKSkin *s, double uid)
{
    int count = (int)s->g[SK_APP_COUNT];
    for (int i = 0; i < count && i < SK_MAX_APPS; i++)
        if (s->a[i][SK_A_UID] == uid) return i;
    return -1;
}

/* ---------- actions ---------- */

void ui_emit(SKSkin *s, int type, int key, int app, double value)
{
    /* A drag reports many values; only the newest matters. */
    if (s->action_count > 0 && (type == SK_ACT_SET || type == SK_ACT_SET_APP)) {
        SKAction *last = &s->actions[(s->action_head + s->action_count - 1) % SK_MAX_ACTIONS];
        if (last->type == type && last->key == key && last->app == app) { last->value = value; goto local; }
    }
    if (s->action_count == SK_MAX_ACTIONS) return;
    s->actions[(s->action_head + s->action_count++) % SK_MAX_ACTIONS] = (SKAction){ type, key, app, value };
local:
    if (type == SK_ACT_SET) sk_set(s, key, value);
    if (type == SK_ACT_SET_APP) sk_set_app(s, app, key, value);
}

bool sk_next_action(SKSkin *s, SKAction *out)
{
    if (s->action_count == 0) return false;
    *out = s->actions[s->action_head];
    s->action_head = (s->action_head + 1) % SK_MAX_ACTIONS;
    s->action_count--;
    return true;
}

/* ---------- widgets ---------- */

uint32_t ui_id(const SKSkin *s, int type, int act, int key, int app, double extra)
{
    uint32_t h = 2166136261u;
    uint32_t parts[5] = { (uint32_t)type, (uint32_t)act, (uint32_t)key,
                          app >= 0 ? (uint32_t)(int)s->a[app][SK_A_UID] : 0xffffffffu, (uint32_t)(int)(extra * 16) };
    for (int i = 0; i < 5; i++) { h ^= parts[i]; h *= 16777619u; }
    return h ? h : 1;
}

Widget *ui_add(SKSkin *s, int type, int x, int y, int w, int h, int act, int key, int app, double value, const char *label)
{
    static Widget overflow;
    Widget *out = s->widget_count < SK_MAX_WIDGETS ? &s->widgets[s->widget_count++] : &overflow;
    out->x = x; out->y = y; out->w = w; out->h = h;
    out->type = (uint8_t)type;
    out->role = type == W_BUTTON ? SK_ROLE_BUTTON : SK_ROLE_SLIDER;
    out->logarithmic = 0;
    out->focusable = type != W_DRAG && type != W_BLOCK;
    out->act = act; out->key = key; out->app = app;
    out->value = value; out->lo = 0; out->hi = 1; out->def = value;
    out->id = ui_id(s, type, act, key, app, type == W_BUTTON ? value : 0);
    s_copy(out->label, label, SK_NAME);
    out->text[0] = 0;
    return out;
}

static bool inside(const Widget *w, int x, int y) { return x >= w->x && y >= w->y && x < w->x + w->w && y < w->y + w->h; }

bool ui_pressed(const SKSkin *s, const Widget *w) { return s->active_id == w->id && s->pressed_inside; }

void ui_led(Canvas *c, int x, int y, bool on, uint32_t rgb)
{
    g_fill(c, x, y, 4, 4, 0x101018);
    g_fill(c, x + 1, y + 1, 2, 2, on ? rgb : g_mix(rgb, 0x101018, 190));
    if (on) g_pixel(c, x + 1, y + 1, g_mix(rgb, 0xffffff, 190));
}

/* A hard-edged plastic key. */
static void key_face(Canvas *c, int x, int y, int w, int h, bool down, bool lit)
{
    g_frame(c, x, y, w, h, 0x14141e);
    if (down || lit) g_dither(c, x + 1, y + 1, w - 2, h - 2, 0x808498, 0xb4b8c8);
    else g_dither(c, x + 1, y + 1, w - 2, h - 2, 0xf0f2f8, 0x9ca0b4);
    g_bevel(c, x + 1, y + 1, w - 2, h - 2, down || lit ? 0x4c5068 : 0xffffff, down || lit ? 0xe8eaf4 : 0x565a70);
}

void ui_button(SKSkin *s, Canvas *c, Button b)
{
    Widget *w = ui_add(s, b.disabled ? W_BLOCK : W_BUTTON, b.x, b.y, b.w, b.h, b.act, b.key, b.app, b.value,
                       b.name != NULL ? b.name : b.label);
    w->def = b.tip ? 1 : 0;
    if (b.lit) s_copy(w->text, "On", sizeof w->text);
    bool down = ui_pressed(s, w);
    key_face(c, b.x, b.y, b.w, b.h, down, b.lit);
    if (b.label[0] == '<' && b.label[1] == ')') {      /* a loudspeaker, crossed out when muted */
        static const char *const speaker[7] = { "...a....", "..aa..a.", "aaaa...a", "aaaa.a.a", "aaaa...a", "..aa..a.", "...a...." };
        static const char *const muted[7] = { "...a....", "..aa....", "aaaab..b", "aaaa.bb.", "aaaa.bb.", "..aab..b", "...a...." };
        static const uint32_t palette[2] = { 0x101028, 0xc00020 };
        g_sprite(c, b.x + (b.w - 8) / 2 + (down || b.lit), b.y + (b.h - 7) / 2 + (down || b.lit), b.lit ? muted : speaker, 7, palette);
        return;
    }
    int text = g_micro_width(b.label);
    int left = b.x + (b.w - text - (b.led ? 6 : 0)) / 2 + (down || b.lit ? 1 : 0);
    int top = b.y + (b.h - 5) / 2 + (down || b.lit ? 1 : 0);
    if (b.led) { ui_led(c, left, top, b.lit, b.led_color ? b.led_color : 0x30ff50); left += 6; }
    g_micro(c, left, top, b.label, b.disabled ? 0x777b90 : 0x101028);
}

/* The square white box every program of the period had. */
void ui_check(SKSkin *s, Canvas *c, int x, int y, const char *label, int key, bool on, bool disabled)
{
    Widget *w = ui_add(s, disabled ? W_BLOCK : W_BUTTON, x, y, 13 + g_text_width(label), 10, DO_SET, key, -1, on ? 0 : 1, label);
    w->role = SK_ROLE_CHECKBOX;
    w->id = ui_id(s, W_BUTTON, DO_SET, key, -1, 0);
    s_copy(w->text, on ? "On" : "Off", sizeof w->text);
    g_fill(c, x, y, 9, 9, disabled ? 0xc0c0c0 : 0xffffff);
    g_bevel(c, x, y, 9, 9, 0x707070, 0xffffff);
    g_bevel(c, x + 1, y + 1, 7, 7, 0x202020, 0xd4d0c8);
    if (on) {
        uint32_t ink = disabled ? 0x808080 : 0x000000;
        for (int i = 0; i < 2; i++) {
            g_line(c, x + 2, y + 3 + i, x + 3, y + 4 + i, ink);
            g_line(c, x + 3, y + 4 + i, x + 6, y + 1 + i, ink);
        }
    }
    g_text(c, x + 13, y + 1, label, disabled ? 0x707070 : 0x000000);
}

double ui_position(double value, double lo, double hi, bool log_scale)
{
    double p = log_scale ? (double)(m_log2((float)(value / lo)) / m_log2((float)(hi / lo))) : (value - lo) / (hi - lo);
    return p >= 0 ? p > 1 ? 1 : p : 0;
}

static double from_position(const Widget *w, double p)
{
    if (p < 0) p = 0;
    if (p > 1) p = 1;
    if (w->logarithmic) {
        if (p <= 0) return w->lo;
        if (p >= 1) return w->hi;
        return w->lo * (double)m_pow2((float)p * m_log2((float)(w->hi / w->lo)));
    }
    return w->lo + p * (w->hi - w->lo);
}

Widget *ui_slider(SKSkin *s, Canvas *c, int x, int y, int w, int h, int key, int app, double value,
                  double lo, double hi, double def, bool log_scale, const char *name, const char *text)
{
    (void)c;
    Widget *out = ui_add(s, h > w ? W_VSLIDER : W_HSLIDER, x, y, w, h, DO_NOTHING, key, app, value, name);
    out->lo = lo; out->hi = hi; out->def = def;
    out->logarithmic = log_scale;
    s_copy(out->text, text, sizeof out->text);
    return out;
}

/* style 0: volume, the track warming from green to red. style 1: parameter. style 2: Windows trackbar. */
void ui_paint_hslider(Canvas *c, int x, int y, int w, double position, int style)
{
    if (position < 0) position = 0;
    if (position > 1) position = 1;
    int thumb = style == 2 ? 7 : 12;
    int travel = w - thumb;
    int at = x + (int)(position * travel + 0.5);
    if (style == 2) {
        g_fill(c, x, y + 3, w, 3, 0xffffff);
        g_bevel(c, x, y + 3, w, 3, 0x404040, 0xffffff);
        g_fill(c, at, y, thumb, 9, 0xd4d0c8);
        g_bevel(c, at, y, thumb, 9, 0xffffff, 0x404040);
        return;
    }
    int t = (int)(position * 256);
    uint32_t heat = t < 128 ? g_mix(0x20d030, 0xf0e020, t * 2) : g_mix(0xf0e020, 0xf03018, (t - 128) * 2);
    if (style == 1) heat = 0x20b8ff;
    g_fill(c, x, y + 1, w, 7, 0x101018);
    g_fill(c, x + 1, y + 2, w - 2, 5, g_mix(heat, 0x000000, style == 1 ? 190 : 60));
    if (style == 1) g_fill(c, x + 1, y + 2, at - x + thumb / 2, 5, heat);
    else for (int i = x + 2; i < x + w - 2; i += 3) g_fill(c, i, y + 3, 1, 3, g_mix(heat, 0xffffff, 80));
    g_frame(c, at, y, thumb, 9, 0x101018);
    g_dither(c, at + 1, y + 1, thumb - 2, 7, 0xfafaff, 0x9094a8);
    g_bevel(c, at + 1, y + 1, thumb - 2, 7, 0xffffff, 0x505468);
    for (int i = 0; i < 3; i++) g_fill(c, at + 3 + i * 2, y + 2, 1, 5, 0x404458);
}

/* An equaliser slider; `position` 1 is the top. */
void ui_paint_vslider(Canvas *c, int x, int y, int h, double position)
{
    if (position < 0) position = 0;
    if (position > 1) position = 1;
    int at = y + (int)((1 - position) * (h - 9) + 0.5);
    int t = (int)(position * 256);
    uint32_t heat = t < 128 ? g_mix(0x20c030, 0xf0d020, t * 2) : g_mix(0xf0d020, 0xf04018, (t - 128) * 2);
    g_fill(c, x + 3, y, 7, h, 0x101018);
    g_fill(c, x + 4, y + 1, 5, h - 2, heat);
    g_fill(c, x + 4, y + 1, 1, h - 2, g_mix(heat, 0xffffff, 110));
    g_fill(c, x + 8, y + 1, 1, h - 2, g_mix(heat, 0x000000, 90));
    g_frame(c, x, at, 13, 9, 0x101018);
    g_dither(c, x + 1, at + 1, 11, 7, 0xfafaff, 0x9094a8);
    g_bevel(c, x + 1, at + 1, 11, 7, 0xffffff, 0x505468);
    g_fill(c, x + 3, at + 4, 7, 1, 0x202030);
    g_fill(c, x + 3, at + 5, 7, 1, 0xffffff);
}

/* Pointer tips for eleven detents, seven pixels from the centre, swept 270 degrees. */
static const int8_t tip[21][2] = {
    { -5, 5 }, { -6, 4 }, { -6, 2 }, { -7, 1 }, { -7, -1 }, { -6, -3 }, { -5, -4 }, { -4, -6 }, { -3, -6 },
    { -1, -7 }, { 0, -7 }, { 1, -7 }, { 3, -6 }, { 4, -6 }, { 5, -4 }, { 6, -3 }, { 7, -1 }, { 7, 1 },
    { 6, 2 }, { 6, 4 }, { 5, 5 },
};

void ui_knob(SKSkin *s, Canvas *c, int cx, int y, int key, int app, double value, double lo, double hi,
             double def, bool log_scale, const char *name, const char *text)
{
    static const uint32_t ramp[6] = { 0xffffff, 0xe0e2ec, 0xbcc0d0, 0x989cb0, 0x74788e, 0x54586c };
    double position = ui_position(value, lo, hi, log_scale);
    int cy = y + 16, index = (int)(position * 20 + 0.5);
    Widget *w = ui_add(s, W_KNOB, cx - 12, y + 6, 24, 24, DO_NOTHING, key, app, value, name);
    w->lo = lo; w->hi = hi; w->def = def; w->logarithmic = log_scale;
    s_copy(w->text, text, sizeof w->text);
    g_micro(c, cx - g_micro_width(name) / 2, y, name, 0x101028);
    for (int i = 0; i <= 20; i += 2)      /* lamps around the dial */
        g_pixel(c, cx + tip[i][0] * 3 / 2, cy + tip[i][1] * 3 / 2, i <= index ? 0x0050e0 : 0x70748a);
    g_disc(c, cx, cy, 8, 0x14141e);
    g_ball(c, cx, cy, 7, ramp, 6);
    g_line(c, cx, cy, cx + tip[index][0] * 6 / 7, cy + tip[index][1] * 6 / 7, 0x000000);
    g_fill(c, cx + tip[index][0] * 5 / 7 - 1, cy + tip[index][1] * 5 / 7 - 1, 2, 2, 0xf04018);
    int width = g_micro_width(text) + 6;
    if (width < 26) width = 26;
    ui_well(c, cx - width / 2, y + 30, width, 9, 0x001028);
    g_micro(c, cx - g_micro_width(text) / 2, y + 32, text, 0x40ffd0);
}

void ui_dropdown(SKSkin *s, Canvas *c, int x, int y, int w, const char *text, int menu, int app, const char *name)
{
    Widget *widget = ui_add(s, W_BUTTON, x, y, w, 13, DO_MENU, menu, app, menu, name);
    s_copy(widget->text, text, sizeof widget->text);
    ui_well(c, x, y, w, 13, 0x001040);
    int cx0 = c->cx1;
    if (c->cx1 > x + w - 13) c->cx1 = x + w - 13;
    g_text(c, x + 3, y + 3, text, 0xffffff);
    c->cx1 = cx0;
    key_face(c, x + w - 12, y + 1, 11, 11, ui_pressed(s, widget) || s->menu == menu, false);
    for (int i = 0; i < 3; i++) g_fill(c, x + w - 9 + i, y + 5 + i, 5 - i * 2, 1, 0x000000);
}

/* ---------- window furniture ---------- */

void ui_window(Canvas *c, int x, int y, int w, int h)
{
    g_brushed(c, x, y, w, h, 0xb8bac8);
    g_frame(c, x, y, w, h, 0x0c0c16);
    g_bevel(c, x + 1, y + 1, w - 2, h - 2, 0xffffff, 0x54566c);
    g_bevel(c, x + 2, y + 2, w - 4, h - 4, 0xdcdee8, 0x80829a);
}

void ui_well(Canvas *c, int x, int y, int w, int h, uint32_t fill)
{
    g_fill(c, x, y, w, h, fill);
    g_bevel(c, x, y, w, h, 0x303248, 0xffffff);
}

/* Ridged gold rails either side of the name, as the players of the day had. */
void ui_titlebar(SKSkin *s, Canvas *c, int x, int y, int w, const char *title)
{
    ui_add(s, W_DRAG, x, y, w, 14, DO_NOTHING, 0, -1, 0, title);
    g_dither(c, x + 3, y + 3, w - 6, 11, 0x3c4478, 0x0c1030);
    g_bevel(c, x + 3, y + 3, w - 6, 11, 0x7880b8, 0x04040c);
    int text = 0;
    for (const char *p = title; *p; p++) text += 6;
    if (text > w - 70) text = w - 70;
    int left = x + (w - text) / 2;
    for (int line = 0; line < 3; line++) {
        int ly = y + 5 + line * 3;
        g_fill(c, x + 8, ly, left - x - 14, 1, 0xf0dc90);
        g_fill(c, x + 8, ly + 1, left - x - 14, 1, 0x6c5418);
        g_fill(c, left + text + 6, ly, x + w - 34 - (left + text + 6), 1, 0xf0dc90);
        g_fill(c, left + text + 6, ly + 1, x + w - 34 - (left + text + 6), 1, 0x6c5418);
    }
    int clip = c->cx1;
    c->cx1 = left + text;
    g_caps(c, left, y + 5, title, 0xffffff);
    c->cx1 = clip;
}

/* ---------- pop-up menus ---------- */

typedef struct { char label[SK_NAME + 8]; int act, key; double value; bool checked; } Item;

static int menu_items(const SKSkin *s, Item *out, int max)
{
    int n = 0, app = ui_app_index(s, s->menu_app);
#define ADD(text, a, k, v, on) do { if (n < max) { s_copy(out[n].label, text, sizeof out[n].label); \
    out[n].act = a; out[n].key = k; out[n].value = v; out[n].checked = on; n++; } } while (0)
    switch (s->menu) {
    case MENU_DEVICE:
        for (int i = 0; i < (int)s->g[SK_DEVICE_COUNT] && i < 16; i++)
            ADD(s->device_name[i], DO_COMMAND, SK_C_DEVICE, i, i == (int)s->g[SK_DEVICE]);
        break;
    case MENU_MOVE:
        ADD("Bounce around", DO_COMMAND, SK_C_MOVE_MODE, 0, s->g[SK_MOVE_MODE] == 0);
        ADD("Float when thrown", DO_COMMAND, SK_C_MOVE_MODE, 1, s->g[SK_MOVE_MODE] == 1);
        ADD("Stay put", DO_COMMAND, SK_C_MOVE_MODE, 2, s->g[SK_MOVE_MODE] == 2);
        break;
    case MENU_PRESETS:
        for (int i = 0; i < (int)s->g[SK_FACTORY_PRESETS] && i < 8; i++)
            ADD(s->factory_preset[i], DO_COMMAND, SK_C_FACTORY_PRESET, i, false);
        for (int i = 0; i < (int)s->g[SK_USER_PRESETS] && i < 6; i++)
            ADD(s->user_preset[i], DO_COMMAND, SK_C_USER_PRESET, i, false);
        for (int i = 0; i < (int)s->g[SK_USER_PRESETS] && i < 6; i++) {
            char label[SK_NAME + 8] = "Delete ";
            s_cat(label, s->user_preset[i], sizeof label);
            ADD(label, DO_COMMAND, SK_C_DELETE_PRESET, i, false);
        }
        break;
    case MENU_EQ_PRESETS:
        for (int i = 0; i < (int)s->g[SK_EQ_PRESETS] && i < 12; i++)
            ADD(s->eq_preset[i], DO_COMMAND, SK_C_EQ_PRESET, i, false);
        break;
    case MENU_DIVISION: {
        static const char *const names[5] = { "1/4", "1/8.", "1/8", "1/8T", "1/16" };
        for (int i = 0; i < 5; i++)
            ADD(names[i], DO_SET_APP, SK_DL_DIVISION, i, app >= 0 && s->a[app][SK_DL_DIVISION] == i);
        break;
    }
    case MENU_APP:
        if (app < 0) break;
        ADD(s->a[app][SK_A_MUTE] != 0 ? "Unmute" : "Mute", DO_SET_APP, SK_A_MUTE, s->a[app][SK_A_MUTE] == 0, false);
        ADD("Volume 100%", DO_SET_APP, SK_A_VOLUME, 1, false);
        ADD("Volume 50%", DO_SET_APP, SK_A_VOLUME, 0.5, false);
        ADD("Effects...", DO_OPEN_FX, 0, 0, false);
        ADD("Bypass effects", DO_SET_APP, SK_A_BYPASS, s->a[app][SK_A_BYPASS] == 0, s->a[app][SK_A_BYPASS] != 0);
        ADD("Clear effects", DO_COMMAND, SK_C_RESET_RACK, 0, false);
        break;
    case MENU_ADD:
        for (int i = 0; i < (int)s->g[SK_OTHER_COUNT] && i < 14; i++)
            ADD(s->other_name[i], DO_COMMAND, SK_C_ADD_OTHER, i, false);
        break;
    case MENU_BACKGROUND:
        ADD("Blue sky", DO_SET, SK_BACKGROUND, 0, s->g[SK_BACKGROUND] == 0);
        if (s->g[SK_HAS_PICTURE] != 0) ADD("My picture", DO_SET, SK_BACKGROUND, 1, s->g[SK_BACKGROUND] == 1);
        ADD("None (your desktop)", DO_SET, SK_BACKGROUND, 2, s->g[SK_BACKGROUND] == 2);
        break;
    case MENU_SIZE:
        ADD("Normal size", DO_SET, SK_SIZE, 0, s->g[SK_SIZE] == 0);
        ADD("Large (x1.5)", DO_SET, SK_SIZE, 1, s->g[SK_SIZE] == 1);
        ADD("Double size", DO_SET, SK_SIZE, 2, s->g[SK_SIZE] == 2);
        break;
    default: break;
    }
#undef ADD
    return n;
}

void ui_draw_menu(SKSkin *s, Canvas *c)
{
    if (s->menu == MENU_NONE) return;
    static Item items[24];
    int n = menu_items(s, items, 24);
    if (n == 0) { s->menu = MENU_NONE; return; }
    int width = 60;
    for (int i = 0; i < n; i++) {
        int w = g_text_width(items[i].label) + 20;
        if (w > width) width = w;
    }
    if (width > c->w - 4) width = c->w - 4;
    int height = n * 11 + 6;
    int x = s->menu_x, y = s->menu_y;
    if (x + width > c->w - 2) x = c->w - 2 - width;
    if (x < 2) x = 2;
    if (y + height > c->h - 2) y = y - height - 14;
    if (y < 2) y = 2;
    g_fill(c, x + 3, y + 3, width, height, 0x14141e);
    g_fill(c, x, y, width, height, 0xd4d0c8);
    g_bevel(c, x, y, width, height, 0xffffff, 0x404040);
    g_bevel(c, x + 1, y + 1, width - 2, height - 2, 0xece9e0, 0x808080);
    ui_add(s, W_BLOCK, x, y, width, height, DO_NOTHING, 0, -1, 0, "");
    int app = ui_app_index(s, s->menu_app);
    for (int i = 0; i < n; i++) {
        int iy = y + 3 + i * 11;
        Widget *w = ui_add(s, W_BUTTON, x + 3, iy, width - 6, 11, items[i].act, items[i].key,
                           items[i].act == DO_COMMAND && items[i].key != SK_C_RESET_RACK ? -1 : app,
                           items[i].value, items[i].label);
        w->role = SK_ROLE_MENUITEM;
        w->id = ui_id(s, W_BUTTON, 100 + s->menu, i, -1, 0);
        bool over = inside(w, s->mouse_x, s->mouse_y) || s->focus_id == w->id;
        if (over) g_fill(c, w->x, w->y, w->w, w->h, 0x000080);
        uint32_t ink = over ? 0xffffff : 0x000000;
        if (items[i].checked) {
            g_line(c, x + 6, iy + 5, x + 8, iy + 7, ink);
            g_line(c, x + 8, iy + 7, x + 11, iy + 3, ink);
        }
        g_text(c, x + 14, iy + 2, items[i].label, ink);
    }
}

void ui_draw_tooltip(SKSkin *s, Canvas *c)
{
    if (s->menu != MENU_NONE || s->active_id != 0 || s->hover_id == 0 || s->g[SK_TIME] - s->hover_since < 0.6) return;
    for (int i = s->widget_count - 1; i >= 0; i--) {
        const Widget *w = &s->widgets[i];
        if (w->id != s->hover_id) continue;
        if (w->type != W_BUTTON || w->def == 0) return;
        int width = g_text_width(w->label) + 8;
        int x = s->mouse_x, y = s->mouse_y + 12;
        if (x + width > c->w - 2) x = c->w - 2 - width;
        if (x < 1) x = 1;
        if (y + 13 > c->h) y = s->mouse_y - 16;
        g_fill(c, x, y, width, 13, 0xffffe1);
        g_frame(c, x, y, width, 13, 0x000000);
        g_text(c, x + 4, y + 3, w->label, 0x000000);
        return;
    }
}

void ui_percent(char *out, double value, int size)
{
    s_int(out, (int)(value * 100 + 0.5), size);
    s_cat(out, "%", size);
}

/* ---------- input ---------- */

static Widget *topmost(SKSkin *s, int x, int y)
{
    for (int i = s->widget_count - 1; i >= 0; i--)
        if (inside(&s->widgets[i], x, y)) return &s->widgets[i];
    return NULL;
}

static Widget *by_id(SKSkin *s, uint32_t id)
{
    for (int i = s->widget_count - 1; i >= 0; i--)
        if (s->widgets[i].id == id) return &s->widgets[i];
    return NULL;
}

static void set_value(SKSkin *s, const Widget *w, double value)
{
    ui_emit(s, w->app >= 0 ? SK_ACT_SET_APP : SK_ACT_SET, w->key, w->app, value);
}

static void zoom_from(SKSkin *s, const Widget *w)
{
    s->zoom_start = s->g[SK_TIME];
    s->zoom_x = w->x + w->w / 2;
    s->zoom_y = w->y + w->h / 2;
}

static void activate(SKSkin *s, const Widget *w)
{
    Widget b = *w;      /* drawing may reuse the slot */
    if (b.act == DO_MENU) {
        bool same = s->menu == b.key;
        s->menu = same ? MENU_NONE : b.key;
        s->menu_x = b.x;
        s->menu_y = b.y + b.h;
        s->menu_app = b.app >= 0 ? (int)s->a[b.app][SK_A_UID] : -1;
        return;
    }
    int menu_app = s->menu != MENU_NONE ? s->menu_app : -1;
    s->menu = MENU_NONE;
    switch (b.act) {
    case DO_SET: ui_emit(s, SK_ACT_SET, b.key, -1, b.value); break;
    case DO_SET_APP: if (b.app >= 0) ui_emit(s, SK_ACT_SET_APP, b.key, b.app, b.value); break;
    case DO_COMMAND:
        if (b.key == SK_C_RESET_VOLUMES || b.key == SK_C_RESET_ALL_EFFECTS) {   /* ask twice */
            if (s->confirm_cmd != b.key || s->g[SK_TIME] > s->confirm_until) {
                s->confirm_cmd = b.key;
                s->confirm_until = s->g[SK_TIME] + 4;
                break;
            }
            s->confirm_cmd = 0;
        }
        {
            int app = b.app;
            if (app < 0 && menu_app >= 0 && b.key == SK_C_RESET_RACK) app = ui_app_index(s, menu_app);
            if (app < 0) app = ui_app_index(s, s->open_uid);
            ui_emit(s, SK_ACT_COMMAND, b.key, app, b.value);
        }
        break;
    case DO_OPEN_FX:
        if (b.app >= 0) {
            s->open_uid = s->a[b.app][SK_A_UID];
            s->options = 0;
            zoom_from(s, &b);
        }
        break;
    case DO_CLOSE_FX: s->open_uid = -1; break;
    case DO_OPTIONS:
        if (s->g[SK_COMPACT] != 0) { ui_emit(s, SK_ACT_COMMAND, SK_C_OPEN_OPTIONS, -1, 0); break; }
        s->options = !s->options;
        if (s->options) zoom_from(s, &b);
        break;
    case DO_CLOSE_OPTIONS: s->options = 0; break;
    case DO_TAB: s->fx_tab = (int)b.value; s->chain_sel = (int)b.value + 1; break;
    case DO_OPTION_TAB: s->option_tab = (int)b.value; break;
    case DO_BAND: s->chain_sel = (int)b.value; if (b.value > 0) s->fx_tab = (int)b.value - 1; break;
    case DO_SCROLL: s->scroll += (int)b.value; if (s->scroll < 0) s->scroll = 0; break;
    case DO_WINK: s->wink_until = s->g[SK_TIME] + 0.3; break;
    default: break;
    }
}

static double slider_value(const Widget *w, int x, int y)
{
    double p = w->type == W_HSLIDER ? (double)(x - w->x - 6) / (w->w - 12) : 1 - (double)(y - w->y - 4) / (w->h - 9);
    double v = from_position(w, p);
    /* Equaliser sliders click into the middle. */
    if (w->type == W_VSLIDER && w->lo < 0 && v > -0.6 && v < 0.6) v = 0;
    return v;
}

int sk_pointer(SKSkin *s, int phase, int x, int y)
{
    s->mouse_x = x;
    s->mouse_y = y;
    Widget *w = topmost(s, x, y);
    uint32_t over = w != NULL && w->focusable ? w->id : 0;
    if (over != s->hover_id) {
        s->hover_id = over;
        s->hover_since = s->g[SK_TIME];
    }
    int flags = w != NULL && w->focusable ? SK_HIT : 0;

    switch (phase) {
    case SK_DOWN:
    case SK_DOUBLE:
        s->focus_id = 0;
        if (s->menu != MENU_NONE && (w == NULL || (w->type != W_BLOCK && w->role != SK_ROLE_MENUITEM && w->act != DO_MENU))) {
            s->menu = MENU_NONE;
            return SK_HIT;
        }
        if (w == NULL) return 0;
        if (w->type == W_DRAG) return SK_WINDOW_DRAG;
        if (w->type == W_BLOCK) return 0;
        s->active_id = w->id;
        s->pressed_inside = true;
        if (w->type == W_HSLIDER || w->type == W_VSLIDER) {
            ui_emit(s, SK_ACT_BEGIN, w->key, w->app, 0);
            set_value(s, w, phase == SK_DOUBLE && w->type == W_VSLIDER ? w->def : slider_value(w, x, y));
        } else if (w->type == W_KNOB) {
            ui_emit(s, SK_ACT_BEGIN, w->key, w->app, 0);
            s->drag_y = y;
            s->drag_value = ui_position(w->value, w->lo, w->hi, w->logarithmic);
            if (phase == SK_DOUBLE) set_value(s, w, w->def);
        }
        return flags;
    case SK_DRAG: {
        Widget *a = by_id(s, s->active_id);
        if (a == NULL) return flags;
        s->pressed_inside = inside(a, x, y);
        if (a->type == W_HSLIDER || a->type == W_VSLIDER) set_value(s, a, slider_value(a, x, y));
        else if (a->type == W_KNOB) set_value(s, a, from_position(a, s->drag_value + (s->drag_y - y) / 80.0));
        return SK_HIT;
    }
    case SK_UP: {
        Widget *a = by_id(s, s->active_id);
        uint32_t was = s->active_id;
        s->active_id = 0;
        s->pressed_inside = false;
        if (was == 0 || a == NULL) return flags;
        if (a->type == W_BUTTON) { if (inside(a, x, y)) activate(s, a); }
        else ui_emit(s, SK_ACT_END, a->key, a->app, 0);
        return SK_HIT;
    }
    case SK_LEAVE:
        s->mouse_x = s->mouse_y = -1;
        s->hover_id = 0;
        return 0;
    case SK_CONTEXT:
        if (w != NULL && w->app >= 0 && s->g[SK_COMPACT] == 0) {
            s->menu = MENU_APP;
            s->menu_app = (int)s->a[w->app][SK_A_UID];
            s->menu_x = x;
            s->menu_y = y;
            return SK_HIT;
        }
        return flags;
    default:
        return flags;
    }
}

void sk_wheel(SKSkin *s, int x, int y, int steps)
{
    Widget *w = topmost(s, x, y);
    if (w != NULL && (w->type == W_KNOB || w->type == W_VSLIDER)) {
        double p = ui_position(w->value, w->lo, w->hi, w->logarithmic);
        set_value(s, w, from_position(w, p - steps * 0.04));
        return;
    }
    s->scroll += steps;
    if (s->scroll < 0) s->scroll = 0;
}

bool sk_menu_open(const SKSkin *s) { return s->menu != MENU_NONE; }

static void step_widget(SKSkin *s, Widget *w, int direction)
{
    double p = ui_position(w->value, w->lo, w->hi, w->logarithmic);
    double v = from_position(w, p + direction * (w->type == W_VSLIDER ? 1.0 / 24 : 0.02));
    ui_emit(s, SK_ACT_BEGIN, w->key, w->app, 0);
    set_value(s, w, v);
    ui_emit(s, SK_ACT_END, w->key, w->app, 0);
    w->value = v;
}

bool sk_key(SKSkin *s, int key)
{
    if (key == SK_KEY_ESCAPE) {
        if (s->menu != MENU_NONE) s->menu = MENU_NONE;
        else if (s->options) s->options = 0;
        else if (s->open_uid >= 0) s->open_uid = -1;
        else return false;
        return true;
    }
    if (key == SK_KEY_TAB || key == SK_KEY_BACKTAB) {
        int n = s->widget_count, at = -1, step = key == SK_KEY_TAB ? 1 : -1;
        for (int i = 0; i < n; i++)
            if (s->widgets[i].id == s->focus_id) at = i;
        if (at < 0 && step < 0) at = 0;
        for (int tries = 0; tries < n; tries++) {
            at = (at + step + n) % n;
            const Widget *w = &s->widgets[at];
            if (w->focusable && (s->menu == MENU_NONE || w->role == SK_ROLE_MENUITEM)) {
                s->focus_id = w->id;
                return true;
            }
        }
        return false;
    }
    Widget *w = by_id(s, s->focus_id);
    if (w == NULL) return false;
    if (key == SK_KEY_ACTIVATE && w->type == W_BUTTON) { activate(s, w); return true; }
    if ((key == SK_KEY_LESS || key == SK_KEY_MORE) && w->type != W_BUTTON) {
        step_widget(s, w, key == SK_KEY_MORE ? 1 : -1);
        return true;
    }
    return false;
}

/* ---------- accessibility ---------- */

static Widget *accessible_at(const SKSkin *s, int index)
{
    int n = 0;
    for (int i = 0; i < s->widget_count; i++) {
        if (!s->widgets[i].focusable) continue;
        if (n++ == index) return (Widget *)&s->widgets[i];
    }
    return NULL;
}

int sk_accessible_count(const SKSkin *s)
{
    int n = 0;
    for (int i = 0; i < s->widget_count; i++) n += s->widgets[i].focusable;
    return n;
}

bool sk_accessible(const SKSkin *s, int index, SKAccessible *out)
{
    const Widget *w = accessible_at(s, index);
    if (w == NULL) return false;
    *out = (SKAccessible){ w->x, w->y, w->w, w->h, w->role, w->label, w->text };
    return true;
}

bool sk_accessible_press(SKSkin *s, int index)
{
    Widget *w = accessible_at(s, index);
    if (w == NULL || w->type != W_BUTTON) return false;
    activate(s, w);
    return true;
}

bool sk_accessible_step(SKSkin *s, int index, int direction)
{
    Widget *w = accessible_at(s, index);
    if (w == NULL || w->type == W_BUTTON) return false;
    step_widget(s, w, direction >= 0 ? 2 : -2);
    return true;
}
