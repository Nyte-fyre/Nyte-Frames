-- Settings.lua: standalone settings window (/nf). Milestone 2 covers the
-- player and target frames: enabled, size, power split, text and name color.
-- Widgets are built from plain frames (no option templates) so nothing here
-- depends on Blizzard template changes.
local _, NF = ...
local L = NF.L
local Settings = {}
NF.Settings = Settings

local window, current
local widgets = {}

Settings.PAGES = {
  { key = "player", label = L["Player"] },
  { key = "target", label = L["Target"] },
  { key = "targettarget", label = L["ToT"] },
  { key = "targettargettarget", label = L["ToToT"] },
  { key = "party", label = L["Party"] },
  { key = "raid", label = L["Raid"] },
  { key = "boss", label = L["Boss"] },
  { key = "focus", label = L["Focus"] },
  { key = "pet", label = L["Pet"] },
}

-- Text in the NyteCore font. size: "title" / "section" / "small" (or nil
-- for body); color: a style color name (default text).
local function label(parent, text, size, color)
  return NF.NC:CreateText(parent, text, size, color)
end

-- NyteCore backdrop: a style color fill (default "bg") with the 1 px border.
local function flatBG(f, color, alpha)
  NF.NC:StyleFrame(f, { bg = color or "bg", alpha = alpha })
  return f.nyteStyle and f.nyteStyle.bg
end

-- NyteCore button states (normal / hover / pressed / selected / disabled).
-- b.selected + b:Refresh() marks the active page tab.
local function button(parent, text, w, onClick)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(w, NF.Media.Style().buttonHeight)
  NF.NC:StyleFrame(b, { bg = "button" })
  b.text = label(b, text)
  b.text:SetPoint("CENTER")
  b.text:SetJustifyH("CENTER")
  b.nyteText = b.text
  NF.NC:ApplyButtonStates(b)
  b.Refresh = function(self)
    self.nyteSelected = self.selected and true or false
    self:NyteRefresh()
  end
  b:SetScript("OnClick", onClick)
  return b
end

local function checkbox(parent, text, get, set)
  local c = CreateFrame("Button", nil, parent)
  c:SetSize(220, NF.Media.Style().rowHeight)
  c.box = CreateFrame("Frame", nil, c)
  c.box:SetSize(16, 16)
  c.box:SetPoint("LEFT")
  flatBG(c.box, "bgAlt")
  c.mark = c.box:CreateTexture(nil, "ARTWORK")
  c.mark:SetTexture(NF.Media.Flat())
  c.mark:SetPoint("TOPLEFT", 3, -3)
  c.mark:SetPoint("BOTTOMRIGHT", -3, 3)
  c.mark:SetVertexColor(NF.Media.Color("accent"))
  c.text = label(c, text)
  c.text:SetPoint("LEFT", c.box, "RIGHT", NF.Media.Style().gap, 0)
  c:SetScript("OnEnter", function(self) NF.NC:SetBorderColor(self.box, "accent") end)
  c:SetScript("OnLeave", function(self) NF.NC:SetBorderColor(self.box, "border") end)
  c.Refresh = function(self) self.mark:SetShown(get() and true or false) end
  c:SetScript("OnClick", function(self) set(not get()) self:Refresh() end)
  return c
end

local function slider(parent, text, min, max, step, get, set)
  local s = CreateFrame("Slider", nil, parent)
  s:SetOrientation("HORIZONTAL")
  s:SetSize(220, 12)
  s:SetMinMaxValues(min, max)
  s:SetValueStep(step)
  s:SetObeyStepOnDrag(true)
  flatBG(s, "bgAlt")
  s:SetThumbTexture(NF.Media.Flat())
  local thumb = s:GetThumbTexture()
  thumb:SetSize(8, 16)
  thumb:SetVertexColor(NF.Media.Color("accent"))
  s.label = label(s, text)
  s.label:SetPoint("BOTTOMLEFT", s, "TOPLEFT", 0, 3)
  s.value = label(s, "")
  s.value:SetPoint("LEFT", s, "RIGHT", 8, 0)
  s.Refresh = function(self)
    self.updating = true
    self:SetValue(get())
    self.value:SetText(tostring(get()))
    self.updating = false
  end
  s:SetScript("OnValueChanged", function(self, v)
    if self.updating then return end
    v = math.floor(v / step + 0.5) * step
    self.value:SetText(tostring(v))
    set(v)
  end)
  s:EnableMouseWheel(true)
  s:SetScript("OnMouseWheel", function(self, delta)
    local v = math.max(min, math.min(max, get() + delta * step))
    set(v)
    self:Refresh()
  end)
  return s
end

-- A button that cycles through options and shows the current one.
local function cycle(parent, text, options, get, set)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(300, 22)
  f.label = label(f, text)
  f.label:SetPoint("LEFT")
  f.button = button(f, "", 110, function()
    local cur, idx = get(), 1
    for i, o in ipairs(options) do if o[1] == cur then idx = i end end
    set(options[idx % #options + 1][1])
    f:Refresh()
  end)
  f.button:SetPoint("LEFT", 120, 0)
  f.Refresh = function(self)
    local cur = get()
    for _, o in ipairs(options) do
      if o[1] == cur then self.button.text:SetText(o[2]) end
    end
  end
  return f
end

-- shared with EditMode.lua
Settings.Widgets = { label = label, flatBG = flatBG, button = button, checkbox = checkbox }

---------------------------------------------------------------------------
local function cfg() return NF.profile.frames[current] end

local function changed()
  NF.Frames.Refresh(current)
end

local function build()
  window = CreateFrame("Frame", "NyteFramesSettings", UIParent)
  window:SetSize(500, 545)
  -- pinned by its top edge: pages differ in height, and a center anchor
  -- would move the tab row every time the height changes
  window:SetPoint("TOP", UIParent, "TOP", 0, -120)
  window:SetFrameStrata("DIALOG")
  window:SetMovable(true)
  window:EnableMouse(true)
  window:RegisterForDrag("LeftButton")
  window:SetScript("OnDragStart", window.StartMoving)
  window:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    -- dragging re-anchors by whatever point WoW picks; pin the top-left again
    local l, t = self:GetLeft(), self:GetTop()
    if l and t then
      self:ClearAllPoints()
      self:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l, t)
    end
  end)
  window:SetClampedToScreen(true)
  flatBG(window, "bg")
  tinsert(UISpecialFrames, "NyteFramesSettings") -- Escape closes it

  local title = label(window, "Nyte Frames  " .. NF.Media.Wrap("textDim", "v" .. NF.VERSION), "title")
  title:SetPoint("TOPLEFT", 14, -12)
  local close = button(window, "X", 22, function() window:Hide() end)
  close:SetPoint("TOPRIGHT", -8, -8)
  local profiles = button(window, L["Profiles / Import"], 130, function()
    window:Hide()
    NF.Profiles.Show()
  end)
  profiles:SetPoint("RIGHT", close, "LEFT", -6, 0)

  -- general section
  local y = -44
  widgets.textMode = cycle(window, L["Text (non-player)"], { { "percent", L["Percent"] }, { "number", L["Number"] }, { "both", L["# and %"] } },
    function() return NF.profile.general.textMode end,
    function(v) NF.profile.general.textMode = v NF.Frames.Refresh() end)
  widgets.textMode:SetPoint("TOPLEFT", 14, y)
  widgets.border = cycle(window, L["Border"],
    { { 1, "1 px" }, { 2, "2 px" }, { 3, "3 px" }, { 4, "4 px" } },
    function() return NF.UnitButton.BorderSize() end,
    function(v)
      NF.profile.general.borderSize = v
      NF.Frames.Refresh()
      for _, m in ipairs({ NF.Party, NF.Raid, NF.Boss }) do if m and m.Apply then pcall(m.Apply) end end
    end)
  widgets.border:SetWidth(230)
  widgets.border.button:ClearAllPoints()
  widgets.border.button:SetPoint("LEFT", 60, 0)
  widgets.border:SetPoint("TOPLEFT", 270, y)
  widgets.abbrev = checkbox(window, L["Abbreviate numbers (12.3k)"],
    function() return NF.profile.general.abbreviate end,
    function(v) NF.profile.general.abbreviate = v NF.Frames.Refresh() end)
  widgets.abbrev:SetPoint("TOPLEFT", 14, y - 28)
  widgets.blizzAuras = checkbox(window, L["Blizzard aura icons (work in combat)"],
    function() return NF.profile.general.blizzardAuras end,
    function(v) NF.profile.general.blizzardAuras = v NF.Blizzard.PromptReload() end)
  widgets.blizzAuras:SetPoint("TOPLEFT", 260, y - 28)

  -- page tabs
  local tabs = {}
  for i, page in ipairs(Settings.PAGES) do
    local t = button(window, page.label, 48, function() Settings.Show(page.key) end)
    t:SetPoint("TOPLEFT", 14 + (i - 1) * 52, y - 66)
    t.key = page.key
    tabs[i] = t
  end
  widgets.tabs = tabs

  local py = y - 104
  widgets.enabled = checkbox(window, L["Enabled (replaces the Blizzard frame)"],
    function() return cfg().enabled end,
    function(v) cfg().enabled = v NF.Blizzard.PromptReload() end)
  widgets.enabled:SetPoint("TOPLEFT", 14, py)

  -- right column: extras for this frame
  local function extra(name, text, get, set, yOff)
    widgets[name] = checkbox(window, text, get, function(v) set(v) changed() end)
    widgets[name]:SetPoint("TOPLEFT", 270, py - yOff)
  end
  extra("castBar", L["Cast bar"], function() return cfg().castBar end,
    function(v) cfg().castBar = v NF.CastBar.Apply() end, 34)
  extra("buffs", L["Buffs"], function() return cfg().auras.buffs end,
    function(v) cfg().auras.buffs = v NF.AuraBridge.ScheduleGroup() pcall(NF.AuraBridge.LayoutTarget) end, 56)
  extra("debuffs", L["Debuffs"], function() return cfg().auras.debuffs end,
    function(v) cfg().auras.debuffs = v NF.AuraBridge.ScheduleGroup() pcall(NF.AuraBridge.LayoutTarget) end, 78)
  extra("healPred", L["Incoming heals"], function() return cfg().overlays.healPrediction end,
    function(v) cfg().overlays.healPrediction = v end, 100)
  extra("absorbs", L["Absorb shields"], function() return cfg().overlays.absorbs end,
    function(v) cfg().overlays.absorbs = v end, 122)
  extra("threat", L["Threat border"], function() return cfg().overlays.threat end,
    function(v) cfg().overlays.threat = v end, 144)
  extra("range", L["Fade when out of range"], function() return cfg().overlays.rangeFade end,
    function(v) cfg().overlays.rangeFade = v end, 166)
  extra("roleIcon", L["Role icon"], function() return cfg().icons.role end,
    function(v) cfg().icons.role = v end, 188)
  extra("statusIcon", L["Ready check / summon / res"], function() return cfg().icons.status end,
    function(v) cfg().icons.status = v end, 210)
  local function tickSet(field)
    return function(v) cfg().manaTicks[field] = v NF.ManaTicks.Refresh() end
  end
  extra("castLatency", L["Latency on cast bar"], function() return cfg().castLatency end,
    function(v) cfg().castLatency = v end, 0)
  extra("manaTick", L["Mana / energy tick spark"], function() return cfg().manaTicks.ticks end, tickSet("ticks"), 0)
  extra("fiveRule", L["5-second rule spark"], function() return cfg().manaTicks.fiveSecond end, tickSet("fiveSecond"), 0)
  extra("manaCost", L["Spell cost on mana bar"], function() return cfg().manaTicks.cost end, tickSet("cost"), 0)
  widgets.auraSize = slider(window, L["Aura icon size"], 8, 40, 1,
    function() return cfg().auras.size end,
    function(v) cfg().auras.size = v NF.AuraBridge.ScheduleGroup() pcall(NF.AuraBridge.LayoutTarget) end)
  widgets.auraSize:SetPoint("TOPLEFT", 270, py - 232)
  widgets.auraSize:SetWidth(170)
  widgets.auraMax = slider(window, L["Max auras"], 0, 20, 1,
    function() return cfg().auras.max end,
    function(v) cfg().auras.max = v NF.AuraBridge.ScheduleGroup() pcall(NF.AuraBridge.LayoutTarget) end)
  widgets.auraMax:SetPoint("TOPLEFT", 270, py - 274)
  widgets.auraMax:SetWidth(170)

  -- Debuff highlight: a side panel (Blizzard draws it, so it works in combat)
  local hl = CreateFrame("Frame", "NyteFramesHighlightPanel", window)
  hl:SetSize(310, 236)
  hl:SetPoint("TOPLEFT", window, "TOPRIGHT", 4, 0)
  hl:EnableMouse(true)
  flatBG(hl, "bg")
  hl:Hide()
  widgets.hlPanel = hl
  local function auraChanged()
    NF.AuraBridge.ScheduleGroup()
    pcall(NF.AuraBridge.LayoutTarget)
  end
  local hlTitle = label(hl, L["Debuff highlight"], "section")
  hlTitle:SetPoint("TOPLEFT", 12, -10)
  hl.title = hlTitle
  local hlClose = button(hl, "X", 22, function() hl:Hide() end)
  hlClose:SetPoint("TOPRIGHT", -6, -6)
  widgets.hlOn = checkbox(hl, L["Color frames with a dispellable debuff"],
    function() return cfg().overlays.dispelHighlight end,
    function(v) cfg().overlays.dispelHighlight = v auraChanged() end)
  widgets.hlOn:SetPoint("TOPLEFT", 12, -36)
  widgets.hlMode = cycle(hl, L["Which debuffs"],
    { { "mine", L["I can dispel"] }, { "all", L["Any type"] } },
    function() return cfg().overlays.dispelMode end,
    function(v) cfg().overlays.dispelMode = v auraChanged() end)
  widgets.hlMode:SetPoint("TOPLEFT", 12, -62)
  widgets.hlColor = cycle(hl, L["Color"],
    { { "debuff", L["Debuff type"] }, { "black", L["Dark"] } },
    function() return cfg().overlays.dispelColor end,
    function(v) cfg().overlays.dispelColor = v auraChanged() end)
  widgets.hlColor:SetPoint("TOPLEFT", 12, -88)
  widgets.hlPulse = checkbox(hl, L["Pulse"],
    function() return cfg().overlays.dispelPulse end,
    function(v) cfg().overlays.dispelPulse = v auraChanged() end)
  widgets.hlPulse:SetPoint("TOPLEFT", 12, -116)
  widgets.hlBorder = checkbox(hl, L["Moving border"],
    function() return cfg().overlays.dispelBorder end,
    function(v) cfg().overlays.dispelBorder = v auraChanged() end)
  widgets.hlBorder:SetPoint("TOPLEFT", 12, -138)
  widgets.hlBig = checkbox(hl, L["Bigger boss / role debuffs"],
    function() return cfg().auras.bigBossDebuffs end,
    function(v) cfg().auras.bigBossDebuffs = v auraChanged() end)
  widgets.hlBig:SetPoint("TOPLEFT", 12, -166)
  widgets.hlOnlyDispel = checkbox(hl, L["Only show debuffs I can dispel"],
    function() return cfg().auras.onlyDispellable end,
    function(v) cfg().auras.onlyDispellable = v auraChanged() end)
  widgets.hlOnlyDispel:SetPoint("TOPLEFT", 12, -188)
  local hlNote = label(hl, L["By debuff type, not spell name: the game hides which spell it is from addons in combat."], "small", "textDim")
  hlNote:SetWidth(286)
  hl.note = hlNote
  widgets.hlButton = button(window, L["Debuff highlight..."], 170, function()
    hl:SetShown(not hl:IsShown())
    Settings.Show(current)
  end)
  widgets.hlButton:SetPoint("TOPLEFT", 270, py - 306)
  widgets.width = slider(window, L["Width"], 40, 500, 1,
    function() return cfg().width end, function(v) cfg().width = v changed() end)
  widgets.width:SetPoint("TOPLEFT", 14, py - 46)
  widgets.height = slider(window, L["Height"], 12, 200, 1,
    function() return cfg().height end, function(v) cfg().height = v changed() end)
  widgets.height:SetPoint("TOPLEFT", 14, py - 88)
  widgets.power = slider(window, L["Power bar height % (0 hides it)"], 0, 50, 1,
    function() return cfg().powerHeightPct end, function(v) cfg().powerHeightPct = v changed() end)
  widgets.power:SetPoint("TOPLEFT", 14, py - 130)
  widgets.frameText = cycle(window, L["Text on this frame"],
    { { "global", L["Use global"] }, { "percent", L["Percent"] }, { "number", L["Number"] }, { "both", L["# and %"] } },
    function() return cfg().textMode or "global" end,
    function(v) cfg().textMode = (v ~= "global") and v or nil changed() end)
  widgets.frameText:SetPoint("TOPLEFT", 14, py - 160)
  widgets.nameColor = cycle(window, L["Name color"],
    { { "white", L["White"] }, { "black", L["Black"] }, { "gold", L["Gold"] }, { "gray", L["Gray"] },
      { "class", L["Class"] }, { "reaction", L["Reaction"] } },
    function() return cfg().nameColor end, function(v) cfg().nameColor = v changed() end)
  widgets.nameColor:SetPoint("TOPLEFT", 14, py - 188)
  widgets.powerText = checkbox(window, L["Show power text"],
    function() return cfg().showPowerText end, function(v) cfg().showPowerText = v changed() end)
  widgets.powerText:SetPoint("TOPLEFT", 14, py - 218)
  widgets.level = checkbox(window, L["Level and Elite / Rare tag"],
    function() return cfg().showLevel end, function(v) cfg().showLevel = v changed() end)
  widgets.level:SetPoint("TOPLEFT", 14, py - 240)
  widgets.partyPets = checkbox(window, L["Show pets (left of their owner)"],
    function() return cfg().showPets end, function(v) cfg().showPets = v changed() end)
  widgets.petWidth = slider(window, L["Pet frame width % of party frame"], 20, 100, 5,
    function() return cfg().petWidthPct end, function(v) cfg().petWidthPct = v changed() end)
  widgets.levelPlate = slider(window, L["Level background opacity %"], 0, 100, 5,
    function() return cfg().levelPlate end, function(v) cfg().levelPlate = v changed() end)
  widgets.reset = button(window, L["Reset this frame"], 140, function()
    NF.Frames.ResetFrame(current)
    Settings.Show(current)
  end)
  widgets.reset:SetPoint("TOPLEFT", 14, py - 254)
  widgets.unlock = button(window, L["Unlock frames"], 140, function()
    window:Hide()
    NF.EditMode.Toggle()
  end)
  widgets.unlock:SetPoint("LEFT", widgets.reset, "RIGHT", 10, 0)
  widgets.columns = slider(window, L["Raid columns per row (more wrap above)"], 1, 8, 1,
    function() return cfg().maxColumnsPerRow or 8 end,
    function(v) cfg().maxColumnsPerRow = v NF.Raid.Apply() end)
  widgets.columns:SetPoint("TOPLEFT", 14, py - 302)

  local note = label(window, L["Blizzard's target-of-target lives inside its target frame, so it stays hidden while Nyte Target is on. Unlock (/nf unlock) to drag, resize from the corner, nudge with arrow keys and use the grid."], "small", "textDim")
  note:SetWidth(470)
  window.note = note
  window.columnsTop = py - 32
  for _, n in ipairs({ "width", "height", "power", "columns", "levelPlate", "petWidth" }) do widgets[n]:SetWidth(200) end
  widgets.frameText:SetWidth(240)
  widgets.nameColor:SetWidth(240)
end

-- Two columns that stack only what's shown on this page (no gaps, no
-- overlap), then the buttons and the note under the taller one; the window
-- grows to fit. Step heights: checkbox 22, cycle 28, slider 44 (label above).
local LEFT_COL = { { "width", L["slider"] }, { "height", L["slider"] }, { "power", L["slider"] },
  { "frameText", "cycle" }, { "nameColor", "cycle" }, { "powerText", "check" }, { "level", "check" }, { "levelPlate", "slider" }, { "partyPets", "check" }, { "petWidth", "slider" }, { "columns", L["slider"] } }
local RIGHT_COL = { { "castBar", "check" }, { "buffs", L["check"] }, { "debuffs", L["check"] },
  { "healPred", "check" }, { "absorbs", L["check"] }, { "threat", L["check"] }, { "range", L["check"] },
  { "roleIcon", "check" }, { "statusIcon", "check" },
  { "castLatency", "check" }, { "manaTick", "check" }, { "fiveRule", "check" }, { "manaCost", "check" }, { "gap", 10 }, { "auraSize", "slider" },
  { "auraMax", "slider" }, { "hlButton", "button" } }
local STEP = { check = 22, cycle = 28, slider = 44, button = 30 }
-- drawn width of each kind (slider: bar + value text), for the overlap test
local WIDTH = { check = 230, cycle = 240, slider = 240, button = 170 }
-- drawn height, independent of STEP (slider: label 14 + gap + 12px bar)
local HEIGHT = { check = 20, cycle = 22, slider = 32, button = 22 }
Settings.placed = {}
Settings.LEFT_X, Settings.RIGHT_X = 14, 270

local function flow(x, y, items)
  local lastWasGap = true
  for _, it in ipairs(items) do
    if it[1] == "gap" then
      if not lastWasGap then y = y - it[2] lastWasGap = true end
    else
      local w = widgets[it[1]]
      if w and w:IsShown() then
        w:ClearAllPoints()
        w:SetPoint("TOPLEFT", window, "TOPLEFT", x, (it[2] == "slider") and (y - 18) or y)
        Settings.placed[#Settings.placed + 1] = { name = it[1], x = x, top = y,
          bottom = y - HEIGHT[it[2]], right = x + WIDTH[it[2]] }
        y = y - STEP[it[2]]
        lastWasGap = false
      end
    end
  end
  return y
end

function Settings.Layout()
  local top = window.columnsTop
  Settings.placed = {}
  local leftY = flow(Settings.LEFT_X, top, LEFT_COL)
  local rightY = flow(Settings.RIGHT_X, top, RIGHT_COL)
  local y = math.min(leftY, rightY) - 8
  widgets.reset:ClearAllPoints()
  widgets.reset:SetPoint("TOPLEFT", window, "TOPLEFT", Settings.LEFT_X, y)
  y = y - 34
  Settings.placed[#Settings.placed + 1] = { name = "reset+unlock", x = Settings.LEFT_X, top = y,
    bottom = y - 26, right = Settings.LEFT_X + 290 }
  window.note:ClearAllPoints()
  window.note:SetPoint("TOPLEFT", window, "TOPLEFT", Settings.LEFT_X, y)
  local noteH = window.note:GetStringHeight() or 26
  if type(noteH) ~= "number" or noteH < 10 then noteH = 26 end
  window:SetHeight(math.floor(-y + noteH + 14))
  Settings.leftBottom, Settings.rightBottom = leftY, rightY
end

function Settings.Show(key)
  if InCombatLockdown() then
    NF.Print("settings open after combat.")
    return
  end
  if not window then build() end
  current = key or current or "player"
  for _, t in ipairs(widgets.tabs) do
    t.selected = (t.key == current)
    t:Refresh()
  end
  for name, w in pairs(widgets) do
    if name ~= "tabs" and w.Refresh then w:Refresh() end
  end
  -- the player frame always shows "# | %"
  widgets.frameText:SetShown(current ~= "player")
  widgets.columns:SetShown(current == "raid")
  widgets.level:SetShown(current == "player" or current == "target" or current == "focus" or current == "boss")
  widgets.levelPlate:SetShown(widgets.level:IsShown())
  widgets.partyPets:SetShown(current == "party")
  widgets.petWidth:SetShown(current == "party")
  local group = (current == "party" or current == "raid")
  widgets.castBar:SetShown(current == "player" or current == "target" or current == "boss")
  widgets.range:SetShown(group)
  widgets.roleIcon:SetShown(group)
  local auras = group or current == "target" or current == "player"
  widgets.buffs:SetShown(auras)
  widgets.debuffs:SetShown(auras)
  widgets.auraSize:SetShown(auras)
  widgets.auraMax:SetShown(auras)
  widgets.hlButton:SetShown(auras)
  widgets.statusIcon:SetShown(current ~= "boss")
  for _, n in ipairs({ "castLatency", "manaTick", "fiveRule", "manaCost" }) do widgets[n]:SetShown(current == "player") end
  if not auras then widgets.hlPanel:Hide() end
  -- frame coloring only on group frames; bigger / only-dispellable apply to all icons
  local pageLabel = current
  for _, pg in ipairs(Settings.PAGES) do if pg.key == current then pageLabel = pg.label end end
  widgets.hlPanel.title:SetText(L["Debuff highlight: %s"]:format(pageLabel))
  for _, n in ipairs({ "hlOn", "hlMode", "hlColor", "hlPulse", "hlBorder" }) do widgets[n]:SetShown(group) end
  local hy = -36
  for _, it in ipairs({ { "hlOn", 26 }, { "hlMode", 26 }, { "hlColor", 28 }, { "hlPulse", 22 },
      { "hlBorder", 28 }, { "hlBig", 22 }, { "hlOnlyDispel", 26 } }) do
    local w = widgets[it[1]]
    if w:IsShown() then
      w:ClearAllPoints()
      w:SetPoint("TOPLEFT", widgets.hlPanel, "TOPLEFT", 12, hy)
      hy = hy - it[2]
    end
  end
  widgets.hlPanel.note:ClearAllPoints()
  widgets.hlPanel.note:SetPoint("TOPLEFT", widgets.hlPanel, "TOPLEFT", 12, hy - 2)
  widgets.hlPanel:SetHeight(-hy + 40)
  Settings.Layout()
  window:Show()
end

-- after a profile switch/import, show the new values
function Settings.RefreshIfShown()
  if window and window:IsShown() then Settings.Show(current) end
end

function Settings.Toggle()
  if window and window:IsShown() then window:Hide() else Settings.Show() end
end

NF.On("PLAYER_REGEN_DISABLED", function()
  if window and window:IsShown() then window:Hide() end
end)
