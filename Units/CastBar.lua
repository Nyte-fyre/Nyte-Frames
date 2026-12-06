-- CastBar.lua: cast bars under the player and target frames (boss later).
-- Cast info is secret for other units (party probe), so the bar runs off the
-- duration object (UnitCastingDuration / UnitChannelDuration ->
-- StatusBar:SetTimerDuration), the spell name goes straight to SetText, and
-- "not interruptible" colors the bar via SetVertexColorFromBoolean.
local _, NF = ...
local CB = {}
NF.CastBar = CB

local Plain, Try, IsSecret = NF.Compat.Plain, NF.Compat.Try, NF.Compat.IsSecret
local HEIGHT = 14

CB.COLOR_CAST = { 1.0, 0.78, 0.25 }
CB.COLOR_CHANNEL = { 0.45, 0.75, 1.0 }
CB.COLOR_LOCKED = { 0.6, 0.6, 0.6 } -- not interruptible

local EVENTS = {
  "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_FAILED",
  "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_DELAYED", "UNIT_SPELLCAST_CHANNEL_START",
  "UNIT_SPELLCAST_CHANNEL_UPDATE", "UNIT_SPELLCAST_CHANNEL_STOP",
  "UNIT_SPELLCAST_INTERRUPTIBLE", "UNIT_SPELLCAST_NOT_INTERRUPTIBLE",
}

local function present(v) return IsSecret(v) or v ~= nil end

local function color(bar, notInt, base)
  local tex = bar:GetStatusBarTexture()
  if type(Plain(notInt)) == "boolean" then
    local c = Plain(notInt) and CB.COLOR_LOCKED or base
    tex:SetVertexColor(c[1], c[2], c[3], 1)
  elseif IsSecret(notInt) and tex.SetVertexColorFromBoolean and CreateColor then
    local ok = pcall(tex.SetVertexColorFromBoolean, tex, notInt,
      CreateColor(CB.COLOR_LOCKED[1], CB.COLOR_LOCKED[2], CB.COLOR_LOCKED[3], 1),
      CreateColor(base[1], base[2], base[3], 1))
    if not ok then tex:SetVertexColor(base[1], base[2], base[3], 1) end
  else
    tex:SetVertexColor(base[1], base[2], base[3], 1)
  end
end

local function runTimer(bar, duration, channel)
  if not duration then return false end
  local dir = Enum and Enum.StatusBarTimerDirection
  local interp = Enum and Enum.StatusBarInterpolation
  if channel and dir and interp then
    if pcall(bar.SetTimerDuration, bar, duration, interp.Immediate, dir.RemainingTime) then return true end
  end
  return pcall(bar.SetTimerDuration, bar, duration)
end

-- Player cast bar: a red zone as long as your latency at the end the cast
-- finishes (right for casts, left for channels, which drain). Once the cast
-- is inside it you can queue the next one. Player cast times are plain
-- numbers (probe); for anyone else this stays hidden.
function CB.LatencyMS()
  if not GetNetStats then return nil end
  local ok, _, _, home, world = pcall(GetNetStats)
  if not ok then return nil end
  home, world = Plain(home), Plain(world)
  local ms = type(world) == "number" and world or home
  if type(ms) ~= "number" or ms <= 0 then return nil end
  return ms
end

function CB.UpdateLatency(bar, startMS, endMS, channel)
  local z = bar.latency
  if not z then return end
  z:Hide()
  if bar.unit ~= "player" or not NF.profile.frames.player.castLatency then return end
  startMS, endMS = Plain(startMS), Plain(endMS)
  local lag = CB.LatencyMS()
  if type(startMS) ~= "number" or type(endMS) ~= "number" or not lag then return end
  local dur = endMS - startMS
  if dur <= 0 then return end
  local w = bar.barWidth or 0
  local zw = math.max(1, math.min(w, w * lag / dur))
  z:ClearAllPoints()
  local side = channel and "LEFT" or "RIGHT"
  z:SetPoint("TOP" .. side, bar.latencyLayer, "TOP" .. side)
  z:SetPoint("BOTTOM" .. side, bar.latencyLayer, "BOTTOM" .. side)
  z:SetWidth(zw)
  z:Show()
  bar.latencyWidth = zw
end

-- Channel ticks (player only): a mark on the bar wherever a tick of your
-- channel lands. Ticks keep their schedule from the start of the channel,
-- so when damage pushes the channel back (its end moves closer) the bar
-- covers less time: the marks spread out and the ticks you lost drop off.
-- One rank-1 spell ID per spell, for its name in the client's language;
-- the interval in seconds works for every rank (ranks change the length).
CB.CHANNEL_TICKS = {
  [5143] = 1,   -- Arcane Missiles
  [10] = 1,     -- Blizzard
  [12051] = 2,  -- Evocation
  [689] = 1,    -- Drain Life
  [5138] = 1,   -- Drain Mana
  [1120] = 3,   -- Drain Soul
  [755] = 1,    -- Health Funnel
  [1949] = 1,   -- Hellfire
  [5740] = 2,   -- Rain of Fire
  [15407] = 1,  -- Mind Flay
  [740] = 2,    -- Tranquility
  [16914] = 1,  -- Hurricane
  [1510] = 1,   -- Volley
}
CB.CHANNEL_TICKS_EN = { -- if the client can't name a spell from its ID
  ["Arcane Missiles"] = 1, ["Blizzard"] = 1, ["Evocation"] = 2, ["Drain Life"] = 1,
  ["Drain Mana"] = 1, ["Drain Soul"] = 3, ["Health Funnel"] = 1, ["Hellfire"] = 1,
  ["Rain of Fire"] = 2, ["Mind Flay"] = 1, ["Tranquility"] = 2, ["Hurricane"] = 1, ["Volley"] = 1,
}

local function spellName(id)
  if type(id) ~= "number" then return nil end
  if C_Spell and C_Spell.GetSpellName then
    local ok, n = pcall(C_Spell.GetSpellName, id)
    if ok and type(n) == "string" then return n end
  end
  if GetSpellInfo then
    local ok, n = pcall(GetSpellInfo, id)
    if ok and type(n) == "string" then return n end
  end
  return nil
end

-- Seconds between ticks of this channel, or nil.
function CB.TickInterval(name, spellID)
  if CB.CHANNEL_TICKS[spellID] then return CB.CHANNEL_TICKS[spellID] end
  if type(name) ~= "string" then return nil end
  if not CB.tickNames then
    CB.tickNames = {}
    for id, sec in pairs(CB.CHANNEL_TICKS) do
      local n = spellName(id)
      if n then CB.tickNames[n] = sec end
    end
    if next(CB.tickNames) == nil then CB.tickNames = nil end -- spell data not ready yet, try again later
  end
  return (CB.tickNames and CB.tickNames[name]) or CB.CHANNEL_TICKS_EN[name]
end

function CB.UpdateTicks(bar, name, spellID, startMS, endMS, channel)
  local marks = bar.ticks
  if not marks then return end
  bar.tickCount = 0
  local function done()
    for i = bar.tickCount + 1, #marks do marks[i]:Hide() end
  end
  if not channel or bar.unit ~= "player" or not NF.profile.frames.player.castTicks then return done() end
  name, spellID, startMS, endMS = Plain(name), Plain(spellID), Plain(startMS), Plain(endMS)
  if type(startMS) ~= "number" or type(endMS) ~= "number" or endMS <= startMS then return done() end
  local every = CB.TickInterval(name, spellID)
  if not every then return done() end
  local span, step, w = endMS - startMS, every * 1000, bar.barWidth or 0
  -- a channel drains right to left: its start is the right edge
  local t = step
  while t < span - 50 and bar.tickCount < 30 do -- the last tick is the bar's left edge
    local i = bar.tickCount + 1
    local m = marks[i]
    if not m then
      m = bar.tickLayer:CreateTexture(nil, "OVERLAY")
      m:SetTexture(NF.Media.Flat())
      m:SetVertexColor(1, 1, 1, 0.85)
      marks[i] = m
    end
    m:ClearAllPoints()
    m:SetPoint("TOP", bar.tickLayer, "TOPRIGHT", -w * t / span, 0)
    m:SetPoint("BOTTOM", bar.tickLayer, "BOTTOMRIGHT", -w * t / span, 0)
    m:SetWidth(1)
    m:Show()
    bar.tickCount = i
    t = t + step
  end
  done()
end

-- The backdrop is the bar's sibling, so it has to be hidden with it.
local function setShown(bar, on)
  bar:SetShown(on)
  bar.backdrop:SetShown(on)
end

function CB.Start(bar)
  local u = bar.unit
  local channel, spellID = false, nil
  local okC, name, _, texture, startMS, endMS, _, _, notInt = pcall(UnitCastingInfo, u)
  if not (okC and present(name)) then
    local okH, cname, _, ctex, cstart, cend, _, cnotInt, cid = pcall(UnitChannelInfo, u)
    if not (okH and present(cname)) then setShown(bar, false) return end
    name, texture, notInt, channel, spellID = cname, ctex, cnotInt, true, cid
    startMS, endMS = cstart, cend
  end
  local duration = channel and Try(UnitChannelDuration, u) or Try(UnitCastingDuration, u)
  if not runTimer(bar, duration, channel) then setShown(bar, false) return end
  bar.duration = duration
  if not pcall(bar.text.SetText, bar.text, name) then bar.text:SetText("") end
  if not pcall(bar.icon.SetTexture, bar.icon, texture) then bar.icon:SetTexture(nil) end
  color(bar, notInt, channel and CB.COLOR_CHANNEL or CB.COLOR_CAST)
  CB.UpdateLatency(bar, startMS, endMS, channel)
  CB.UpdateTicks(bar, name, spellID, startMS, endMS, channel)
  bar.elapsed = 1
  setShown(bar, true)
end

local function onUpdate(bar, e)
  bar.elapsed = (bar.elapsed or 0) + e
  if bar.elapsed < 0.1 then return end
  bar.elapsed = 0
  local d = bar.duration
  if d and d.GetRemainingDuration then
    local ok, rem = pcall(d.GetRemainingDuration, d)
    if not (ok and pcall(bar.time.SetFormattedText, bar.time, "%.1f", rem)) then bar.time:SetText("") end
  end
end

-- Every cast event just re-reads the unit's current cast: a STOP/FAILED can
-- arrive after the next cast already started, so "hide on stop" would be wrong.
local function onEvent(bar)
  CB.Start(bar)
end

function CB.Create(b)
  local bar = CreateFrame("StatusBar", nil, b)
  bar.unit = b.unit
  bar:SetStatusBarTexture(NF.Media.Flat())
  -- NyteCore backdrop one pixel outside the bar: a sibling under the bar
  -- (a child would draw over it)
  bar:SetFrameLevel(b:GetFrameLevel() + 2)
  bar.backdrop = CreateFrame("Frame", nil, b)
  bar.backdrop:SetFrameLevel(b:GetFrameLevel() + 1)
  bar.backdrop:SetPoint("TOPLEFT", bar, "TOPLEFT", -1, 1)
  bar.backdrop:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 1, -1)
  NF.NC:StyleFrame(bar.backdrop, { bg = "unitBg", border = "border" })
  -- the icon sits in its own small frame so Masque can skin it
  bar.iconFrame = CreateFrame("Frame", nil, bar)
  bar.iconFrame:SetPoint("RIGHT", bar, "LEFT", -2, 0)
  bar.icon = bar.iconFrame:CreateTexture(nil, "ARTWORK")
  bar.icon:SetAllPoints()
  NF.NC:StyleIcon(bar.icon, { noInset = true }) -- trim only; Masque re-skins it when loaded
  NF.Skin.Add("Cast Bars", bar.iconFrame, { Icon = bar.icon }, "Action")
  bar.text = bar:CreateFontString(nil, "OVERLAY")
  bar.text:SetPoint("LEFT", 3, 0)
  bar.text:SetJustifyH("LEFT")
  bar.text:SetWordWrap(false)
  -- latency zone: its own layer (a bar's own textures only show over the fill)
  if b.key == "player" then
    bar.latencyLayer = CreateFrame("Frame", nil, bar)
    bar.latencyLayer:SetAllPoints(bar)
    bar.latency = bar.latencyLayer:CreateTexture(nil, "OVERLAY")
    bar.latency:SetTexture(NF.Media.Flat())
    bar.latency:SetVertexColor(NF.Media.Color("danger", 0.55))
    bar.latency:Hide()
    -- channel tick marks, over the fill
    bar.tickLayer = CreateFrame("Frame", nil, bar)
    bar.tickLayer:SetAllPoints(bar)
    bar.ticks = {}
  end
  bar.time = bar:CreateFontString(nil, "OVERLAY")
  bar.time:SetPoint("RIGHT", -3, 0)
  for _, fs in ipairs({ bar.text, bar.time }) do NF.Media.Shadow(fs) end
  setShown(bar, false)
  bar:SetScript("OnUpdate", onUpdate) -- runs only while a cast is showing
  bar:SetScript("OnEvent", function(self, event)
    local perf = NF.Perf.on
    local t0 = perf and NF.Perf.Now()
    local ok, err = pcall(onEvent, self, event)
    if not ok then NF.Error("castbar " .. tostring(event), err) end
    if perf then NF.Perf.Add("cast bar (" .. b.key .. ")", NF.Perf.Now() - t0) end
  end)
  for _, e in ipairs(EVENTS) do pcall(bar.RegisterUnitEvent, bar, e, b.unit) end
  b.castBar = bar
  CB.Layout(b)
  return bar
end

function CB.Layout(b)
  local bar = b.castBar
  if not bar then return end
  local cfg = NF.profile.frames[b.key]
  local w = cfg.width
  local icon = HEIGHT
  bar:ClearAllPoints()
  bar:SetPoint("TOPLEFT", b, "BOTTOMLEFT", icon + 2, -3)
  bar:SetSize(math.max(20, w - icon - 2), HEIGHT)
  bar.barWidth = math.max(20, w - icon - 2)
  bar.iconFrame:SetSize(icon, icon)
  NF.Skin.Resize(bar.iconFrame)
  local font = NF.Media.Font(NF.profile.general.font)
  local small = NF.Media.Size("small")
  bar.text:SetFont(font, small, NF.Media.Style().fontOutline)
  bar.time:SetFont(font, small, NF.Media.Style().fontOutline)
  bar.text:SetWidth(math.max(10, w - icon - 40))
  bar:SetStatusBarTexture(NF.Media.Texture(NF.profile.general.texture))
  b.castBarSpace = cfg.castBar and (HEIGHT + 4) or 0
end

-- Create/refresh for the frames that want one.
function CB.Apply()
  local list = {}
  for _, key in ipairs({ "player", "target" }) do
    if NF.Frames.byKey[key] then list[#list + 1] = NF.Frames.byKey[key] end
  end
  for _, b in ipairs(NF.Boss and NF.Boss.buttons or {}) do list[#list + 1] = b end
  for _, b in ipairs(list) do
    local cfg = NF.profile.frames[b.key]
    if b and cfg.castBar then
      if not b.castBar then CB.Create(b) else CB.Layout(b) end
    elseif b and b.castBar then
      setShown(b.castBar, false)
      b.castBar:UnregisterAllEvents()
      b.castBar = nil
      b.castBarSpace = 0
    end
  end
end

NF.On("PLAYER_TARGET_CHANGED", function()
  local b = NF.Frames and NF.Frames.byKey.target
  if b and b.castBar then CB.Start(b.castBar) end
end)
