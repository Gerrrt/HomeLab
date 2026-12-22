#!/usr/bin/env python3
"""Fail a tracked image that carries anything besides its pixels.

WHY THIS EXISTS

The repository is public, and an image can say more than it shows. A phone
photo carries the GPS fix and the camera's serial number in EXIF. A PNG can
hold free text in tEXt, zTXt and iTXt chunks, and draw.io writes the whole
editable diagram into one. Bytes after a PNG's IEND chunk are ignored by every
viewer, so whatever sits there goes unseen. When this check was written
(2026-11-29) two of the ten tracked images had exactly that:
docs/diagrams/previous/Network_Diagram.png held its draw.io source in a tEXt
chunk, and matrix_elysium.png carried 9.9 MB of another diagram's source
after IEND, with device names by room that docs/security.md keeps out of
every file. Both were stripped in the same PR. Git history still holds the
old bytes.

So this does not try to recognise sensitive metadata, which would be a list
that is never finished. For PNG it allows only what a rendered image needs and
fails everything else; JPEG is still the weaker denylist below:

  PNG   the critical chunks, plus the ancillary chunks that describe how to
        draw the pixels (colour space, gamma, background, physical size,
        transparency, palette histogram, modification time). No eXIf, no text
        chunk except a `Software` keyword, no chunk this list does not name,
        and nothing after IEND.
  JPEG  no APP1 (EXIF or XMP), APP13 (Photoshop/IPTC) or COM segment, and
        the file must end on an end-of-image marker. That is a denylist, and
        the end test only reads the last two bytes, so appended data that
        itself ends in FF D9 passes. No JPEG is tracked.
  other raster types in IMAGE_SUFFIXES are refused outright: none is
        tracked, and a new format should arrive with its own rules here
        rather than unchecked.
  SVG is not in IMAGE_SUFFIXES, so it is neither checked nor refused; 49 are
        tracked on 2026-12-21.

It reads the files git tracks, so an untracked scratch image never fails it.
It needs only the standard library, so the lint job runs it with no image or
pipx package.

To strip a PNG without touching its pixels, re-encode it, or drop the chunks:
  scripts/check_image_metadata.py --strip <file.png>
This rewrites the file keeping only the allowed chunks, ending at IEND.

Usage:
  scripts/check_image_metadata.py               check every tracked image
  scripts/check_image_metadata.py <file>...     check these files
  scripts/check_image_metadata.py --strip <png>... rewrite PNGs with only the allowed chunks
  scripts/check_image_metadata.py --self-test   run the fixtures
"""

from __future__ import annotations

import struct
import subprocess
import sys
import tempfile
import zlib
from pathlib import Path

PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"

# Critical chunks, and the ancillary ones that only describe how to render the
# pixels. Anything else, including eXIf and every private chunk, is refused.
PNG_ALLOWED = {
    b"IHDR",
    b"PLTE",
    b"IDAT",
    b"IEND",
    b"tRNS",
    b"cHRM",
    b"gAMA",
    b"iCCP",
    b"sBIT",
    b"sRGB",
    b"cICP",
    b"mDCV",
    b"cLLI",
    b"bKGD",
    b"hIST",
    b"pHYs",
    b"sPLT",
    b"tIME",
}
PNG_TEXT = {b"tEXt", b"zTXt", b"iTXt"}
# Text keywords that say which program wrote the file and nothing about where.
TEXT_KEYWORDS_ALLOWED = {b"Software"}

JPEG_REFUSED = {0xE1: "APP1 (EXIF or XMP)", 0xED: "APP13 (Photoshop/IPTC)", 0xFE: "COM (comment)"}

IMAGE_SUFFIXES = {".png", ".jpg", ".jpeg", ".gif", ".webp", ".tif", ".tiff", ".heic", ".heif", ".bmp", ".avif"}


def png_chunks(data: bytes):
    """Yield (offset, type, payload) for each chunk; raise ValueError if truncated."""
    if not data.startswith(PNG_SIGNATURE):
        raise ValueError("not a PNG signature")
    i = len(PNG_SIGNATURE)
    while i < len(data):
        if i + 8 > len(data):
            raise ValueError(f"truncated chunk header at byte {i}")
        (length,) = struct.unpack(">I", data[i : i + 4])
        kind = data[i + 4 : i + 8]
        end = i + 12 + length
        if end > len(data):
            raise ValueError(f"chunk {kind!r} at byte {i} runs past the end of the file")
        yield i, kind, data[i + 8 : i + 8 + length]
        i = end
        if kind == b"IEND":
            if i != len(data):
                raise ValueError(f"{len(data) - i} bytes after IEND")
            return
    raise ValueError("no IEND chunk")


def png_problems(data: bytes) -> list[str]:
    problems: list[str] = []
    try:
        for offset, kind, payload in png_chunks(data):
            if kind in PNG_TEXT:
                keyword = payload.split(b"\0", 1)[0]
                if keyword not in TEXT_KEYWORDS_ALLOWED:
                    problems.append(f"{kind.decode('latin1')} chunk {keyword.decode('latin1')!r} at byte {offset}")
            elif kind not in PNG_ALLOWED:
                problems.append(f"chunk {kind.decode('latin1')!r} at byte {offset}")
    except ValueError as exc:
        problems.append(str(exc))
    return problems


def jpeg_problems(data: bytes) -> list[str]:
    if not data.startswith(b"\xff\xd8"):
        return ["not a JPEG start-of-image marker"]
    problems: list[str] = []
    i = 2
    while i + 4 <= len(data):
        if data[i] != 0xFF:
            return problems + [f"no segment marker at byte {i}"]
        marker = data[i + 1]
        if marker == 0xDA:  # start of scan: entropy-coded data follows
            break
        (length,) = struct.unpack(">H", data[i + 2 : i + 4])
        if marker in JPEG_REFUSED:
            problems.append(f"{JPEG_REFUSED[marker]} segment at byte {i}")
        i += 2 + length
    if not data.endswith(b"\xff\xd9"):
        problems.append("data after the end-of-image marker, or no end-of-image marker")
    return problems


def problems_for(path: Path) -> list[str]:
    suffix = path.suffix.lower()
    data = path.read_bytes()
    if suffix == ".png":
        return png_problems(data)
    if suffix in (".jpg", ".jpeg"):
        return jpeg_problems(data)
    return [f"{suffix} images are not checked here; convert it to PNG, or add rules for the format"]


def strip_png(data: bytes) -> bytes:
    out = bytearray(PNG_SIGNATURE)
    i = len(PNG_SIGNATURE)
    while i + 8 <= len(data):
        (length,) = struct.unpack(">I", data[i : i + 4])
        kind = data[i + 4 : i + 8]
        chunk = data[i : i + 12 + length]
        if kind in PNG_ALLOWED or (
            kind in PNG_TEXT and data[i + 8 : i + 8 + length].split(b"\0", 1)[0] in TEXT_KEYWORDS_ALLOWED
        ):
            out += chunk
        i += 12 + length
        if kind == b"IEND":
            break
    return bytes(out)


def tracked_images() -> list[Path]:
    out = subprocess.run(["git", "ls-files", "-z"], capture_output=True, check=True).stdout
    return [Path(p) for p in out.decode().split("\0") if p and Path(p).suffix.lower() in IMAGE_SUFFIXES]


def chunk(kind: bytes, payload: bytes) -> bytes:
    return struct.pack(">I", len(payload)) + kind + payload + struct.pack(">I", zlib.crc32(kind + payload))


def self_test() -> int:
    failed = 0

    def check(label: str, got, expected) -> None:
        nonlocal failed
        if got == expected:
            print(f"\033[0;32m  PASS\033[0m {label}")
        else:
            print(f"\033[0;31m  FAIL\033[0m {label}\n       got      {got!r}\n       expected {expected!r}")
            failed = 1

    ihdr = chunk(b"IHDR", struct.pack(">IIBBBBB", 1, 1, 8, 0, 0, 0, 0))
    idat = chunk(b"IDAT", zlib.compress(b"\x00\x00"))
    iend = chunk(b"IEND", b"")
    clean = PNG_SIGNATURE + ihdr + chunk(b"bKGD", b"\x00\xff") + idat + iend

    check("a PNG with only render chunks passes", png_problems(clean), [])
    check(
        "a Software text chunk passes",
        png_problems(PNG_SIGNATURE + ihdr + chunk(b"tEXt", b"Software\0rsvg") + idat + iend),
        [],
    )
    check("an eXIf chunk fails", len(png_problems(PNG_SIGNATURE + ihdr + chunk(b"eXIf", b"MM\0*") + idat + iend)), 1)
    check(
        "a draw.io mxfile text chunk fails",
        len(png_problems(PNG_SIGNATURE + ihdr + chunk(b"tEXt", b"mxfile\0<mxfile/>") + idat + iend)),
        1,
    )
    check(
        "an iTXt XMP chunk fails",
        len(png_problems(PNG_SIGNATURE + ihdr + chunk(b"iTXt", b"XML:com.adobe.xmp\0\0\0\0\0<x/>") + idat + iend)),
        1,
    )
    check("a private chunk fails", len(png_problems(PNG_SIGNATURE + ihdr + chunk(b"prVt", b"x") + idat + iend)), 1)
    check("bytes after IEND fail", png_problems(clean + b"%3Cmxfile"), ["9 bytes after IEND"])
    check("a PNG with no IEND fails", png_problems(PNG_SIGNATURE + ihdr + idat), ["no IEND chunk"])
    check("a truncated chunk fails", len(png_problems(clean[:-3])), 1)

    dirty = PNG_SIGNATURE + ihdr + chunk(b"tEXt", b"mxfile\0x") + idat + iend + b"trailing"
    check("--strip leaves exactly the clean file", strip_png(dirty), PNG_SIGNATURE + ihdr + idat + iend)
    check("a stripped file passes", png_problems(strip_png(dirty)), [])

    app0 = b"\xff\xe0" + struct.pack(">H", 16) + b"JFIF\0" + b"\0" * 9
    sos = b"\xff\xda" + struct.pack(">H", 2) + b"\x12\x34"
    jpeg = b"\xff\xd8" + app0 + sos + b"\xff\xd9"
    check("a JPEG with only JFIF passes", jpeg_problems(jpeg), [])
    exif = b"\xff\xe1" + struct.pack(">H", 8) + b"Exif\0\0"
    check(
        "a JPEG with EXIF fails",
        jpeg_problems(b"\xff\xd8" + exif + sos + b"\xff\xd9"),
        ["APP1 (EXIF or XMP) segment at byte 2"],
    )
    com = b"\xff\xfe" + struct.pack(">H", 4) + b"hi"
    check("a JPEG comment fails", len(jpeg_problems(b"\xff\xd8" + com + sos + b"\xff\xd9")), 1)
    check("data after a JPEG's end fails", len(jpeg_problems(jpeg + b"zip")), 1)

    with tempfile.TemporaryDirectory() as d:
        gif = Path(d) / "x.gif"
        gif.write_bytes(b"GIF89a")
        check("a .gif is refused, not skipped", len(problems_for(gif)), 1)
    return failed


def main(argv: list[str]) -> int:
    if "--self-test" in argv:
        return self_test()
    if argv and argv[0] in ("-h", "--help"):
        print(__doc__)
        return 0
    if argv and argv[0] == "--strip":
        for name in argv[1:]:
            path = Path(name)
            before = path.read_bytes()
            after = strip_png(before)
            path.write_bytes(after)
            print(f"-- {path}: {len(before)} -> {len(after)} bytes")
        return 0
    paths = [Path(a) for a in argv] if argv else tracked_images()
    bad = 0
    for path in paths:
        for problem in problems_for(path):
            print(f"{path}: {problem}")
            bad = 1
    if bad:
        print(
            "\nAn image here carries more than its pixels. docs/security.md says what this repository does not"
            " publish; strip PNGs with: scripts/check_image_metadata.py --strip <file>"
        )
    return bad


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
