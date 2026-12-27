-- tornpaper.lua -- outlines of torn paper.  Part of the tornpaper package.
-- Copyright (C) 2026 Anton Alkin.  LaTeX Project Public License 1.3c or later.
--
-- This is the only place where geometry is computed.  The image generator
-- (tornpaper.py) reads the outlines from the spec files written here.
-- Lengths are millimetres, the origin is the lower left corner of the path's
-- bounding box, so a shape gives the same pictures wherever it is placed.

local M = {}

local FORMAT = 1          -- part of the hash: raise it when the look changes
local STEP = 0.3          -- sample spacing of the outline
local CHORD = 0.9         -- length of the chords that replace a curve
local FACE_TOL = 0.04     -- simplification of the face path; its chords show
                          -- where the rim is thin, so keep it small
local MIN_MARGIN = 6      -- picture margin around the bounding box
local INSET = 0.35        -- how far torn content stays inside its path at least
local RIM = 1.25          -- mean rim width that "rim width" is measured against

local floor, ceil, sqrt, abs, max, min = math.floor, math.ceil, math.sqrt,
  math.abs, math.max, math.min
local fmt = string.format

-- ------------------------------------------------------------------ noise
-- A multiply-xorshift hash; the first two factors are primes of xxHash.
-- Own hash instead of math.random.  It is required, not a matter of taste: the
-- name of a picture is the MD5 sum of the torn outline, so the outline must be
-- the same in every run and on every machine, or no picture is found again.
-- The value depends on i and seed alone, not on earlier calls or on the
-- generator of the platform.  A document's own random numbers stay as they are.
-- Any change here renames all pictures: raise FORMAT with it.
local function hash(i, seed)
  local x = (i * 374761393 + seed * 668265263) & 0xffffffff
  x = ((x ~ (x >> 13)) * 1274126177) & 0xffffffff
  x = x ~ (x >> 16)
  return (x & 0xffffff) / 0x7fffff - 1
end

-- value noise along a closed line of length P with feature size L, blended
-- with the smoothstep polynomial
local function noise(s, P, L, seed)
  local n = max(3, floor(P / L + 0.5))
  local t = s / P * n
  local i = floor(t)
  local f = t - i
  f = f * f * (3 - 2 * f)
  return hash(i % n, seed) * (1 - f) + hash((i + 1) % n, seed) * f
end

-- ------------------------------------------------------------- input path
local PT = 25.4 / 72.27     -- mm per TeX point

local function mm(dim) return (tonumber((dim:gsub("pt", ""))) or 0) * PT end

-- The detokenised PGF soft path, as subpaths of segments.  A segment is a
-- list of points: two for a line, four for a Bezier curve.
function M.parse(str)
  local subs, cur = {}, nil
  local x, y, sx, sy = 0, 0, 0, 0
  local ca, cb, corner
  local function start(px, py)
    cur = { segs = {}, closed = false }
    subs[#subs + 1] = cur
    x, y, sx, sy = px, py, px, py
  end
  local function seg(...)
    if not cur then start(x, y) end
    cur.segs[#cur.segs + 1] = { ... }
  end
  local function line(px, py)
    if abs(px - x) > 0.01 or abs(py - y) > 0.01 then seg({ x, y }, { px, py }) end
    x, y = px, py
  end
  for op, a, b in str:gmatch("softpath@(%a+)%s*{([^}]*)}{([^}]*)}") do
    local px, py = mm(a), mm(b)
    if op == "movetotoken" then
      start(px, py)
    elseif op == "linetotoken" then
      line(px, py)
    elseif op == "curvetosupportatoken" then
      ca = { px, py }
    elseif op == "curvetosupportbtoken" then
      cb = { px, py }
    elseif op == "curvetotoken" then
      seg({ x, y }, ca, cb, { px, py })
      x, y = px, py
    elseif op == "closepathtoken" then
      if cur then
        line(sx, sy)
        cur.closed = true
        cur = nil
      end
    elseif op == "rectcornertoken" then
      corner = { px, py }
    elseif op == "rectsizetoken" then
      local cx, cy = corner[1], corner[2]
      start(cx, cy)
      line(cx + px, cy)
      line(cx + px, cy + py)
      line(cx, cy + py)
      line(cx, cy)
      cur.closed = true
      cur = nil
    end
  end
  return subs
end

local function length(a, b) return sqrt((b[1] - a[1])^2 + (b[2] - a[2])^2) end

-- straight edges of one segment: a Bezier curve in Bernstein form, at equal
-- steps of its parameter
local function flatten(s)
  if #s == 2 then return { s[1], s[2] } end
  local a, b, c, d = s[1], s[2], s[3], s[4]
  local n = max(4, ceil((length(a, b) + length(b, c) + length(c, d)) / CHORD))
  local out = {}
  for i = 0, n do
    local t = i / n
    local u = 1 - t
    out[#out + 1] = {
      u^3 * a[1] + 3 * u^2 * t * b[1] + 3 * u * t^2 * c[1] + t^3 * d[1],
      u^3 * a[2] + 3 * u^2 * t * b[2] + 3 * u * t^2 * c[2] + t^3 * d[2],
    }
  end
  return out
end

-- Picks the subpath to tear and returns its edges, counter-clockwise, each
-- with the number of the path segment it comes from, plus a list of notes
-- for the user.
function M.edges(subs)
  local best, bestlen, real = nil, 0, 0
  for _, sub in ipairs(subs) do
    local edges, total = {}, 0
    for k, s in ipairs(sub.segs) do
      local p = flatten(s)
      for i = 1, #p - 1 do
        local l = length(p[i], p[i + 1])
        if l > 0.001 then
          edges[#edges + 1] = { p[i][1], p[i][2], p[i + 1][1], p[i + 1][2], seg = k }
          total = total + l
        end
      end
    end
    if #edges > 0 then
      real = real + 1
      if total > bestlen then
        best, bestlen = { edges = edges, closed = sub.closed, nsegs = #sub.segs }, total
      end
    end
  end
  if not best then return nil, { "empty" } end
  local notes = {}
  if real > 1 then notes[#notes + 1] = "subpaths" end
  local e = best.edges
  local first, last = e[1], e[#e]
  if abs(last[3] - first[1]) > 0.01 or abs(last[4] - first[2]) > 0.01 then
    e[#e + 1] = { last[3], last[4], first[1], first[2], seg = best.nsegs + 1 }
    notes[#notes + 1] = "open"
  end
  -- the shoelace formula: a negative area means clockwise
  local area = 0
  for _, q in ipairs(e) do area = area + q[1] * q[4] - q[3] * q[2] end
  if abs(area) < 0.5 then return nil, { "empty" } end
  if area < 0 then
    local r = {}
    for i = #e, 1, -1 do
      local q = e[i]
      r[#r + 1] = { q[3], q[4], q[1], q[2], seg = q.seg }
    end
    e = r
  end
  return e, notes
end

-- counter-clockwise, numbered as TikZ draws a rectangle: left, top, right,
-- bottom
function M.rectangle(w, h)
  return {
    { 0, 0, w, 0, seg = 4 }, { w, 0, w, h, seg = 3 },
    { w, h, 0, h, seg = 2 }, { 0, h, 0, 0, seg = 1 },
  }
end

-- the side an edge belongs to: where its outward normal points to
local function side(nx, ny)
  if abs(ny) >= abs(nx) - 1e-6 then
    return ny > 0 and "top" or "bottom"
  end
  return nx > 0 and "right" or "left"
end

-- shift to the origin, round (so that copies of a shape hash alike) and mark
-- the torn edges
local function prepare(edges, torn, cut)
  local x0, y0, x1, y1 = 1e9, 1e9, -1e9, -1e9
  for _, e in ipairs(edges) do
    x0, y0 = min(x0, e[1]), min(y0, e[2])
    x1, y1 = max(x1, e[1]), max(y1, e[2])
  end
  local function r(v) return floor(v * 100 + 0.5) / 100 end
  local out = {}
  for _, e in ipairs(edges) do
    local q = { r(e[1] - x0), r(e[2] - y0), r(e[3] - x0), r(e[4] - y0), seg = e.seg }
    local dx, dy = q[3] - q[1], q[4] - q[2]
    local l = sqrt(dx * dx + dy * dy)
    if l > 0 then
      q.side = side(dy / l, -dx / l)
      q.torn = not cut[e.seg] and (torn.all or torn[q.side]) and true or false
      out[#out + 1] = q
    end
  end
  return out, x0, y0, r(x1 - x0), r(y1 - y0)
end

-- ---------------------------------------------------------------- outline
local function sample(edges)
  local pts, total = {}, 0
  for _, e in ipairs(edges) do
    local ax, ay, bx, by = e[1], e[2], e[3], e[4]
    local len = sqrt((bx - ax)^2 + (by - ay)^2)
    local n = max(1, floor(len / STEP + 0.5))
    for i = 0, n - 1 do
      local t = i / n
      pts[#pts + 1] = {
        x = ax + (bx - ax) * t, y = ay + (by - ay) * t,
        nx = (by - ay) / len, ny = -(bx - ax) / len,
        s = total + len * t, torn = e.torn and 1 or 0,
        atcorner = (i == 0),
      }
    end
    total = total + len
  end
  return pts, total
end

-- Moving average of the normals and the torn weight over +- r samples.  Only torn
-- samples give normals: a tear that meets a straight cut then moves along
-- the cut and not away from it.
local function smooth(pts, r)
  local n = #pts
  local out = {}
  for i = 1, n do
    local nx, ny, tw = 0, 0, 0
    for j = -r, r do
      local p = pts[(i - 1 + j) % n + 1]
      nx, ny, tw = nx + p.nx * p.torn, ny + p.ny * p.torn, tw + p.torn
    end
    local l = sqrt(nx * nx + ny * ny)
    if l < 1e-6 then nx, ny, l = pts[i].nx, pts[i].ny, 1 end
    out[i] = { nx = nx / l, ny = ny / l, tw = tw / (2 * r + 1) }
  end
  return out
end

-- acute corners, where an inward tear would cross the other side
local function tips(edges)
  local list, s = {}, 0
  local prev = edges[#edges]
  for _, e in ipairs(edges) do
    local ax, ay = prev[3] - prev[1], prev[4] - prev[2]
    local bx, by = e[3] - e[1], e[4] - e[2]
    local turn = math.atan(ax * by - ay * bx, ax * bx + ay * by)
    local inner = math.pi - turn
    if turn > 0 and inner < math.rad(75) then
      list[#list + 1] = { s = s, k = math.tan(inner / 2) }
    end
    s = s + sqrt(bx * bx + by * by)
    prev = e
  end
  return list
end

-- An offset line crosses itself at a corner when it lies deeper than the
-- normals turn; the small loops would show as flaps beside the rim.  Cuts
-- them out of a closed point list.
local LOOP = 60           -- samples ahead in which a crossing is looked for
local function unloop(pts)
  local n = #pts
  local out, i, last = {}, 1, n
  -- start where no loop can be: rotate the list away from the first corner
  local shift = floor(n / 8)
  local function at(k) return pts[(k - 1 + shift) % n + 1] end
  while i <= last do
    local a, b = at(i), at(i + 1)
    out[#out + 1] = a
    local rx, ry = b[1] - a[1], b[2] - a[2]
    for j = min(i + LOOP, i + n - 2), i + 2, -1 do
      local c = at(j)
      -- far apart: cannot cross (samples lie closely)
      local near = abs(c[1] - a[1]) < 3 and abs(c[2] - a[2]) < 3
      local d = near and at(j + 1)
      local sx, sy, den = 0, 0, 0
      if near then
        sx, sy = d[1] - c[1], d[2] - c[2]
        den = rx * sy - ry * sx
      end
      if abs(den) > 1e-12 then
        local t = ((c[1] - a[1]) * sy - (c[2] - a[2]) * sx) / den
        local u = ((c[1] - a[1]) * ry - (c[2] - a[2]) * rx) / den
        if t >= 0 and t <= 1 and u >= 0 and u <= 1 then
          out[#out + 1] = { a[1] + t * rx, a[2] + t * ry }
          i = j
          break
        end
      end
    end
    i = i + 1
  end
  return out
end

-- Soft clipping: holds v within +-m.  Unchanged up to 0.6 m, then it approaches m: a hard
-- limit would give flat stretches with corners.
local function limit(v, m)
  if m <= 0 then return 0 end
  local knee = 0.6 * m
  local a = abs(v)
  if a <= knee then return v end
  a = knee + (m - knee) * (1 - math.exp((knee - a) / (m - knee)))
  return v < 0 and -a or a
end

-- o: seed, rim (factor), rough, fibres, inside (keep the tear within the path)
function M.outline(edges, o)
  local pts, P = sample(edges)
  local nm = smooth(pts, floor(2 / STEP))
  local seed = o.seed
  local area = 0
  for _, e in ipairs(edges) do area = area + e[1] * e[4] - e[3] * e[2] end
  -- area over length of edge, about half the width of a narrow strip: limits
  -- tear and rim on small and narrow pieces, without effect on larger ones
  local R = abs(area) / 2 / P
  local maxd, maxw = 0.35 * R, 0.45 * R
  -- two torn edges that lie close must not meet: less inwards, narrower rim
  local narrow = min(1, max(0.7, R / 3))
  local maxin = maxd * narrow
  maxw = maxw * narrow
  -- On small pieces the waves of the tear and the rim are made smaller as a
  -- whole, so that the limits are seldom reached.  The fine tear is added
  -- after the limit, so that no stretch becomes as straight as a ruler.
  local waves, band = min(1, maxd / 1.6), min(1, maxw / 1.4)
  local rag = min(1, maxw / 1.2)
  local tip = tips(edges)
  local D, DI, T, outward = {}, {}, {}, 0
  for i, p in ipairs(pts) do
    local s, q = p.s, nm[i]
    -- a cut edge stays straight; a torn edge fades to it over 4 mm
    local t = p.torn == 1 and min(1, max(0, (q.tw - 0.3) / 0.5) * 0.6 + 0.4) or 0
    local coarse = o.rough * (1.7 * noise(s, P, 31, seed)
                   + 0.85 * noise(s, P, 9.3, seed + 1)
                   + 0.40 * noise(s, P, 2.9, seed + 2))
    local fine = o.rough * (0.20 * noise(s, P, 1.05, seed + 3)
                   + 0.13 * noise(s, P, 0.5, seed + 4))
    local d = (limit(coarse * waves, coarse < 0 and maxin or maxd) + fine * rag) * t
    -- rim width: wide stretches, nearly nothing elsewhere, never constant
    local wd = 1.25 + 2.0 * noise(s, P, 23, seed + 5)
               + 0.85 * noise(s, P, 6.7, seed + 6)
               + 0.30 * noise(s, P, 2.1, seed + 7)
    wd = limit(max(0.12, wd) * o.rim * band, maxw * min(1, o.rim))
    local ragged = (0.28 * noise(s, P, 1.3, seed + 8)
                    + 0.16 * noise(s, P, 0.55, seed + 9)) * min(1, o.rim) * rag
    local di = d - (wd + ragged) * t
    di = min(di, d - 0.08 * t)
    for _, c in ipairs(tip) do
      local dist = abs(s - c.s)
      dist = min(dist, P - dist)
      if dist < 15 then
        local lim = -(0.6 * dist * c.k + 0.15) * t
        if di < lim then di = lim end
        if d < di + 0.04 * t then d = di + 0.04 * t end
      end
    end
    D[i], DI[i], T[i] = d, di, t
    if d > outward then outward = d end
  end

  local outer, inner, mid, fib, mask = {}, {}, {}, {}, {}
  for i, p in ipairs(pts) do
    local s, q, t = p.s, nm[i], T[i]
    local d, di = D[i], DI[i]
    -- Torn content: the whole tear lies inside the path, with a little to
    -- spare, so that a border drawn around a picture is torn off too.
    if o.inside then
      local shift = (outward + INSET) * t
      d, di = d - shift, di - shift
    end
    local nx, ny = p.nx, p.ny
    if p.torn == 1 then nx, ny = q.nx, q.ny end
    local jit = 0.14 * noise(s, P, 0.7, seed + 10) * t * min(1, o.rough)
    local ox = p.x + nx * d - ny * jit
    local oy = p.y + ny * d + nx * jit
    local ix, iy = p.x + nx * di, p.y + ny * di
    if p.atcorner then
      -- a corner between two cut edges stays a corner
      local prev = pts[(i - 2) % #pts + 1]
      if prev.torn == 0 and p.torn == 0 then ox, oy, ix, iy = p.x, p.y, p.x, p.y end
    end
    outer[#outer + 1] = { ox, oy }
    inner[#inner + 1] = { ix, iy }
    mid[#mid + 1] = { (ox + ix) / 2, (oy + iy) / 2 }
    -- along cut edges the mask lies outside, so that nothing shows there
    mask[#mask + 1] = p.torn == 1 and { ix, iy } or { p.x + nx * 1.5, p.y + ny * 1.5 }
    -- loose fibres at the outer edge, in tufts
    if t > 0.9 then
      for k = 1, 2 do
        local key = i * 7 + k
        if (hash(key, seed + 20) + 1) / 2 < 0.20 * o.fibres * (1 + noise(s, P, 4.3, seed + 25)) then
          local len = 0.15 + 0.75 * ((hash(key, seed + 21) + 1) / 2)^2
          local turn = hash(key, seed + 22) * 1.3
          local tx, ty = -ny, nx
          local x0, y0 = ox - nx * 0.15, oy - ny * 0.15
          local x1 = ox + (nx + tx * turn) * len * 0.65
          local y1 = oy + (ny + ty * turn) * len * 0.65
          local bend = 0.18 * hash(key, seed + 23)
          fib[#fib + 1] = { x0, y0, (x0 + x1) / 2 + tx * bend,
                            (y0 + y1) / 2 + ty * bend, x1, y1,
                            0.035 + 0.04 * (hash(key, seed + 24) + 1) / 2 }
        end
      end
    end
  end
  return { outer = unloop(outer), inner = unloop(inner), mid = unloop(mid),
    fibres = fib, mask = unloop(mask) }
end

-- Douglas-Peucker line simplification
function M.simplify(pts, tol)
  local keep = { [1] = true, [#pts] = true }
  local todo = { { 1, #pts } }
  while #todo > 0 do
    local ab = table.remove(todo)
    local a, b = ab[1], ab[2]
    local ax, ay = pts[a][1], pts[a][2]
    local dx, dy = pts[b][1] - ax, pts[b][2] - ay
    local len = sqrt(dx * dx + dy * dy)
    local best, at = 0, nil
    for i = a + 1, b - 1 do
      local px, py = pts[i][1] - ax, pts[i][2] - ay
      local d = len > 1e-9 and abs(dx * py - dy * px) / len or sqrt(px * px + py * py)
      if d > best then best, at = d, i end
    end
    if best > tol then
      keep[at] = true
      todo[#todo + 1] = { a, at }
      todo[#todo + 1] = { at, b }
    end
  end
  local out = {}
  for i = 1, #pts do
    if keep[i] then out[#out + 1] = pts[i] end
  end
  return out
end

-- ------------------------------------------------------------------ pieces
local pieces = {}
M.pieces = pieces

local function spec(g, o, w, h, margin)
  local t = {
    fmt("tornpaper %d", FORMAT),
    fmt("dpi %d", o.dpi),
    fmt("size %.2f %.2f %d", w, h, margin),
    fmt("seed %d", o.seed),
    fmt("rimrgb %d %d %d", o.rgb[1], o.rgb[2], o.rgb[3]),
  }
  if o.shadow then
    t[#t + 1] = fmt("shadow %.3f %.3f %.3f %.3f", o.sdx, o.sdy, o.sblur, o.salpha)
  end
  for _, name in ipairs({ "outer", "mask" }) do
    local l = { name }
    for _, p in ipairs(g[name]) do l[#l + 1] = fmt("%.3f %.3f", p[1], p[2]) end
    t[#t + 1] = table.concat(l, " ")
  end
  for _, f in ipairs(g.fibres) do
    t[#t + 1] = fmt("fibre %.3f %.3f %.3f %.3f %.3f %.3f %.3f", table.unpack(f))
  end
  t[#t + 1] = "end"
  return table.concat(t, "\n") .. "\n"
end

-- Returns the piece for edges and settings; computed once per build.
function M.piece(edges, o)
  local torn, cut = o.torn, o.cut
  local list, x0, y0, w, h = prepare(edges, torn, cut)
  local key = { o.seed, o.rim, o.rough, o.fibres, o.dpi, tostring(o.inside),
    tostring(o.shadow), o.sdx, o.sdy, o.sblur, o.salpha,
    o.rgb[1], o.rgb[2], o.rgb[3] }
  for _, e in ipairs(list) do
    key[#key + 1] = fmt("%.2f,%.2f,%s", e[1], e[2], e.torn and "t" or "c")
  end
  key = table.concat(key, ";")
  local p = pieces[key]
  if not p then
    local g = M.outline(list, o)
    local ex0, ey0, ex1, ey1 = 0, 0, w, h
    for _, q in ipairs(g.outer) do
      ex0, ey0 = min(ex0, q[1]), min(ey0, q[2])
      ex1, ey1 = max(ex1, q[1]), max(ey1, q[2])
    end
    local over = max(-ex0, -ey0, ex1 - w, ey1 - h)
    local reach = o.shadow and max(abs(o.sdx), abs(o.sdy)) + 2.6 * o.sblur or 0
    local margin = max(MIN_MARGIN, ceil(over + reach + 1))
    local text = spec(g, o, w, h, margin)
    p = { hash = md5.sumhexa(text), spec = text, geo = g, w = w, h = h,
          margin = margin, ex = { ex0, ey0, ex1, ey1 }, edges = list }
    g.face = M.simplify(g.mid, FACE_TOL)
    pieces[key] = p
    pieces[p.hash] = p
  end
  p.edges = list        -- the segment numbers of the latest path
  return p, x0, y0
end

-- ------------------------------------------------------------- PDF operators
local BP = 72 / 25.4

local function polygon(list, dx, dy)
  local t = {}
  for i, p in ipairs(list) do
    t[i] = fmt("%.2f %.2f %s", (p[1] + dx) * BP, (p[2] + dy) * BP, i == 1 and "m" or "l")
  end
  t[#t + 1] = "h"
  return table.concat(t, " ")
end

-- which: face, outer, inner (closed paths) or fibres (stroked at once)
function M.operators(hash_, which, dx, dy)
  local g = pieces[hash_].geo
  if which == "fibres" then
    local t = { "1 J" }
    for _, f in ipairs(g.fibres) do
      t[#t + 1] = fmt("%.3f w %.2f %.2f m %.2f %.2f %.2f %.2f y S",
        f[7] * BP, (f[1] + dx) * BP, (f[2] + dy) * BP, (f[3] + dx) * BP,
        (f[4] + dy) * BP, (f[5] + dx) * BP, (f[6] + dy) * BP)
    end
    return table.concat(t, " ")
  end
  return polygon(g[which], dx, dy)
end

-- ------------------------------------------------------------------- files
local function exists(path) return lfs.attributes(path, "mode") == "file" end

function M.outputdir()
  local d = os.getenv("TEXMF_OUTPUT_DIRECTORY")
  if not d or d == "" then d = status.output_directory end
  if d == "" then d = nil end
  return d
end

-- the image folder: inside the output directory if the build has one
function M.folder(name, jobname)
  if name == "" then
    name = "tornpaper-" .. jobname:gsub('"', ""):gsub("[^%w%._%-]", "_")
  end
  local windows = os.type == "windows"
  -- one kind of slash: a backslash before a closing quote would escape it
  if windows then name = name:gsub("\\", "/") end
  local out = M.outputdir()
  if out and not (name:match("^/") or name:match("^%a:")) then
    if windows then out = out:gsub("\\", "/") end
    name = out:gsub("/$", "") .. "/" .. name
  end
  return name
end

local function mkdirs(dir)
  -- "/", or "//" of a Windows network path
  local path = dir:match("^//?") or ""
  for part in dir:gmatch("[^/]+") do
    path = path .. part
    if not lfs.isdir(path) and not path:match("^%a:$") then lfs.mkdir(path) end
    path = path .. "/"
  end
  return lfs.isdir(dir)
end

local function quote(s)
  if os.type == "windows" then return '"' .. s:gsub('"', "") .. '"' end
  return "'" .. s:gsub("'", [['\'']]) .. "'"
end

function M.script()
  local found = kpse.find_file("tornpaper.py", "texmfscripts")
    or kpse.find_file("tornpaper.py", "tex")
  if not found then
    local me = kpse.find_file("tornpaper.lua", "lua")
    if me then found = me:gsub("%.lua$", ".py") end
  end
  return found or "tornpaper.py"
end

-- the first page a piece without pictures was shipped on
local firstpage = {}
function M.seen(hash_, page)
  firstpage[hash_] = min(page, firstpage[hash_] or page)
end

-- where a piece is used; the input line, if it never reached a page
function M.where(hash_, line)
  if firstpage[hash_] then return "first on page " .. firstpage[hash_] end
  return "from input line " .. line .. " (on no page)"
end

-- to the terminal, in one line however long
function M.say(text)
  io.stdout:write("\n\n  " .. text .. "\n\n")
  io.stdout:flush()
end

function M.command(python, folder)
  if python:find(" ") then python = quote(python) end
  return python .. " -I " .. quote(M.script()) .. " " .. quote(folder)
end

-- The line for os.execute.  On Windows it goes through cmd.exe /c, which
-- removes the first and the last quote of a line that starts with one, so the
-- whole line gets an outer pair.
function M.shellline(python, folder, hash_)
  local line = quote(python) .. " -I " .. quote(M.script()) .. " "
    .. quote(folder) .. " " .. hash_
  if os.type == "windows" then line = '"' .. line .. '"' end
  return line
end

-- ----------------------------------------------------------- called by TeX
local function answer(p, x0, y0)
  local set = function(name, v) token.set_macro("l__tornpaper_" .. name .. "_tl", v) end
  local num = function(v) return fmt("%.4f", v) end
  set("hash", p.hash)
  set("x", num(x0))
  set("y", num(y0))
  set("w", num(p.w))
  set("h", num(p.h))
  set("margin", tostring(p.margin))
  set("exx", num(p.ex[1]))
  set("exy", num(p.ex[2]))
  set("exw", num(p.ex[3] - p.ex[1]))
  set("exh", num(p.ex[4] - p.ex[2]))
end

-- a path drawn with TikZ; notes (several subpaths, open path) go to TeX
function M.frompath(str, o)
  local edges, notes = M.edges(M.parse(str))
  token.set_macro("l__tornpaper_notes_tl", table.concat(notes, ","))
  if not edges then
    token.set_macro("l__tornpaper_hash_tl", "")
    return
  end
  answer(M.piece(edges, o))
end

-- the rectangle of a box, millimetres
function M.frombox(w, h, o)
  answer(M.piece(M.rectangle(w, h), o))
end

-- what a piece is made of, for tests and for the curious
function M.describe(hash_)
  local p = pieces[hash_]
  local segs, order = {}, {}
  for _, e in ipairs(p.edges) do
    local s = segs[e.seg]
    if not s then
      s = { torn = 0, cut = 0 }
      segs[e.seg] = s
      order[#order + 1] = e.seg
    end
    if e.torn then s.torn = s.torn + 1 else s.cut = s.cut + 1 end
  end
  table.sort(order)
  local t = {}
  for _, k in ipairs(order) do
    local s = segs[k]
    t[#t + 1] = fmt("%d=%s", k, s.cut == 0 and "torn" or s.torn == 0 and "straight" or "partly")
  end
  return fmt("size %.2f x %.2f, segments %s", p.w, p.h, table.concat(t, " "))
end

local function complete(p, folder)
  local base = folder .. "/" .. p.hash
  if not exists(base .. "-rim.png") then return false end
  return not p.spec:find("\nshadow ", 1, true) or exists(base .. "-shadow.png")
end

-- The folder of a theme or a package that has all pictures of the piece, or
-- nil.  A folder is looked up as TeX looks up a graphic.
local function shipped(p, folders)
  for _, dir in ipairs(folders) do
    local name = dir:gsub("/+$", "") .. "/" .. p.hash .. "-rim.png"
    local found = kpse.find_file(name, "graphic/figure")
    local at = found and found:match("^(.*)/")
    if at and complete(p, at) then return at end
  end
end

local function make(p, folder, python)
  if not complete(p, folder) then
    local path = folder .. "/" .. p.hash .. ".tpd"
    if mkdirs(folder) and not exists(path) then
      local f = io.open(path, "wb")
      if f then
        f:write(p.spec)
        f:close()
      end
    end
    if status.shell_escape == 1 and exists(path) then
      os.execute(M.shellline(python, folder, p.hash))
    end
  end
  return complete(p, folder)
end

-- Makes sure the pictures of a piece are there, if that is possible: in the
-- image folder, else in one of the shipped folders, else made in the image
-- folder.  Returns the folder that has them, or "".
function M.pictures(hash_, folder, python, folders)
  local p = pieces[hash_]
  folders = folders or {}
  local key = folder .. "\0" .. table.concat(folders, "\0")
  p.tried = p.tried or {}
  if p.tried[key] == nil then
    local at = complete(p, folder) and folder or shipped(p, folders)
    p.tried[key] = at or (make(p, folder, python) and folder) or ""
  end
  return p.tried[key]
end

return M
