require "import"
import "android.widget.*"
import "android.view.*"
import "android.content.*"
import "android.net.Uri"
import "android.os.*"
import "android.provider.MediaStore"
import "android.media.MediaPlayer"
import "android.media.PlaybackParams"
import "android.media.AudioManager"
import "android.text.TextWatcher"
import "java.io.File"
import "java.util.ArrayList"
import "java.net.URL"
import "java.io.BufferedReader"
import "java.io.InputStreamReader"
import "java.lang.Thread"

-- ===================== Smart Media Pro by Tech Smart VI =====================
-- Developer: Salman Khan
-- Compatible: Android 10 to Android 17+
-- ============================================================================

local APP_TITLE = "Smart Media Pro by Tech Smart VI"
local DEV_TEXT = "Developer: Salman Khan"
local APP_VER = "1.2 (Test)"
local REMOTE_RAW_URL = "https://raw.githubusercontent.com/sk231983410-beep/swat/main/salman%20main.lua"

local prefs = service.getSharedPreferences("smart_media_pro_vi", 0)
local posPrefs = service.getSharedPreferences("smart_media_pro_pos", 0)

local SPEEDS = {0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0}
local SEEKS = {5, 10, 15, 20, 30, 60}
local SORTS = {"Name", "Date", "Size"}
local REPEATS = {"Off", "One", "All", "Shuffle"}

local mainHandler = Handler(Looper.getMainLooper())

local function toast(msg)
  mainHandler.post(Runnable{
    run = function()
      pcall(function() Toast.makeText(service, tostring(msg), 0).show() end)
    end
  })
end

local function announce(view, text)
  pcall(function()
    if view then view.announceForAccessibility(tostring(text)) end
  end)
  toast(text)
end

local function dp(n)
  local ok, res = pcall(function()
    return math.floor(n * service.getResources().getDisplayMetrics().density + 0.5)
  end)
  return ok and res or n
end

local SCREEN_H = 1600
pcall(function()
  SCREEN_H = service.getResources().getDisplayMetrics().heightPixels
end)
local FULL_H = math.floor(SCREEN_H * 0.88)

local function getBg() return prefs.getBoolean("bg", false) end
local function getResume() return prefs.getBoolean("resume", true) end
local function getHeadsetPause() return prefs.getBoolean("headset_pause", true) end
local function getSeek() return prefs.getInt("seek", 10) end
local function getSort() return prefs.getInt("sort", 1) end
local function getSpeedIdx() return prefs.getInt("speedidx", 3) end
local function getRepeatIdx() return prefs.getInt("repeatidx", 1) end

local function fmt(ms)
  local s = math.floor((ms or 0) / 1000)
  if s < 0 then s = 0 end
  local h = math.floor(s / 3600)
  local m = math.floor((s % 3600) / 60)
  local sec = s % 60
  if h > 0 then
    return string.format("%02d:%02d:%02d", h, m, sec)
  end
  return string.format("%02d:%02d", m, sec)
end

local function fmtSize(bytes)
  local b = tonumber(bytes) or 0
  if b >= 1048576 then
    return string.format("%.1f MB", b / 1048576)
  elseif b >= 1024 then
    return string.format("%.0f KB", b / 1024)
  end
  return b .. " B"
end

local function vbox()
  local l = LinearLayout(service)
  l.setOrientation(1)
  l.setPadding(dp(12), dp(10), dp(12), dp(10))
  return l
end

local function hbox()
  local l = LinearLayout(service)
  l.setOrientation(0)
  return l
end

local function label(text, size)
  local t = TextView(service)
  t.setText(tostring(text))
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
  lp.setMargins(dp(1), dp(2), dp(1), dp(2))
  parent.addView(view, lp)
end

local function makeBtn(text, desc, fn)
  if type(desc) == "function" then
    fn = desc
    desc = text
  end
  local b = Button(service)
  b.setText(text)
  b.setAllCaps(false)
  pcall(function() b.setContentDescription(tostring(desc)) end)
  b.setOnClickListener(View.OnClickListener{
    onClick = function(v)
      local ok, err = pcall(fn)
      if not ok then toast("Error: " .. tostring(err)) end
    end
  })
  return b
end

local function rowCtrlBtn(text, desc, fn)
  local b = makeBtn(text, desc, fn)
  b.setMinHeight(dp(50))
  b.setMinimumWidth(0)
  b.setMinWidth(0)
  b.setPadding(dp(2), dp(2), dp(2), dp(2))
  b.setTextSize(11)
  b.setSingleLine(true)
  return b
end

local dlg = LuaDialog()
dlg.setTitle(APP_TITLE)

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

local P = {
  kind = nil, mp = nil, vv = nil, vmp = nil,
  ready = false, speed = 1.0,
  list = {}, idx = 1,
  ui = nil, active = false, ticking = false,
  lastTime = nil, lastPlay = nil,
  handler = Handler(),
  lastSavedPos = 0,
  focusListener = nil,
  headsetReceiver = nil,
  pausedByFocus = false,
}

local function curItem() return P.list[P.idx] end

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

local function savePosition()
  local it = curItem()
  if not it or not P.ready then return end
  local pos = getPos()
  local dur = getDur()
  if pos > 3000 and dur > 0 and pos < (dur - 4000) then
    pcall(function() posPrefs.edit().putInt(it.uri, math.floor(pos)).apply() end)
  elseif dur > 0 and pos >= (dur - 4000) then
    pcall(function() posPrefs.edit().remove(it.uri).apply() end)
  end
end

local function setVolume(vol)
  pcall(function()
    if P.mp then P.mp.setVolume(vol, vol) end
    if P.vmp then P.vmp.setVolume(vol, vol) end
  end)
end

local function requestAudioFocus()
  pcall(function()
    local am = service.getSystemService(Context.AUDIO_SERVICE)
    if not am then return end
    if not P.focusListener then
      P.focusListener = AudioManager.OnAudioFocusChangeListener{
        onAudioFocusChange = function(focusChange)
          if focusChange == AudioManager.AUDIOFOCUS_LOSS or focusChange == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT then
            if isPlaying() then
              P.pausedByFocus = true
              local c = curPlayer()
              if c then pcall(function() c.pause() end) end
              savePosition()
            end
          elseif focusChange == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK then
            setVolume(0.2)
          elseif focusChange == AudioManager.AUDIOFOCUS_GAIN then
            setVolume(1.0)
            if P.pausedByFocus and P.active and P.ready then
              P.pausedByFocus = false
              local c = curPlayer()
              if c then pcall(function() c.start() end) end
            end
          end
        end
      }
    end
    am.requestAudioFocus(P.focusListener, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN)
  end)
end

local function releaseAudioFocus()
  pcall(function()
    local am = service.getSystemService(Context.AUDIO_SERVICE)
    if am and P.focusListener then
      am.abandonAudioFocus(P.focusListener)
    end
  end)
end

local function registerHeadsetGuard()
  if P.headsetReceiver then return end
  pcall(function()
    P.headsetReceiver = luajava.createProxy("android.content.BroadcastReceiver", {
      onReceive = function(ctx, intent)
        if getHeadsetPause() and isPlaying() then
          local c = curPlayer()
          if c then pcall(function() c.pause() end) end
          savePosition()
          toast("Headset disconnected: paused")
        end
      end
    })
    local filter = IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY)
    service.registerReceiver(P.headsetReceiver, filter)
  end)
end

local function unregisterHeadsetGuard()
  if not P.headsetReceiver then return end
  pcall(function() service.unregisterReceiver(P.headsetReceiver) end)
  P.headsetReceiver = nil
end

local function stopAll()
  savePosition()
  P.active = false
  P.ready = false
  P.pausedByFocus = false
  pcall(function() if P.mp then P.mp.release() end end)
  P.mp = nil
  pcall(function() if P.vv then P.vv.stopPlayback() end end)
  P.vv = nil
  P.vmp = nil
  releaseAudioFocus()
end

local function applySpeed(m)
  pcall(function()
    if Build.VERSION.SDK_INT >= 23 then
      m.setPlaybackParams(PlaybackParams().setSpeed(P.speed))
    end
  end)
end

local function updateUI()
  if not P.ui then return end
  pcall(function()
    local pos = getPos()
    local dur = getDur()
    local t = fmt(pos) .. " / " .. fmt(dur)
    if t ~= P.lastTime then
      P.lastTime = t
      P.ui.time.setText(t)
    end
    local playing = isPlaying()
    local p = playing and "Pause" or "Play"
    if p ~= P.lastPlay then
      P.lastPlay = p
      P.ui.play.setText(p)
      P.ui.play.setContentDescription(p)
    end
  end)
end

local tick
tick = luajava.createProxy("java.lang.Runnable", {
  run = function()
    if not P.active then
      P.ticking = false
      return
    end
    if P.ready and isPlaying() then
      local pos = getPos()
      if math.abs(pos - P.lastSavedPos) > 10000 then
        P.lastSavedPos = pos
        savePosition()
      end
    end
    updateUI()
    P.handler.postDelayed(tick, 1000)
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
  savePosition()
  local n = #P.list
  if n == 0 then return end
  local rep = getRepeatIdx()
  if auto and rep == 2 then
    playItem(P.idx)
    return
  end
  local ni
  if rep == 4 and n > 1 then
    ni = math.random(1, n)
    if ni == P.idx then ni = (ni % n) + 1 end
  else
    ni = P.idx + d
    if ni > n then
      if auto and rep == 1 then
        updateUI()
        return
      end
      ni = 1
    end
    if ni < 1 then ni = n end
  end
  playItem(ni)
end

playItem = function(i)
  local item = P.list[i]
  if not item then return end
  P.idx = i
  P.ready = false
  P.pausedByFocus = false
  P.lastSavedPos = 0
  requestAudioFocus()
  registerHeadsetGuard()

  if P.ui then
    pcall(function()
      P.ui.title.setText(item.name)
      P.ui.title.setContentDescription("Playing " .. item.name)
      local folderShort = item.folder:match("([^/]+)$") or item.folder
      P.ui.meta.setText(folderShort .. "  |  " .. fmtSize(item.size))
    end)
  end

  local function onReady(m)
    P.ready = true
    if getResume() then
      local saved = 0
      pcall(function() saved = posPrefs.getInt(item.uri, 0) end)
      local dur = getDur()
      if saved > 3000 and dur > 0 and saved < (dur - 4000) then
        pcall(function() m.seekTo(saved) end)
        toast("Resumed at " .. fmt(saved))
      end
    end
    pcall(function() m.start() end)
    applySpeed(m)
    updateUI()
  end

  if P.kind == "video" then
    local vv = P.vv
    if not vv then return end
    pcall(function() vv.stopPlayback() end)
    vv.setOnPreparedListener(MediaPlayer.OnPreparedListener{
      onPrepared = function(mm)
        P.vmp = mm
        onReady(mm)
      end
    })
    vv.setOnCompletionListener(MediaPlayer.OnCompletionListener{
      onCompletion = function(mm) go(1, true) end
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
      end
    })
    m.setOnCompletionListener(MediaPlayer.OnCompletionListener{
      onCompletion = function(mm)
        if P.mp ~= mm then return end
        go(1, true)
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
    P.pausedByFocus = false
    pcall(function() c.pause() end)
    savePosition()
  else
    requestAudioFocus()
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

local function leavePlayer()
  savePosition()
  P.ui = nil
  P.active = false
  unregisterHeadsetGuard()
  if P.kind == "video" or not getBg() then
    stopAll()
  end
end

pcall(function()
  dlg.setOnDismissListener(DialogInterface.OnDismissListener{
    onDismiss = function(d) leavePlayer() end
  })
end)

local function fetchRemoteCode(callback)
  Thread(Runnable{
    run = function()
      local ok, codeOrErr = pcall(function()
        local conn = URL(REMOTE_RAW_URL).openConnection()
        conn.setConnectTimeout(10000)
        conn.setReadTimeout(15000)
        conn.setRequestProperty("User-Agent", "TechSmartVI-Updater")
        local reader = BufferedReader(InputStreamReader(conn.getInputStream(), "UTF-8"))
        local lines = {}
        local line = reader.readLine()
        while line ~= nil do
          lines[#lines + 1] = line
          line = reader.readLine()
        end
        reader.close()
        return table.concat(lines, "\n")
      end)
      mainHandler.post(Runnable{
        run = function()
          if ok and codeOrErr and #codeOrErr > 0 then
            callback(true, codeOrErr)
          else
            callback(false, tostring(codeOrErr))
          end
        end
      })
    end
  }).start()
end

local function scan(kind)
  local base = (kind == "audio")
    and MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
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
      local path = (iData >= 0) and c.getString(iData) or nil
      local name = (iName >= 0) and c.getString(iName) or nil
      if (not name) and path then
        name = tostring(path):match("([^/]+)$")
      end
      if name and iId >= 0 then
        local id = c.getLong(iId)
        local folder = "Unknown"
        if path then
          folder = tostring(path):match("^(.*)/[^/]*$") or "Unknown"
        end
        out[#out + 1] = {
          id = id,
          path = path and tostring(path) or nil,
          name = tostring(name),
          size = (iSize >= 0) and c.getLong(iSize) or 0,
          date = (iDate >= 0) and c.getLong(iDate) or 0,
          folder = folder,
          uri = tostring(ContentUris.withAppendedId(base, id)),
        }
      end
    end
  end)
  if c then pcall(function() c.close() end) end
  if not ok then toast("Scan error: " .. tostring(err)) end
  return out
end

local function sortItems(list, mode)
  if mode == 2 then
    table.sort(list, function(a, b)
      if a.date == b.date then return a.name:lower() < b.name:lower() end
      return a.date > b.date
    end)
  elseif mode == 3 then
    table.sort(list, function(a, b)
      if a.size == b.size then return a.name:lower() < b.name:lower() end
      return a.size > b.size
    end)
  else
    table.sort(list, function(a, b) return a.name:lower() < b.name:lower() end)
  end
end

local function confirmDialog(msg, onYes)
  local d = LuaDialog()
  d.setTitle("Confirm")
  local l = vbox()
  addTo(l, label(msg, 16))
  addTo(l, makeBtn("Yes", function() d.dismiss(); onYes() end))
  addTo(l, makeBtn("No", function() d.dismiss() end))
  d.setView(l)
  d.show()
end

local function renameDialog(item, onDone)
  local d = LuaDialog()
  d.setTitle("Rename")
  local l = vbox()
  local ext = item.name:match("(%.[^%.]+)$") or ""
  local base = (ext ~= "") and item.name:sub(1, #item.name - #ext) or item.name
  local et = EditText(service)
  et.setText(base)
  et.setSingleLine(true)
  addTo(l, et)
  addTo(l, makeBtn("Save", function()
    local newBase = tostring(et.getText()):gsub("[/\\]", ""):gsub("^%s+", ""):gsub("%s+$", "")
    if newBase == "" then toast("Name cannot be empty"); return end
    local newName = newBase .. ext
    if not item.path then toast("Rename not possible for this file"); return end
    local oldF = File(item.path)
    local newF = File(oldF.getParent(), newName)
    if newF.exists() then toast("A file with this name already exists"); return end
    if oldF.renameTo(newF) then
      item.name = newName
      item.path = tostring(newF.getAbsolutePath())
      pcall(function()
        local cv = ContentValues()
        cv.put("_display_name", newName)
        service.getContentResolver().update(Uri.parse(item.uri), cv, nil, nil)
      end)
      d.dismiss()
      toast("Renamed")
      onDone()
    else
      toast("Rename failed")
    end
  end))
  addTo(l, makeBtn("Cancel", function() d.dismiss() end))
  d.setView(l)
  d.show()
end

local showMain, showFolders, showList, showPlayer, showSettings, showAbout

showMain = function()
  local l = vbox()
  local title = label(APP_TITLE, 22)
  title.setTypeface(nil, 1)
  addTo(l, title)
  addTo(l, label(DEV_TEXT, 15))
  addTo(l, makeBtn("Audio", "Open Audio folders", function() showFolders("audio") end))
  addTo(l, makeBtn("Video", "Open Video folders", function() showFolders("video") end))
  addTo(l, makeBtn("Settings", "Open Settings", function() showSettings() end))
  addTo(l, makeBtn("About", "Developer info and update test", function() showAbout() end))
  addTo(l, makeBtn("Exit", "Exit player", function()
    leavePlayer()
    stopAll()
    dlg.dismiss()
  end))
  local sv = ScrollView(service)
  sv.addView(l)
  setScreen(sv, false)
end

showAbout = function()
  local l = vbox()
  local title = label("About " .. APP_TITLE, 20)
  title.setTypeface(nil, 1)
  addTo(l, title)
  addTo(l, label("Developer: Salman Khan", 16))
  addTo(l, label("Brand: Tech Smart VI", 15))
  addTo(l, label("Location: Swat, Pakistan", 15))
  addTo(l, label("WhatsApp: 03494020995", 15))
  addTo(l, label("Version: " .. APP_VER, 14))

  local statusTv = label("Update status: Not tested yet", 14)
  addTo(l, statusTv)

  addTo(l, makeBtn("Check Update (Test)", "Check GitHub remote script status", function()
    statusTv.setText("Update status: Checking GitHub...")
    toast("Checking GitHub update...")
    fetchRemoteCode(function(ok, res)
      if ok then
        local bytes = #res
        statusTv.setText("Update status: Available / Reachable (" .. bytes .. " chars)")
        announce(statusTv, "GitHub update reachable, " .. bytes .. " characters")
      else
        statusTv.setText("Update status: Failed (" .. res .. ")")
        announce(statusTv, "Update check failed")
      end
    end)
  end))

  addTo(l, makeBtn("Reload Remote Now (Test)", "Fetch and run remote Lua script", function()
    statusTv.setText("Update status: Downloading and loading...")
    fetchRemoteCode(function(ok, res)
      if not ok then
        statusTv.setText("Update status: Load failed (" .. res .. ")")
        return
      end
      local chunk, loadErr = load(res, "@salman_main.lua")
      if not chunk then
        statusTv.setText("Update status: Syntax error (" .. tostring(loadErr) .. ")")
        return
      end
      leavePlayer()
      stopAll()
      dlg.dismiss()
      local okRun, runErr = pcall(chunk)
      if not okRun then toast("Runtime error: " .. tostring(runErr)) end
    end)
  end))

  addTo(l, makeBtn("Back to Menu", function() showMain() end))
  local sv = ScrollView(service)
  sv.addView(l)
  setScreen(sv, false)
end

showSettings = function()
  local l = vbox()
  addTo(l, label("Settings", 22))

  local bgCheck = CheckBox(service)
  bgCheck.setText("Background play")
  bgCheck.setChecked(getBg())
  addTo(l, bgCheck)

  local resumeCheck = CheckBox(service)
  resumeCheck.setText("Auto resume last position")
  resumeCheck.setChecked(getResume())
  addTo(l, resumeCheck)

  local headsetCheck = CheckBox(service)
  headsetCheck.setText("Pause when headset unplugged")
  headsetCheck.setChecked(getHeadsetPause())
  addTo(l, headsetCheck)

  local seekVal = getSeek()
  local seekBtn
  seekBtn = makeBtn("Forward / Rewind: " .. seekVal .. " sec", function()
    local nextVal = SEEKS[1]
    for i = 1, #SEEKS do
      if SEEKS[i] == seekVal then
        nextVal = SEEKS[(i % #SEEKS) + 1]
        break
      end
    end
    seekVal = nextVal
    seekBtn.setText("Forward / Rewind: " .. seekVal .. " sec")
  end)
  addTo(l, seekBtn)

  addTo(l, makeBtn("Save Settings", function()
    prefs.edit()
      .putBoolean("bg", bgCheck.isChecked())
      .putBoolean("resume", resumeCheck.isChecked())
      .putBoolean("headset_pause", headsetCheck.isChecked())
      .putInt("seek", seekVal)
      .apply()
    toast("Settings saved")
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
  if #items == 0 then addTo(l, label("No files found", 16)) end
  local arr = ArrayList()
  for _, e in ipairs(entries) do arr.add(e.text) end
  local lv = ListView(service)
  lv.setAdapter(ArrayAdapter(service, android.R.layout.simple_list_item_1, arr))
  lv.setOnItemClickListener(AdapterView.OnItemClickListener{
    onItemClick = function(parent, v, pos, id)
      local e = entries[pos + 1]
      if e then pcall(function() showList(kind, e.folder) end) end
    end
  })
  addTo(l, lv, -1, 0, 1.0)
  addTo(l, makeBtn("Back to Menu", function() showMain() end))
  setScreen(l, true)
end

showList = function(kind, folder)
  local all = {}
  for _, it in ipairs(scan(kind)) do
    if (not folder) or it.folder == folder then all[#all + 1] = it end
  end
  local sel, shown = {}, {}

  local l = vbox()
  addTo(l, label(kind == "audio" and "Audio" or "Video", 20))

  local search = EditText(service)
  search.setHint("Search")
  search.setSingleLine(true)
  addTo(l, search)

  local sortBtn
  local lv = ListView(service)

  local function refresh()
    local q = tostring(search.getText()):lower()
    shown = {}
    for _, it in ipairs(all) do
      if q == "" or it.name:lower():find(q, 1, true) then
        shown[#shown + 1] = it
      end
    end
    sortItems(shown, getSort())
    local arr = ArrayList()
    for _, it in ipairs(shown) do
      arr.add((sel[it] and "Selected: " or "") .. it.name)
    end
    lv.setAdapter(ArrayAdapter(service, android.R.layout.simple_list_item_1, arr))
  end

  sortBtn = makeBtn("Sort by: " .. SORTS[getSort()], function()
    local n = getSort() % #SORTS + 1
    prefs.edit().putInt("sort", n).apply()
    sortBtn.setText("Sort by: " .. SORTS[n])
    refresh()
  end)
  addTo(l, sortBtn)

  search.addTextChangedListener(TextWatcher{
    beforeTextChanged = function(s, a, b, c) end,
    onTextChanged = function(s, a, b, c) pcall(refresh) end,
    afterTextChanged = function(s) end,
  })

  local function hasSelection()
    for _, it in ipairs(all) do if sel[it] then return true end end
    return false
  end

  local function selectedItems()
    local r = {}
    for _, it in ipairs(all) do if sel[it] then r[#r + 1] = it end end
    return r
  end

  lv.setOnItemClickListener(AdapterView.OnItemClickListener{
    onItemClick = function(parent, v, pos, id)
      local it = shown[pos + 1]
      if not it then return end
      pcall(function()
        if hasSelection() then
          sel[it] = (not sel[it]) or nil
          refresh()
        else
          showPlayer(shown, pos + 1, kind)
        end
      end)
    end
  })
  lv.setOnItemLongClickListener(AdapterView.OnItemLongClickListener{
    onItemLongClick = function(parent, v, pos, id)
      local it = shown[pos + 1]
      if it then
        pcall(function()
          sel[it] = (not sel[it]) or nil
          refresh()
        end)
      end
      return true
    end
  })
  addTo(l, lv, -1, 0, 1.0)

  local row = hbox()
  addTo(row, makeBtn("Share", function()
    local s = selectedItems()
    if #s == 0 then toast("Long press files to select"); return end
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
  end), 0, -2, 1.0)

  addTo(row, makeBtn("Rename", function()
    local s = selectedItems()
    if #s ~= 1 then toast("Select exactly one file to rename"); return end
    renameDialog(s[1], function() sel = {}; refresh() end)
  end), 0, -2, 1.0)

  addTo(row, makeBtn("Delete", function()
    local s = selectedItems()
    if #s == 0 then toast("Long press files to select"); return end
    confirmDialog("Delete " .. #s .. " file(s)?", function()
      local deleted = 0
      for _, it in ipairs(s) do
        local gone = false
        if it.path then
          pcall(function() File(it.path).delete() end)
          gone = not File(it.path).exists()
        end
        if not gone then
          pcall(function() service.getContentResolver().delete(Uri.parse(it.uri), nil, nil) end)
          if it.path then gone = not File(it.path).exists() end
        end
        if gone then
          deleted = deleted + 1
          for i = #all, 1, -1 do
            if all[i] == it then table.remove(all, i) end
          end
          sel[it] = nil
        end
      end
      toast(deleted .. " deleted")
      refresh()
    end)
  end), 0, -2, 1.0)
  addTo(l, row)

  local navRow = hbox()
  addTo(navRow, makeBtn("Back", function() showFolders(kind) end), 0, -2, 1.0)
  addTo(navRow, makeBtn("Menu", function() showMain() end), 0, -2, 1.0)
  addTo(l, navRow)

  setScreen(l, true)
  refresh()
end

showPlayer = function(list, idx, kind)
  stopAll()
  P.kind = kind
  P.list = list
  P.idx = idx
  P.speed = SPEEDS[getSpeedIdx()] or 1.0
  P.lastTime = nil
  P.lastPlay = nil

  local sec = getSeek()

  local l = LinearLayout(service)
  l.setOrientation(1)
  l.setPadding(dp(6), dp(8), dp(6), dp(6))

  local top = LinearLayout(service)
  top.setOrientation(1)
  local title = label("", 18)
  title.setTypeface(nil, 1)
  addTo(top, title)

  local timeTv = label("00:00 / 00:00", 16)
  addTo(top, timeTv)

  local metaTv = label("", 13)
  addTo(top, metaTv)

  if kind == "video" then
    local vv = VideoView(service)
    P.vv = vv
    addTo(top, vv, -1, dp(240))
  end

  addTo(l, top, -1, 0, 1.0)

  local navRow = hbox()
  addTo(navRow, makeBtn("Back", "Back to folders", function()
    leavePlayer()
    showFolders(kind)
  end), 0, -2, 1.0)
  addTo(navRow, makeBtn("Menu", "Back to main menu", function()
    leavePlayer()
    showMain()
  end), 0, -2, 1.0)
  addTo(l, navRow)

  local playBtn = rowCtrlBtn("Play", "Play or Pause", function() togglePlay() end)

  local repBtn
  repBtn = rowCtrlBtn("Rep:" .. REPEATS[getRepeatIdx()], "Repeat mode: " .. REPEATS[getRepeatIdx()], function()
    local n = getRepeatIdx() % #REPEATS + 1
    prefs.edit().putInt("repeatidx", n).apply()
    local txt = REPEATS[n]
    repBtn.setText("Rep:" .. txt)
    repBtn.setContentDescription("Repeat mode: " .. txt)
    announce(repBtn, "Repeat " .. txt)
  end)

  local speedBtn
  speedBtn = rowCtrlBtn(P.speed .. "x", "Playback speed " .. P.speed .. "x", function()
    local n = getSpeedIdx() % #SPEEDS + 1
    prefs.edit().putInt("speedidx", n).apply()
    P.speed = SPEEDS[n]
    speedBtn.setText(P.speed .. "x")
    speedBtn.setContentDescription("Playback speed " .. P.speed .. "x")
    if isPlaying() then
      local m = (P.kind == "video") and P.vmp or P.mp
      if m then applySpeed(m) end
    end
    announce(speedBtn, "Speed " .. P.speed .. "x")
  end)

  local bottomRow = hbox()
  addTo(bottomRow, rowCtrlBtn("Prev", "Previous track", function() go(-1, false) end), 0, -2, 1.0)
  addTo(bottomRow, rowCtrlBtn("-" .. sec .. "s", "Rewind " .. sec .. " seconds", function() seekBy(-getSeek()) end), 0, -2, 1.0)
  addTo(bottomRow, playBtn, 0, -2, 1.2)
  addTo(bottomRow, rowCtrlBtn("+" .. sec .. "s", "Forward " .. sec .. " seconds", function() seekBy(getSeek()) end), 0, -2, 1.0)
  addTo(bottomRow, rowCtrlBtn("Next", "Next track", function() go(1, false) end), 0, -2, 1.0)
  addTo(bottomRow, repBtn, 0, -2, 1.1)
  addTo(bottomRow, speedBtn, 0, -2, 1.0)
  addTo(l, bottomRow)

  P.ui = {title = title, time = timeTv, meta = metaTv, play = playBtn}
  setScreen(l, true)

  P.active = true
  playItem(idx)
  startTick()
end

showMain()
dlg.setView(root)
dlg.show()

pcall(function() dlg.getWindow().setLayout(-1, -2) end)
pcall(function() dlg.getWindow().setGravity(80) end)
