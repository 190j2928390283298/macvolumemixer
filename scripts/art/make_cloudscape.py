#!/usr/bin/env python3
"""Draws the original default backdrop, a blue sky with cumulus clouds. Needs numpy and Pillow.

    python3 scripts/art/make_cloudscape.py App/Resources/Art/cloudscape.jpg
"""
import sys

import numpy as np
from PIL import Image

W, H = 1400, 1600
rng = np.random.default_rng(2002)


def value_noise(cell_x, cell_y):
    """Smoothly interpolated random grid, sampled at every pixel."""
    gx, gy = W // cell_x + 3, H // cell_y + 3
    grid = rng.random((gy, gx))
    x = np.arange(W) / cell_x
    y = np.arange(H) / cell_y
    xi, yi = x.astype(int), y.astype(int)
    fx, fy = x - xi, y - yi
    fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
    top = grid[yi][:, xi] * (1 - fx) + grid[yi][:, xi + 1] * fx
    bottom = grid[yi + 1][:, xi] * (1 - fx) + grid[yi + 1][:, xi + 1] * fx
    return top * (1 - fy)[:, None] + bottom * fy[:, None]


def fractal(cell, octaves, gain=0.55):
    total, norm, amplitude = 0, 0, 1.0
    for o in range(octaves):
        size = max(2, cell >> o)
        total = total + amplitude * value_noise(size, max(2, int(size * 0.8)))
        norm += amplitude
        amplitude *= gain
    return total / norm


def smoothstep(a, b, v):
    t = np.clip((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


yy, xx = np.mgrid[0:H, 0:W].astype(float)

# Sky: deep cobalt at the top fading to a pale horizon.
stops = np.array([0.0, 0.45, 0.8, 1.0])
colours = np.array([[14, 72, 176], [46, 126, 222], [118, 184, 244], [178, 219, 250]], float)
sky = np.stack([np.interp(yy / H, stops, colours[:, c]) for c in range(3)], axis=-1)

# A few big cloud masses; noise breaks up their outlines.
masses = [(260, 330, 330, 170), (1100, 200, 360, 150), (960, 760, 420, 210),
          (180, 1060, 340, 180), (720, 1390, 620, 190), (1330, 1190, 260, 170), (640, 90, 220, 90)]
shape = np.zeros((H, W))
for cx, cy, rx, ry in masses:
    dy = (yy - cy) / ry
    dy = np.where(dy > 0, dy * 1.7, dy)            # flatter undersides
    d = np.sqrt(((xx - cx) / rx) ** 2 + dy ** 2)
    shape = np.maximum(shape, np.clip(1.25 - d, 0, 1))

billow = fractal(220, 7, 0.58)
wisp = fractal(360, 6, 0.6)
density = shape * 0.95 + (billow - 0.5) * 1.5
alpha = smoothstep(0.16, 0.62, density)
alpha = np.maximum(alpha, smoothstep(0.62, 0.9, wisp) * 0.38)

# Light from the upper left: compare each point with density a little further up.
shifted = np.pad(density, ((34, 0), (18, 0)), mode="edge")[:H, :W]
lit = np.clip(0.62 + (density - shifted) * 1.25 + (fractal(70, 4) - 0.5) * 0.35, 0, 1)
shadow = np.array([172, 193, 226], float)
highlight = np.array([255, 255, 255], float)
cloud = shadow + (highlight - shadow) * lit[..., None]

image = sky * (1 - alpha[..., None]) + cloud * alpha[..., None]
image += rng.normal(0, 1.2, (H, W, 1))              # hides banding in the gradient
out = sys.argv[1] if len(sys.argv) > 1 else "cloudscape.jpg"
Image.fromarray(np.clip(image, 0, 255).astype(np.uint8)).save(out, quality=88)
