#include "MotionCore.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

#define TAU 6.28318530717958647692

struct MXParticles {
    MXParticle items[MX_MAX_PARTICLES];
    uint32_t count;
    uint32_t seed;
};

static double unit(MXParticles *p)     /* 0 ..< 1, deterministic from the seed */
{
    uint32_t s = p->seed;
    s ^= s << 13; s ^= s >> 17; s ^= s << 5;
    p->seed = s;
    return (double)(s >> 8) / 16777216.0;
}

static double between(MXParticles *p, double lo, double hi) { return lo + (hi - lo) * unit(p); }

void mx_particles_init(MXParticles *p, uint32_t seed)
{
    memset(p, 0, sizeof *p);
    p->seed = seed ? seed : 0x2002u;
}

MXParticles *mx_particles_create(uint32_t seed)
{
    MXParticles *p = malloc(sizeof *p);
    if (p != NULL) mx_particles_init(p, seed);
    return p;
}

void mx_particles_destroy(MXParticles *p) { free(p); }

uint32_t mx_particles_count(const MXParticles *p) { return p->count; }

const MXParticle *mx_particles_get(const MXParticles *p, uint32_t index) { return &p->items[index]; }

static MXParticle *slot(MXParticles *p)
{
    if (p->count < MX_MAX_PARTICLES) return &p->items[p->count++];
    uint32_t oldest = 0;
    double worst = -1;
    for (uint32_t i = 0; i < p->count; i++) {
        double used = p->items[i].age / p->items[i].life;
        if (used > worst) { worst = used; oldest = i; }
    }
    return &p->items[oldest];
}

static void emit(MXParticles *p, double x, double y, double angle, double speed, double life,
                 double size, int shape, int color, double gravity, double drag)
{
    MXParticle *q = slot(p);
    q->x = x; q->y = y;
    q->vx = cos(angle) * speed; q->vy = sin(angle) * speed;
    q->age = 0; q->life = life; q->size = size;
    q->gravity = gravity; q->drag = drag;
    q->shape = (uint8_t)shape; q->color = (uint8_t)color;
    q->twinkle = unit(p) < 0.35;
}

void mx_particles_burst(MXParticles *p, MXBurst kind, double x, double y,
                        double nx, double ny, double amount)
{
    if (!(amount > 0)) return;
    if (amount > 1) amount = 1;
    int directed = nx != 0 || ny != 0;
    double facing = atan2(ny, nx);
    double arc = directed ? TAU * 0.5 : TAU;
    double base = directed ? facing - arc / 2 : 0;

    if (kind == MXBurstSpark) {
        int count = (int)ceil(9 * amount);
        int color = (int)(unit(p) * MX_PARTICLE_COLORS);
        for (int i = 0; i < count; i++)
            emit(p, x, y, TAU * i / count + between(p, -0.3, 0.3), between(p, 50, 140),
                 between(p, 0.22, 0.45), between(p, 4, 8), (int)(unit(p) * 4),
                 unit(p) < 0.6 ? color : 4, -60, 3.0);
        return;
    }
    if (kind == MXBurstZap) {
        int count = (int)ceil(6 * amount);
        for (int i = 0; i < count; i++)
            emit(p, x + between(p, -6, 6), y + between(p, -6, 6), between(p, 0, TAU),
                 between(p, 40, 110), between(p, 0.12, 0.28), between(p, 6, 11),
                 MXShapeBolt, unit(p) < 0.5 ? 1 : 2, 0, 2.0);
        return;
    }

    /* Fireworks come in four flavours so consecutive hits look different. */
    int flavour = (int)(unit(p) * 4);
    int a = (int)(unit(p) * MX_PARTICLE_COLORS), b = (a + 1 + (int)(unit(p) * 4)) % MX_PARTICLE_COLORS;
    int count = (int)ceil((flavour == 3 ? 70 : 55) * amount);
    for (int i = 0; i < count; i++) {
        double t = (i + unit(p)) / count;
        double angle = base + arc * t, speed, life = between(p, 0.6, 1.3), gravity = -240;
        int color = unit(p) < 0.5 ? a : b;
        int shape = (int)(unit(p) * 4);
        switch (flavour) {
        case 0:     /* ring */
            speed = between(p, 210, 240);
            break;
        case 1:     /* double ring */
            speed = (i & 1) ? between(p, 250, 290) : between(p, 120, 150);
            color = (i & 1) ? a : b;
            break;
        case 2:     /* fountain of stars */
            angle = (directed ? facing : TAU / 4) + between(p, -0.7, 0.7);
            speed = between(p, 120, 380);
            gravity = -420;
            shape = unit(p) < 0.5 ? MXShapeStar : MXShapeSparkle;
            break;
        default:    /* glitter */
            speed = between(p, 40, 330);
            color = (int)(unit(p) * MX_PARTICLE_COLORS);
            life = between(p, 0.5, 1.6);
            break;
        }
        emit(p, x, y, angle, speed, life, between(p, 4, 12), shape, color, gravity, 1.6);
    }
}

void mx_particles_step(MXParticles *p, double dt)
{
    if (!(dt > 0)) return;
    if (dt > 0.05) dt = 0.05;
    uint32_t i = 0;
    while (i < p->count) {
        MXParticle *q = &p->items[i];
        q->age += dt;
        if (q->age >= q->life) {
            *q = p->items[--p->count];
            continue;
        }
        double decay = exp(-q->drag * dt);
        q->vx *= decay;
        q->vy = q->vy * decay + q->gravity * dt;
        q->x += q->vx * dt;
        q->y += q->vy * dt;
        i++;
    }
}
