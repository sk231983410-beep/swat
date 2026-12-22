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
    playItem(P.idx
