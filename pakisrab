require "import"
import "android.widget.*"
import "android.view.*"
import "android.content.*"
import "android.net.Uri"
import "android.os.*"
import "android.provider.MediaStore"
import "android.media.MediaPlayer"
import "android.media.PlaybackParams"
import "android.text.TextWatcher"
import "java.io.File"
import "java.util.ArrayList"

-- ================ Smart Media Pro by Tech Smart VI ================
-- Developed by Salman Khan
-- ==================================================================

local APP_NAME = "Smart Media Pro by Tech Smart VI"
local DEVELOPER = "Developed by Salman Khan"

-- stop a player left over from an earlier run (background play)
if SMP_STOP then pcall(SMP_STOP) end

local prefs = service.getSharedPreferences("smart_media_pro", 0)

local SPEEDS = {0.75, 1.0, 1.25, 1.5, 1.75, 2.0}
local SEEKS = {5, 10, 15, 20, 30, 60}
local SORTS = {"Name", "Date", "Size"}
local FILTERS = {"All", "Today", "This week", "This month", "Favorites"}
local REPEATS = {"Off", "One", "All"}
local SLEEPS = {0, 10, 20, 30, 45, 60}

math.randomseed(os.time())

local function toast(msg)
  pcall(function() Toast.makeText(service, tostring(msg), 0).show() end)
end

-- speak through the screen reader, toast if not available
local function say(msg)
  local ok = pcall(function() service.speak(tostring(msg)) end)
  if not ok then toast(msg) end
end

local function dp(n)
  return math.floor(n * service.getResources().getDisplayMetrics().density + 0.5)
end

local SCREEN_H = 1600
pcall(function() SCREEN_H = service.getResources().getDisplayMetrics().heightPixels end)
local FULL_H = math.floor(SCREEN_H * 0.85)

local function getBool(k, d) return prefs.getBoolean(k, d) end
local function getInt(k, d) return prefs.getInt(k, d) end
local function putBool(k, v) prefs.edit().putBoolean(k, v).apply() end
local function putInt(k, v) prefs.edit().putInt(k, v).apply() end

local function isFav(item) return getBool("fav_" .. item.uri, false) end

local function fmt(ms)
  local s = math.floor((ms or 0) / 1000)
  local h = math.floor(s / 3600)
  local m = math.floor((s % 3600) / 60)
  if h > 0 then return string.format("%d:%02d:%02d", h, m, s % 60) end
  return string.format("%02d:%02d", m, s % 60)
end

-- ===================== UI helpers =====================
local function vbox()
  local l = LinearLayout(service)
  l.setOrientation(1)
  l.setPadding(dp(12), dp(12), dp(12), dp(12))
  return l
end

local function label(text, size)
  local t = TextView(service)
  t.setText(text)
  t.setTextSize(size or 16)
  return t
end

local function addTo(parent, view, w, h, weight)
  local lp
  if weight then
    lp = LinearLayout.LayoutParams(w or -1, h or -2, weight)
  else
    lp = LinearLayout.LayoutParams(w or -1, h or -2)
  end
  lp.setMargins(0, dp(3), 0, dp(3))
  parent.addView(view, lp)
end

local function makeBtn(text, fn)
  local b = Button(service)
  b.setText(text)
  b.setAllCaps(false)
  b.setMinHeight(dp(52))
  b.setOnClickListener(View.OnClickListener{
    onClick = function(v)
      local ok, err = pcall(fn, b)
      if not ok then toast("Error: " .. tostring(err)) end
    end
  })
  return b
end

-- one single line of buttons (swipe sideways to reach all)
local function buttonLine(parent, buttons)
  local row = LinearLayout(service)
  row.setOrientation(0)
  for _, b in ipairs(buttons) do
    row.addView(b, LinearLayout.LayoutParams(-2, -2))
  end
  local hs = HorizontalScrollView(service)
  hs.addView(row)
  addTo(parent, hs)
end

local dlg = LuaDialog()
dlg.setTitle(APP_NAME)
local root = FrameLayout(service)

local function setScreen(v, full)
  root.removeAllViews()
  if full then
    root.setMinimumHeight(FULL_H)
    root.addView(v, FrameLayout.LayoutParams(-1, FULL_H))
  else
    root.setMinimumHeight(0)
    root.addView(v, FrameLayout.LayoutParams(-1, -2))
  end
end

-- ===================== Player core =====================
local P = {
  kind = nil, mp = nil, vv = nil, vmp = nil,
  ready = false, speed = 1.0,
  list = {}, idx = 1, history = {},
  ui = nil, active = false, ticking = false,
  lastTime = nil, lastPlay = nil,
  a = nil, b = nil, ticks = 0,
  handler = Handler(),
}

local function curPlayer()
  if P.kind == "video" then return P.vv end
  return P.mp
end

local function isPlaying()
  local c = curPlayer()
  if not c or not P.ready then return false end
  local ok, r = pcall(function() return c.isPlaying() end)
  return ok and r == true
end

local function getPos()
  local c = curPlayer()
  if not c or not P.ready then return 0 end
  local ok, r = pcall(function() return c.getCurrentPosition() end)
  return ok and r or 0
end

local function getDur()
  local c = curPlayer()
  if not c or not P.ready then return 0 end
  local ok, r = pcall(function() return c.getDuration() end)
  return ok and r or 0
end

local function curItem() return P.list[P.idx] end

-- remember position of long files
local function savePosition()
  local item = curItem()
  if not item or not P.ready then return end
  local pos, dur = getPos(), getDur()
  if dur < 60000 then return end
  if pos > 10000 and pos < dur - 10000 then
    putInt("pos_" .. item.uri, math.floor(pos))
  else
    prefs.edit().remove("pos_" .. item.uri).apply()
  end
end

local function stopAll()
  pcall(savePosition)
  P.active = false
  P.ready = false
  pcall(function() if P.mp then P.mp.release() end end)
  P.mp = nil
  pcall(function() if P.vv then P.vv.stopPlayback() end end)
  P.vv = nil
  P.vmp = nil
end

local function applySpeed(m)
  pcall(function() m.setPlaybackParams(PlaybackParams().setSpeed(P.speed)) end)
end

local function updateUI()
  if not P.ui then return end
  pcall(function()
    local t = fmt(getPos()) .. " / " .. fmt(getDur())
    if t ~= P.lastTime then
      P.lastTime = t
      P.ui.time.setText(t)
    end
    local p = isPlaying() and "Pause" or "Play"
    if p ~= P.lastPlay then
      P.lastPlay = p
      P.ui.play.setText(p)
    end
  end)
end

local tick
tick = luajava.createProxy("java.lang.Runnable", {
  run = function()
    if not P.active and not P.mp then
      P.ticking = false
      return
    end
    pcall(function()
      if P.a and P.b and isPlaying() and getPos() >= P.b then
        curPlayer().seekTo(P.a)
      end
      P.ticks = P.ticks + 1
      if P.ticks % 10 == 0 and isPlaying() then savePosition() end
      updateUI()
    end)
    P.handler.postDelayed(tick, 500)
  end
})

local function startTick()
  if not P.ticking then
    P.ticking = true
    P.handler.postDelayed(tick, 500)
  end
end

local playItem

local function go(d, auto)
  local n = #P.list
  if n == 0 then return end
  local ni
  if getBool("shuffle", false) and n > 1 then
    if d < 0 and #P.history > 0 then
      ni = table.remove(P.history)
    elseif auto and getInt("repeat", 1) ~= 3 and #P.history >= n - 1 then
      updateUI()
      return
    else
      repeat ni = math.random(n) until ni ~= P.idx
      P.history[#P.history + 1] = P.idx
    end
  else
    ni = P.idx + d
    if ni > n then
      if auto and getInt("repeat", 1) ~= 3 then
        updateUI()
        return
      end
      ni = 1
    end
    if ni < 1 then ni = n end
  end
  playItem(ni)
end

local function onFinished()
  local item = curItem()
  if item then prefs.edit().remove("pos_" .. item.uri).apply() end
  if getInt("repeat", 1) == 2 then
    playItem(P.idx)
  else
    go(1, true)
  end
end

local function onReady(player)
  P.ready = true
  local item = curItem()
  local saved = item and getInt("pos_" .. item.uri, 0) or 0
  pcall(function() player.start() end)
  if saved > 0 then
    pcall(function() player.seekTo(saved) end)
    say("Resumed from " .. fmt(saved))
  end
  updateUI()
end

playItem = function(i)
  local item = P.list[i]
  if not item then return end
  pcall(savePosition)
  P.idx = i
  P.ready = false
  P.a, P.b = nil, nil
  prefs.edit().putString("last_uri", item.uri).putString("last_kind", P.kind).apply()
  if P.ui then
    pcall(function()
      P.ui.title.setText(item.name .. "\n" .. i .. " of " .. #P.list)
      P.ui.fav.setText(isFav(item) and "Remove favorite" or "Add favorite")
      P.ui.ab.setText("A-B repeat: Off")
    end)
  end

  if P.kind == "video" then
    local vv = P.vv
    if not vv then return end
    pcall(function() vv.stopPlayback() end)
    vv.setOnPreparedListener(MediaPlayer.OnPreparedListener{
      onPrepared = function(mm)
        P.vmp = mm
        onReady(vv)
        applySpeed(mm)
      end
    })
    vv.setOnCompletionListener(MediaPlayer.OnCompletionListener{
      onCompletion = function(mm) onFinished() end
    })
    vv.setOnErrorListener(MediaPlayer.OnErrorListener{
      onError = function(mm, what, extra)
        toast("Cannot play this video")
        return true
      end
    })
    vv.setVideoURI(Uri.parse(item.uri))
  else
    pcall(function() if P.mp then P.mp.release() end end)
    local m = MediaPlayer()
    P.mp = m
    m.setOnPreparedListener(MediaPlayer.OnPreparedListener{
      onPrepared = function(mm)
        if P.mp ~= mm then return end
        onReady(mm)
        applySpeed(mm)
      end
    })
    m.setOnCompletionListener(MediaPlayer.OnCompletionListener{
      onCompletion = function(mm)
        if P.mp ~= mm then return end
        onFinished()
      end
    })
    m.setOnErrorListener(MediaPlayer.OnErrorListener{
      onError = function(mm, what, extra)
        toast("Cannot play this audio")
        return true
      end
    })
    local ok, err = pcall(function()
      m.setDataSource(service, Uri.parse(item.uri))
      m.prepareAsync()
    end)
    if not ok then toast("Error: " .. tostring(err)) end
  end
end

local function togglePlay()
  local c = curPlayer()
  if not c or not P.ready then return end
  if isPlaying() then
    pcall(function() c.pause() end)
    savePosition()
  else
    pcall(function() c.start() end)
    local m = (P.kind == "video") and P.vmp or P.mp
    if m then applySpeed(m) end
  end
  updateUI()
end

local function seekBy(sec)
  local c = curPlayer()
  if not c or not P.ready then return end
  pcall(function()
    local pos = c.getCurrentPosition() + sec * 1000
    local dur = c.getDuration()
    if pos < 0 then pos = 0 end
    if pos > dur then pos = dur end
    c.seekTo(math.floor(pos))
  end)
  updateUI()
end

-- sleep timer (also works in background)
local sleepRun = luajava.createProxy("java.lang.Runnable", {
  run = function()
    pcall(function()
      if isPlaying() then
        curPlayer().pause()
        savePosition()
      end
      if P.ui then P.ui.sleep.setText("Sleep: Off") end
      updateUI()
      say("Sleep timer finished")
    end)
  end
})
local sleepIdx = 1

SMP_STOP = function()
  P.handler.removeCallbacks(sleepRun)
  stopAll()
end

local function leavePlayer()
  pcall(savePosition)
  P.ui = nil
  P.active = false
  if P.kind == "video" or not getBool("bg", false) then
    stopAll()
  end
end

pcall(function()
  dlg.setOnDismissListener(DialogInterface.OnDismissListener{
    onDismiss = function(d) leavePlayer() end
  })
end)

-- ===================== Media scan (cached) =====================
local cache = {}

local function scan(kind)
  if cache[kind] then return cache[kind] end
  local base = (kind == "audio") and MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
    or MediaStore.Video.Media.EXTERNAL_CONTENT_URI
  local out = {}
  local c = nil
  local ok, err = pcall(function()
    c = service.getContentResolver().query(base, nil, nil, nil, nil)
    if not c then return end
    local iId = c.getColumnIndex("_id")
    local iData = c.getColumnIndex("_data")
    local iName = c.getColumnIndex("_display_name")
    local iSize = c.getColumnIndex("_size")
    local iDate = c.getColumnIndex("date_added")
    while c.moveToNext() do
      local path = nil
      if iData >= 0 then path = c.getString(iData) end
      local name = nil
      if iName >= 0 then name = c.getString(iName) end
      if (not name) and path then name = tostring(path):match("([^/]+)$") end
      if name and iId >= 0 then
        local folder = "Unknown"
        if path then folder = tostring(path):match("^(.*)/[^/]*$") or "Unknown" end
        out[#out + 1] = {
          path = path and tostring(path) or nil,
          name = tostring(name),
          size = (iSize >= 0) and c.getLong(iSize) or 0,
          date = (iDate >= 0) and c.getLong(iDate) or 0,
          folder = folder,
          uri = tostring(ContentUris.withAppendedId(base, c.getLong(iId))),
        }
      end
    end
  end)
  if c then pcall(function() c.close() end) end
  if ok then
    cache[kind] = out
  else
    toast("Scan error: " .. tostring(err))
  end
  return out
end

local function passFilter(item, f)
  if f == 1 then return true end
  if f == 5 then return isFav(item) end
  if f == 2 then
    return os.date("%Y%m%d", item.date) == os.date("%Y%m%d")
  end
  local days = (f == 3) and 7 or 30
  return os.time() - item.date <= days * 86400
end

local function sortItems(list, mode)
  table.sort(list, function(a, b)
    if mode == 2 and a.date ~= b.date then return a.date > b.date end
    if mode == 3 and a.size ~= b.size then return a.size > b.size end
    return a.name:lower() < b.name:lower()
  end)
end

local function confirmDialog(msg, onYes)
  local d = LuaDialog()
  d.setTitle("Confirm")
  local l = vbox()
  addTo(l, label(msg, 16))
  addTo(l, makeBtn("Yes", function() d.dismiss() onYes() end))
  addTo(l, makeBtn("No", function() d.dismiss() end))
  d.setView(l)
  d.show()
end

local function renameDialog(item, onDone)
  local d = LuaDialog()
  d.setTitle("Rename")
  local l = vbox()
  local ext = item.name:match("(%.[^%.]+)$") or ""
  local et = EditText(service)
  et.setText(item.name:sub(1, #item.name - #ext))
  et.setSingleLine(true)
  addTo(l, et)
  addTo(l, makeBtn("Save", function()
    local newBase = tostring(et.getText()):gsub("[/\\]", "")
    newBase = newBase:gsub("^%s+", ""):gsub("%s+$", "")
    if newBase == "" then toast("Name cannot be empty") return end
    if not item.path then toast("Rename not possible for this file") return end
    local newName = newBase .. ext
    local oldF = File(item.path)
    local newF = File(oldF.getParent(), newName)
    if newF.exists() then toast("A file with this name already exists") return end
    if oldF.renameTo(newF) then
      item.name = newName
      item.path = tostring(newF.getAbsolutePath())
      pcall(function()
        local cv = ContentValues()
        cv.put("_display_name", newName)
        service.getContentResolver().update(Uri.parse(item.uri), cv, nil, nil)
      end)
      d.dismiss()
      say("Renamed")
      onDone()
    else
      toast("Rename failed")
    end
  end))
  addTo(l, makeBtn("Cancel", function() d.dismiss() end))
  d.setView(l)
  d.show()
end

-- ===================== Screens =====================
local showMain, showFolders, showList, showPlayer, showSettings

local function continueLast()
  local uri = prefs.getString("last_uri", "")
  local kind = prefs.getString("last_kind", "audio")
  local list = {}
  for _, it in ipairs(scan(kind)) do list[#list + 1] = it end
  sortItems(list, getInt("sort", 1))
  for i, it in ipairs(list) do
    if it.uri == uri then
      showPlayer(list, i, kind)
      return
    end
  end
  say("Nothing to continue")
end

showMain = function()
  local l = vbox()
  local title = label(APP_NAME, 22)
  title.setTypeface(nil, 1)
  addTo(l, title)
  addTo(l, label(DEVELOPER, 16))
  addTo(l, makeBtn("Continue last played", continueLast))
  addTo(l, makeBtn("Audio", function() showFolders("audio") end))
  addTo(l, makeBtn("Video", function() showFolders("video") end))
  addTo(l, makeBtn("Scan again", function()
    cache = {}
    say(#scan("audio") .. " audio and " .. #scan("video") .. " video files found")
  end))
  addTo(l, makeBtn("Settings", function() showSettings() end))
  addTo(l, makeBtn("Exit", function()
    SMP_STOP()
    dlg.dismiss()
  end))
  local sv = ScrollView(service)
  sv.addView(l)
  setScreen(sv, false)
end

showSettings = function()
  local l = vbox()
  addTo(l, label("Settings", 22))
  local bg = CheckBox(service)
  bg.setText("Background play (audio)")
  bg.setChecked(getBool("bg", false))
  addTo(l, bg)
  local seek = getInt("seek", 10)
  addTo(l, makeBtn("Forward / Rewind seconds: " .. seek, function(b)
    local nextVal = SEEKS[1]
    for i = 1, #SEEKS do
      if SEEKS[i] == seek then nextVal = SEEKS[(i % #SEEKS) + 1] break end
    end
    seek = nextVal
    b.setText("Forward / Rewind seconds: " .. seek)
  end))
  addTo(l, makeBtn("Save Settings", function()
    putBool("bg", bg.isChecked())
    putInt("seek", seek)
    say("Settings saved")
    showMain()
  end))
  addTo(l, makeBtn("Back to Menu", function() showMain() end))
  local sv = ScrollView(service)
  sv.addView(l)
  setScreen(sv, false)
end

showFolders = function(kind)
  local items = scan(kind)
  local counts, names = {}, {}
  for _, it in ipairs(items) do
    if not counts[it.folder] then
      counts[it.folder] = 0
      names[#names + 1] = it.folder
    end
    counts[it.folder] = counts[it.folder] + 1
  end
  table.sort(names, function(a, b) return a:lower() < b:lower() end)

  local entries = {{text = "All files (" .. #items .. ")", folder = nil}}
  for _, f in ipairs(names) do
    local short = f:match("([^/]+)$") or f
    entries[#entries + 1] = {text = short .. " (" .. counts[f] .. ")", folder = f}
  end

  local l = vbox()
  addTo(l, label(kind == "audio" and "Audio folders" or "Video folders", 20))
  local arr = ArrayList()
  for _, e in ipairs(entries) do arr.add(e.text) end
  local lv = ListView(service)
  lv.setAdapter(ArrayAdapter(service, android.R.layout.simple_list_item_1, arr))
  lv.setOnItemClickListener(AdapterView.OnItemClickListener{
    onItemClick = function(parent, v, pos, id)
      local e = entries[pos + 1]
      if e then
        local ok, err = pcall(showList, kind, e.folder)
        if not ok then toast("Error: " .. tostring(err)) end
      end
    end
  })
  addTo(l, lv, -1, 0, 1.0)
  buttonLine(l, {makeBtn("Back to Menu", function() showMain() end)})
  setScreen(l, true)
end

showList = function(kind, folder)
  local all = {}
  for _, it in ipairs(scan(kind)) do
    if (not folder) or it.folder == folder then all[#all + 1] = it end
  end
  local sel, shown = {}, {}
  local filter = 1

  local l = vbox()
  local head = label("", 20)
  addTo(l, head)
  local search = EditText(service)
  search.setHint("Search")
  search.setSingleLine(true)
  addTo(l, search)
  local lv = ListView(service)

  local function refresh()
    local q = tostring(search.getText()):lower()
    shown = {}
    for _, it in ipairs(all) do
      if passFilter(it, filter) and (q == "" or it.name:lower():find(q, 1, true)) then
        shown[#shown + 1] = it
      end
    end
    sortItems(shown, getInt("sort", 1))
    local arr = ArrayList()
    for _, it in ipairs(shown) do
      arr.add((sel[it] and "Selected, " or "") .. it.name)
    end
    local first = lv.getFirstVisiblePosition()
    lv.setAdapter(ArrayAdapter(service, android.R.layout.simple_list_item_1, arr))
    lv.setSelection(first)
    head.setText((kind == "audio" and "Audio: " or "Video: ") .. #shown .. " files")
  end

  search.addTextChangedListener(TextWatcher{
    beforeTextChanged = function(s, a, b, c) end,
    onTextChanged = function(s, a, b, c) pcall(refresh) end,
    afterTextChanged = function(s) end,
  })

  local function selectedItems()
    local r = {}
    for _, it in ipairs(all) do
      if sel[it] then r[#r + 1] = it end
    end
    return r
  end

  lv.setOnItemClickListener(AdapterView.OnItemClickListener{
    onItemClick = function(parent, v, pos, id)
      local it = shown[pos + 1]
      if not it then return end
      local ok, err = pcall(function()
        if #selectedItems() > 0 then
          sel[it] = (not sel[it]) or nil
          refresh()
        else
          showPlayer(shown, pos + 1, kind)
        end
      end)
      if not ok then toast("Error: " .. tostring(err)) end
    end
  })
  lv.setOnItemLongClickListener(AdapterView.OnItemLongClickListener{
    onItemLongClick = function(parent, v, pos, id)
      local it = shown[pos + 1]
      if it then
        pcall(function()
          sel[it] = (not sel[it]) or nil
          refresh()
          say(sel[it] and "Selected" or "Unselected")
        end)
      end
      return true
    end
  })
  addTo(l, lv, -1, 0, 1.0)

  local filterBtn = makeBtn("Filter: All", function(b)
    filter = filter % #FILTERS + 1
    b.setText("Filter: " .. FILTERS[filter])
    refresh()
    say(FILTERS[filter] .. ", " .. #shown .. " files")
  end)
  local sortBtn = makeBtn("Sort: " .. SORTS[getInt("sort", 1)], function(b)
    local n = getInt("sort", 1) % #SORTS + 1
    putInt("sort", n)
    b.setText("Sort: " .. SORTS[n])
    refresh()
  end)
  local shareBtn = makeBtn("Share", function()
    local s = selectedItems()
    if #s == 0 then say("Long press files to select") return end
    local intent
    if #s == 1 then
      intent = Intent(Intent.ACTION_SEND)
      intent.putExtra(Intent.EXTRA_STREAM, Uri.parse(s[1].uri))
    else
      intent = Intent(Intent.ACTION_SEND_MULTIPLE)
      local uris = ArrayList()
      for _, it in ipairs(s) do uris.add(Uri.parse(it.uri)) end
      intent.putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
    end
    intent.setType(kind == "audio" and "audio/*" or "video/*")
    intent.addFlags(1)
    local chooser = Intent.createChooser(intent, "Share")
    chooser.addFlags(268435457)
    service.startActivity(chooser)
    leavePlayer()
    dlg.dismiss()
  end)
  local renameBtn = makeBtn("Rename", function()
    local s = selectedItems()
    if #s ~= 1 then say("Select exactly one file to rename") return end
    renameDialog(s[1], function() sel = {} refresh() end)
  end)
  local deleteBtn = makeBtn("Delete", function()
    local s = selectedItems()
    if #s == 0 then say("Long press files to select") return end
    confirmDialog("Delete " .. #s .. " file(s)?", function()
      local deleted = 0
      for _, it in ipairs(s) do
        if it.path then pcall(function() File(it.path).delete() end) end
        local rows = 0
        pcall(function()
          rows = service.getContentResolver().delete(Uri.parse(it.uri), nil, nil)
        end)
        local gone
        if it.path then gone = not File(it.path).exists() else gone = rows > 0 end
        if gone then
          deleted = deleted + 1
          for i = #all, 1, -1 do
            if all[i] == it then table.remove(all, i) end
          end
          sel[it] = nil
        end
      end
      cache[kind] = nil
      say(deleted .. " deleted")
      refresh()
    end)
  end)

  buttonLine(l, {
    filterBtn, sortBtn, shareBtn, renameBtn, deleteBtn,
    makeBtn("Back", function() showFolders(kind) end),
    makeBtn("Back to Menu", function() showMain() end),
  })
  setScreen(l, true)
  refresh()
end

showPlayer = function(list, idx, kind)
  stopAll()
  P.kind = kind
  P.list = list
  P.idx = idx
  P.history = {}
  P.speed = SPEEDS[getInt("speed2", 2)] or 1.0
  P.lastTime, P.lastPlay = nil, nil

  local sec = getInt("seek", 10)
  local l = vbox()
  local top = LinearLayout(service)
  top.setOrientation(1)
  local title = label("", 18)
  addTo(top, title)
  local timeTv = label("00:00 / 00:00", 16)
  addTo(top, timeTv)
  if kind == "video" then
    local vv = VideoView(service)
    P.vv = vv
    addTo(top, vv, -1, dp(220))
  end
  addTo(l, top, -1, 0, 1.0)

  local prevBtn = makeBtn("Previous", function() go(-1, false) end)
  local rewBtn = makeBtn("Rewind " .. sec, function() seekBy(-sec) end)
  local playBtn = makeBtn("Play", togglePlay)
  local fwdBtn = makeBtn("Forward " .. sec, function() seekBy(sec) end)
  local nextBtn = makeBtn("Next", function() go(1, false) end)

  local speedBtn = makeBtn("Speed " .. P.speed .. "x", function(b)
    local n = getInt("speed2", 2) % #SPEEDS + 1
    putInt("speed2", n)
    P.speed = SPEEDS[n]
    b.setText("Speed " .. P.speed .. "x")
    if isPlaying() then
      local m = (P.kind == "video") and P.vmp or P.mp
      if m then applySpeed(m) end
    end
  end)
  local repeatBtn = makeBtn("Repeat: " .. REPEATS[getInt("repeat", 1)], function(b)
    local n = getInt("repeat", 1) % #REPEATS + 1
    putInt("repeat", n)
    b.setText("Repeat: " .. REPEATS[n])
  end)
  local function shuffleText()
    return "Shuffle: " .. (getBool("shuffle", false) and "On" or "Off")
  end
  local shuffleBtn = makeBtn(shuffleText(), function(b)
    putBool("shuffle", not getBool("shuffle", false))
    b.setText(shuffleText())
  end)
  local abBtn = makeBtn("A-B repeat: Off", function(b)
    if not P.ready then return end
    if not P.a then
      P.a = math.floor(getPos())
      b.setText("A-B repeat: set B")
      say("Point A " .. fmt(P.a))
    elseif not P.b then
      local pos = math.floor(getPos())
      if pos <= P.a + 1000 then say("Point B must be after A") return end
      P.b = pos
      b.setText("A-B repeat: On")
      say("Point B " .. fmt(P.b))
    else
      P.a, P.b = nil, nil
      b.setText("A-B repeat: Off")
    end
  end)
  local sleepBtn = makeBtn("Sleep: Off", function(b)
    sleepIdx = sleepIdx % #SLEEPS + 1
    local m = SLEEPS[sleepIdx]
    P.handler.removeCallbacks(sleepRun)
    if m > 0 then P.handler.postDelayed(sleepRun, m * 60000) end
    b.setText(m > 0 and ("Sleep: " .. m .. " min") or "Sleep: Off")
  end)
  -- a new player screen starts with the sleep timer off
  P.handler.removeCallbacks(sleepRun)
  sleepIdx = 1

  local favBtn = makeBtn("Add favorite", function(b)
    local item = curItem()
    if not item then return end
    local v = not isFav(item)
    putBool("fav_" .. item.uri, v)
    b.setText(v and "Remove favorite" or "Add favorite")
    say(v and "Added to favorites" or "Removed from favorites")
  end)
  local markBtn = makeBtn("Save bookmark", function()
    local item = curItem()
    if not item or not P.ready then return end
    putInt("mark_" .. item.uri, math.floor(getPos()))
    say("Bookmark saved at " .. fmt(getPos()))
  end)
  local jumpBtn = makeBtn("Go to bookmark", function()
    local item = curItem()
    if not item or not P.ready then return end
    local m = getInt("mark_" .. item.uri, -1)
    if m < 0 then say("No bookmark") return end
    curPlayer().seekTo(m)
    updateUI()
  end)
  local infoBtn = makeBtn("Time left", function()
    say(fmt(getPos()) .. " played, " .. fmt(math.max(0, getDur() - getPos())) .. " left")
  end)

  buttonLine(l, {
    prevBtn, rewBtn, playBtn, fwdBtn, nextBtn,
    speedBtn, repeatBtn, shuffleBtn, abBtn, sleepBtn,
    favBtn, markBtn, jumpBtn, infoBtn,
    makeBtn("Back", function() leavePlayer() showFolders(kind) end),
    makeBtn("Back to Menu", function() leavePlayer() showMain() end),
  })

  P.ui = {title = title, time = timeTv, play = playBtn, fav = favBtn, ab = abBtn, sleep = sleepBtn}
  setScreen(l, true)
  P.active = true
  playItem(idx)
  startTick()
end

showMain()
dlg.setView(root)
dlg.show()

-- pin the dialog to the bottom of the screen, full width
pcall(function() dlg.getWindow().setLayout(-1, -2) end)
pcall(function() dlg.getWindow().setGravity(80) end)
