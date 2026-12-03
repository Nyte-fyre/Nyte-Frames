-- Movers.lua: every draggable Nyte Frames element is a NyteCore mover.
--
-- NyteCore owns unlock mode (/nyte unlock or /nf unlock), dragging, snapping,
-- arrow-key nudges, reset and the "Movers" tab. Positions are saved per
-- profile in this addon's db (profile.nyteMovers[id], CENTER offsets from
-- UIParent) and applied out of combat by NyteCore.
--
-- Registered here:
--   frames:<key>   each single-unit frame (player, target, ToT, ToToT, focus, pet)
--   frames:party   a plain anchor frame covering the party column
--   frames:raid    a plain anchor frame covering a 25-player raid block
--   frames:boss    a plain anchor frame covering the 5-slot boss stack
-- Group buttons hang off their anchor (SetPoint relative to it), so moving
-- the anchor moves the whole group. Until a group is dragged, its default
-- spot is the old one: party/raid sit on the player frame's top-right corner
-- (plus the saved offset) and follow it; the boss stack sits above the
-- target column.
--
-- With NyteCore build 8+ each mover also has a resize grip (it changes the
-- same width / height as the Frames tab; for a group, the cell size), groups
-- save their growth corner, and party / raid follow a dragged player frame
-- live. Older builds: sizes only on the Frames tab, keepCorner below.
-- This file also keeps the fake party / raid / boss preview shown while
-- unlocked out of a group.
local _, NF = ...
local L = NF.L
local Movers = {}
NF.Movers = Movers

Movers.PREFIX = "frames:"
Movers.SINGLE = { "player", "target", "targettarget", "targettargettarget", "focus", "pet" }
Movers.GROUPS = { "party", "raid", "boss" }
Movers.anchors = {}   -- [group key] = anchor frame
Movers.registered = {} -- [key] = frame registered with NyteCore

local LABELS = {
  player = L["Player"], target = L["Target"], targettarget = L["Target of Target"],
  targettargettarget = L["ToT's Target"], focus = L["Focus"], pet = L["Pet"], party = L["Party"],
  raid = L["Raid (25-player block)"], boss = L["Boss stack"],
}
Movers.LABELS = LABELS

local function round(v) return math.floor(v + 0.5) end
local function NC() return NF.NC end

function Movers.Id(key) return Movers.PREFIX .. key end

-- Saved mover positions of the active profile (read only; may be empty).
local function saved()
  local p = NF.profile
  return p and type(p.nyteMovers) == "table" and p.nyteMovers or {}
end

---------------------------------------------------------------------------
-- Defaults
---------------------------------------------------------------------------
local function uiScale()
  local h = UIParent:GetHeight()
  if type(h) ~= "number" or h <= 0 then return 1 end
  return h / NF.DB.REF_H
end

-- The reference layout scaled to this screen (what "Reset" goes back to).
function Movers.DefaultCenter(key)
  local cfg = NF.profile.frames[key]
  local r = cfg and cfg.refPos or { x = 0, y = 0 }
  local s = uiScale()
  return round((r.x or 0) * s), round((r.y or 0) * s)
end

-- Where a single frame's center is: its saved mover spot, else the default.
function Movers.Center(key)
  local pos = saved()[Movers.Id(key)]
  if type(pos) == "table" and type(pos.x) == "number" and type(pos.y) == "number" then
    return pos.x, pos.y
  end
  return Movers.DefaultCenter(key)
end

-- Size of a group's anchor (the block the mover covers).
function Movers.GroupSize(key)
  local c = NF.profile.frames[key]
  if key == "boss" then
    return c.width, NF.Boss.StackHeight()
  end
  local cols, rows = 1, NF.Party.SIZE
  if key == "raid" then cols, rows = NF.Raid.PREVIEW_COLS, NF.Raid.COLUMN end
  return NF.GroupLayout.BlockSize(c, cols, rows)
end

local function defaultPoint(key)
  if key == "party" or key == "raid" then return NF.GroupLayout.DefaultPoint(NF.profile.frames[key]) end
  if key == "boss" then return NF.Boss.DefaultPoint() end
  -- left of the player frame (its cast bar and buffs are underneath),
  -- following it until the pet frame is dragged
  if key == "pet" and NF.Frames.byKey.player then
    return { "BOTTOMRIGHT", NF.Frames.byKey.player, "BOTTOMLEFT", -4, 0 }
  end
  local x, y = Movers.DefaultCenter(key)
  return { "CENTER", UIParent, "CENTER", x, y }
end
Movers.DefaultPoint = defaultPoint

---------------------------------------------------------------------------
-- Group anchors
---------------------------------------------------------------------------
-- Plain frame the group's secure buttons are anchored to. NyteCore only
-- moves it out of combat; resizing happens out of combat too (Sync).
function Movers.Anchor(key)
  local a = Movers.anchors[key]
  if a then return a end
  local name = "NyteFrames" .. key:sub(1, 1):upper() .. key:sub(2) .. "Anchor"
  a = CreateFrame("Frame", name, UIParent)
  a:SetSize(Movers.GroupSize(key))
  local d = defaultPoint(key)
  a:SetPoint(d[1], d[2], d[3], d[4], d[5])
  Movers.anchors[key] = a
  return a
end

-- Group anchors keep their growth corner in place when their size changes:
-- party/raid grow up and left from the bottom-right, the boss stack up and
-- right from the bottom-left. NyteCore saves centers, so a dragged group's
-- saved center shifts by half the size change.
local CORNER_X = { party = 1, raid = 1, boss = -1 }
local function keepCorner(key, ow, oh, w, h)
  local p = NF.profile
  local pos = type(p.nyteMovers) == "table" and p.nyteMovers[Movers.Id(key)]
  if type(pos) ~= "table" or type(pos.x) ~= "number" or type(pos.y) ~= "number" then return end
  pos.x = round(pos.x + CORNER_X[key] * (ow - w) / 2)
  pos.y = round(pos.y + (h - oh) / 2)
end

---------------------------------------------------------------------------
-- NyteCore build 8+ mover options: the growth corner as the saved anchor,
-- a resize grip (sizes go into the same settings as the Frames tab), a
-- live size label, and dependent groups following the frame they hang off
-- while it's dragged. Older builds get plain movers (and keepCorner above).
---------------------------------------------------------------------------
function Movers.V8()
  local nc = NC()
  return nc ~= nil and (tonumber(nc.BUILD) or 0) >= 8
end

-- the same ranges as the Frames tab sliders
local MIN_W, MAX_W, MIN_H, MAX_H = 40, 500, 12, 200
local function clamp(v, lo, hi) return math.max(lo, math.min(hi, round(v))) end

local GROWTH_CORNER = { party = "BOTTOMRIGHT", raid = "BOTTOMRIGHT", boss = "BOTTOMLEFT" }

-- Block size (w, h) -> cell size for a group; frame size for a single.
local function cellSizeFor(key, w, h)
  local c = NF.profile.frames[key]
  local sp = c.spacing or 2
  if key == "party" or key == "raid" then
    local cols, rows = 1, NF.Party.SIZE
    if key == "raid" then cols, rows = NF.Raid.PREVIEW_COLS, NF.Raid.COLUMN end
    return (w - (cols - 1) * sp) / cols, (h - (rows - 1) * sp) / rows
  elseif key == "boss" then
    local castH = c.castBar and NF.Boss.CAST_SPACE or 0
    return w, (h + sp) / NF.Boss.SIZE - castH - sp
  end
  return w, h
end

local function resizeOpts(key)
  return {
    minW = 20, minH = 10, maxW = 2000, maxH = 2000,
    onResize = function(w, h)
      if InCombatLockdown() then return end
      local c = NF.profile.frames[key]
      local cw, ch = cellSizeFor(key, w, h)
      c.width, c.height = clamp(cw, MIN_W, MAX_W), clamp(ch, MIN_H, MAX_H)
      NF.Frames.Refresh(key)
      if NF.Settings and NF.Settings.RefreshIfShown then NF.Settings.RefreshIfShown() end
    end,
  }
end

local function labelFor(key)
  local c = NF.profile.frames[key]
  local base = LABELS[key] or key
  if not c then return base end
  return string.format("%s  %dx%d", base, c.width or 0, c.height or 0)
end

-- A group still on its default spot (never dragged) hangs off the player
-- frame (party / raid) or sits above the target column (boss).
local function onDefault(key)
  return Movers.registered[key] ~= nil and NC():GetMoverPosition(Movers.Id(key)) == nil
end

-- The player frame moved: party / raid on their default follow it, live
-- while dragging (their overlay follows the player overlay) and for real
-- once it's dropped. Target / ToT / ToToT moved: the boss stack's default
-- is measured again once dropped.
local function onSingleMoved(key, dragging)
  local nc = NC()
  if key == "player" then
    for _, g in ipairs({ "party", "raid" }) do
      if onDefault(g) then
        if dragging then
          local c = NF.profile.frames[g]
          local ox, oy = (c.offset and c.offset.x) or 0, (c.offset and c.offset.y) or 0
          if nc.SetMoverOverlayAnchor then
            nc:SetMoverOverlayAnchor(Movers.Id(g), "BOTTOMRIGHT", Movers.Id("player"), "TOPRIGHT", ox, (c.spacing or 2) + oy)
          else
            -- build 8 before SetMoverOverlayAnchor: place the overlay ourselves
            local m, pm = nc.movers[Movers.Id(g)], nc.movers[Movers.Id("player")]
            if m and m.overlay and pm and pm.overlay then
              m.overlay:ClearAllPoints()
              m.overlay:SetPoint("BOTTOMRIGHT", pm.overlay, "TOPRIGHT", ox, (c.spacing or 2) + oy)
            end
          end
        else
          if nc.SetMoverOverlayAnchor then nc:SetMoverOverlayAnchor(Movers.Id(g)) end
          nc:ApplyMover(Movers.Id(g))
        end
      end
    end
  elseif not dragging and (key == "target" or key == "targettarget" or key == "targettargettarget") then
    if onDefault("boss") then Movers.Sync("boss") end
  end
end

local function moverOpts(key)
  if not Movers.V8() then return nil end
  local opts = {
    resize = resizeOpts(key),
    labelFn = function() return labelFor(key) end,
  }
  if GROWTH_CORNER[key] then
    opts.anchor = GROWTH_CORNER[key]
  else
    opts.onMove = function(_, _, _, _, dragging) onSingleMoved(key, dragging) end
  end
  return opts
end

---------------------------------------------------------------------------
-- Registration
---------------------------------------------------------------------------
local function register(key, frame)
  local ok, err = NC():RegisterMover(frame, Movers.Id(key), defaultPoint(key), LABELS[key] or key, NF.DB.db, moverOpts(key))
  if not ok then NF.Error("mover " .. key, err) return end
  Movers.registered[key] = frame
end

-- Single frames: called once they're spawned.
function Movers.RegisterSingles()
  for _, key in ipairs(Movers.SINGLE) do
    local b = NF.Frames.byKey[key]
    if b and Movers.registered[key] ~= b then register(key, b) end
  end
end

-- A group's anchor: (re)size it and register it with its current default.
-- Out of combat only (the anchor holds secure buttons).
function Movers.Sync(key)
  local c = NF.profile.frames[key]
  if not (c and c.enabled) then return end
  NF.RunOOC("mover-sync-" .. key, function()
    local a = Movers.Anchor(key)
    local w, h = Movers.GroupSize(key)
    local ow, oh = a:GetWidth(), a:GetHeight()
    -- build 8+ saves the growth corner itself (opts.anchor), so it stays put
    if a.nfSized and not Movers.V8() and (round(ow) ~= round(w) or round(oh) ~= round(h)) then
      keepCorner(key, ow, oh, w, h)
    end
    a:SetSize(w, h)
    a.nfSized = true
    register(key, a)
    Movers.UpdateEnabled()
  end)
end

function Movers.SyncGroups()
  for _, key in ipairs(Movers.GROUPS) do Movers.Sync(key) end
end

-- A single frame that isn't registered yet goes where its mover will put it.
-- Registered frames belong to NyteCore and are left alone.
function Movers.PlaceSingle(b)
  if Movers.registered[b.key] == b then return end
  local x, y = Movers.Center(b.key)
  b:ClearAllPoints()
  b:SetPoint("CENTER", UIParent, "CENTER", x, y)
end

-- After a profile change: every frame goes where the active profile says.
function Movers.ApplyAll()
  for key in pairs(Movers.registered) do
    if Movers.anchors[key] then Movers.Sync(key) else NC():ApplyMover(Movers.Id(key)) end
  end
end

-- Back to the default spot (Reset on the Frames tab).
function Movers.Reset(key)
  if Movers.registered[key] then NC():ResetMover(Movers.Id(key)) end
end

---------------------------------------------------------------------------
-- Unlock mode (NyteCore's). Party and raid share a spot, so only one of
-- them has a mover at a time: raid while you're in a raid (or after
-- /nf unlock raid), party otherwise.
---------------------------------------------------------------------------
function Movers.DefaultPreviewMode()
  return IsInRaid() and "raid" or "party"
end

function Movers.UpdateEnabled()
  local nc = NC()
  if not nc then return end
  local mode = Movers.previewMode or Movers.DefaultPreviewMode()
  if Movers.registered.party then nc:SetMoverEnabled(Movers.Id("party"), mode ~= "raid") end
  if Movers.registered.raid then nc:SetMoverEnabled(Movers.Id("raid"), mode == "raid") end
end

-- mode: "party" / "raid" to pick which group block shows, or nil.
function Movers.Unlock(mode)
  if mode == "party" or mode == "raid" then Movers.previewMode = mode end
  Movers.UpdateEnabled()
  if NC().moversUnlocked then
    Movers.RefreshPreview()
    return true
  end
  return NC():SetMoversUnlocked(true)
end

function Movers.Lock() return NC():SetMoversUnlocked(false) end

function Movers.Toggle(mode)
  if NC().moversUnlocked then return Movers.Lock() end
  return Movers.Unlock(mode)
end

-- NyteCore calls this on every lock / unlock (from any Nyte addon).
local function onUnlock(unlocked)
  Movers.active = unlocked
  if unlocked then
    Movers.previewMode = Movers.previewMode or Movers.DefaultPreviewMode()
    Movers.UpdateEnabled()
  else
    Movers.previewMode = nil
    -- the boss stack's default follows the target column: re-measure it
    Movers.SyncGroups()
  end
  Movers.RefreshPreview()
end

function Movers.Init()
  NC():RegisterMoverCallback(onUnlock)
end

---------------------------------------------------------------------------
-- Fake party preview: shown while unlocked when you're not in a party, so the
-- sorting and sizes are visible. Plain frames (not secure, no real units),
-- anchored to the group anchor like the real buttons.
---------------------------------------------------------------------------
Movers.FAKE_PARTY = {   -- deliberately unsorted; the preview sorts it
  { key = "f1", name = "Ember", class = "MAGE", role = "DAMAGER" },
  { key = "f2", name = "Lumen", class = "PRIEST", role = "HEALER" },
  { key = "f3", name = "Vex", class = "ROGUE", role = "DAMAGER" },
  { key = "f4", name = "Brakka", class = "WARRIOR", role = "TANK" },
}
local fakes = {}
Movers.fakes = fakes

local function fakeFrame(i, pool)
  pool = pool or fakes
  local f = pool[i]
  if f then return f end
  f = CreateFrame("Frame", nil, UIParent)
  f:SetFrameStrata("MEDIUM")
  NF.NC:StyleFrame(f, { bg = "border", border = false })
  f.bar = f:CreateTexture(nil, "ARTWORK")
  f.bar:SetTexture(NF.Media.Flat())
  f.bar:SetPoint("TOPLEFT", 1, -1)
  f.power = f:CreateTexture(nil, "ARTWORK")
  f.power:SetTexture(NF.Media.Flat())
  f.power:SetPoint("BOTTOMLEFT", 1, 1)
  f.power:SetPoint("BOTTOMRIGHT", -1, 1)
  f.power:SetVertexColor(0, 0.45, 0.95, 1)
  f.name = NF.NC:CreateText(f, "", "small")
  f.name:SetPoint("TOPLEFT", 3, -3)
  f.name:SetJustifyH("LEFT")
  f.value = NF.NC:CreateText(f, "", "small")
  f.value:SetPoint("BOTTOMRIGHT", -3, 3)
  f.role = NF.NC:CreateText(f, "", "small")
  f.role:SetPoint("TOPRIGHT", -3, -3)
  pool[i] = f
  return f
end

local function paintFake(f, c, nameText, r, g, b, roleText)
  local pct = math.max(0, math.min(60, c.powerHeightPct or 0))
  local powerH = (pct > 0) and math.max(1, math.floor((c.height - 2) * pct / 100 + 0.5)) or 0
  f:SetSize(c.width, c.height)
  f.power:SetHeight(math.max(1, powerH))
  f.power:SetShown(powerH > 0)
  f.bar:SetPoint("BOTTOMRIGHT", -1, 1 + powerH + (powerH > 0 and 1 or 0))
  f.bar:SetVertexColor(r, g, b)
  f.name:SetText(nameText)
  f.role:SetText(roleText or "")
  f:Show()
end

-- A 25-player fake raid: the player's group (1) plus 20 others with a mix of
-- roles, deliberately unsorted. Built once.
local fakeRaid
local function FakeRaid()
  if fakeRaid then return fakeRaid end
  local classes = { "WARRIOR", "MAGE", "PRIEST", "ROGUE", "DRUID", "HUNTER", "WARLOCK", "SHAMAN", "PALADIN" }
  local roles = { "DAMAGER", "DAMAGER", "HEALER", "DAMAGER", "TANK" }
  fakeRaid = { { key = "me", name = "You", class = "PALADIN", subgroup = 1, isPlayer = true } }
  for i = 1, 24 do
    local cls = classes[(i * 7) % #classes + 1]
    local role = roles[(i * 3) % #roles + 1]
    if cls == "MAGE" or cls == "ROGUE" or cls == "HUNTER" or cls == "WARLOCK" then role = "DAMAGER" end
    if cls == "PRIEST" and role == "TANK" then role = "HEALER" end
    fakeRaid[#fakeRaid + 1] = { key = "r" .. i, name = "Raider" .. i, class = cls, role = role,
      subgroup = math.floor((i) / 5) + 1 }
  end
  return fakeRaid
end
Movers.FakeRaid = FakeRaid

function Movers.RefreshPreview()
  local mode = Movers.previewMode or "party"
  local frames = NF.profile.frames
  local c, placed, key
  if Movers.active and mode == "party" and frames.party.enabled and not NF.Party.Active() then
    c, key = frames.party, "party"
    placed = NF.Sorting.Place(NF.Sorting.PartyColumns(Movers.FAKE_PARTY), 1)
  elseif Movers.active and mode == "raid" and frames.raid.enabled and not NF.Raid.Active() then
    c, key = frames.raid, "raid"
    placed = NF.Sorting.Place(NF.Sorting.RaidColumns(FakeRaid(), 1, 5), c.maxColumnsPerRow or 8, 5)
  end
  placed = placed or {}
  for i = #placed + 1, #fakes do fakes[i]:Hide() end
  Movers.RefreshBossPreview()
  if not c then return end
  local anchor = Movers.Anchor(key)
  local textMode = c.textMode or NF.profile.general.textMode
  for i, e in ipairs(placed) do
    local f = fakeFrame(i)
    local dx, dy = NF.GroupLayout.CellOffset(c, e.colFromRight, e.rowFromBottom)
    f:ClearAllPoints()
    f:SetPoint("CENTER", anchor, "BOTTOMRIGHT", dx, dy)
    local r, g, b = NF.Compat.ClassColor(e.member.class)
    paintFake(f, c, e.member.name, r, g, b, NF.UnitButton.ROLE_LETTER[e.member.role])
    f.name:SetWidth(math.max(10, c.width - 20))
    f.value:SetText(textMode == "number" and "12.3k" or (textMode == "both" and "12.3k | 100%" or "100%"))
  end
end

-- Boss preview: the Illidari Council, with Gathios as your target (so he's
-- in the main slot = target frame) and the other three in the stack.
Movers.FAKE_BOSSES = { "High Nethermancer Zerevor", "Lady Malande", "Veras Darkshadow" }
local bossFakes = {}
Movers.bossFakes = bossFakes
function Movers.RefreshBossPreview()
  local c = NF.profile.frames.boss
  local real = NF.Compat.Plain(NF.Compat.Try(UnitExists, "boss1")) == true
  local show = Movers.active and c.enabled and not real
  for i, name in ipairs(Movers.FAKE_BOSSES) do
    local f = bossFakes[i]
    if show then
      f = fakeFrame(i, bossFakes)
      local dx, dy = NF.Boss.SlotOffset(i - 1)
      f:ClearAllPoints()
      f:SetPoint("CENTER", Movers.Anchor("boss"), "BOTTOMLEFT", dx, dy)
      paintFake(f, c, name, 0.85, 0.2, 0.2)
      f.name:SetWidth(math.max(10, c.width - 40))
      f.value:SetText("100%")
    elseif f then
      f:Hide()
    end
  end
end
