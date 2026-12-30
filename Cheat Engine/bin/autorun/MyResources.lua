-- My Resources v0.1 - offline Unity games only (Mono and IL2CPP)

local KEYWORDS = {}
for w in ([[gold money coin cash gem diamond crystal credit currency wood stone
iron ore food ammo xp exp experience energy mana token ticket silver
resource scrap fuel point]]):gmatch('%S+') do KEYWORDS[w] = true end

local GENERIC, GOOD, BAD = {}, {}, {}
for w in ('amount value count quantity balance current total'):gmatch('%S+') do GENERIC[w] = true end
for w in ('player save inventory wallet currency resource bank stat state data manager profile'):gmatch('%S+') do GOOD[w] = true end
for w in ('cost price max min reward required drop chance icon text id index color speed time ui'):gmatch('%S+') do BAD[w] = true end

local SKIP_IMAGES = {'mscorlib','system','unity','mono.','netstandard',
  'newtonsoft','dotween','microsoft'}
local ANTICHEAT = {'easyanticheat','beclient','battleye','vgk','eossdk-anticheat'}
local MAX_CLASSES, MAX_INSTANCES, MAX_ROWS = 60, 5, 300

-- Number types: read, write, isFloat, min, max
local TYPES = {
  [0x05] = {'byte',   function(a) return readBytes(a, 1) end, function(a,v) return writeBytes(a, v) end, false, 0, 255},
  [0x06] = {'int16',  function(a) return readSmallInteger(a, true) end, writeSmallInteger, false, -32768, 32767},
  [0x07] = {'uint16', function(a) return readSmallInteger(a) end, writeSmallInteger, false, 0, 65535},
  [0x08] = {'int',    function(a) return readInteger(a, true) end, writeInteger, false, -2147483648, 2147483647},
  [0x09] = {'uint',   function(a) return readInteger(a) end, writeInteger, false, 0, 4294967295},
  [0x0a] = {'int64',  function(a) return readQword(a) end, writeQword, false},
  [0x0b] = {'uint64', function(a) return readQword(a) end, writeQword, false, 0},
  [0x0c] = {'float',  function(a) return readFloat(a) end, writeFloat, true},
  [0x0d] = {'double', function(a) return readDouble(a) end, writeDouble, true},
}

local ui, rows = nil, {}
local pid, scanning, stopScan, tick = 0, false, false, 0

local function status(s)
  if ui then ui.status.Caption = s end
  processMessages()
end

local function toNumber(s)
  return tonumber((tostring(s or ''):gsub('[,%s]', '')))
end

-- "<PlayerGold>k__BackingField" -> "PlayerGold"
local function cleanName(n) return n:match('^<(.-)>') or n end

-- "currentGoldAmount" -> {current, gold, amount}
local function words(name)
  local s = cleanName(name)
  s = s:gsub('(%l)(%u)', '%1 %2')
  s = s:gsub('(%u)(%u%l)', '%1 %2')
  s = s:gsub('[^%a]', ' '):lower()
  local t = {}
  for w in s:gmatch('%a+') do
    t[#t+1] = w
    if #w > 3 and w:sub(-1) == 's' then t[#t+1] = w:sub(1, -2) end
  end
  return t
end

local function hasAny(list, set)
  for _, w in ipairs(list) do if set[w] then return true end end
  return false
end

local function scoreField(class, field, extra)
  local fw, cw = words(field), words(class)
  local score
  if hasAny(fw, KEYWORDS) then score = 10
  elseif hasAny(fw, GENERIC) and hasAny(cw, KEYWORDS) then score = 8 end
  for _, e in ipairs(extra) do
    if field:lower():find(e, 1, true) then score = 20 end
  end
  if not score then return nil end
  if hasAny(cw, GOOD) then score = score + 5 end
  if hasAny(fw, BAD) then score = score - 6 end
  return score
end

local function keyOf(ns, class, field)
  return (ns or '') .. '\t' .. class .. '\t' .. field
end

local function rowAlive(r)
  if getOpenedProcessID() ~= pid then return false end
  if r.obj then return readPointer(r.obj) == r.header end
  return true
end

local function readRow(r)
  if not rowAlive(r) then return nil end
  return TYPES[r.mt][2](r.address)
end

local function writeRow(r, v)
  if not rowAlive(r) then return false end
  TYPES[r.mt][3](r.address, v)
  return true
end

local function show(r, v)
  if v == nil then return 'gone - scan again' end
  if TYPES[r.mt][4] then return string.format('%.2f', v) end
  return tostring(v)
end

local function rebuild()
  ui.list.Items.clear()
  for _, r in ipairs(rows) do
    r.shown = show(r, readRow(r))
    local it = ui.list.Items.add()
    it.Caption = cleanName(r.field)
    it.SubItems.add(r.shown)
    it.SubItems.add(r.frozen and 'yes' or '')
    it.SubItems.add(r.class .. r.note)
    it.SubItems.add(TYPES[r.mt][1])
  end
end

local function antiCheatFound()
  for _, m in ipairs(enumModules() or {}) do
    local n = (m.Name or ''):lower()
    for _, a in ipairs(ANTICHEAT) do
      if n:find(a, 1, true) then return m.Name end
    end
  end
end

local function skipImage(name)
  name = name:lower()
  for _, p in ipairs(SKIP_IMAGES) do
    if name:sub(1, #p) == p then return true end
  end
  return false
end

-- Step 1: find classes with promising field names
local function findCandidates(extra, profile)
  local found = {}
  local wantedClass = {}
  if profile then
    for k in pairs(profile) do
      wantedClass[k:match('^(.*\t.*)\t') or ''] = true
    end
  end
  for _, asm in ipairs(mono_enumAssemblies() or {}) do
    local image = mono_getImageFromAssembly(asm)
    local iname = image and mono_image_get_name(image) or ''
    if iname ~= '' and not skipImage(iname) then
      local classes = mono_image_enumClasses(image) or {}
      for i, c in ipairs(classes) do
        if stopScan or not monopipe then return found end
        if i % 50 == 0 then
          status(string.format('Reading names: %s %d/%d', iname, i, #classes))
        end
        local cname, ns = c.classname or '', c.namespace or ''
        local ok = cname ~= '' and not cname:find('`', 1, true)
        if profile and not wantedClass[ns .. '\t' .. cname] then ok = false end
        if ok then
          local hits, best = {}, -99
          for _, f in pairs(mono_class_enumFields(c.class, true) or {}) do
            local constant = ((f.flags or 0) & 0x40) ~= 0
            if f.name and TYPES[f.monotype] and not constant then
              local s
              if profile then s = profile[keyOf(ns, cname, f.name)] and 50 or nil
              else s = scoreField(cname, f.name, extra) end
              if s then
                hits[#hits+1] = {f = f, score = s}
                if s > best then best = s end
              end
            end
          end
          if #hits > 0 then
            found[#found+1] = {id = c.class, name = cname, ns = ns, hits = hits, best = best}
          end
        end
      end
    end
  end
  return found
end

-- Step 2: find where those values live in memory
local function resolve(cands)
  table.sort(cands, function(a, b) return a.best > b.best end)
  local out, noStatic = {}, 0
  local domains = mono_enumDomains() or {}
  local n = math.min(#cands, MAX_CLASSES)

  local function add(c, h, address, obj, note)
    local r = {class = c.name, ns = c.ns, field = h.f.name, mt = h.f.monotype,
      address = address, obj = obj, header = obj and readPointer(obj),
      note = note, score = h.score}
    if TYPES[r.mt][2](address) ~= nil then out[#out+1] = r end
  end

  for i = 1, n do
    if stopScan or not monopipe or #out >= MAX_ROWS then break end
    local c = cands[i]
    status(string.format('Finding values %d/%d: %s', i, n, c.name))
    pcall(function()
      local hasStatic, hasNormal = false, false
      for _, h in ipairs(c.hits) do
        if h.f.isStatic then hasStatic = true else hasNormal = true end
      end
      if hasStatic then
        local base = mono_class_getStaticFieldAddress(domains[1] or 0, c.id)
        for _, h in ipairs(c.hits) do
          if h.f.isStatic then
            if base and base ~= 0 then add(c, h, base + h.f.offset, nil, ' (static)')
            else noStatic = noStatic + 1 end
          end
        end
      end
      if hasNormal then
        local list = mono_class_findInstancesOfClassListOnly(0, c.id) or {}
        for k = 1, math.min(#list, MAX_INSTANCES) do
          for _, h in ipairs(c.hits) do
            if not h.f.isStatic then
              add(c, h, list[k] + h.f.offset, list[k], string.format(' (%d of %d)', k, #list))
            end
          end
        end
      end
    end)
  end
  table.sort(out, function(a, b) return a.score > b.score end)
  return out, noStatic
end

local function scan(profile)
  if scanning then return end
  if (getOpenedProcessID() or 0) == 0 then
    showMessage('Open your game in Cheat Engine first.') return
  end
  local ac = antiCheatFound()
  if ac then
    showMessage('Anti-cheat found (' .. ac .. '). This tool is for offline games only.') return
  end
  scanning, stopScan, rows = true, false, {}
  pid = getOpenedProcessID()
  rebuild()
  local ok, err = pcall(function()
    status('Connecting to Unity...')
    local base = LaunchMonoDataCollector()
    if not base or base == 0 then
      status('Could not connect. This may not be a Unity game.') return
    end
    local extra = {}
    for w in ui.extra.Text:lower():gmatch('[^,%s]+') do extra[#extra+1] = w end
    local cands = findCandidates(extra, profile)
    local result, noStatic = resolve(cands)
    rows = result
    rebuild()
    status(string.format('%s: %d values from %d matching classes. %d static values unreadable.%s',
      monopipe and monopipe.IL2CPP and 'Unity IL2CPP' or 'Unity Mono',
      #rows, #cands, noStatic, stopScan and ' Stopped early.' or ''))
  end)
  scanning = false
  if not ok then
    print('My Resources error: ' .. tostring(err))
    status('Error - see the Lua Engine window.')
  end
end

local function selected()
  local r = rows[(ui.list.ItemIndex or -1) + 1]
  if not r then showMessage('Click a row first.') end
  return r
end

local function setValue()
  local r = selected()
  if not r then return end
  local text = inputQuery('My Resources', 'New value for ' .. cleanName(r.field), show(r, readRow(r)))
  if not text then return end
  local v, t = toNumber(text), TYPES[r.mt]
  if v and not t[4] then v = math.tointeger(v) end
  if not v or (t[5] and v < t[5]) or (t[6] and v > t[6]) then
    showMessage('That number does not fit this value type (' .. t[1] .. ').') return
  end
  if not writeRow(r, v) then showMessage('This value is gone. Scan again.') return end
  if r.frozen then r.frozen = v end
  rebuild()
end

local function toggleFreeze()
  local r = selected()
  if not r then return end
  if r.frozen then r.frozen = nil else r.frozen = readRow(r) end
  rebuild()
end

local function removeRow()
  local r = selected()
  if not r then return end
  table.remove(rows, ui.list.ItemIndex + 1)
  rebuild()
end

local function keepMatches()
  local n = toNumber(ui.number.Text)
  if not n then showMessage('Type the number the game shows.') return end
  local keep = {}
  for _, r in ipairs(rows) do
    local v = readRow(r)
    if v and (v == n or (TYPES[r.mt][4] and math.abs(v - n) < 1)) then keep[#keep+1] = r end
  end
  if #keep == 0 then showMessage('No row has that number. List not changed.') return end
  rows = keep
  rebuild()
  status(#rows .. ' values match.')
end

local function profilePath()
  local name = (process or 'game'):gsub('[^%w%-_]', '_')
  return (os.getenv('APPDATA') or '.') .. '\\MyResources_' .. name .. '.txt'
end

local function saveProfile()
  if #rows == 0 then showMessage('Nothing to save.') return end
  local f, err = io.open(profilePath(), 'w')
  if not f then showMessage('Could not save: ' .. tostring(err)) return end
  local done = {}
  for _, r in ipairs(rows) do
    local k = keyOf(r.ns, r.class, r.field)
    if not done[k] then f:write(k, '\n') done[k] = true end
  end
  f:close()
  status('Saved: ' .. profilePath())
end

local function loadProfile()
  local f = io.open(profilePath(), 'r')
  if not f then showMessage('No saved profile for this game.') return end
  local p = {}
  for line in f:lines() do if line ~= '' then p[line] = true end end
  f:close()
  scan(p)
end

local function onTimer()
  if scanning or #rows == 0 then return end
  if getOpenedProcessID() ~= pid then
    rows = {} rebuild() status('Game changed or closed. Scan again.') return
  end
  tick = tick + 1
  for i, r in ipairs(rows) do
    if r.frozen and not writeRow(r, r.frozen) then r.frozen = nil end
    if tick % 5 == 0 then
      local s = show(r, readRow(r))
      if s ~= r.shown then
        r.shown = s
        local it = ui.list.Items[i-1]
        it.SubItems[0] = s
        it.SubItems[1] = r.frozen and 'yes' or ''
      end
    end
  end
end

local function buildWindow()
  local d = getScreenDPI() / 96
  local function px(n) return math.floor(n * d) end
  local form = createForm(false)
  form.Caption = 'My Resources v0.1'
  form.Width, form.Height = px(800), px(500)
  pcall(function() form.BorderStyle = 'bsSizeable' end)
  pcall(function() form.Position = 'poScreenCenter' end)

  local top = createPanel(form)
  top.Align, top.Height, top.Caption = alTop, px(78), ''

  local function place(c, x, y, w)
    c.Left, c.Top, c.Width = px(x), px(y), px(w)
    return c
  end
  local function button(text, x, y, w, fn)
    local b = place(createButton(top), x, y, w)
    b.Caption, b.OnClick = text, fn
  end
  local function label(text, x, y)
    local l = createLabel(top)
    l.Caption, l.Left, l.Top = text, px(x), px(y)
  end

  ui = {form = form}
  button('Scan game', 8, 8, 100, function() scan() end)
  button('Stop', 114, 8, 60, function() stopScan = true end)
  label('Extra names:', 190, 13)
  ui.extra = place(createEdit(top), 275, 9, 180)
  ui.extra.Text = ''
  button('Save profile', 480, 8, 100, saveProfile)
  button('Load profile', 586, 8, 100, loadProfile)

  label('Number in game:', 8, 47)
  ui.number = place(createEdit(top), 115, 43, 100)
  ui.number.Text = ''
  button('Keep matches', 222, 42, 110, keepMatches)
  button('Set value', 360, 42, 90, setValue)
  button('Freeze on/off', 456, 42, 110, toggleFreeze)
  button('Remove row', 572, 42, 100, removeRow)

  local bottom = createPanel(form)
  bottom.Align, bottom.Height, bottom.Caption = alBottom, px(26), ''
  ui.status = createLabel(bottom)
  ui.status.Left, ui.status.Top = px(8), px(5)
  ui.status.Caption = 'Open your game, load a save, then click Scan game.'

  local lv = createListView(form)
  lv.Align = alClient
  pcall(function() lv.ViewStyle = vsReport or 'vsReport' end)
  pcall(function() lv.ReadOnly = true end)
  pcall(function() lv.RowSelect = true end)
  pcall(function() lv.HideSelection = false end)
  for _, c in ipairs({{'Name',190},{'Value',130},{'Frozen',60},{'Found in',290},{'Type',70}}) do
    local col = lv.Columns.add()
    col.Caption, col.Width = c[1], px(c[2])
  end
  ui.list = lv

  local t = createTimer(form, false)
  t.Interval, t.OnTimer, t.Enabled = 100, onTimer, true

  form.OnClose = function()
    stopScan = true
    for _, r in ipairs(rows) do r.frozen = nil end
    return caHide
  end
end

local function openWindow()
  if not ui then buildWindow() end
  if not scanning then rebuild() end
  ui.form.show()
end

local menu = getMainForm().Menu
local item = createMenuItem(menu)
item.Caption = 'My Resources'
item.OnClick = openWindow
menu.Items.add(item)