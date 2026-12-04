"""Figure readability on a small phone (founder 4 Dec): a question figure is used in a game (Night Battle, games)
only if it stays readable on a 360x640 phone; otherwise the question stays in the lessons only.

Rule (same as the app's figureReadable() in lib/data/games/):
  - the figure is drawn 328 dp wide (360 minus margins);
  - every text size in the SVG, scaled by 328 / viewBox width, must be >= 10 dp;
  - the scaled height (viewBox height * 328 / width) must be <= 300 dp (room for the question and options);
  - a figure that cannot be measured (no inline SVG, no viewBox) is NOT readable.
"""
from __future__ import annotations

import re

PHONE_W = 328.0
MIN_TEXT_DP = 10.0
MAX_H_DP = 300.0
DEFAULT_TEXT = 16.0  # SVG default font size when a <text> sets none

_VIEWBOX = re.compile(r'viewBox\s*=\s*"\s*[-\d.]+[\s,]+[-\d.]+[\s,]+([\d.]+)[\s,]+([\d.]+)\s*"')
_FONT_ATTR = re.compile(r'font-size\s*=\s*"\s*([\d.]+)(?:px)?\s*"')
_FONT_CSS = re.compile(r'font-size\s*:\s*([\d.]+)(?:px)?')


def svg_of(fig) -> str | None:
    if isinstance(fig, dict):
        asset = fig.get('asset') if isinstance(fig.get('asset'), dict) else fig
        svg = asset.get('svg')
        return svg if isinstance(svg, str) and '<svg' in svg else None
    return None


def readable(fig) -> bool:
    svg = svg_of(fig)
    if not svg:
        return False
    m = _VIEWBOX.search(svg)
    if not m:
        return False
    w, h = float(m.group(1)), float(m.group(2))
    if w <= 0 or h <= 0:
        return False
    scale = PHONE_W / w
    if h * scale > MAX_H_DP:
        return False
    sizes = [float(x) for x in _FONT_ATTR.findall(svg) + _FONT_CSS.findall(svg)]
    if '<text' in svg and not sizes:
        sizes = [DEFAULT_TEXT]
    return all(s * scale >= MIN_TEXT_DP for s in sizes)
