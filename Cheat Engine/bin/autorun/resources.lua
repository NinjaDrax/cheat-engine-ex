-- Cheat Engine EX: resource finder, panel and Claude bridge
local BASE = os.getenv("USERPROFILE") .. "\\CheatEngineEX\\"
local MAX_HITS, MAX_ITEMS = 200000, 8
local S = { pid = 0, res = {}, order = {} }
local busy = false

local TYPES = {
  i32 = { vt = vtDword,  read = readInteger, write = writeInteger },
  i64 = { vt = vtQword,  read = readQword,   write = writeQword },
  f32 = { vt = vtSingle, read = readFloat,   write = writeFloat,  float = true },
  f64 = { vt = vtDouble, read = readDouble,  write = writeDouble, float = true },
}

-- ---------- helpers ----------
local function parseNum(s)
  s = tostring(s):gsub("[, ]", "")
  if not s:match("^%d+%.?%d*$") then return nil end
  local n = tonumber(s)
  if not n or n > 1e15 then return nil end
  return math.tointeger(n) or n
end

local function cleanName(s)
  s = s:gsub("[%c=:]", ""):gsub("^%s+", ""):gsub("%s+$", "")
  return s:lower():sub(1, 24)
end

-- Games may round or cut off decimals on screen, so allow both.
local function bounds(v)
  if math.type(v) == "integer" then return v - 0.5, v + 0.9999 end
  return v - 0.06, v + 0.06
end

local function matches(t, cur, v)
  if cur == nil then return false end
  if TYPES[t].float then
    local lo, hi = bounds(v)
    return cur >= lo and cur <= hi
  end
  return cur == v
end

local function isReady(r)
  return (r.rounds >= 2 and #r.hits == 1) or (r.rounds >= 3 and #r.hits <= 4)
end

local function describe(name, r)
  if isReady(r) then
    return name .. (#r.hits > 1 and (" OK (" .. #r.hits .. " copies)") or " OK")
  end
  return name .. ": " .. #r.hits .. " left, change it"
end

-- ---------- saved progress ----------
local function savePath()
  local p = tostring(process or "game"):gsub("[^%w%-_%.]", "_")
  return BASE .. "progress_" .. p .. ".txt"
end

local function save()
  local f = io.open(savePath(), "wb")
  if not f then return false end
  f:write(S.pid, "\n")
  for _, name in ipairs(S.order) do
    local r, h = S.res[name], {}
    for i, x in ipairs(r.hits) do h[i] = string.format("%s:%X", x.t, x.a) end
    f:write(name, "\t", r.rounds, "\t", tostring(r.last), "\t",
            table.concat(h, ","), "\n")
  end
  f:close()
  return true
end

local function load(pid)
  S = { pid = pid, res = {}, order = {} }
  local f = io.open(savePath(), "rb")
  if not f then return end
  -- Addresses are only valid while the same game process is running.
  if tonumber(f:read("l") or "") == pid then
    for line in f:lines() do
      local name, rounds, last, list =
        line:match("^([^\t]+)\t(%d+)\t([^\t]+)\t(.*)$")
      if name then
        local hits = {}
        for t, a in list:gmatch("(%w+):(%x+)") do
          if TYPES[t] then hits[#hits + 1] = { t = t, a = tonumber(a, 16) } end
        end
        if #hits > 0 then
          S.res[name] = { rounds = tonumber(rounds), last = parseNum(last), hits = hits }
          S.order[#S.order + 1] = name
        end
      end
    end
  end
  f:close()
end

local function ensure()
  local pid = getOpenedProcessID()
  if not pid or pid == 0 then return false end
  if pid ~= S.pid then load(pid) end
  return true
end

local NO_GAME = "No game open. Next: user opens the game in Cheat Engine."

-- ---------- scanning ----------
local function scanType(t, v, hits)
  local T, ms = TYPES[t], createMemScan()
  local opt, a, b = soExactValue, tostring(v), ""
  if T.float then
    local lo, hi = bounds(v)
    opt, a, b = soValueBetween, string.format("%.4f", lo), string.format("%.4f", hi)
  end
  ms.firstScan(opt, T.vt, rtRounded, a, b, 0, 0x7fffffffffffffff,
               "+W-C", fsmAligned, "4", false, false, false, false)
  ms.waitTillDone()
  local fl = createFoundList(ms)
  fl.initialize()
  local n = fl.getCount()
  local fits = #hits + n <= MAX_HITS
  if fits then
    for i = 0, n - 1 do
      local addr = tonumber(fl.getAddress(i), 16)
      if addr then hits[#hits + 1] = { t = t, a = addr } end
    end
  end
  fl.deinitialize()
  fl.destroy()
  ms.destroy()
  return fits
end

local function firstFind(v)
  if v == 0 then return nil, "can't start at 0, get some first" end
  local list
  if math.type(v) ~= "integer" then list = { "f32", "f64" }
  elseif v > 2147483647 then list = { "i64", "f32", "f64" }
  else list = { "i32", "f32", "f64" } end
  local hits = {}
  for _, t in ipairs(list) do
    if not scanType(t, v, hits) then
      return nil, "too many matches, retry at a larger amount"
    end
  end
  if #hits == 0 then return nil, "not found, check the amount" end
  return { rounds = 1, last = v, hits = hits }
end

-- ---------- the three commands ----------
local function find(items)
  if not ensure() then return NO_GAME end
  if #items == 0 then return "Nothing to find. Next: give names and amounts." end
  local out, pending = {}, false
  for _, it in ipairs(items) do
    local name, v, r, msg = it.name, it.value, S.res[it.name], nil
    if r then
      local keep = {}
      for _, x in ipairs(r.hits) do
        if matches(x.t, TYPES[x.t].read(x.a), v) then keep[#keep + 1] = x end
      end
      if #keep > 0 then
        if v ~= r.last then r.rounds = r.rounds + 1 end
        r.hits, r.last, r.miss = keep, v, nil
      elseif not r.miss then
        r.miss = true -- might be a typo, so keep the old progress once
        msg = "no match, recheck amount and retry"
      else
        r, msg = firstFind(v)
        if r then S.res[name] = r end
      end
    else
      r, msg = firstFind(v)
      if r then
        S.res[name] = r
        S.order[#S.order + 1] = name
      end
    end
    if msg or not isReady(r) then pending = true end
    out[#out + 1] = msg and (name .. ": " .. msg) or describe(name, r)
  end
  local saved = save()
  out[#out + 1] = pending
    and "Next: change those amounts in game, then find again."
    or "Next: set."
  if not saved then out[#out] = out[#out] .. " (Progress not saved: folder missing)" end
  return table.concat(out, "\n")
end

local function list()
  if not ensure() then return NO_GAME end
  if #S.order == 0 then return "Nothing saved. Next: find." end
  local out = {}
  for i, name in ipairs(S.order) do
    if i > 9 then
      out[#out + 1] = "+" .. (#S.order - 9) .. " more"
      break
    end
    local r = S.res[name]
    if isReady(r) then
      local cur = TYPES[r.hits[1].t].read(r.hits[1].a)
      local shown = cur == nil and "unreadable"
        or (math.type(cur) == "integer" and tostring(cur) or string.format("%.1f", cur))
      out[#out + 1] = name .. " " .. shown .. " OK"
    else
      out[#out + 1] = describe(name, r)
    end
  end
  return table.concat(out, "\n")
end

local function set(items, skipPopup)
  if not ensure() then return NO_GAME end
  local out, todo, ask = {}, {}, {}
  for _, it in ipairs(items) do
    local r, v = S.res[it.name], it.value
    if not r or not isReady(r) then
      out[#out + 1] = it.name .. ": not ready, find it first"
    else
      local valid = true
      for _, x in ipairs(r.hits) do
        if not TYPES[x.t].float and math.type(v) ~= "integer" then valid = false end
        if x.t == "i32" and v > 2147483647 then valid = false end
      end
      if valid then
        todo[#todo + 1] = { name = it.name, r = r, v = v }
        ask[#ask + 1] = it.name .. " -> " .. tostring(v)
      else
        out[#out + 1] = it.name .. ": amount too big or not whole"
      end
    end
  end
  if #todo > 0 and not skipPopup then
    local answer = messageDialog("Claude wants to change:\n\n" ..
      table.concat(ask, "\n") .. "\n\nAllow?", mtConfirmation, mbYes, mbNo)
    if answer ~= mrYes then return "User declined. Nothing changed." end
    if getOpenedProcessID() ~= S.pid then return "Game changed. Nothing changed." end
  end
  for _, c in ipairs(todo) do
    local good = true
    for _, x in ipairs(c.r.hits) do
      TYPES[x.t].write(x.a, c.v)
      if not matches(x.t, TYPES[x.t].read(x.a), c.v) then good = false end
    end
    if good then c.r.last = c.v end
    out[#out + 1] = c.name .. (good and " set to " .. tostring(c.v) or ": change failed")
  end
  save()
  return #out > 0 and table.concat(out, "\n") or "Nothing to set."
end

local function guarded(fn, ...)
  if busy then return "Busy. Try again shortly." end
  busy = true
  local ok, res = pcall(fn, ...)
  busy = false
  return ok and res or ("Error: " .. tostring(res):sub(1, 150))
end

-- ---------- panel ----------
local panel
local function openPanel()
  if panel then panel.show() return end
  panel = createForm(false)
  panel.Caption = "Resources"
  panel.Width, panel.Height = 400, 400

  local function label(text, top)
    local l = createLabel(panel)
    l.Caption, l.Left, l.Top = text, 10, top
  end
  local function memo(top, height)
    local m = createMemo(panel)
    m.Left, m.Top, m.Width, m.Height = 10, top, 380, height
    return m
  end

  label("One per line, for example: wood 150", 8)
  local input = memo(28, 130)
  label("Result", 205)
  local result = memo(225, 160)
  result.ReadOnly = true

  local function readInput()
    local items = {}
    for line in (input.Lines.Text .. "\n"):gmatch("([^\r\n]*)\r?\n") do
      local name, num = line:match("^%s*(.-)%s*[=:%s]%s*([%d%.,]+)%s*$")
      local v = num and parseNum(num)
      name = name and cleanName(name) or ""
      if v and name ~= "" then items[#items + 1] = { name = name, value = v } end
    end
    return items
  end
  local function button(text, left, width, fn)
    local b = createButton(panel)
    b.Caption, b.Left, b.Top, b.Width, b.Height = text, left, 166, width, 28
    b.OnClick = function() result.Lines.Text = guarded(fn) end
  end

  button("Scan", 10, 90, function() return find(readInput()) end)
  button("Change to these amounts", 110, 180, function() return set(readInput(), true) end)
  button("Forget all", 300, 90, function()
    if not ensure() then return NO_GAME end
    S.res, S.order = {}, {}
    save()
    return "Cleared."
  end)
  panel.OnClose = function() return caHide or 1 end
  panel.show()
end

local menu = getMainForm().Menu
local item = createMenuItem(menu)
item.Caption = "Resources"
item.OnClick = openPanel
menu.Items.add(item)

-- ---------- Claude bridge ----------
local function poll()
  if busy then return end
  local path = BASE .. "request.txt"
  local f = io.open(path, "rb")
  if not f then return end
  local text = f:read("a")
  f:close()
  if not os.remove(path) then return end

  local lines = {}
  for l in text:gmatch("[^\r\n]+") do lines[#lines + 1] = l end
  local id, sent, cmd = lines[1], tonumber(lines[2] or ""), lines[3]
  if not id or not id:match("^%x+$") or not sent then return end
  if os.time() - sent > 30 then return end -- ignore old requests

  local items = {}
  for i = 4, math.min(#lines, 3 + MAX_ITEMS) do
    local name, num = lines[i]:match("^(.-)=(.+)$")
    local v = num and parseNum(num)
    name = name and cleanName(name) or ""
    if v and name ~= "" then items[#items + 1] = { name = name, value = v } end
  end

  local reply
  if cmd == "find" then reply = guarded(find, items)
  elseif cmd == "list" then reply = guarded(list)
  elseif cmd == "set" then reply = guarded(set, items)
  else reply = "Unknown command." end

  local tmp = BASE .. "response_" .. id .. ".tmp"
  local o = io.open(tmp, "wb")
  if o then
    o:write(reply)
    o:close()
    os.rename(tmp, BASE .. "response_" .. id .. ".txt")
  end
end

local timer = createTimer(nil, false)
timer.Interval = 200
timer.OnTimer = poll
timer.Enabled = true
