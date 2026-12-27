#!/usr/bin/env python3
"""tornpaper.py -- the pictures of the tornpaper LaTeX package.

    python3 tornpaper.py <image folder> [hash ...]

Reads the spec files <hash>.tpd that LuaLaTeX wrote into the folder and makes
<hash>-rim.png (pale paper core and loose fibres) and <hash>-shadow.png where
they are missing.  Needs the Python standard library and Ghostscript.
The same spec gives the same bytes.

Copyright (C) 2026 Anton Alkin.  LaTeX Project Public License 1.3c or later.
"""
import math
import os
import random
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import zlib

FORMAT = 1
SHADOW_DPI = 100
NONZERO = bytes([0]) + bytes([1]) * 255
BELOW_250 = bytes([1]) * 250 + bytes(6)


class SpecError(Exception):
    pass


def read_spec(path):
    spec = {"fibres": [], "shadow": None}
    try:
        with open(path, encoding="ascii") as f:
            lines = f.read().split("\n")
        if lines[0] != "tornpaper %d" % FORMAT:
            raise SpecError("not a spec file of format %d" % FORMAT)
        ended = False
        for line in lines[1:]:
            if not line:
                continue
            key, *v = line.split()
            if key == "end":
                ended = True
                continue
            v = [float(x) for x in v]
            if not all(map(math.isfinite, v)):
                raise SpecError("number out of range")
            if key in ("outer", "mask"):
                if len(v) < 6 or len(v) % 2:
                    raise SpecError("bad outline")
                spec[key] = list(zip(v[0::2], v[1::2]))
            elif key == "fibre":
                if len(v) != 7:
                    raise SpecError("bad fibre")
                spec["fibres"].append(v)
            elif key in ("dpi", "seed"):
                spec[key] = int(v[0])
            else:
                spec[key] = v
        if not ended:
            raise SpecError("file is cut short")
        for key in ("dpi", "size", "seed", "rimrgb", "outer", "mask"):
            if key not in spec:
                raise SpecError("no '%s' line" % key)
        w, h, margin = spec["size"]
        if not (0 < w <= 2000 and 0 < h <= 2000 and 0 <= margin <= 200
                and 30 <= spec["dpi"] <= 1200):
            raise SpecError("size or resolution out of range")
    except (ValueError, IndexError, UnicodeError) as e:
        raise SpecError("unreadable (%s)" % e) from None
    return spec


def ghostscript():
    for name in (os.environ.get("TORNPAPER_GS"), "gs", "gswin64c", "gswin32c"):
        if name and shutil.which(name):
            return name
    raise SpecError("Ghostscript (gs) not found")


class Canvas:
    """Grey pictures of one page (piece plus margin), drawn by Ghostscript."""

    def __init__(self, spec, tmp):
        w, h, self.margin = spec["size"]
        self.width, self.height = w + 2 * self.margin, h + 2 * self.margin
        self.tmp = tmp
        self.gs = ghostscript()

    def pixels(self, dpi):
        return (max(1, round(self.width / 25.4 * dpi)),
                max(1, round(self.height / 25.4 * dpi)))

    def draw(self, body, dpi, tag, ground=0.0):
        pw, ph = self.pixels(dpi)
        ps = os.path.join(self.tmp, tag + ".ps")
        out = os.path.join(self.tmp, tag + ".pgm")
        k = 72 / 25.4
        with open(ps, "w", encoding="ascii") as f:
            f.write("%.3f setgray clippath fill\n%.9f %.9f scale\n%.4f %.4f translate\n"
                    "1 setgray\n" % (ground, k, k, self.margin, self.margin))
            f.write(body + "\nshowpage\n")
        subprocess.run([self.gs, "-q", "-dNOPAUSE", "-dBATCH", "-dSAFER",
                        "-sDEVICE=pgmraw", "-r%d" % dpi, "-g%dx%d" % (pw, ph),
                        "-dGraphicsAlphaBits=4", "-sOutputFile=" + out, ps], check=True)
        with open(out, "rb") as f:
            data = f.read()
        # the header ends with the maximum value, then one white space
        head = re.match(rb"P5\s+(?:#[^\n]*\n\s*)*(\d+)\s+(\d+)\s+(\d+)\s", data)
        if not head or (int(head[1]), int(head[2])) != (pw, ph):
            raise SpecError("unexpected output of Ghostscript")
        return data[head.end():]

    def soft(self, pts, sigma, dpi, tag):
        """The filled outline with a Gaussian soft edge of width sigma (mm).

        Instead of blurring pixels, strokes of falling width paint the grey of
        a blurred straight edge at each distance, outside and then inside.
        """
        path = "newpath %.3f %.3f moveto " % pts[0]
        path += " ".join("%.3f %.3f lineto" % p for p in pts[1:]) + " closepath"
        step = 25.4 / dpi
        levels = max(3, min(20, int(2.6 * sigma / step) + 1))
        reach = 2.6 * sigma
        d = [reach * (levels - i) / levels for i in range(levels)]

        def grey(x):
            return 0.5 * (1 + math.erf(x / (sigma * math.sqrt(2))))

        body = ["1 setlinejoin 1 setlinecap", "/P { %s } def" % path, "P fill"]
        far = self.width + self.height
        rect = "%.1f %.1f %.1f %.1f rectclip" % (-self.margin, -self.margin, far, far)
        # outside: the page without the shape
        body.append("gsave %s P %.1f %.1f moveto %.1f %.1f lineto %.1f %.1f lineto "
                    "%.1f %.1f lineto closepath eoclip newpath" %
                    (rect, -far, -far, far, -far, far, far, -far, far))
        for i, x in enumerate(d):
            mid = x - (reach / levels) / 2
            body.append("%.4f setgray %.4f setlinewidth P stroke" % (grey(-mid), 2 * x))
        body.append("grestore gsave P eoclip newpath")
        for i, x in enumerate(d):
            mid = x - (reach / levels) / 2
            body.append("%.4f setgray %.4f setlinewidth P stroke" % (grey(mid), 2 * x))
        body.append("grestore")
        return self.draw("\n".join(body), dpi, tag)


def write_png(path, w, h, ctype, rows):
    """rows: h rows, each with its filter byte 0; ctype 4 grey+alpha, 6 RGBA."""
    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    data = (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, ctype, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(bytes(rows), 6))
            + chunk(b"IEND", b""))
    # renamed into place: a build never sees half a picture
    part = "%s.%d.part" % (path, os.getpid())
    with open(part, "wb") as f:
        f.write(data)
    os.replace(part, path)


def lattice(seed):
    rnd = random.Random(seed)
    return [rnd.random() for _ in range(256 * 256)]


def noise(table, x, y, cell):
    """Value noise in the plane, with bilinear interpolation."""
    gx, gy = x / cell, y / cell
    ix, iy = int(gx), int(gy)
    fx, fy = gx - ix, gy - iy
    r0, r1 = (iy & 255) << 8, ((iy + 1) & 255) << 8
    x0, x1 = ix & 255, (ix + 1) & 255
    a, b, c, d = table[r0 + x0], table[r0 + x1], table[r1 + x0], table[r1 + x1]
    return (a + (b - a) * fx) * (1 - fy) + (c + (d - c) * fx) * fy


def make_rim(spec, canvas, path):
    dpi, seed = spec["dpi"], spec["seed"]
    pw, ph = canvas.pixels(dpi)
    px = dpi / 25.4
    outer_pts = spec["outer"]

    def poly(pts):
        return ("%.3f %.3f moveto " % pts[0]
                + " ".join("%.3f %.3f lineto" % p for p in pts[1:]) + " closepath fill")

    outer = canvas.draw(poly(outer_pts), dpi, "outer")
    mask = canvas.draw(poly(spec["mask"]), dpi, "mask")
    soft = canvas.soft(spec["mask"], 0.22, dpi, "soft")
    near = canvas.soft(outer_pts, 0.45, dpi, "near")
    strokes = ["1 setlinecap"]
    for x0, y0, cx, cy, x1, y1, lw in spec["fibres"]:
        strokes.append("%.3f setlinewidth %.3f %.3f moveto %.3f %.3f %.3f %.3f %.3f %.3f "
                       "curveto stroke" % (lw, x0, y0, cx, cy, cx, cy, x1, y1))
    hairs = canvas.draw("\n".join(strokes), dpi, "hairs")

    rnd = random.Random(seed)
    # short pressed fibres inside the core
    body = ["1 setlinecap 0.045 setlinewidth"]
    for _ in range(int(len(outer_pts) * 2.2)):
        x, y = outer_pts[rnd.randrange(len(outer_pts))]
        x += rnd.uniform(-2.6, 2.6)
        y += rnd.uniform(-2.6, 2.6)
        body.append("%.2f setgray %.3f %.3f moveto %.3f %.3f rlineto stroke"
                    % (rnd.choice((0.35, 1.0)), x, y, rnd.gauss(0, 0.45), rnd.gauss(0, 0.45)))
    pressed = canvas.draw("\n".join(body), dpi, "pressed", ground=0.6)

    # speckle of the torn inner edge (two sizes) and cloudiness of the core
    spk, spk2, cloud = lattice(seed + 1), lattice(seed + 2), lattice(seed + 3)
    c1, c2, c3 = 0.16 * px, 0.55 * px, 1.6 * px
    base = [int(v) for v in spec["rimrgb"]]
    stride = 4 * pw + 1
    rows = bytearray(stride * ph)
    gauss = rnd.gauss
    runs = re.compile(rb"\x01+")
    for y in range(ph):
        a0, a1 = y * pw, (y + 1) * pw
        o_row, h_row, s_row = outer[a0:a1], hairs[a0:a1], soft[a0:a1]
        # only the band needs work: something painted, and not deep inside
        want = ((int.from_bytes(o_row.translate(NONZERO), "little")
                 | int.from_bytes(h_row.translate(NONZERO), "little"))
                & int.from_bytes(s_row.translate(BELOW_250), "little"))
        if not want:
            continue
        for run in runs.finditer(want.to_bytes(pw, "little")):
            for x in range(run.start(), run.end()):
                i = a0 + x
                o, si, hr = o_row[x], s_row[x], h_row[x]
                # coverage: inside the outer edge, outside the frayed inner one
                a = o / 255.0
                if si > 4:
                    th = (0.5 + 0.95 * (noise(spk, x, y, c1) - 0.5)
                          + 0.75 * (noise(spk2, x, y, c2) - 0.5))
                    # clamped, so that no speckle is left over the face
                    th = 0.25 if th < 0.25 else 0.75 if th > 0.75 else th
                    face = (si / 255.0 - th) * 2.6 + 0.5
                    if face > 0:
                        a *= 1 - (face if face < 1 else 1.0)
                elif mask[i] == 255:
                    continue
                a += hr / 255.0 * 0.7 * (1 - a)
                if a < 0.01:
                    continue
                tone = ((pressed[i] - 153) * 0.11 + (noise(cloud, x, y, c3) - 0.5) * 17
                        + gauss(0, 2.6))
                # the core thins and greys a little towards the outer edge;
                # the loose fibres outside stay pale
                edge = 1.0 - near[i] / 215.0
                if edge > 0:
                    tone -= (30 if o > 100 else 4) * edge
                else:
                    edge = 0.0
                j = y * stride + 1 + 4 * x
                for c in range(3):
                    v = int(base[c] + tone - 2 * edge * c)
                    rows[j + c] = 0 if v < 0 else 255 if v > 255 else v
                rows[j + 3] = int(a * 255 + 0.5)
    write_png(path, pw, ph, 6, rows)


def make_shadow(spec, canvas, path):
    dx, dy, sigma, alpha = spec["shadow"]
    moved = [(x + dx, y + dy) for x, y in spec["outer"]]
    sw, sh = canvas.pixels(SHADOW_DPI)
    grey = canvas.soft(moved, max(sigma, 0.05), SHADOW_DPI, "shadow")
    scale = bytes(min(255, int(v * alpha + 0.5)) for v in range(256))
    grey = grey.translate(scale)
    stride = 2 * sw + 1
    rows = bytearray(stride * sh)
    for y in range(sh):
        rows[y * stride + 2:(y + 1) * stride:2] = grey[y * sw:(y + 1) * sw]
    write_png(path, sw, sh, 4, rows)


def make(folder, name):
    """Makes the missing pictures of one spec; returns the files written."""
    spec_path = os.path.join(folder, name + ".tpd")
    rim = os.path.join(folder, name + "-rim.png")
    shadow = os.path.join(folder, name + "-shadow.png")
    spec = read_spec(spec_path)
    todo = []
    if not os.path.exists(rim):
        todo.append((make_rim, rim))
    if spec["shadow"] and not os.path.exists(shadow):
        todo.append((make_shadow, shadow))
    if todo:
        with tempfile.TemporaryDirectory() as tmp:
            canvas = Canvas(spec, tmp)
            for job, path in todo:
                job(spec, canvas, path)
    return [path for _, path in todo]


def main(argv):
    if not argv or argv[0].startswith("-"):
        print(__doc__.strip())
        return 0 if argv[:1] in (["-h"], ["--help"]) else 2
    folder, names = argv[0], argv[1:]
    if not os.path.isdir(folder):
        print("tornpaper: no such folder: %s" % folder, file=sys.stderr)
        return 2
    if not names:
        names = sorted(f[:-4] for f in os.listdir(folder) if f.endswith(".tpd"))
    made = failed = 0
    for name in names:
        try:
            made += len(make(folder, name))
        except (SpecError, OSError, subprocess.CalledProcessError) as e:
            print("tornpaper: %s.tpd: %s" % (name, e), file=sys.stderr)
            failed += 1
    print("tornpaper: %d piece(s), %d picture(s) made, %d failed" % (len(names), made, failed))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
