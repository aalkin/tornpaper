-- helpers of the test "shape": measures on outlines of small pieces
local T = {}

local function outline(edges, seed)
  for _, e in ipairs(edges) do e.torn = true end
  return tornpaper.outline(edges, { seed = seed, rim = 1, rough = 1, fibres = 1 })
end

-- the lower and upper crossing of a closed line with the vertical at x
local function span(list, x, mid)
  local low, high = -1e9, 1e9
  for i, p in ipairs(list) do
    local q = list[i % #list + 1]
    if p[1] ~= q[1] and (p[1] - x) * (q[1] - x) <= 0 then
      local y = p[2] + (q[2] - p[2]) * (x - p[1]) / (q[1] - p[1])
      if y < mid then low = math.max(low, y) else high = math.min(high, y) end
    end
  end
  return high - low
end

-- the narrowest place of the face of a strip, over seeds 1 to 20
function T.strip(w, h)
  local least = h
  for seed = 1, 20 do
    local g = outline(tornpaper.rectangle(w, h), seed)
    for x = 4, w - 4, 0.5 do least = math.min(least, span(g.inner, x, h / 2)) end
  end
  return least
end

local function circle(r)
  local e, n = {}, 120
  for i = 0, n - 1 do
    local a, b = 2 * math.pi * i / n, 2 * math.pi * (i + 1) / n
    e[#e + 1] = { r + r * math.cos(a), r + r * math.sin(a),
                  r + r * math.cos(b), r + r * math.sin(b), seg = 1 }
  end
  return e
end

-- the longest stretch (in points) that stays at one distance from the centre,
-- that is, follows the path like a ruler line or an arc of compasses
function T.flat(r)
  local longest = 0
  for seed = 1, 20 do
    local g = outline(circle(r), seed)
    local run, last = 0, nil
    for _, p in ipairs(g.outer) do
      local d = math.sqrt((p[1] - r)^2 + (p[2] - r)^2)
      run = (last and math.abs(d - last) < 0.003) and run + 1 or 0
      longest, last = math.max(longest, run), d
    end
  end
  return longest
end

-- how close torn content comes to the edge of its box, over seeds 1 to 20
function T.inset(w, h)
  local least = h
  for seed = 1, 20 do
    local e = tornpaper.rectangle(w, h)
    for _, q in ipairs(e) do q.torn = true end
    local g = tornpaper.outline(e,
      { seed = seed, rim = 1, rough = 1, fibres = 1, inside = true })
    -- away from the corners, where only one edge counts
    for _, p in ipairs(g.outer) do
      if p[1] > 8 and p[1] < w - 8 then least = math.min(least, p[2], h - p[2]) end
      if p[2] > 8 and p[2] < h - 8 then least = math.min(least, p[1], w - p[1]) end
    end
  end
  return least
end

return T
