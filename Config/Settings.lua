-- Settings.lua: the "Frames" tab of the shared Nyte UI window (/nyte, /nf).
-- Everything is built from NyteCore widgets (CreateCheck, CreateSlider,
-- CreateDropdown, CreateButton, CreateHeader, CreateText), so it looks and
-- behaves like every other Nyte addon's tab. NyteCore owns the window: it
-- won't open in combat, closes when combat starts and scrolls tall pages.
--
-- Layout inside the tab: the general options, a row of page buttons (one per
-- frame), the "replaces the Blizzard frame" toggle, then two columns that
-- stack only what applies to the page (no gaps, no overlap), the debuff
-- highlight section, the buttons and a note.
local _, NF = ...
local L = NF.L
local Settings = {}
NF.Settings = Settings

Settings.MODULE = "frames"
local content, current = nil, "player"
local widgets = {}
Settings.widgets = widgets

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

---------------------------------------------------------------------------
-- Small factories on NyteCore widgets (they keep the old call shapes).
---------------------------------------------------------------------------
local function NC() return NF.NC end

-- Text in the NyteCore font. size: "title" / "section" / "small" (or nil
-- for body); color: a style color name (default text).
local function label(parent, text, size, color)
  return NC():CreateText(parent, text, size, color)
end

-- NyteCore backdrop: a style color fill (default "bg") with the 1 px border.
local function flatBG(f, color, alpha)
  NC():StyleFrame(f, { bg = color or "bg", alpha = alpha })
  return f.nyteStyle and f.nyteStyle.bg
end

-- NyteCore button. b.selected + b:Refresh() marks an active page button.
local function button(parent, text, w, onClick)
  local b = NC():CreateButton(parent, text, onClick, w)
  b.text = b.nyteText
  b.Refresh = function(self)
    self.nyteSelected = self.selected and true or false
    self:NyteRefresh()
  end
  return b
end

local function checkbox(parent, text, get, set, width)
  return NC():CreateCheck(parent, text, get, set, width or 220)
end

Settings.Widgets = { label = label, flatBG = flatBG, button = button, checkbox = checkbox }

---------------------------------------------------------------------------
-- The page
---------------------------------------------------------------------------
local COL_W = 260            -- column width
Settings.LEFT_X, Settings.RIGHT_X = 0, 290
local GENERAL_Y, TABS_Y, ENABLED_Y, COLUMNS_Y = 0, -62, -96, -126

local function cfg() return NF.profile.frames[current] end
local function changed() NF.Frames.Refresh(current) end
local function auraChanged()
  NF.AuraBridge.ScheduleGroup()
  pcall(NF.AuraBridge.LayoutTarget)
end

local function check(name, text, get, set)
  widgets[name] = checkbox(content, text, get, set, COL_W)
  widgets[name].kind = "check"
  return widgets[name]
end

local function slider(name, text, min, max, step, get, set)
  widgets[name] = NC():CreateSlider(content, text, min, max, step, get, set, COL_W - 20)
  widgets[name].kind = "slider"
  return widgets[name]
end

-- options: { { value, text }, ... } or a function returning that list
local function dropdown(name, text, options, get, set)
  widgets[name] = NC():CreateDropdown(content, text, type(options) == "function" and options or function() return options end, get, set, COL_W)
  widgets[name].kind = "dropdown"
  return widgets[name]
end

local function build(parent)
  content = parent
  local C = NC()

  -- general (every frame)
  dropdown("textMode", L["Text (non-player)"], { { "percent", L["Percent"] }, { "number", L["Number"] }, { "both", L["# and %"] } },
    function() return NF.profile.general.textMode end,
    function(v) NF.profile.general.textMode = v NF.Frames.Refresh() end)
  dropdown("border", L["Border"], { { 1, "1 px" }, { 2, "2 px" }, { 3, "3 px" }, { 4, "4 px" } },
    function() return NF.UnitButton.BorderSize() end,
    function(v)
      NF.profile.general.borderSize = v
      NF.Frames.Refresh()
      for _, m in ipairs({ NF.Party, NF.Raid, NF.Boss }) do if m and m.Apply then pcall(m.Apply) end end
    end)
  check("abbrev", L["Abbreviate numbers (12.3k)"],
    function() return NF.profile.general.abbreviate end,
    function(v) NF.profile.general.abbreviate = v NF.Frames.Refresh() end)
  check("blizzAuras", L["Blizzard aura icons (work in combat)"],
    function() return NF.profile.general.blizzardAuras end,
    function(v) NF.profile.general.blizzardAuras = v NF.Blizzard.PromptReload() end)
  widgets.textMode:SetPoint("TOPLEFT", Settings.LEFT_X, GENERAL_Y)
  widgets.border:SetPoint("TOPLEFT", Settings.RIGHT_X, GENERAL_Y)
  widgets.abbrev:SetPoint("TOPLEFT", Settings.LEFT_X, GENERAL_Y - 30)
  widgets.blizzAuras:SetPoint("TOPLEFT", Settings.RIGHT_X, GENERAL_Y - 30)

  -- one button per frame page
  local tabs = {}
  for i, page in ipairs(Settings.PAGES) do
    local t = button(content, page.label, 58, function() Settings.Show(page.key) end)
    t:SetPoint("TOPLEFT", (i - 1) * 62, TABS_Y)
    t.key = page.key
    tabs[i] = t
  end
  widgets.tabs = tabs

  -- the per-frame switch back to Blizzard's frame
  widgets.enabled = checkbox(content, L["Enabled (replaces the Blizzard frame)"],
    function() return cfg().enabled end,
    function(v) cfg().enabled = v NF.Blizzard.PromptReload() end, 520)
  widgets.enabled:SetPoint("TOPLEFT", Settings.LEFT_X, ENABLED_Y)

  -- left column: size and text
  slider("width", L["Width"], 40, 500, 1, function() return cfg().width end, function(v) cfg().width = v changed() end)
  slider("height", L["Height"], 12, 200, 1, function() return cfg().height end, function(v) cfg().height = v changed() end)
  slider("power", L["Power bar height % (0 hides it)"], 0, 50, 1,
    function() return cfg().powerHeightPct end, function(v) cfg().powerHeightPct = v changed() end)
  dropdown("frameText", L["Text on this frame"],
    { { "global", L["Use global"] }, { "percent", L["Percent"] }, { "number", L["Number"] }, { "both", L["# and %"] } },
    function() return cfg().textMode or "global" end,
    function(v) cfg().textMode = (v ~= "global") and v or nil changed() end)
  dropdown("nameColor", L["Name color"],
    { { "white", L["White"] }, { "black", L["Black"] }, { "gold", L["Gold"] }, { "gray", L["Gray"] },
      { "class", L["Class"] }, { "reaction", L["Reaction"] } },
    function() return cfg().nameColor end, function(v) cfg().nameColor = v changed() end)
  check("powerText", L["Show power text"],
    function() return cfg().showPowerText end, function(v) cfg().showPowerText = v changed() end)
  check("level", L["Level and Elite / Rare tag"],
    function() return cfg().showLevel end, function(v) cfg().showLevel = v changed() end)
  slider("levelPlate", L["Level background opacity %"], 0, 100, 5,
    function() return cfg().levelPlate end, function(v) cfg().levelPlate = v changed() end)
  check("partyPets", L["Show pets (left of their owner)"],
    function() return cfg().showPets end, function(v) cfg().showPets = v changed() end)
  slider("petWidth", L["Pet frame width % of party frame"], 20, 100, 5,
    function() return cfg().petWidthPct end, function(v) cfg().petWidthPct = v changed() end)
  dropdown("sortMode", L["Sort members"], function()
      local o = { { "role", current == "raid" and L["Roles (my group first)"] or L["Roles"] } }
      if current == "raid" then o[#o + 1] = { "roleAll", L["Roles (everyone together)"] } end
      o[#o + 1] = { "group", L["Groups (Blizzard order)"] }
      o[#o + 1] = { "class", L["Class"] }
      return o
    end,
    function() return cfg().sortMode or "role" end,
    function(v)
      cfg().sortMode = v
      if current == "raid" then NF.Raid.Apply() else NF.Party.Apply() end
    end)
  slider("columns", L["Raid columns per row (more wrap above)"], 1, 8, 1,
    function() return cfg().maxColumnsPerRow or 8 end,
    function(v) cfg().maxColumnsPerRow = v NF.Raid.Apply() end)

  -- right column: extras for this frame
  local function extra(name, text, get, set)
    check(name, text, get, function(v) set(v) changed() end)
  end
  extra("castBar", L["Cast bar"], function() return cfg().castBar end,
    function(v) cfg().castBar = v NF.CastBar.Apply() end)
  extra("buffs", L["Buffs"], function() return cfg().auras.buffs end,
    function(v) cfg().auras.buffs = v auraChanged() end)
  extra("debuffs", L["Debuffs"], function() return cfg().auras.debuffs end,
    function(v) cfg().auras.debuffs = v auraChanged() end)
  extra("healPred", L["Incoming heals"], function() return cfg().overlays.healPrediction end,
    function(v) cfg().overlays.healPrediction = v end)
  extra("absorbs", L["Absorb shields"], function() return cfg().overlays.absorbs end,
    function(v) cfg().overlays.absorbs = v end)
  extra("threat", L["Threat border"], function() return cfg().overlays.threat end,
    function(v) cfg().overlays.threat = v end)
  extra("range", L["Fade when out of range"], function() return cfg().overlays.rangeFade end,
    function(v) cfg().overlays.rangeFade = v end)
  extra("roleIcon", L["Role icon"], function() return cfg().icons.role end,
    function(v) cfg().icons.role = v end)
  extra("statusIcon", L["Ready check / summon / res"], function() return cfg().icons.status end,
    function(v) cfg().icons.status = v end)
  local function tickSet(field)
    return function(v) cfg().manaTicks[field] = v NF.ManaTicks.Refresh() end
  end
  extra("castLatency", L["Latency on cast bar"], function() return cfg().castLatency end,
    function(v) cfg().castLatency = v end)
  extra("castTicks", L["Channel ticks on cast bar"], function() return cfg().castTicks end,
    function(v) cfg().castTicks = v end)
  extra("manaTick", L["Mana / energy tick spark"], function() return cfg().manaTicks.ticks end, tickSet("ticks"))
  extra("fiveRule", L["5-second rule spark"], function() return cfg().manaTicks.fiveSecond end, tickSet("fiveSecond"))
  extra("manaCost", L["Spell cost on mana bar"], function() return cfg().manaTicks.cost end, tickSet("cost"))
  slider("auraSize", L["Aura icon size"], 8, 40, 1,
    function() return cfg().auras.size end, function(v) cfg().auras.size = v auraChanged() end)
  slider("auraMax", L["Max auras"], 0, 20, 1,
    function() return cfg().auras.max end, function(v) cfg().auras.max = v auraChanged() end)

  -- Debuff highlight: a collapsible section under the columns (Blizzard
  -- draws it, so it works in combat)
  widgets.hlHeader = C:CreateHeader(content, L["Debuff highlight"], 550)
  widgets.hlToggle = button(content, L["Show"], 70, function()
    Settings.hlOpen = not Settings.hlOpen
    Settings.Show(current)
  end)
  widgets.hlToggle:SetPoint("TOPRIGHT", widgets.hlHeader, "TOPRIGHT", 0, 2)
  check("hlOn", L["Color frames with a dispellable debuff"],
    function() return cfg().overlays.dispelHighlight end,
    function(v) cfg().overlays.dispelHighlight = v auraChanged() end)
  dropdown("hlMode", L["Which debuffs"], { { "mine", L["I can dispel"] }, { "all", L["Any type"] } },
    function() return cfg().overlays.dispelMode end,
    function(v) cfg().overlays.dispelMode = v auraChanged() end)
  dropdown("hlColor", L["Color"], { { "debuff", L["Debuff type"] }, { "black", L["Dark"] } },
    function() return cfg().overlays.dispelColor end,
    function(v) cfg().overlays.dispelColor = v auraChanged() end)
  check("hlPulse", L["Pulse"],
    function() return cfg().overlays.dispelPulse end,
    function(v) cfg().overlays.dispelPulse = v auraChanged() end)
  check("hlBorder", L["Moving border"],
    function() return cfg().overlays.dispelBorder end,
    function(v) cfg().overlays.dispelBorder = v auraChanged() end)
  check("hlBig", L["Bigger boss / role debuffs"],
    function() return cfg().auras.bigBossDebuffs end,
    function(v) cfg().auras.bigBossDebuffs = v auraChanged() end)
  check("hlOnlyDispel", L["Only show debuffs I can dispel"],
    function() return cfg().auras.onlyDispellable end,
    function(v) cfg().auras.onlyDispellable = v auraChanged() end)
  widgets.hlNote = label(content, L["By debuff type, not spell name: the game hides which spell it is from addons in combat."], "small", "textDim")
  widgets.hlNote:SetWidth(COL_W)

  -- buttons and the note
  widgets.reset = button(content, L["Reset this frame"], 140, function()
    NF.Frames.ResetFrame(current)
    Settings.Show(current)
  end)
  widgets.unlock = button(content, L["Unlock frames"], 140, function()
    NF.NC:CloseSettings()
    -- on the Raid page, unlock shows the raid block
    NF.Movers.Toggle((current == "raid" or current == "party") and current or nil)
  end)
  widgets.unlock:SetPoint("LEFT", widgets.reset, "RIGHT", 10, 0)
  widgets.export = button(content, L["Export..."], 90, function()
    NF.NC:CloseSettings()
    NF.ImportExport.ShowExport()
  end)
  widgets.export:SetPoint("LEFT", widgets.unlock, "RIGHT", 10, 0)
  widgets.import = button(content, L["Import..."], 90, function()
    NF.NC:CloseSettings()
    NF.ImportExport.ShowImport()
  end)
  widgets.import:SetPoint("LEFT", widgets.export, "RIGHT", 6, 0)
  widgets.note = label(content, L["Blizzard's target-of-target lives inside its target frame, so it stays hidden while Nyte Target is on. Unlock (/nf unlock or /nyte unlock) to drag frames and nudge them with the arrow keys; sizes are set here."], "small", "textDim")
  widgets.note:SetWidth(540)
end

---------------------------------------------------------------------------
-- Columns: stack only what's shown on this page. Step = drawn height + gap.
---------------------------------------------------------------------------
local LEFT_COL = { "width", "height", "power", "frameText", "nameColor", "powerText", "level", "levelPlate",
  "sortMode", "partyPets", "petWidth", "columns" }
local RIGHT_COL = { "castBar", "buffs", "debuffs", "healPred", "absorbs", "threat", "range", "roleIcon",
  "statusIcon", "castLatency", "castTicks", "manaTick", "fiveRule", "manaCost", "gap", "auraSize", "auraMax" }
local HL_ITEMS = { "hlOn", "hlMode", "hlColor", "hlPulse", "hlBorder", "hlBig", "hlOnlyDispel" }
local HEIGHT = { check = 20, dropdown = 22, slider = 32 }
local STEP = { check = 22, dropdown = 28, slider = 40 }
local GAP = 10
Settings.placed = {}

local function place(name, x, top, h, w)
  Settings.placed[#Settings.placed + 1] = { name = name, x = x, top = top, bottom = top - h, right = x + w }
end

local function flow(x, y, items)
  local lastWasGap = true
  for _, name in ipairs(items) do
    if name == "gap" then
      if not lastWasGap then y = y - GAP lastWasGap = true end
    else
      local w = widgets[name]
      if w and w:IsShown() then
        w:ClearAllPoints()
        w:SetPoint("TOPLEFT", content, "TOPLEFT", x, y)
        place(name, x, y, HEIGHT[w.kind], COL_W)
        y = y - STEP[w.kind]
        lastWasGap = false
      end
    end
  end
  return y
end

function Settings.Layout()
  Settings.placed = {}
  place("general", Settings.LEFT_X, GENERAL_Y, 50, COL_W)
  place("general2", Settings.RIGHT_X, GENERAL_Y, 50, COL_W)
  local leftY = flow(Settings.LEFT_X, COLUMNS_Y, LEFT_COL)
  local rightY = flow(Settings.RIGHT_X, COLUMNS_Y, RIGHT_COL)
  local y = math.min(leftY, rightY) - 8

  local hl = widgets.hlHeader
  if hl:IsShown() then
    hl:ClearAllPoints()
    hl:SetPoint("TOPLEFT", content, "TOPLEFT", Settings.LEFT_X, y)
    y = y - 28
    if Settings.hlOpen then
      y = flow(Settings.LEFT_X, y, HL_ITEMS)
      widgets.hlNote:ClearAllPoints()
      widgets.hlNote:SetPoint("TOPLEFT", content, "TOPLEFT", Settings.LEFT_X, y - 2)
      y = y - 34
    end
  end

  widgets.reset:ClearAllPoints()
  widgets.reset:SetPoint("TOPLEFT", content, "TOPLEFT", Settings.LEFT_X, y)
  place("reset+unlock", Settings.LEFT_X, y, 22, 440)
  y = y - 34
  widgets.note:ClearAllPoints()
  widgets.note:SetPoint("TOPLEFT", content, "TOPLEFT", Settings.LEFT_X, y)
  Settings.leftBottom, Settings.rightBottom = leftY, rightY
  Settings.bottom = y
end

-- Shows and hides what applies to the current page, then lays it out.
-- NyteCore calls it (module refresh) every time the tab is shown.
function Settings.Apply()
  if not content then return end
  for _, t in ipairs(widgets.tabs) do
    t.selected = (t.key == current)
    t:Refresh()
  end
  for name, w in pairs(widgets) do
    if name ~= "tabs" and w.Refresh and w.kind then w:Refresh() end
  end
  -- the player frame always shows "# | %"
  widgets.frameText:SetShown(current ~= "player")
  widgets.columns:SetShown(current == "raid")
  widgets.sortMode:SetShown(current == "party" or current == "raid")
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
  widgets.statusIcon:SetShown(current ~= "boss")
  for _, n in ipairs({ "castLatency", "castTicks", "manaTick", "fiveRule", "manaCost" }) do widgets[n]:SetShown(current == "player") end

  -- debuff highlight: only where auras show; frame coloring only on group frames
  local pageLabel = current
  for _, pg in ipairs(Settings.PAGES) do if pg.key == current then pageLabel = pg.label end end
  widgets.hlHeader:SetShown(auras)
  widgets.hlToggle:SetShown(auras)
  widgets.hlHeader.text:SetText(L["Debuff highlight: %s"]:format(pageLabel))
  widgets.hlToggle.text:SetText(Settings.hlOpen and L["Hide"] or L["Show"])
  local open = auras and Settings.hlOpen
  for _, n in ipairs(HL_ITEMS) do widgets[n]:SetShown(open and true or false) end
  for _, n in ipairs({ "hlOn", "hlMode", "hlColor", "hlPulse", "hlBorder" }) do
    if not group then widgets[n]:Hide() end
  end
  widgets.hlNote:SetShown(open and true or false)
  Settings.Layout()
end

function Settings.Register()
  NF.NC:RegisterModule(Settings.MODULE, {
    title = L["Frames"], order = 10,
    build = build,
    refresh = function() Settings.Apply() end,
  }, NF.DB.db)
end

-- Opens the Frames tab on page `key` (default: the last one).
function Settings.Show(key)
  current = key or current or "player"
  NF.NC:OpenSettings(Settings.MODULE) -- NyteCore refuses in combat and says so
end

local function frameTabShown()
  local w = _G.NyteCoreSettings
  local tab = NF.NC.ui and NF.NC.ui.settings and NF.NC.ui.settings.tab
  return w and w:IsShown() and tab == Settings.MODULE
end
Settings.IsShown = frameTabShown

-- after a profile switch/import, show the new values
function Settings.RefreshIfShown()
  if frameTabShown() then NF.NC:RefreshSettings() end
end

function Settings.Toggle()
  if frameTabShown() then NF.NC:CloseSettings() else Settings.Show() end
end
