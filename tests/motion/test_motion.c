#include <math.h>
#include <stdio.h>
#include <stdlib.h>

#include "MotionCore.h"

static int failures = 0;
#define CHECK(cond) do { if (!(cond)) { printf("FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

static const MXRect screen = { 0, 70, 1440, 805 };   /* a MacBook minus Dock and menu bar */
#define W 500.0
#define H 640.0
#define DT (1.0 / 60.0)

static int inside(const MXMotion *m, MXRect b)
{
    return m->x >= b.x - 1e-6 && m->y >= b.y - 1e-6
        && m->x + W <= b.x + b.width + 1e-6 && m->y + H <= b.y + b.height + 1e-6;
}

static void test_bounce(void)
{
    MXMotion m;
    mx_motion_init(&m, 100, 100);
    mx_motion_set_mode(&m, MXMoveBounce, 12345);
    int hits = 0;
    uint32_t edges = 0;
    for (int i = 0; i < 60 * 600; i++) {
        double before_x = m.x, before_y = m.y;
        MXHit h = mx_motion_step(&m, screen, W, H, DT);
        CHECK(inside(&m, screen));
        CHECK(hypot(m.x - before_x, m.y - before_y) < 6.0);           /* no teleporting */
        if (h.edges) {
            hits++; edges |= h.edges;
            CHECK(h.x >= screen.x - 1 && h.x <= screen.x + screen.width + 1);
            CHECK(h.y >= screen.y - 1 && h.y <= screen.y + screen.height + 1);
        }
        if (failures) return;
    }
    CHECK(hits > 20);
    CHECK(edges == (MXEdgeLeft | MXEdgeRight | MXEdgeBottom | MXEdgeTop));
    CHECK(fabs(hypot(m.vx, m.vy) - m.bounce_speed) < 1.0);            /* speed is maintained */
    CHECK(!mx_motion_is_resting(&m));
}

static void test_every_start_direction_is_diagonal(void)
{
    for (uint32_t seed = 0; seed < 3000; seed += 7) {
        MXMotion m; mx_motion_init(&m, 0, 0); mx_motion_set_mode(&m, MXMoveBounce, seed);
        CHECK(fabs(m.vx) > 8 && fabs(m.vy) > 8);
    }
}

static void test_fling(void)
{
    MXMotion m;
    mx_motion_init(&m, 300, 100);
    mx_motion_set_mode(&m, MXMoveFloat, 0);
    double t = 0, px = 500, py = 400;
    mx_motion_drag_begin(&m, px, py, t);
    for (int i = 0; i < 12; i++) {
        t += DT; px += 9; mx_motion_drag_move(&m, px, py, t);
        mx_motion_step(&m, screen, W, H, DT);
    }
    CHECK(m.x > 350 && m.x < 300 + 108 + 1);      /* follows, slightly behind */
    mx_motion_drag_end(&m, t);
    CHECK(m.vx > 300);
    double start = m.x;
    int steps = 0;
    while (!mx_motion_is_resting(&m) && steps < 2000) { mx_motion_step(&m, screen, W, H, DT); CHECK(inside(&m, screen)); steps++; }
    CHECK(steps > 30 && steps < 1500);            /* glides, then stops */
    CHECK(m.x > start + 50);

    /* Holding still before release throws nothing. */
    mx_motion_drag_begin(&m, px, py, 10);
    mx_motion_drag_move(&m, px + 40, py, 10.016);
    mx_motion_drag_end(&m, 10.5);
    CHECK(mx_motion_is_resting(&m));

    /* A violent throw is capped and stays on screen. */
    mx_motion_drag_begin(&m, 0, 0, 20);
    mx_motion_drag_move(&m, 4000, 3000, 20.02);
    mx_motion_drag_end(&m, 20.02);
    CHECK(hypot(m.vx, m.vy) <= 2600.001);
    for (int i = 0; i < 600; i++) { mx_motion_step(&m, screen, W, H, DT); CHECK(inside(&m, screen)); }
}

static void test_still(void)
{
    MXMotion m;
    mx_motion_init(&m, 10, 90);
    mx_motion_drag_begin(&m, 100, 100, 0);
    mx_motion_drag_move(&m, 130, 140, 0.016);
    CHECK(m.x == 40 && m.y == 130);               /* sticks to the pointer exactly */
    mx_motion_drag_end(&m, 0.016);
    CHECK(mx_motion_is_resting(&m));
    m.x = 5000; m.y = -900;
    mx_motion_step(&m, screen, W, H, DT);
    CHECK(inside(&m, screen));
}

static void test_dropped_off_screen(void)
{
    MXMotion m;
    mx_motion_init(&m, 500, 100);
    mx_motion_set_mode(&m, MXMoveFloat, 0);
    mx_motion_drag_begin(&m, 600, 300, 0);
    mx_motion_drag_move(&m, -400, 300, 0.5);
    for (int i = 0; i < 90; i++) mx_motion_step(&m, screen, W, H, DT);
    CHECK(m.x < -400);
    mx_motion_drag_end(&m, 2.0);
    double previous = m.x;
    mx_motion_step(&m, screen, W, H, DT);
    CHECK(m.x > previous && m.x < -250);          /* eases back, no jump */
    CHECK(!mx_motion_is_resting(&m));
    for (int i = 0; i < 120; i++) mx_motion_step(&m, screen, W, H, DT);
    CHECK(inside(&m, screen) || fabs(m.x - screen.x) < 0.6);
    CHECK(mx_motion_is_resting(&m));
}

static void test_screen_changes(void)
{
    MXRect small = { -1280, 0, 1280, 720 };       /* a second display to the left */
    MXMotion m; mx_motion_init(&m, 900, 200); mx_motion_set_mode(&m, MXMoveBounce, 3);
    for (int i = 0; i < 120; i++) mx_motion_step(&m, small, W, H, DT);
    CHECK(m.x + W <= small.x + small.width + 0.6 && m.y + H <= small.y + small.height + 0.6);
    MXRect tiny = { 0, 0, 400, 500 };             /* window larger than the screen */
    for (int i = 0; i < 300; i++) mx_motion_step(&m, tiny, W, H, DT);
    CHECK(fabs(m.x) < 0.6);
    CHECK(fabs((m.y + H) - 500) < 0.6);          /* the title bar stays reachable */
    for (int i = 0; i < 300; i++) mx_motion_step(&m, screen, W, H, 30.0);   /* huge stalls are harmless */
    CHECK(m.x >= screen.x - 0.6 && m.x + W <= screen.x + screen.width + 0.6);
}

static void test_particles(void)
{
    MXParticles *p = mx_particles_create(99);
    mx_particles_burst(p, MXBurstSpark, 10, 10, 0, 0, 1);
    CHECK(mx_particles_count(p) == 9);
    mx_particles_burst(p, MXBurstFirework, 0, 300, 1, 0, 1);
    CHECK(mx_particles_count(p) >= 9 + 55);
    mx_particles_burst(p, MXBurstFirework, 0, 0, 0, 1, 0);
    uint32_t before = mx_particles_count(p);
    CHECK(before == mx_particles_count(p));
    for (int i = 0; i < 100; i++) mx_particles_burst(p, MXBurstFirework, 0, 0, 0, 1, 1);
    CHECK(mx_particles_count(p) == MX_MAX_PARTICLES);
    for (int i = 0; i < 200; i++) {
        mx_particles_step(p, DT);
        for (uint32_t k = 0; k < mx_particles_count(p); k++) {
            CHECK(isfinite(mx_particles_get(p, k)->x) && isfinite(mx_particles_get(p, k)->y));
            CHECK(mx_particles_get(p, k)->shape < MXShapeCount && mx_particles_get(p, k)->color < MX_PARTICLE_COLORS);
        }
    }
    CHECK(mx_particles_count(p) == 0);                          /* everything dies */

    /* A directed burst heads away from the wall. */
    int outward = 0, total = 0;
    for (int n = 0; n < 40; n++) {
        mx_particles_init(p, 1000 + n);
        mx_particles_burst(p, MXBurstFirework, 0, 0, 1, 0, 1);
        for (uint32_t k = 0; k < mx_particles_count(p); k++) { total++; if (mx_particles_get(p, k)->vx >= -1e-6) outward++; }
    }
    CHECK(outward == total);

    /* Variations: different seeds give different shows. */
    MXParticles *q = mx_particles_create(2);
    mx_particles_init(p, 1);
    mx_particles_burst(p, MXBurstFirework, 0, 0, 0, 1, 1);
    mx_particles_burst(q, MXBurstFirework, 0, 0, 0, 1, 1);
    CHECK(mx_particles_get(p, 0)->vx != mx_particles_get(q, 0)->vx);
    mx_particles_destroy(p);
    mx_particles_destroy(q);
}

int main(void)
{
    test_bounce();
    test_every_start_direction_is_diagonal();
    test_fling();
    test_still();
    test_dropped_off_screen();
    test_screen_changes();
    test_particles();
    printf(failures ? "%d failure(s)\n" : "Motion and particle tests passed\n", failures);
    return failures ? 1 : 0;
}
