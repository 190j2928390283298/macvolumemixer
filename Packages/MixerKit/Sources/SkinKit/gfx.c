#include "internal.h"

/* ---------- pixels ---------- */

void g_pixel(Canvas *c, int x, int y, uint32_t rgb)
{
    if (x < c->cx0 || y < c->cy0 || x >= c->cx1 || y >= c->cy1) return;
    uint8_t *p = c->p + (size_t)(y * c->w + x) * 4;
    p[0] = (uint8_t)(rgb >> 16); p[1] = (uint8_t)(rgb >> 8); p[2] = (uint8_t)rgb; p[3] = 255;
}

void g_blend(Canvas *c, int x, int y, uint32_t rgb, int alpha)
{
    if (x < c->cx0 || y < c->cy0 || x >= c->cx1 || y >= c->cy1) return;
    uint8_t *p = c->p + (size_t)(y * c->w + x) * 4;
    int keep = 255 - alpha;
    p[0] = (uint8_t)((((rgb >> 16) & 255) * alpha + p[0] * keep) / 255);
    p[1] = (uint8_t)((((rgb >> 8) & 255) * alpha + p[1] * keep) / 255);
    p[2] = (uint8_t)(((rgb & 255) * alpha + p[2] * keep) / 255);
    p[3] = (uint8_t)(alpha + p[3] * keep / 255);
}

void g_fill(Canvas *c, int x, int y, int w, int h, uint32_t rgb)
{
    for (int j = y; j < y + h; j++)
        for (int i = x; i < x + w; i++) g_pixel(c, i, j, rgb);
}

uint32_t g_mix(uint32_t a, uint32_t b, int t)
{
    if (t < 0) t = 0;
    if (t > 256) t = 256;
    uint32_t r = (((a >> 16) & 255) * (uint32_t)(256 - t) + ((b >> 16) & 255) * (uint32_t)t) >> 8;
    uint32_t g = (((a >> 8) & 255) * (uint32_t)(256 - t) + ((b >> 8) & 255) * (uint32_t)t) >> 8;
    uint32_t bl = ((a & 255) * (uint32_t)(256 - t) + (b & 255) * (uint32_t)t) >> 8;
    return (r << 16) | (g << 8) | bl;
}

static const uint8_t bayer[4][4] = { { 0, 8, 2, 10 }, { 12, 4, 14, 6 }, { 3, 11, 1, 9 }, { 15, 7, 13, 5 } };

/* A 256-colour style gradient: a few flat shades with ordered dithering between them. */
void g_dither(Canvas *c, int x, int y, int w, int h, uint32_t top, uint32_t bottom)
{
    const int shades = 6;
    for (int j = 0; j < h; j++) {
        int t = h > 1 ? j * (shades - 1) * 16 / (h - 1) : 0;
        for (int i = 0; i < w; i++) {
            int level = t / 16 + (t % 16 > bayer[(y + j) & 3][(x + i) & 3] ? 1 : 0);
            g_pixel(c, x + i, y + j, g_mix(top, bottom, level * 256 / (shades - 1)));
        }
    }
}

static uint32_t noise(uint32_t v)
{
    v ^= v << 13; v ^= v >> 17; v ^= v << 5;
    return v;
}

/* Horizontal grain, like brushed aluminium. */
void g_brushed(Canvas *c, int x, int y, int w, int h, uint32_t base)
{
    for (int j = 0; j < h; j++) {
        for (int i = 0; i < w; i++) {
            uint32_t n = noise((uint32_t)((y + j) * 977 + ((x + i) + (y + j) * 7) / 11 + 1));
            int k = (int)(n % 23) - 11;
            g_pixel(c, x + i, y + j, g_mix(base, k > 0 ? 0xffffff : 0x000000, (k > 0 ? k : -k) * 2));
        }
    }
}

void g_bevel(Canvas *c, int x, int y, int w, int h, uint32_t light, uint32_t dark)
{
    g_fill(c, x, y, w - 1, 1, light);
    g_fill(c, x, y, 1, h - 1, light);
    g_fill(c, x, y + h - 1, w, 1, dark);
    g_fill(c, x + w - 1, y, 1, h, dark);
}

void g_frame(Canvas *c, int x, int y, int w, int h, uint32_t rgb)
{
    g_fill(c, x, y, w, 1, rgb);
    g_fill(c, x, y + h - 1, w, 1, rgb);
    g_fill(c, x, y, 1, h, rgb);
    g_fill(c, x + w - 1, y, 1, h, rgb);
}

void g_dotted(Canvas *c, int x, int y, int w, int h, uint32_t rgb)
{
    for (int i = x; i < x + w; i += 2) { g_pixel(c, i, y, rgb); g_pixel(c, i, y + h - 1, rgb); }
    for (int j = y; j < y + h; j += 2) { g_pixel(c, x, j, rgb); g_pixel(c, x + w - 1, j, rgb); }
}

void g_line(Canvas *c, int x0, int y0, int x1, int y1, uint32_t rgb)
{
    int dx = x1 > x0 ? x1 - x0 : x0 - x1, dy = y1 > y0 ? y0 - y1 : y1 - y0;
    int sx = x0 < x1 ? 1 : -1, sy = y0 < y1 ? 1 : -1, error = dx + dy;
    for (int guard = 0; guard < 4000; guard++) {
        g_pixel(c, x0, y0, rgb);
        if (x0 == x1 && y0 == y1) break;
        int twice = 2 * error;
        if (twice >= dy) { error += dy; x0 += sx; }
        if (twice <= dx) { error += dx; y0 += sy; }
    }
}

void g_disc(Canvas *c, int cx, int cy, int r, uint32_t rgb)
{
    for (int j = -r; j <= r; j++)
        for (int i = -r; i <= r; i++)
            if (i * i + j * j <= r * r + r / 2) g_pixel(c, cx + i, cy + j, rgb);
}

/* A lit sphere in a handful of dithered shades, light from the top left. */
void g_ball(Canvas *c, int cx, int cy, int r, const uint32_t *ramp, int steps)
{
    int lx = cx - r * 2 / 5, ly = cy - r / 2;
    for (int j = -r; j <= r; j++) {
        for (int i = -r; i <= r; i++) {
            if (i * i + j * j > r * r + r / 2) continue;
            float d = __builtin_sqrtf((float)((cx + i - lx) * (cx + i - lx) + (cy + j - ly) * (cy + j - ly)));
            int t = (int)(d * 16.0f * (float)(steps - 1) / ((float)r * 1.7f));
            int level = t / 16 + (t % 16 > bayer[(cy + j) & 3][(cx + i) & 3] ? 1 : 0);
            if (level > steps - 1) level = steps - 1;
            g_pixel(c, cx + i, cy + j, ramp[level]);
        }
    }
}

void g_sprite(Canvas *c, int x, int y, const char *const *rows, int count, const uint32_t *palette)
{
    for (int j = 0; j < count; j++)
        for (int i = 0; rows[j][i] != 0; i++)
            if (rows[j][i] != '.') g_pixel(c, x + i, y + j, palette[rows[j][i] - 'a']);
}

/* ---------- lettering ---------- */

/* Original 5 x 8 faces; each byte is a row, bit 4 is the left column. Row 8 holds descenders. */
typedef struct { char ch; uint8_t r[8]; } Glyph;

static const Glyph glyphs[] = {
    { 'A', {14,17,17,31,17,17,17,0} }, { 'B', {30,17,17,30,17,17,30,0} }, { 'C', {14,17,16,16,16,17,14,0} },
    { 'D', {30,17,17,17,17,17,30,0} }, { 'E', {31,16,16,30,16,16,31,0} }, { 'F', {31,16,16,30,16,16,16,0} },
    { 'G', {14,17,16,23,17,17,15,0} }, { 'H', {17,17,17,31,17,17,17,0} }, { 'I', {14,4,4,4,4,4,14,0} },
    { 'J', {7,2,2,2,2,18,12,0} }, { 'K', {17,18,20,24,20,18,17,0} }, { 'L', {16,16,16,16,16,16,31,0} },
    { 'M', {17,27,21,21,17,17,17,0} }, { 'N', {17,25,21,19,17,17,17,0} }, { 'O', {14,17,17,17,17,17,14,0} },
    { 'P', {30,17,17,30,16,16,16,0} }, { 'Q', {14,17,17,17,21,18,13,0} }, { 'R', {30,17,17,30,20,18,17,0} },
    { 'S', {15,16,16,14,1,1,30,0} }, { 'T', {31,4,4,4,4,4,4,0} }, { 'U', {17,17,17,17,17,17,14,0} },
    { 'V', {17,17,17,17,17,10,4,0} }, { 'W', {17,17,17,21,21,21,10,0} }, { 'X', {17,17,10,4,10,17,17,0} },
    { 'Y', {17,17,10,4,4,4,4,0} }, { 'Z', {31,1,2,4,8,16,31,0} },
    { 'a', {0,0,14,1,15,17,15,0} }, { 'b', {16,16,30,17,17,17,30,0} }, { 'c', {0,0,14,16,16,16,14,0} },
    { 'd', {1,1,15,17,17,17,15,0} }, { 'e', {0,0,14,17,31,16,14,0} }, { 'f', {6,8,28,8,8,8,8,0} },
    { 'g', {0,0,15,17,17,15,1,14} }, { 'h', {16,16,30,17,17,17,17,0} }, { 'i', {4,0,12,4,4,4,14,0} },
    { 'j', {2,0,6,2,2,2,18,12} }, { 'k', {16,16,18,20,24,20,18,0} }, { 'l', {12,4,4,4,4,4,14,0} },
    { 'm', {0,0,26,21,21,21,21,0} }, { 'n', {0,0,30,17,17,17,17,0} }, { 'o', {0,0,14,17,17,17,14,0} },
    { 'p', {0,0,30,17,17,30,16,16} }, { 'q', {0,0,15,17,17,15,1,1} }, { 'r', {0,0,22,25,16,16,16,0} },
    { 's', {0,0,15,16,14,1,30,0} }, { 't', {8,8,28,8,8,9,6,0} }, { 'u', {0,0,17,17,17,19,13,0} },
    { 'v', {0,0,17,17,17,10,4,0} }, { 'w', {0,0,17,17,21,21,10,0} }, { 'x', {0,0,17,10,4,10,17,0} },
    { 'y', {0,0,17,17,17,15,1,14} }, { 'z', {0,0,31,2,4,8,31,0} },
    { '0', {14,17,19,21,25,17,14,0} }, { '1', {4,12,4,4,4,4,14,0} }, { '2', {14,17,1,2,4,8,31,0} },
    { '3', {30,1,1,14,1,1,30,0} }, { '4', {2,6,10,18,31,2,2,0} }, { '5', {31,16,30,1,1,17,14,0} },
    { '6', {6,8,16,30,17,17,14,0} }, { '7', {31,1,2,4,8,8,8,0} }, { '8', {14,17,17,14,17,17,14,0} },
    { '9', {14,17,17,15,1,2,12,0} },
    { '.', {0,0,0,0,0,12,12,0} }, { ',', {0,0,0,0,0,12,4,8} }, { ':', {0,12,12,0,12,12,0,0} },
    { '-', {0,0,0,31,0,0,0,0} }, { '+', {0,4,4,31,4,4,0,0} }, { '%', {25,26,2,4,8,11,19,0} },
    { '/', {1,2,2,4,8,8,16,0} }, { '!', {4,4,4,4,4,0,4,0} }, { '?', {14,17,1,2,4,0,4,0} },
    { '\'', {4,4,8,0,0,0,0,0} }, { '(', {2,4,8,8,8,4,2,0} }, { ')', {8,4,2,2,2,4,8,0} },
    { '*', {0,4,21,14,21,4,0,0} }, { '&', {12,18,20,8,21,18,13,0} }, { '>', {8,4,2,1,2,4,8,0} },
    { '<', {2,4,8,16,8,4,2,0} }, { '=', {0,0,31,0,31,0,0,0} }, { '_', {0,0,0,0,0,0,31,0} },
    { '#', {10,10,31,10,31,10,10,0} }, { '|', {4,4,4,4,4,4,4,0} }, { '"', {10,10,0,0,0,0,0,0} },
};

static const Glyph *find(char ch)
{
    for (size_t i = 0; i < sizeof glyphs / sizeof glyphs[0]; i++)
        if (glyphs[i].ch == ch) return &glyphs[i];
    return NULL;
}

/* One code point of UTF-8, mapped onto what the faces can show. */
static char next_char(const char **s)
{
    unsigned char c = (unsigned char)**s;
    (*s)++;
    if (c < 0x80) return (char)c;
    while (((unsigned char)**s & 0xc0) == 0x80) (*s)++;
    return '?';
}

static void span(const Glyph *g, int *first, int *width)
{
    int all = 0;
    for (int r = 0; r < 8; r++) all |= g->r[r];
    int left = 0, right = 4;
    while (left < 4 && !(all & (16 >> left))) left++;
    while (right > left && !(all & (16 >> right))) right--;
    *first = left;
    *width = right - left + 1;
}

static void draw_glyph(Canvas *c, int x, int y, const Glyph *g, int first, uint32_t rgb)
{
    for (int r = 0; r < 8; r++)
        for (int k = 0; k < 5; k++)
            if (g->r[r] & (16 >> k)) g_pixel(c, x + k - first, y + r, rgb);
}

static int proportional(Canvas *c, int x, int y, const char *s, uint32_t rgb)
{
    int start = x;
    while (*s) {
        char ch = next_char(&s);
        if (ch == ' ') { x += 4; continue; }
        const Glyph *g = find(ch);
        if (g == NULL) g = find('?');
        int first, width;
        span(g, &first, &width);
        if (c != NULL) draw_glyph(c, x, y, g, first, rgb);
        x += width + 1;
    }
    return x > start ? x - start - 1 : 0;
}

int g_text(Canvas *c, int x, int y, const char *s, uint32_t rgb) { return proportional(c, x, y, s, rgb); }
int g_text_width(const char *s) { return proportional(NULL, 0, 0, s, 0); }

int g_caps(Canvas *c, int x, int y, const char *s, uint32_t rgb)
{
    int start = x;
    while (*s) {
        char ch = next_char(&s);
        if (ch >= 'a' && ch <= 'z') ch = (char)(ch - 32);
        const Glyph *g = find(ch);
        if (ch != ' ') draw_glyph(c, x, y, g != NULL ? g : find('?'), 0, rgb);
        x += 6;
    }
    return x - start;
}

/* 3 x 5 micro capitals: fifteen bits, top row first. */
typedef struct { char ch; uint16_t bits; } Micro;
static const Micro micros[] = {
    {'A',0x2BED},{'B',0x6BAE},{'C',0x3923},{'D',0x6B6E},{'E',0x79A7},{'F',0x79A4},{'G',0x396B},
    {'H',0x5BED},{'I',0x7497},{'J',0x126A},{'K',0x5BAD},{'L',0x4927},{'M',0x5FED},{'N',0x6B6D},
    {'O',0x2B6A},{'P',0x6BA4},{'Q',0x2B73},{'R',0x6BAD},{'S',0x388E},{'T',0x7492},{'U',0x5B6F},
    {'V',0x5B6A},{'W',0x5BFD},{'X',0x5AAD},{'Y',0x5A92},{'Z',0x72A7},
    {'0',0x7B6F},{'1',0x2C97},{'2',0x73E7},{'3',0x72CF},{'4',0x5BC9},{'5',0x79CF},{'6',0x79EF},
    {'7',0x7249},{'8',0x7BEF},{'9',0x7BCF},
    {'+',0x05D0},{'-',0x01C0},{'.',0x0002},{'/',0x12A4},{'%',0x52A5},{':',0x0410},{'!',0x2482},
    {'>',0x4454},{'<',0x1511},{'&',0x2AAB},
};

static int micro(Canvas *c, int x, int y, const char *s, uint32_t rgb)
{
    int start = x;
    while (*s) {
        char ch = next_char(&s);
        if (ch >= 'a' && ch <= 'z') ch = (char)(ch - 32);
        if (ch != ' ' && c != NULL) {
            for (size_t i = 0; i < sizeof micros / sizeof micros[0]; i++) {
                if (micros[i].ch != ch) continue;
                for (int r = 0; r < 5; r++)
                    for (int k = 0; k < 3; k++)
                        if (micros[i].bits & (1u << (14 - r * 3 - k))) g_pixel(c, x + k, y + r, rgb);
                break;
            }
        }
        x += ch == ' ' ? 3 : 4;
    }
    return x > start ? x - start - 1 : 0;
}

int g_micro(Canvas *c, int x, int y, const char *s, uint32_t rgb) { return micro(c, x, y, s, rgb); }
int g_micro_width(const char *s) { return micro(NULL, 0, 0, s, 0); }

/* Seven-segment numerals, 9 x 15, with the unlit segments faintly visible. */
void g_digits(Canvas *c, int x, int y, const char *s, uint32_t on, uint32_t off)
{
    static const uint8_t segments[10] = { 0x77, 0x24, 0x5d, 0x6d, 0x2e, 0x6b, 0x7b, 0x25, 0x7f, 0x6f };
    for (; *s; s++, x += 11) {
        int lit = *s >= '0' && *s <= '9' ? segments[*s - '0'] : *s == '-' ? 0x08 : 0;
        static const int8_t box[7][4] = {
            { 1, 0, 7, 2 }, { 0, 1, 2, 6 }, { 7, 1, 2, 6 }, { 1, 6, 7, 2 }, { 0, 8, 2, 6 }, { 7, 8, 2, 6 }, { 1, 13, 7, 2 },
        };
        for (int b = 0; b < 7; b++)
            g_fill(c, x + box[b][0], y + box[b][1], box[b][2], box[b][3], lit & (1 << b) ? on : off);
    }
}
