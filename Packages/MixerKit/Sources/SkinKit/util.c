#include "internal.h"

void s_copy(char *dst, const char *src, int size)
{
    int i = 0;
    if (src != NULL)
        for (; i < size - 1 && src[i] != 0; i++) dst[i] = src[i];
    dst[i] = 0;
}

void s_cat(char *dst, const char *src, int size)
{
    int i = 0;
    while (i < size - 1 && dst[i] != 0) i++;
    s_copy(dst + i, src, size - i);
}

void s_int(char *dst, int value, int size)
{
    char tmp[14];
    int n = 0;
    unsigned v = value < 0 ? (unsigned)-(value + 1) + 1u : (unsigned)value;
    do { tmp[n++] = (char)('0' + v % 10); v /= 10; } while (v);
    if (value < 0) tmp[n++] = '-';
    int i = 0;
    while (n > 0 && i < size - 1) dst[i++] = tmp[--n];
    dst[i] = 0;
}

/* Good to a few thousandths, which is far finer than a knob can show. Saves needing libm. */
float m_log2(float x)
{
    union { float f; uint32_t i; } v = { x > 1e-30f ? x : 1e-30f };
    int exponent = (int)((v.i >> 23) & 255) - 127;
    v.i = (v.i & 0x007fffffu) | 0x3f800000u;
    float m = v.f;
    return (float)exponent + (-1.7417939f + (2.8212026f + (-1.4699568f + (0.44717955f - 0.056570851f * m) * m) * m) * m);
}

float m_pow2(float x)
{
    if (x < -30) x = -30;
    if (x > 30) x = 30;
    int whole = (int)x;
    if ((float)whole > x) whole--;
    float f = x - (float)whole;
    float p = 1.0f + f * (0.6931472f + f * (0.2402265f + f * (0.0555041f + f * (0.0096181f + f * 0.0013498f))));
    union { uint32_t i; float f; } scale = { (uint32_t)(whole + 127) << 23 };
    return p * scale.f;
}
