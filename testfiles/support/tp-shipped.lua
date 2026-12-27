-- helpers of the test "shipped": folders with dummy pictures
local T = {}

-- a grey PNG of one pixel
local PNG = ("89504e470d0a1a0a0000000d4948445200000001000000010800000000"
  .. "3a7e9b550000000a49444154789c63f80f0001010100b138f614"
  .. "0000000049454e44ae426082"):gsub("%x%x", function(h)
    return string.char(tonumber(h, 16))
  end)

-- removes a folder left by an earlier run
function T.clear(folder)
  if not lfs.isdir(folder) then return end
  for name in lfs.dir(folder) do
    if name ~= "." and name ~= ".." then os.remove(folder .. "/" .. name) end
  end
  lfs.rmdir(folder)
end

-- puts the pictures named by the kinds ("rim", "shadow") of a piece there
function T.put(folder, hash, ...)
  lfs.mkdir(folder)
  for _, kind in ipairs({ ... }) do
    local f = assert(io.open(folder .. "/" .. hash .. "-" .. kind .. ".png", "wb"))
    f:write(PNG)
    f:close()
  end
end

-- the files of a folder, without their hashes
function T.list(folder)
  if not lfs.isdir(folder) then return folder .. ": no folder" end
  local t = {}
  for name in lfs.dir(folder) do
    if name ~= "." and name ~= ".." then
      t[#t + 1] = name:gsub("^%x+", "*")
    end
  end
  table.sort(t)
  return folder .. ": " .. table.concat(t, ", ")
end

return T
