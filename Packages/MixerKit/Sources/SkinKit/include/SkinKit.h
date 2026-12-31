#ifndef SKIN_KIT_H
#define SKIN_KIT_H

/* The whole interface, drawn pixel by pixel into a bitmap the way early media-player skins were.
 * Plain C with no operating system calls, so the same code runs in the Mac app, in the browser
 * preview and in the tests.
 *
 * The host describes the current state with the sk_set functions, calls sk_render, forwards
 * pointer and key input, and carries out the actions that come back from sk_next_action.
 * Coordinates are skin pixels; the host scales them up without smoothing. */

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define SK_MAX_APPS 24
#define SK_BANDS 19
#define SK_CURVE 90
#define SK_EQ 10

/* Values that describe the whole mixer. */
enum {
    SK_TIME, SK_ANIM, SK_MASTER, SK_MASTER_MUTE, SK_HAS_VOLUME, SK_HAS_MUTE,
    SK_APP_COUNT, SK_OTHER_COUNT, SK_DEVICE_COUNT, SK_DEVICE, SK_CAPTURE, SK_MOVE_MODE,
    SK_COMPACT, SK_BACKGROUND, SK_HAS_PICTURE, SK_BG_FIT, SK_BG_X, SK_BG_Y, SK_BG_DIM,
    SK_BOUNCE_ON_OPEN, SK_FLOATY, SK_HOLD, SK_MOVE_INTENSITY, SK_ANIM_INTENSITY, SK_REDUCE_MOTION,
    SK_FIREWORKS, SK_SPARKS, SK_VISUALISERS, SK_LISTEN_ALL, SK_REMEMBER_VOLUMES,
    SK_REMEMBER_EFFECTS, SK_AUTO_ADD, SK_LOGIN, SK_START_MINIMISED, SK_SIZE, SK_TESTING,
    SK_LOADING, SK_HAS_OUTPUT, SK_USER_PRESETS, SK_EQ_PRESETS, SK_FACTORY_PRESETS,
    SK_GLOBAL_KEYS
};

/* Values that belong to one application. */
enum {
    SK_A_UID, SK_A_VOLUME, SK_A_MUTE, SK_A_PLAYING, SK_A_FX_ACTIVE, SK_A_BYPASS,
    SK_A_ORDER0, SK_A_ORDER1, SK_A_ORDER2, SK_A_ORDER3,   /* 0 EQ, 1 reverb, 2 delay, 3 distortion */
    SK_EQ_ON, SK_EQ_PRE, SK_EQ_MIX,
    SK_EQ_GAIN0, SK_EQ_FREQ0 = SK_EQ_GAIN0 + SK_EQ, SK_EQ_Q0 = SK_EQ_FREQ0 + SK_EQ,
    SK_RV_ON = SK_EQ_Q0 + SK_EQ, SK_RV_ROOM, SK_RV_DECAY, SK_RV_DAMP, SK_RV_PRE, SK_RV_MIX,
    SK_DL_ON, SK_DL_SYNC, SK_DL_TIME, SK_DL_BPM, SK_DL_DIVISION, SK_DL_FEEDBACK, SK_DL_MIX,
    SK_DS_ON, SK_DS_MODE, SK_DS_DRIVE, SK_DS_TONE, SK_DS_LEVEL, SK_DS_MIX,
    SK_APP_KEYS
};

/* Text. `index` picks the app, device or preset. */
enum { SK_T_APP, SK_T_OTHER, SK_T_DEVICE, SK_T_USER_PRESET, SK_T_EQ_PRESET, SK_T_FACTORY_PRESET, SK_T_MESSAGE, SK_T_ERROR };

enum { SK_ACT_NONE, SK_ACT_SET, SK_ACT_SET_APP, SK_ACT_COMMAND, SK_ACT_BEGIN, SK_ACT_END };

enum {
    SK_C_MUTE_ALL = 1, SK_C_RESET_VOLUMES, SK_C_ADD_OTHER, SK_C_DEVICE, SK_C_CLOSE, SK_C_MINIMISE,
    SK_C_MOVE_MODE, SK_C_OPEN_OPTIONS, SK_C_OPEN_MIXER, SK_C_QUIT, SK_C_FACTORY_PRESET,
    SK_C_USER_PRESET, SK_C_SAVE_PRESET, SK_C_DELETE_PRESET, SK_C_EQ_PRESET, SK_C_MOVE_EFFECT_UP,
    SK_C_MOVE_EFFECT_DOWN, SK_C_RESET_EFFECT, SK_C_RESET_RACK, SK_C_CHOOSE_PICTURE,
    SK_C_RESTORE_BACKGROUND, SK_C_RESET_LOOKS, SK_C_RESET_ALL_EFFECTS, SK_C_PRIVACY, SK_C_RETRY,
    SK_C_AUDIO_TEST, SK_C_COPY_DIAGNOSTICS
};

enum { SK_DOWN, SK_DRAG, SK_UP, SK_MOVE, SK_LEAVE, SK_DOUBLE, SK_CONTEXT };
enum { SK_HIT = 1, SK_WINDOW_DRAG = 2 };
enum { SK_KEY_TAB = 1, SK_KEY_BACKTAB, SK_KEY_ACTIVATE, SK_KEY_LESS, SK_KEY_MORE, SK_KEY_ESCAPE };
enum { SK_ROLE_BUTTON, SK_ROLE_SLIDER, SK_ROLE_CHECKBOX, SK_ROLE_MENUITEM };

typedef struct {
    int type;      /* SK_ACT_... */
    int key;       /* value key, or command */
    int app;       /* app index, or -1 */
    double value;
} SKAction;

typedef struct {
    int x, y, width, height, role;
    const char *label;
    const char *value;
} SKAccessible;

typedef struct SKSkin SKSkin;

size_t sk_size(void);
SKSkin *sk_init(void *memory);      /* `memory` holds sk_size() bytes, aligned to 8 */

void sk_set(SKSkin *s, int key, double value);
void sk_set_app(SKSkin *s, int app, int key, double value);
double sk_get_app(const SKSkin *s, int app, int key);
void sk_set_text(SKSkin *s, int kind, int index, const char *utf8);
void sk_set_bands(SKSkin *s, int app, const float *bands);      /* app -1 is the master */
void sk_set_curve(SKSkin *s, const float *decibels);            /* SK_CURVE points of the open EQ */
void sk_set_icon(SKSkin *s, int app, const uint8_t *rgba16);    /* 16 x 16, straight alpha; NULL clears */

int sk_width(const SKSkin *s);
int sk_height(const SKSkin *s);
int sk_open_app(const SKSkin *s);                               /* index of the app in the FX rack, or -1 */
void sk_show_options(SKSkin *s, bool show);
void sk_render(SKSkin *s, uint8_t *rgba);                       /* width x height x 4, premultiplied */

int sk_pointer(SKSkin *s, int phase, int x, int y);
void sk_wheel(SKSkin *s, int x, int y, int steps);
bool sk_key(SKSkin *s, int key);
bool sk_menu_open(const SKSkin *s);
bool sk_next_action(SKSkin *s, SKAction *out);

int sk_accessible_count(const SKSkin *s);
bool sk_accessible(const SKSkin *s, int index, SKAccessible *out);
bool sk_accessible_press(SKSkin *s, int index);
bool sk_accessible_step(SKSkin *s, int index, int direction);

#endif
