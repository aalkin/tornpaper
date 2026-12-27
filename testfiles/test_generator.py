#!/usr/bin/env python3
"""Tests of the image generator (needs Ghostscript).

    python3 testfiles/test_generator.py
"""
import os
import subprocess
import sys
import tempfile
import unittest
import zlib

SCRIPT = os.path.join(os.path.dirname(os.path.abspath(__file__)), os.pardir, "tornpaper.py")

# a 30 x 20 mm piece, as LuaLaTeX writes it, with a coarse outline
SPEC = """tornpaper 1
dpi 100
size 30.00 20.00 6
seed 3
rimrgb 244 241 233
shadow 0.900 -1.400 1.300 0.420
outer 0 0 15 -1 30 0 31 10 30 20 15 21 0 20 -1 10
mask 1 1 15 0 29 1 29 10 29 19 15 19 1 19 0 10
fibre 15 -1 15.2 -1.4 15.5 -1.7 0.050
end
"""


def run(*args, env=None):
    return subprocess.run([sys.executable, "-I", SCRIPT, *args], capture_output=True,
                          text=True, env=env)


def rows(path):
    """width, height and the decompressed rows of a PNG of the generator."""
    with open(path, "rb") as f:
        data = f.read()
    pos, parts, size = 8, b"", None
    while pos < len(data):
        n = int.from_bytes(data[pos:pos + 4], "big")
        kind, body = data[pos + 4:pos + 8], data[pos + 8:pos + 8 + n]
        if kind == b"IHDR":
            size = int.from_bytes(body[:4], "big"), int.from_bytes(body[4:8], "big")
        elif kind == b"IDAT":
            parts += body
        pos += n + 12
    return size[0], size[1], zlib.decompress(parts)


class Generator(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        # a folder whose name needs quoting
        self.folder = os.path.join(self.tmp.name, "it's a folder")
        os.mkdir(self.folder)

    def tearDown(self):
        self.tmp.cleanup()

    def spec(self, text=SPEC, name="abc"):
        with open(os.path.join(self.folder, name + ".tpd"), "w") as f:
            f.write(text)

    def read(self, name):
        with open(os.path.join(self.folder, name), "rb") as f:
            return f.read()

    def test_makes_both_pictures(self):
        self.spec()
        r = run(self.folder)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("2 picture(s) made", r.stdout)
        w, h, raw = rows(os.path.join(self.folder, "abc-rim.png"))
        self.assertEqual((w, h), (165, 126))        # 42 x 32 mm at 100 dpi
        centre = raw[(h // 2) * (4 * w + 1) + 1 + 4 * (w // 2) + 3]
        self.assertEqual(centre, 0)                 # nothing over the face
        self.assertTrue(any(raw[3 + 1::4]))         # but something in the band
        w, h, raw = rows(os.path.join(self.folder, "abc-shadow.png"))
        alpha = raw[(h // 2) * (2 * w + 1) + 2 + 2 * (w // 2)]
        self.assertEqual(alpha, round(255 * 0.42))
        self.assertEqual(raw[2], 0)

    def test_same_spec_same_bytes(self):
        self.spec()
        run(self.folder)
        first = self.read("abc-rim.png"), self.read("abc-shadow.png")
        os.remove(os.path.join(self.folder, "abc-rim.png"))
        os.remove(os.path.join(self.folder, "abc-shadow.png"))
        run(self.folder, "abc")
        self.assertEqual(first, (self.read("abc-rim.png"), self.read("abc-shadow.png")))

    def test_keeps_existing_files(self):
        self.spec()
        with open(os.path.join(self.folder, "abc-rim.png"), "wb") as f:
            f.write(b"mine")
        r = run(self.folder)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("1 picture(s) made", r.stdout)
        self.assertEqual(self.read("abc-rim.png"), b"mine")

    def test_no_shadow(self):
        self.spec(SPEC.replace("shadow 0.900 -1.400 1.300 0.420\n", ""))
        run(self.folder)
        self.assertFalse(os.path.exists(os.path.join(self.folder, "abc-shadow.png")))

    def test_bad_specs(self):
        cases = {
            "cut": SPEC.replace("end\n", ""),
            "version": SPEC.replace("tornpaper 1", "tornpaper 9"),
            "number": SPEC.replace("seed 3", "seed three"),
            "outline": SPEC.replace("outer 0 0 ", "outer 0 "),
            "size": SPEC.replace("size 30.00", "size 90000"),
        }
        for name, text in cases.items():
            self.spec(text, name)
        self.spec(name="good")
        r = run(self.folder)
        self.assertEqual(r.returncode, 1)
        for name in cases:
            self.assertIn("%s.tpd:" % name, r.stderr)
        self.assertNotIn("Traceback", r.stderr)
        # a bad spec does not keep the others from being made
        self.assertTrue(os.path.exists(os.path.join(self.folder, "good-rim.png")))

    def test_no_ghostscript(self):
        self.spec()
        r = run(self.folder, env=dict(os.environ, PATH=self.folder))
        self.assertEqual(r.returncode, 1)
        self.assertIn("Ghostscript (gs) not found", r.stderr)

    def test_no_folder(self):
        r = run(os.path.join(self.folder, "nowhere"))
        self.assertEqual(r.returncode, 2)


if __name__ == "__main__":
    unittest.main()
