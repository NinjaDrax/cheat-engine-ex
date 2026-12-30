-- My Resources v0.2 - offline games: Unity (Mono/IL2CPP) and Unreal 4/5
-- Unreal support needs Cheat Engine 7.7+ (uses its built-in Unreal scanner)

local function set(s)
  local t = {}
  for w in s:gmatch('%S+') do t[w] = true end
  return t
end

local KEYWORDS = set([[gold money coin cash gem diamond crystal credit currency
wood log plank lumber stone iron ore food ammo xp exp experience energy stamina
mana token ticket silver resource scrap fuel point dollar buck]])
local GENERIC = set('amount value count quantity balance current total')
local GOOD = set('player save inventory wallet currency resource bank stat state data manager profile game')
local BAD = set('cost price max min reward required drop chance icon text id index color speed time ui widget')
local UE_NOISE = set('point resource token') -- too common inside Unreal itself

local SKIP_IMAGES = {'mscorlib','system','unity','mono.','netstandard',
  'newtonsoft','dotween','microsoft'}
local ANTICHEAT = {'easyanticheat','beclient','battleye','vgk','eossdk-anticheat'}
local UNITY_MODULES = set('unityplayer.dll gameassembly.dll mono.dll mono-2.0-bdwgc.dll mono-2.0-sgen.dll')
local MAX_CLASSES, MAX_INSTANCES, MAX_ROWS = 60, 5, 300
local UE_MAX_INSTANCES, UE_CHUNK = 20, 65536

-- Number types: name, read, write, isFloat, min, max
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

local UE_TYPES = {
  ByteProperty = 0x05, Int16Property = 0x06, UInt16Property = 0x07,
  IntProperty = 0x08, UInt32Property = 0x09, Int64Property = 0x0a,
  UInt64Property = 0x0b, FloatProperty = 0x0c, DoubleProperty = 0x0d,
}
local UE_LISTS = {ArrayProperty = true, MapProperty = true, SetProperty = true}

local ui, rows = nil, {}
local pid, scanning, stopScan, tick = 0, false, false, 0

local function status(s)
  if ui then ui.status.Caption = s end
  processMessages()
end

local function toNumber(s)
  return tonumber((tostring(s or ''):gsub('[,%s]', '')))
end

local function cleanName(n) return n:match('^<(.-)>') or n end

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

local function hasAny(list, wanted, ignore)
  for _, w in ipairs(list) do
    if wanted[w] and not (ignore and ignore[w]) then return true end
  end
  return false
end

local function scoreField(class, field, extra, ignore)
  local fw, cw = words(field), words(class)
  local score
  if hasAny(fw, KEYWORDS, ignore) then score = 10
  elseif hasAny(fw, GENERIC) and hasAny(cw, KEYWORDS, ignore) then score = 8 end
  for _, e in ipairs(extra) do
    if field:lower():find(e, 1, true) then score = 20 end
  end
  if not score then return nil end
  if hasAny(cw, GOOD) then score = score + 5 end
  if hasAny(fw, BAD) or hasAny(cw, {widget = true}) then score = score - 6 end
  return score
end

local function keyOf(ns, class, field)
  return (ns or '') .. '\t' .. class .. '\t' .. field
end

local function matches(r, v, n)
  return v == n or (TYPES[r.mt][4] and math.abs(v - n) < 1)
end

local function rowAlive(r)
  if getOpenedProcessID() ~= pid then return false end
  if r.obj then
    if r.header == nil or readPointer(r.obj) ~= r.header then return false end
    if r.nameAt and readQword(r.nameAt) ~= r.nameId then return false end
  end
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

-- Sort, prefer rows equal to the typed number, and limit the list
local function finish(list)
  local want = toNumber(ui.number.Text)
  for i, r in ipairs(list) do
    local v = readRow(r)
    if want and v and matches(r, v, want) then r.score = r.score + 30 end
    if v and v ~= 0 then r.score = r.score + 1 end
    r.order = i
  end
  table.sort(list, function(a, b)
    if a.score ~= b.score then return a.score > b.score end
    return a.order < b.order
  end)
  local out = {}
  for i = 1, math.min(#list, MAX_ROWS) do out[i] = list[i] end
  return out
end

---------------------------------------------------------------- UNITY

local function skipImage(name)
  name = name:lower()
  for _, p in ipairs(SKIP_IMAGES) do
    if name:sub(1, #p) == p then return true end
  end
  return false
end

local function unityCandidates(extra, profile)
  local found, wantedClass = {}, {}
  if profile then
    for k in pairs(profile) do wantedClass[k:match('^(.*\t.*)\t') or ''] = true end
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

local function scanUnity(extra, profile)
  status('Connecting to Unity...')
  local base = LaunchMonoDataCollector()
  if not base or base == 0 then status('Could not connect to Unity.') return end
  local cands = unityCandidates(extra, profile)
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
    if stopScan or not monopipe or #out >= 3000 then break end
    local c = cands[i]
    status(string.format('Finding values %d/%d: %s', i, n, c.name))
    pcall(function()
      local hasStatic, hasNormal = false, false
      for _, h in ipairs(c.hits) do
        if h.f.isStatic then hasStatic = true else hasNormal = true end
      end
      if hasStatic then
        local sbase = mono_class_getStaticFieldAddress(domains[1] or 0, c.id)
        for _, h in ipairs(c.hits) do
          if h.f.isStatic then
            if sbase and sbase ~= 0 then add(c, h, sbase + h.f.offset, nil, ' (static)')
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
  rows = finish(out)
  rebuild()
  status(string.format('Unity: %d values from %d matching classes. %d static values unreadable.%s',
    #rows, #cands, noStatic, stopScan and ' Stopped early.' or ''))
end

---------------------------------------------------------------- UNREAL

local function unrealReady()
  local u = UEngine
  return u and u.processid == getOpenedProcessID() and u.ObjectArray
    and u.IndexToName and u.UObject and u.UObject.Name and u.UObject.Class
    and u.UClass and u.UClass.SuperStruct and u.UClass.PropertyLink
    and u.FProperty and u.FProperty.Name and u.FProperty.Class
    and u.FProperty.Offset and u.FProperty.PropertyLinkNext
    and u.FFieldClass and u.FFieldClass.Name and true or false
end

-- How many of the first 200 entries look like real Unreal objects?
local function countObjects(first, size)
  local n = 0
  pcall(function()
    for i = 0, 199 do
      local o = readPointer(first + i * size)
      if o == nil then break end
      if o ~= 0 and UObject_getName(o) then n = n + 1 end
    end
  end)
  return n
end

-- Work out how this game stores its object list
local function findObjectTable()
  local A, sizes, seen = UEngine.ObjectArray, {}, {}
  for _, s in ipairs({UEngine.ObjectArrayEntryStructSize or 0x18, 0x18, 0x10, 0x20, 0x14, 0x08}) do
    if s > 0 and not seen[s] then sizes[#sizes+1] = s seen[s] = true end
  end
  local starts = {A}
  for _, off in ipairs({0, 0x10, 0x08, 0x18, 0x20}) do
    local p = readPointer(A + off)
    if p and p ~= 0 then starts[#starts+1] = p end
  end
  for _, size in ipairs(sizes) do
    for _, s in ipairs(starts) do
      local chunk = readPointer(s)
      if chunk and chunk ~= 0 and countObjects(chunk, size) >= 100 then
        return {chunked = true, start = s, size = size}
      end
      if countObjects(s, size) >= 100 then
        return {chunked = false, start = s, size = size}
      end
    end
  end
end

local function scanUnreal(extra, profile)
  local U = UEngine
  local names, P = U.IndexToName, U.FProperty
  status('Reading the Unreal object list...')
  local tbl = findObjectTable()
  if not tbl then
    print(string.format('My Resources: object list not understood. ObjectArray=%X size=%s type=%s',
      U.ObjectArray, tostring(U.ObjectArrayEntryStructSize), tostring(U.ObjectArrayListType)))
    status('Could not read the Unreal object list - see the Lua Engine window.')
    return
  end

  local propCache, structCache, classCache = {}, {}, {}
  local inLists, listCount = {}, 0

  local function prop(p)
    local info = propCache[p]
    if info ~= nil then return info end
    info = false
    local ni = readInteger(p + P.Name)
    local name = ni and names[ni]
    local c = readPointer(p + P.Class)
    local ti = c and c ~= 0 and readInteger(c + U.FFieldClass.Name)
    local ptype = ti and names[ti]
    local off = readInteger(p + P.Offset)
    if name and ptype and off and ptype:sub(-8) == 'Property' then
      local mt = UE_TYPES[ptype]
      if ptype == 'FloatProperty' and P.Size and readInteger(p + P.Size) == 8 then mt = 0x0d end
      info = {name = (name:gsub('_%d+_%x+$', '')), ptype = ptype, mt = mt,
        offset = off, address = p, next = readPointer(p + P.PropertyLinkNext)}
    end
    propCache[p] = info
    return info
  end

  -- All properties of a class or struct, including inherited ones
  local function propsOf(class)
    local seen, list, c, depth = {}, {}, class, 0
    while c and c ~= 0 and depth < 40 do
      for _, link in ipairs({U.UClass.PropertyLink, U.UClass.PropertyLinkAlt}) do
        local p = readPointer(c + link)
        while p and p ~= 0 and not seen[p] and #list < 5000 do
          seen[p] = true
          local info = prop(p)
          if not info then break end
          list[#list+1] = info
          p = info.next
        end
      end
      c = readPointer(c + U.UClass.SuperStruct)
      depth = depth + 1
    end
    return list
  end

  -- Number fields, also looking inside structs
  local function numbersOf(class, depth)
    if structCache[class] then return structCache[class] end
    local out = {}
    for _, i in ipairs(propsOf(class)) do
      if i.mt then
        out[#out+1] = {path = i.name, offset = i.offset, mt = i.mt}
      elseif UE_LISTS[i.ptype] then
        out[#out+1] = {path = i.name, offset = i.offset, list = i.ptype}
      elseif i.ptype == 'StructProperty' and P.ObjectClassType and depth < 3 then
        local st = readPointer(i.address + P.ObjectClassType)
        if st and st ~= 0 and UObject_getName(st) then
          for _, s in ipairs(numbersOf(st, depth + 1)) do
            out[#out+1] = {path = i.name .. '.' .. s.path, offset = i.offset + s.offset,
              mt = s.mt, list = s.list}
          end
        end
      end
    end
    if depth > 0 then structCache[class] = out end
    return out
  end

  local function classInfo(class)
    local info = classCache[class]
    if info ~= nil then return info end
    info = false
    local cname = UObject_getName(class)
    if cname then
      local hits = {}
      for _, f in ipairs(numbersOf(class, 0)) do
        local s
        if profile then s = profile[keyOf('', cname, f.path)] and 50 or nil
        else s = scoreField(cname, f.path, extra, UE_NOISE) end
        if s and f.mt then
          hits[#hits+1] = {f = f, score = s}
        elseif s and s >= 10 and not profile then
          local k = cname .. ' -> ' .. f.path .. ' (' .. f.list .. ')'
          if not inLists[k] then inLists[k] = true listCount = listCount + 1 end
        end
      end
      if #hits > 0 then info = {name = cname, hits = hits, used = 0} end
    end
    classCache[class] = info
    return info
  end

  local out, objects, matched = {}, 0, 0
  local classOff, nameOff = U.UObject.Class, U.UObject.Name

  local function visit(obj)
    local class = readPointer(obj + classOff)
    if not class or class == 0 then return end
    local info = classInfo(class)
    if not info or info.used >= UE_MAX_INSTANCES then return end
    local oname = UObject_getName(obj)
    if not oname or oname:sub(1, 9) == 'Default__' then return end
    if info.used == 0 then matched = matched + 1 end
    info.used = info.used + 1
    for _, h in ipairs(info.hits) do
      local r = {class = info.name, ns = '', field = h.f.path, mt = h.f.mt,
        address = obj + h.f.offset, obj = obj, header = readPointer(obj),
        nameAt = obj + nameOff, nameId = readQword(obj + nameOff),
        note = ' (' .. oname .. ')', score = h.score}
      local v = TYPES[r.mt][2](r.address)
      if v and v == v and math.abs(v) < 1e15 then out[#out+1] = r end
    end
  end

  -- Returns false when the end of the list is reached
  local function walk(first, count)
    local empty = 0
    for i = 0, count - 1 do
      if stopScan or #out >= 20000 then return false end
      if i % 2000 == 0 then
        status(string.format('Checking objects: %d (found %d values)', objects, #out))
      end
      local o = readPointer(first + i * tbl.size)
      if o == nil then return false end
      if o == 0 then
        empty = empty + 1
        if empty > 20000 then return false end
      else
        empty = 0
        objects = objects + 1
        pcall(visit, o)
      end
    end
    return true
  end

  if tbl.chunked then
    for c = 0, 99 do
      local chunk = readPointer(tbl.start + c * 8)
      if not chunk or chunk == 0 or not walk(chunk, UE_CHUNK) then break end
    end
  else
    walk(tbl.start, 2000000)
  end

  rows = finish(out)
  rebuild()
  if listCount > 0 then
    print('My Resources: matching names stored in lists (not readable yet):')
    local n = 0
    for k in pairs(inLists) do
      n = n + 1
      if n > 60 then print('  ...') break end
      print('  ' .. k)
    end
  end
  status(string.format('Unreal: %d values shown, %d found in %d classes. %d objects checked.%s',
    #rows, #out, matched, objects, stopScan and ' Stopped early.' or ''))
end

---------------------------------------------------------------- ACTIONS

local function scan(profile)
  if scanning then return end
  if (getOpenedProcessID() or 0) == 0 then
    showMessage('Open your game in Cheat Engine first.') return
  end
  local hasUnity = false
  for _, m in ipairs(enumModules() or {}) do
    local n = (m.Name or ''):lower()
    if UNITY_MODULES[n] then hasUnity = true end
    for _, a in ipairs(ANTICHEAT) do
      if n:find(a, 1, true) then
        showMessage('Anti-cheat found (' .. m.Name .. '). This tool is for offline games only.') return
      end
    end
  end
  scanning, stopScan, rows = true, false, {}
  pid = getOpenedProcessID()
  rebuild()
  local ok, err = pcall(function()
    local extra = {}
    for w in ui.extra.Text:lower():gmatch('[^,%s]+') do extra[#extra+1] = w end
    if hasUnity then
      scanUnity(extra, profile)
    elseif unrealReady() then
      scanUnreal(extra, profile)
    elseif UEngine or (process or ''):lower():find('shipping', 1, true) then
      status('Unreal game: Cheat Engine is still reading it. Wait a minute, then scan again.')
    else
      status('Not a Unity or Unreal game that this version can read.')
    end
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
    if v and matches(r, v, n) then keep[#keep+1] = r end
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

---------------------------------------------------------------- WINDOW

local function buildWindow()
  local d = getScreenDPI() / 96
  local function px(n) return math.floor(n * d) end
  local form = createForm(false)
  form.Caption = 'My Resources v0.2'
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
  ui.status.Caption = 'Open your game, load a save, type a number the game shows, then click Scan game.'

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
