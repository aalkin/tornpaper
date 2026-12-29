-- l3build for tornpaper
module = "tornpaper"

sourcefiles  = { "tornpaper.sty", "tornpaper.lua", "tornpaper.py", "tornpaper-grain.jpg" }
installfiles = { "tornpaper.sty", "tornpaper.lua", "tornpaper-grain.jpg" }
scriptfiles  = { "tornpaper.py" }
unpackfiles  = { }
typesetfiles = { "tornpaper.tex" }
docfiledir   = "doc"
docfiles     = { "tornpaper.tex", "tornpaper.pdf" }
textfiles    = { "README.md", "CHANGELOG.md" }
binaryfiles  = { "*.pdf", "*.zip", "*.jpg" }

checkengines = { "luatex" }
stdengine    = "luatex"
checkformat  = "latex"
-- without shell escape: the tests must not depend on Python
checkopts    = "-interaction=nonstopmode -no-shell-escape"
checkruns    = 1
-- a copy of the package in the personal tree must not be found by the tests
-- or the manual
if arg[1] == "check" or arg[1] == "save" or arg[1] == "doc" or arg[1] == "ctan" then
  os.setenv("TEXMFHOME", lfs.currentdir() .. "/build/no-texmfhome")
end

typesetexe   = "lualatex"
typesetopts  = "-interaction=nonstopmode -shell-escape"

-- The CTAN archive, as CTAN asks for it: all files at the top level, without
-- the licence file, the tests and this file.  They stay in the repository.
flatten      = true
excludefiles = { "*~", ".DS_Store" }
