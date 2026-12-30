/*
 * Window physics and pixel particles. Plain C with no platform calls, so it is tested on
 * any OS. Units are screen points and seconds; y grows upwards, as in AppKit.
 */
#pragma once

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct { double x, y, width, height; } MXRect;

/* ---- Window motion ------------------------------------------------------------------ */

typedef enum { MXMoveBounce = 0, MXMoveFloat = 1, MXMoveStill = 2 } MXMoveMode;

enum { MXEdgeLeft = 1, MXEdgeRight = 2, MXEdgeBottom = 4, MXEdgeTop = 8 };

typedef struct {
    uint32_t edges;          /* MXEdge* bits, 0 when nothing was hit */
    double x, y;             /* where the window touched the boundary */
    double speed;            /* speed into the wall, points per second */
} MXHit;

#define MX_DRAG_SAMPLES 8

typedef struct {
    MXMoveMode mode;
    double x, y;             /* window origin */
    double vx, vy;
    double bounce_speed;     /* target speed while bouncing */
    double friction;         /* 1/s; higher stops sooner */
    double fling_scale;      /* multiplies the release velocity */
    bool dragging;
    bool returning;          /* easing back after being dropped off screen */
    double grab_x, grab_y;   /* pointer position minus window origin */
    double target_x, target_y;
    double sample_x[MX_DRAG_SAMPLES], sample_y[MX_DRAG_SAMPLES], sample_t[MX_DRAG_SAMPLES];
    uint32_t sample_count;
} MXMotion;

void mx_motion_init(MXMotion *m, double x, double y);
/* `intensity` is 0...1 and sets bounce speed, glide length and fling strength. */
void mx_motion_set_intensity(MXMotion *m, double intensity);
/* Keeps the current position. Entering bounce picks up the current heading if there is one. */
void mx_motion_set_mode(MXMotion *m, MXMoveMode mode, uint32_t seed);
void mx_motion_drag_begin(MXMotion *m, double pointer_x, double pointer_y, double time);
void mx_motion_drag_move(MXMotion *m, double pointer_x, double pointer_y, double time);
void mx_motion_drag_end(MXMotion *m, double time);
/* Advances by dt and keeps the window inside `bounds` (except while being dragged). */
MXHit mx_motion_step(MXMotion *m, MXRect bounds, double width, double height, double dt);
/* Pulls the window fully inside `bounds`. A window too big to fit keeps its top visible. */
void mx_motion_clamp(MXMotion *m, MXRect bounds, double width, double height);
/* True when stepping would change nothing, so the animation timer can stop. */
bool mx_motion_is_resting(const MXMotion *m);

/* ---- Particles ---------------------------------------------------------------------- */

#define MX_MAX_PARTICLES 600

typedef enum { MXShapeSquare, MXShapeStar, MXShapeCross, MXShapeSparkle, MXShapeBolt, MXShapeCount } MXShape;
typedef enum { MXBurstFirework, MXBurstSpark, MXBurstZap } MXBurst;

#define MX_PARTICLE_COLORS 6   /* lime, yellow, cyan, pink, white, orange */

typedef struct {
    double x, y, vx, vy;
    double age, life;
    double size;             /* points */
    double gravity, drag;
    uint8_t shape, color;
    uint8_t twinkle;
} MXParticle;

/* Opaque: Swift would import a 600-element array as an unwieldy tuple. */
typedef struct MXParticles MXParticles;

MXParticles *mx_particles_create(uint32_t seed);
void mx_particles_destroy(MXParticles *p);
/* Empties the system and restarts the random sequence. */
void mx_particles_init(MXParticles *p, uint32_t seed);
uint32_t mx_particles_count(const MXParticles *p);
/* `index` must be below the count. The pointer is only valid until the next burst or step. */
const MXParticle *mx_particles_get(const MXParticles *p, uint32_t index);
/*
 * Adds one burst at (x, y). (nx, ny) is the direction to favour, pointing away from the
 * wall that was hit; pass 0, 0 for all round. `amount` (0...1) scales the particle count.
 * Never exceeds MX_MAX_PARTICLES; the oldest are replaced.
 */
void mx_particles_burst(MXParticles *p, MXBurst kind, double x, double y,
                        double nx, double ny, double amount);
void mx_particles_step(MXParticles *p, double dt);

#ifdef __cplusplus
}
#endif
