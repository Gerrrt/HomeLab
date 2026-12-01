#!/usr/bin/env python3
"""Hold the office wall's stylesheet to the sizes and contrast it is read at.

Usage:
  scripts/check_wall_css.py              check stacks/sensitive/wall/wall.css
  scripts/check_wall_css.py --self-test  run the fixtures below

WHY THIS EXISTS

The wall (ADR-0119) is a 40" 1080p screen read from about seven feet. At that
distance one CSS pixel on the fixed 1920x1080 stage is about 0.46mm, so a
20px label is the smallest that still reads, and a dim grey that looks fine
on a laptop at arm's length goes to mush. wall.css says so in its header, but
a header is advice: the 2026-12-01 pass found its quietest colour, --mute,
used for every label and the status bar, at 3.5:1 on the node tiles, under
the 4.5:1 WCAG AA sets for text that size. Nothing had measured it.

WHAT IT CHECKS

  - every font size, in `font:` or `font-size:`, is in px and at least
    MIN_PX. The stage is a fixed 1920x1080 scaled as a whole, so px is the
    unit the screen is designed in, and em or rem would hide a size from
    this check;
  - every `color:` resolves, through :root's custom properties, to a hex
    colour, or is transparent, inherit or currentColor;
  - every such colour has at least MIN_CONTRAST against every surface in
    SURFACES, the backgrounds text is drawn on. Checking each colour against
    every surface, not the one each rule happens to sit on, is deliberately
    stricter: a class moved from the stage to a tile stays legible.

WHAT IT DOES NOT CHECK

Colours wall.js sets at run time (it sets none today, only the stage's
transform), the dots and bars that are not text, and whether a layout fits:
that is the render journey's job, in a browser.
"""

from __future__ import annotations

import pathlib
import re
import sys

REPO = pathlib.Path(__file__).resolve().parent.parent
CSS = "stacks/sensitive/wall/wall.css"

MIN_PX = 20.0
MIN_CONTRAST = 4.5
SURFACES = ("--bg-deep", "--bg", "--panel", "--panel-2")
PASSTHROUGH = {"transparent", "inherit", "currentcolor", "initial", "unset"}

HEX = re.compile(r"^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6})$")
VAR = re.compile(r"^var\(\s*(--[\w-]+)\s*\)$")
BLOCK = re.compile(r"([^{}]+)\{([^{}]*)\}")
SIZE = re.compile(r"(?:^|\s)(\d+(?:\.\d+)?)(px|em|rem|%|pt|vh|vw|ch|ex)?(?=/|\s|$)")


def strip_comments(text: str) -> str:
    return re.sub(r"/\*.*?\*/", "", text, flags=re.DOTALL)


def declarations(text: str) -> list[tuple[str, str, str]]:
    """(selector, property, value) for every declaration in an innermost block."""
    out = []
    for m in BLOCK.finditer(strip_comments(text)):
        selector = " ".join(m.group(1).split())
        for decl in m.group(2).split(";"):
            if ":" not in decl:
                continue
            prop, value = decl.split(":", 1)
            out.append((selector, prop.strip().lower(), " ".join(value.split())))
    return out


def custom_properties(decls: list[tuple[str, str, str]]) -> dict[str, str]:
    return {p: v for s, p, v in decls if s == ":root" and p.startswith("--")}


def expand(hexcode: str) -> str:
    h = hexcode.lstrip("#")
    return "#" + ("".join(c * 2 for c in h) if len(h) == 3 else h).lower()


def luminance(hexcode: str) -> float:
    h = expand(hexcode)
    channels = [int(h[i : i + 2], 16) / 255 for i in (1, 3, 5)]
    lin = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in channels]
    return 0.2126 * lin[0] + 0.7152 * lin[1] + 0.0722 * lin[2]


def contrast(a: str, b: str) -> float:
    hi, lo = sorted((luminance(a), luminance(b)), reverse=True)
    return (hi + 0.05) / (lo + 0.05)


def resolve(value: str, props: dict[str, str], depth: int = 0) -> str | None:
    """A hex colour, the lower-cased passthrough keyword, or None."""
    v = value.strip()
    if v.lower() in PASSTHROUGH:
        return v.lower()
    if HEX.match(v):
        return expand(v)
    m = VAR.match(v)
    if m and depth < 8 and m.group(1) in props:
        return resolve(props[m.group(1)], props, depth + 1)
    return None


def font_size(prop: str, value: str) -> tuple[float, str] | None:
    """The size in a `font` shorthand or a `font-size`, as (number, unit)."""
    if prop == "font-size":
        m = SIZE.match(" " + value)
    elif prop == "font":
        # The size is the token before the optional /line-height and the
        # family; weights (500, 700) carry no unit and are skipped.
        m = next((s for s in SIZE.finditer(value) if s.group(2)), None)
    else:
        return None
    if not m:
        return None
    return float(m.group(1)), m.group(2) or ""


def check(css_text: str) -> list[str]:
    problems: list[str] = []
    decls = declarations(css_text)
    props = custom_properties(decls)

    surfaces: dict[str, str] = {}
    for name in SURFACES:
        hexcode = resolve(f"var({name})", props)
        if hexcode is None or hexcode in PASSTHROUGH:
            problems.append(f"surface {name} is not a hex colour in :root")
        else:
            surfaces[name] = hexcode

    for selector, prop, value in decls:
        if selector == ":root":
            continue
        size = font_size(prop, value)
        if size is not None:
            number, unit = size
            if unit != "px":
                problems.append(f"{selector}: {prop} {value!r} is not in px (the stage is a fixed 1920x1080)")
            elif number < MIN_PX:
                problems.append(f"{selector}: {number:g}px is under {MIN_PX:g}px")
        if prop != "color":
            continue
        colour = resolve(value, props)
        if colour is None:
            problems.append(f"{selector}: color {value!r} does not resolve to a hex colour")
            continue
        if colour in PASSTHROUGH:
            continue
        for name, surface in surfaces.items():
            ratio = contrast(colour, surface)
            if ratio < MIN_CONTRAST:
                problems.append(f"{selector}: color {value} is {ratio:.2f}:1 on {name}, under {MIN_CONTRAST:g}:1")
    return problems


def self_test() -> int:
    root = """:root {
  --bg-deep: #16161e; --bg: #1a1b26; --panel: #1f2335; --panel-2: #24283b;
  --fg: #c0caf5; --mute: #888fb6; --old-mute: #737aa2; --alias: var(--fg);
}
"""
    cases: list[tuple[str, str, bool]] = [
        ("a bright label at 20px passes", ".a { font: 500 20px/1 var(--mono); color: var(--fg); }", True),
        ("the lifted --mute passes on every surface", ".a { color: var(--mute); }", True),
        ("the old --mute fails on the tiles", ".a { color: var(--old-mute); }", False),
        ("a colour through two var() hops resolves", ".a { color: var(--alias); }", True),
        ("a literal dim hex fails", ".a { color: #555; }", False),
        ("an unknown custom property fails", ".a { color: var(--nope); }", False),
        ("a named colour does not resolve and fails", ".a { color: grey; }", False),
        ("transparent and currentColor pass", ".a { color: transparent; } .b { color: currentColor; }", True),
        ("18px in a font shorthand fails", ".a { font: 400 18px/1.2 var(--sans); }", False),
        ("font-size under the floor fails", ".a { font-size: 16px; }", False),
        ("a size in em fails", ".a { font: 600 1.2em/1 var(--sans); }", False),
        ("a size in rem via font-size fails", ".a { font-size: 2rem; }", False),
        ("a weight alone is not taken for a size", ".a { font: 700 76px/1 var(--mono); }", True),
        (
            "a dim colour inside @media is still checked",
            "@media (prefers-reduced-motion: no-preference) { .a { color: #444; } }",
            False,
        ),
        ("a small size inside a comment is ignored", "/* .a { font-size: 9px; } */ .b { font-size: 22px; }", True),
    ]
    results: list[tuple[str, bool]] = []
    for label, body, want_ok in cases:
        got_ok = not check(root + body)
        results.append((label, got_ok == want_ok))
    results.append(("a :root missing a surface fails", bool(check(":root { --bg: #000; }\n"))))
    real = (REPO / CSS).read_text(encoding="utf-8")
    results.append(("the real wall.css passes", not check(real)))
    failed = [label for label, ok in results if not ok]
    for label, ok in results:
        print(f"  {'PASS' if ok else 'FAIL'} {label}")
    print(f"{len(results) - len(failed)}/{len(results)} fixtures passed")
    return 1 if failed else 0


def main() -> int:
    if "--self-test" in sys.argv[1:]:
        return self_test()
    problems = check((REPO / CSS).read_text(encoding="utf-8"))
    for p in problems:
        print(f"check_wall_css: {p}", file=sys.stderr)
    if problems:
        return 1
    print(f"wall css OK — every size at least {MIN_PX:g}px, every text colour at least {MIN_CONTRAST:g}:1")
    return 0


if __name__ == "__main__":
    sys.exit(main())
