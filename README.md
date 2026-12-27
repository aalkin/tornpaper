# tornpaper: torn paper for LaTeX

Version 0.2.0, 2026-12-27. LuaLaTeX only.

`tornpaper` draws a TikZ shape, or the sheet under a piece of text, as torn
paper: a flat colour or a picture with a paper grain, a pale frayed rim along
the torn edges, loose fibres and a soft shadow. Cut edges stay straight.

```latex
\documentclass{article}
\usepackage{tornpaper}
\begin{document}

\tornbox{Text on a torn sheet.}

\begin{tikzpicture}
  \tornpaper[color=red!80!black, torn={top,right}] (0,0) rectangle (8,4);
\end{tikzpicture}

\end{document}
```

## Needs

* LuaLaTeX with TikZ, xcolor, graphicx and varwidth (all in TeX Live),
* for the pictures of rim and shadow: Python 3 (standard library only) and
  Ghostscript.

The pictures are made during the build with `lualatex -shell-escape`, or once
by hand with the command that the package prints. They stay in the folder
`tornpaper-<jobname>/`; with them there, a build needs neither shell escape
nor Python. Without them the package draws a plain vector rim, so a document
always builds. In draft mode nothing is made at all.

The package was tested on macOS only. Windows and Linux are untested.

## Installation

Put `tornpaper.sty`, `tornpaper.lua`, `tornpaper.py` and `tornpaper-grain.jpg`
beside your document, or run `l3build install` to copy them into your own TeX
tree.

## Documentation

The manual is `doc/tornpaper.pdf` (source `doc/tornpaper.tex`). The GitHub
repository also has an `examples/` folder, with an article, a beamer
presentation and a TikZ poster.

## Tests

```sh
l3build check                       # LaTeX side, without Python
python3 testfiles/test_generator.py # the picture generator (needs Ghostscript)
```

## Reporting issues

Please report faults and wishes on the project's GitHub page,
<https://github.com/aalkin/tornpaper>.

## Use of AI

This package was developed with the help of an AI assistant (Claude by
Anthropic); the author directed and reviewed the work and is responsible for
it.

## Licence

Copyright (C) 2026 Anton Alkin. LaTeX Project Public License 1.3c or later.
The work consists of `tornpaper.sty`, `tornpaper.lua`, `tornpaper.py`,
`tornpaper-grain.jpg` (a computed picture), `build.lua`, the manual, the
examples and the tests.
