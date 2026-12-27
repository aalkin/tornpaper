# Changes

## 0.2.0 (2026-12-27)

First public version.

* `\tornpaper` tears any closed TikZ path; `\tornbox` and the environment
  `tornpaperbox` put text and pictures on a torn sheet or tear the content
  itself.
* Torn and cut edges by side or by path segment; rim width and colour,
  roughness, fibres, shadow and paper grain can be set, and named as styles.
* A picture can be the fill, with the options of `\includegraphics`.
* Rim and shadow pictures are made by `tornpaper.py` (Python 3 and
  Ghostscript), during the build or by hand; a plain vector rim is drawn
  without them.
* The paper grain can be replaced by a picture of your own.
* Draft mode (`draft` in the class or the package, or `lualatex -draftmode`)
  makes no pictures and writes no files.
* A theme (e.g. a beamer theme) or a package can ship the pictures of its pieces.
* Each piece is stored once in the PDF.
