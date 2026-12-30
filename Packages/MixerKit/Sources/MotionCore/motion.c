#include "MotionCore.h"

#include <math.h>
#include <string.h>

#define PI 3.14159265358979323846
#define REST_SPEED 6.0
#define MAX_SPEED 2600.0
#define RESTITUTION 0.55

static double clampd(double v, double lo, double hi) { return !(v >= lo) ? lo : v > hi ? hi : v; }

void mx_motion_init(MXMotion *m, double x, double y)
{
    memset(m, 0, sizeof *m);
    m->mode = MXMoveStill;
    m->x = x;
    m->y = y;
    mx_motion_set_intensity(m, 0.5);
}

void mx_motion_set_intensity(MXMotion *m, double intensity)
{
    double i = clampd(intensity, 0.0, 1.0);
    m->bounce_speed = 70.0 + 250.0 * i;
    m->friction = 4.0 - 3.0 * i;
    m->fling_scale = 0.5 + 0.9 * i;
}

static void stop(MXMotion *m) { m->vx = 0; m->vy = 0; }

void mx_motion_set_mode(MXMotion *m, MXMoveMode mode, uint32_t seed)
{
    m->mode = mode;
    if (mode == MXMoveStill) {
        stop(m);
    } else if (mode == MXMoveBounce) {
        double speed = hypot(m->vx, m->vy);
        double angle = speed > 1.0 ? atan2(m->vy, m->vx)
                                   : (25.0 + (double)(seed % 41)) * PI / 180.0 + (double)((seed >> 8) % 4) * PI / 2;
        /* Keep both axes lively: never run parallel to an edge. */
        double cx = cos(angle), cy = sin(angle);
        double a = atan2(fabs(cy), fabs(cx));
        a = clampd(a, 25.0 * PI / 180.0, 65.0 * PI / 180.0);
        double initial = clampd(speed, 30.0, MAX_SPEED);    /* eases up to bounce_speed */
        m->vx = copysign(cos(a), cx) * initial;
        m->vy = copysign(sin(a), cy) * initial;
    }
}

static void add_sample(MXMotion *m, double x, double y, double t)
{
    if (m->sample_count == MX_DRAG_SAMPLES) {
        for (int i = 1; i < MX_DRAG_SAMPLES; i++) {
            m->sample_x[i - 1] = m->sample_x[i];
            m->sample_y[i - 1] = m->sample_y[i];
            m->sample_t[i - 1] = m->sample_t[i];
        }
        m->sample_count--;
    }
    m->sample_x[m->sample_count] = x;
    m->sample_y[m->sample_count] = y;
    m->sample_t[m->sample_count] = t;
    m->sample_count++;
}

void mx_motion_drag_begin(MXMotion *m, double px, double py, double t)
{
    m->dragging = true;
    m->returning = false;
    stop(m);
    m->grab_x = px - m->x;
    m->grab_y = py - m->y;
    m->target_x = m->x;
    m->target_y = m->y;
    m->sample_count = 0;
    add_sample(m, px, py, t);
}

void mx_motion_drag_move(MXMotion *m, double px, double py, double t)
{
    if (!m->dragging) return;
    m->target_x = px - m->grab_x;
    m->target_y = py - m->grab_y;
    add_sample(m, px, py, t);
    if (m->mode == MXMoveStill) { m->x = m->target_x; m->y = m->target_y; }
}

void mx_motion_drag_end(MXMotion *m, double t)
{
    if (!m->dragging) return;
    m->dragging = false;
    stop(m);
    if (m->mode != MXMoveFloat || m->sample_count < 2) return;

    /* Velocity over the last tenth of a second; a pointer held still throws nothing. */
    uint32_t last = m->sample_count - 1, first = last;
    while (first > 0 && t - m->sample_t[first - 1] <= 0.1) first--;
    if (first == last || t - m->sample_t[last] > 0.08) return;
    double span = m->sample_t[last] - m->sample_t[first];
    if (span < 0.004) return;
    m->vx = (m->sample_x[last] - m->sample_x[first]) / span * m->fling_scale;
    m->vy = (m->sample_y[last] - m->sample_y[first]) / span * m->fling_scale;
    double speed = hypot(m->vx, m->vy);
    if (speed > MAX_SPEED) { m->vx *= MAX_SPEED / speed; m->vy *= MAX_SPEED / speed; }
}

/* Reflects one axis. Returns the edge hit, or 0. */
static uint32_t wall(double *position, double *velocity, double low, double high,
                     double restitution, uint32_t low_edge, uint32_t high_edge, double *speed)
{
    if (high < low) return 0;
    if (*position < low) {
        double incoming = -*velocity;
        *position = clampd(low + (low - *position) * restitution, low, high);
        if (incoming > 0) {
            *velocity = incoming * restitution;
            if (incoming > *speed) *speed = incoming;
            return low_edge;
        }
    } else if (*position > high) {
        double incoming = *velocity;
        *position = clampd(high - (*position - high) * restitution, low, high);
        if (incoming > 0) {
            *velocity = -incoming * restitution;
            if (incoming > *speed) *speed = incoming;
            return high_edge;
        }
    }
    return 0;
}

void mx_motion_clamp(MXMotion *m, MXRect b, double width, double height)
{
    double max_x = b.x + b.width - width, max_y = b.y + b.height - height;
    m->x = max_x < b.x ? b.x : clampd(m->x, b.x, max_x);
    m->y = max_y < b.y ? max_y : clampd(m->y, b.y, max_y);
}

MXHit mx_motion_step(MXMotion *m, MXRect b, double width, double height, double dt)
{
    MXHit hit = { 0, 0, 0, 0 };
    dt = clampd(dt, 0.0, 0.05);        /* a stalled frame must not teleport the window */

    if (m->dragging) {
        if (m->mode != MXMoveStill) {  /* a little weight behind the pointer */
            double k = 1.0 - exp(-24.0 * dt);
            m->x += (m->target_x - m->x) * k;
            m->y += (m->target_y - m->y) * k;
        }
        return hit;
    }

    if (m->mode == MXMoveStill) { m->returning = false; mx_motion_clamp(m, b, width, height); return hit; }

    /* Dropped well outside the screen: glide back instead of jumping. */
    MXMotion inside = *m;
    mx_motion_clamp(&inside, b, width, height);
    double away = fmax(fabs(inside.x - m->x), fabs(inside.y - m->y));
    if (away > 60.0 || (m->returning && away > 0.5)) {
        double k = 1.0 - exp(-14.0 * dt);
        m->x += (inside.x - m->x) * k;
        m->y += (inside.y - m->y) * k;
        if (m->mode == MXMoveFloat) stop(m);
        m->returning = true;
        return hit;
    }
    m->returning = false;

    if (m->mode == MXMoveBounce) {
        double speed = hypot(m->vx, m->vy);
        if (speed > 0.001) {
            double next = speed + (m->bounce_speed - speed) * (1.0 - exp(-2.0 * dt));
            m->vx *= next / speed;
            m->vy *= next / speed;
        }
    } else {
        double decay = exp(-m->friction * dt);
        m->vx *= decay;
        m->vy *= decay;
        if (hypot(m->vx, m->vy) < REST_SPEED) stop(m);
    }

    m->x += m->vx * dt;
    m->y += m->vy * dt;

    double restitution = m->mode == MXMoveBounce ? 1.0 : RESTITUTION;
    double max_x = b.x + b.width - width, max_y = b.y + b.height - height;
    hit.edges |= wall(&m->x, &m->vx, b.x, max_x, restitution, MXEdgeLeft, MXEdgeRight, &hit.speed);
    hit.edges |= wall(&m->y, &m->vy, b.y, max_y, restitution, MXEdgeBottom, MXEdgeTop, &hit.speed);
    mx_motion_clamp(m, b, width, height);

    if (hit.edges) {
        hit.x = (hit.edges & MXEdgeLeft) ? m->x : (hit.edges & MXEdgeRight) ? m->x + width : m->x + width / 2;
        hit.y = (hit.edges & MXEdgeBottom) ? m->y : (hit.edges & MXEdgeTop) ? m->y + height : m->y + height / 2;
    }
    return hit;
}

bool mx_motion_is_resting(const MXMotion *m)
{
    if (m->dragging || m->returning) return false;
    if (m->mode == MXMoveBounce) return false;
    return m->vx == 0 && m->vy == 0;
}
