#ifndef SKIN_INTERNAL_H
#define SKIN_INTERNAL_H

#include "SkinKit.h"

#define SK_NAME 48
#define SK_MAX_WIDGETS 220
#define SK_MAX_ACTIONS 64
#define SK_INNER 275        /* the classic player width */
#define SK_MARGIN 8         /* desktop showing around the windows */
#define SK_HEAD_H 138

typedef struct { uint8_t *p; int w, h; int cx0, cy0, cx1, cy1; } Canvas;

enum { W_BUTTON, W_HSLIDER, W_VSLIDER, W_KNOB, W_DRAG, W_BLOCK };
enum { MENU_NONE, MENU_DEVICE, MENU_MOVE, MENU_PRESETS, MENU_EQ_PRESETS, MENU_DIVISION,
       MENU_APP, MENU_ADD, MENU_OPTIONS, MENU_BACKGROUND, MENU_SIZE };

/* What pressing a button does. */
enum { DO_NOTHING, DO_SET, DO_SET_APP, DO_COMMAND, DO_MENU, DO_OPEN_FX, DO_CLOSE_FX, DO_OPTIONS,
       DO_CLOSE_OPTIONS, DO_TAB, DO_OPTION_TAB, DO_BAND, DO_CLOSE_MENU, DO_WINK, DO_SCROLL };

typedef struct {
    int x, y, w, h;
    uint8_t type, role, logarithmic, focusable;
    int act, key, app;          /* app is an index; -1 for global */
    double value;               /* what a button sends, or the current value of a slider */
    double lo, hi, def;
    uint32_t id;
    char label[SK_NAME];
    char text[20];              /* readable value, for accessibility and tooltips */
} Widget;

struct SKSkin {
    double g[SK_GLOBAL_KEYS];
    double a[SK_MAX_APPS][SK_APP_KEYS];
    char app_name[SK_MAX_APPS][SK_NAME];
    char other_name[SK_MAX_APPS][SK_NAME];
    char device_name[16][SK_NAME];
    char user_preset[16][SK_NAME];
    char eq_preset[12][SK_NAME];
    char factory_preset[8][SK_NAME];
    char message[200], error[200];
    float bands[SK_MAX_APPS + 1][SK_BANDS];    /* last row is the master */
    float peaks[SK_BANDS];
    float curve[SK_CURVE];
    uint8_t icon[SK_MAX_APPS][16 * 16 * 4];
    bool has_icon[SK_MAX_APPS];

    /* What the person is looking at. */
    double open_uid;            /* app in the FX rack, or -1 */
    int fx_tab, eq_band, options, option_tab, scroll;
    int menu, menu_x, menu_y, menu_app, menu_width;
    double wink_until, zoom_start;
    int zoom_x, zoom_y;
    double peak_time;

    Widget widgets[SK_MAX_WIDGETS];
    int widget_count;
    uint32_t active_id, hover_id, focus_id;
    double hover_since;
    int mouse_x, mouse_y, drag_y;
    double drag_value;
    bool pressed_inside;

    SKAction actions[SK_MAX_ACTIONS];
    int action_head, action_count;
    int chain_sel, confirm_cmd;
    double confirm_until;
};

/* gfx.c */
void g_fill(Canvas *c, int x, int y, int w, int h, uint32_t rgb);
void g_pixel(Canvas *c, int x, int y, uint32_t rgb);
void g_blend(Canvas *c, int x, int y, uint32_t rgb, int alpha);
void g_dither(Canvas *c, int x, int y, int w, int h, uint32_t top, uint32_t bottom);
void g_brushed(Canvas *c, int x, int y, int w, int h, uint32_t base);
void g_bevel(Canvas *c, int x, int y, int w, int h, uint32_t light, uint32_t dark);
void g_frame(Canvas *c, int x, int y, int w, int h, uint32_t rgb);
void g_dotted(Canvas *c, int x, int y, int w, int h, uint32_t rgb);
void g_line(Canvas *c, int x0, int y0, int x1, int y1, uint32_t rgb);
void g_disc(Canvas *c, int cx, int cy, int r, uint32_t rgb);
void g_ball(Canvas *c, int cx, int cy, int r, const uint32_t *ramp, int steps);
int g_text(Canvas *c, int x, int y, const char *s, uint32_t rgb);       /* proportional, 7 high */
int g_text_width(const char *s);
int g_caps(Canvas *c, int x, int y, const char *s, uint32_t rgb);       /* fixed pitch LCD capitals */
int g_micro(Canvas *c, int x, int y, const char *s, uint32_t rgb);      /* 3 x 5 labels */
int g_micro_width(const char *s);
void g_digits(Canvas *c, int x, int y, const char *s, uint32_t on, uint32_t off);
void g_sprite(Canvas *c, int x, int y, const char *const *rows, int count, const uint32_t *palette);
uint32_t g_mix(uint32_t a, uint32_t b, int t);                          /* t 0..256 */

/* util */
void s_copy(char *dst, const char *src, int size);
void s_cat(char *dst, const char *src, int size);
void s_int(char *dst, int value, int size);
float m_log2(float x);
float m_pow2(float x);


/* ui.c */
typedef struct {
    int x, y, w, h, act, key, app;
    double value;
    const char *label;          /* what is drawn */
    const char *name;           /* spoken name and tooltip; defaults to label */
    bool lit, disabled, tip, led;
    uint32_t led_color;
} Button;

uint32_t ui_id(const SKSkin *s, int type, int act, int key, int app, double extra);
Widget *ui_add(SKSkin *s, int type, int x, int y, int w, int h, int act, int key, int app, double value, const char *label);
bool ui_pressed(const SKSkin *s, const Widget *w);
void ui_button(SKSkin *s, Canvas *c, Button b);
void ui_check(SKSkin *s, Canvas *c, int x, int y, const char *label, int key, bool on, bool disabled);
/* Volume and parameter sliders: `position` is 0...1 of the travel; `lo`...`hi` are the values at the ends. */
Widget *ui_slider(SKSkin *s, Canvas *c, int x, int y, int w, int h, int key, int app, double value,
                  double lo, double hi, double def, bool log_scale, const char *name, const char *text);
void ui_paint_hslider(Canvas *c, int x, int y, int w, double position, int style);
void ui_paint_vslider(Canvas *c, int x, int y, int h, double position);
void ui_knob(SKSkin *s, Canvas *c, int cx, int y, int key, int app, double value, double lo, double hi,
             double def, bool log_scale, const char *name, const char *text);
void ui_dropdown(SKSkin *s, Canvas *c, int x, int y, int w, const char *text, int menu, int app, const char *name);
void ui_titlebar(SKSkin *s, Canvas *c, int x, int y, int w, const char *title);
void ui_window(Canvas *c, int x, int y, int w, int h);
void ui_well(Canvas *c, int x, int y, int w, int h, uint32_t fill);
void ui_led(Canvas *c, int x, int y, bool on, uint32_t rgb);
void ui_draw_menu(SKSkin *s, Canvas *c);
void ui_draw_tooltip(SKSkin *s, Canvas *c);
void ui_emit(SKSkin *s, int type, int key, int app, double value);
int ui_app_index(const SKSkin *s, double uid);
void ui_percent(char *out, double value, int size);
double ui_position(double value, double lo, double hi, bool log_scale);

/* screens.c */
void screens_draw(SKSkin *s, Canvas *c);
#endif
