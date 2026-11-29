-- Party.lua: one column of up to 4 party members directly above the player
-- frame, sorted tank -> healer -> DPS (Layout/Sorting.lua). The player is
-- never in it.
--
-- A pool of 4 secure buttons is created out of combat. Sorting is plain Lua;
-- it's applied (unit attributes + positions) only out of combat. A roster
-- change in combat is queued for PLAYER_REGEN_ENABLED; until then the
-- buttons keep valid unit tokens and RegisterUnitWatch handles visibility.
local _, NF = ...
local Party = {}
NF.Party = Party
local UB = NF.UnitButton
local Plain, Try = NF.Compat.Plain, NF.Compat.Try

Party.SIZE = 4
Party.buttons = {}
Party.pets = {}     -- [i] = pet button hanging left of Party.buttons[i]
Party.placed = {}   -- [button] = Sorting.Place entry

local function cfg() return NF.profile.frames.party end

---------------------------------------------------------------------------
-- Geometry: offsets from the screen center (same space as saved positions)
---------------------------------------------------------------------------
function Party.Anchor() return NF.GroupLayout.Anchor(cfg()) end

function Party.CellCenter(colFromRight, rowFromBottom)
  return NF.GroupLayout.CellCenter(cfg(), colFromRight, rowFromBottom)
end

-- Rectangle covering a full column (used by unlock mode): cx, cy, w, h
function Party.GroupRect() return NF.GroupLayout.Rect(cfg(), 1, Party.SIZE) end

-- Unlock mode drop: new group rect -> offset and cell size.
function Party.SetGroupRect(cx, cy, w, h, resized)
  NF.GroupLayout.SetRect(cfg(), 1, Party.SIZE, cx, cy, w, h, resized)
  Party.Refresh()
end

local function placeButton(b)
  local e = Party.placed[b]
  if not e then return end
  local x, y = Party.CellCenter(e.colFromRight, e.rowFromBottom)
  b:ClearAllPoints()
  b:SetPoint("CENTER", UIParent, "CENTER", x, y)
end

---------------------------------------------------------------------------
-- Pets: one small button per party slot, left of its owner. The settings
-- come from the party page (same height, text and overlays; width is a %
-- of the party width; no auras, role or status icons).
---------------------------------------------------------------------------
local PET_ICONS = { raidTarget = true, leader = false, role = false, status = false }
local PET_AURAS = { buffs = false, debuffs = false, max = 0, size = 14, growth = "LEFT",
  onlyMine = false, hideLong = true, dispellableFirst = false, filter = {},
  bigBossDebuffs = false, onlyDispellable = false }
local petCfg = setmetatable({}, { __index = function(_, k) return cfg()[k] end })

function Party.PetWidth()
  local c = cfg()
  local pct = math.max(20, math.min(100, tonumber(c.petWidthPct) or 50))
  return math.max(20, math.floor(c.width * pct / 100 + 0.5))
end

function Party.PetCfg()
  local c = cfg()
  rawset(petCfg, "width", Party.PetWidth())
  rawset(petCfg, "icons", PET_ICONS)
  rawset(petCfg, "auras", PET_AURAS)
  rawset(petCfg, "showLevel", false)
  rawset(petCfg, "enabled", c.enabled and c.showPets)
  return petCfg
end

-- partyN -> partypetN
function Party.PetUnit(ownerUnit)
  local n = type(ownerUnit) == "string" and ownerUnit:match("^party(%d)$")
  return n and ("partypet" .. n) or nil
end

local function placePet(pb)
  local owner = pb.owner
  pb:ClearAllPoints()
  pb:SetPoint("RIGHT", owner, "LEFT", -(cfg().spacing or 2), 0)
end

local function applyPet(i, ownerUnit)
  local pb = Party.pets[i]
  if not pb then return end
  local unit = cfg().showPets and Party.PetUnit(ownerUnit)
  if unit then
    UB.SetUnit(pb, unit)
    UB.Layout(pb)
    RegisterUnitWatch(pb)
  else
    UnregisterUnitWatch(pb)
    pb:Hide()
  end
end

---------------------------------------------------------------------------
-- Roster -> sorted members
---------------------------------------------------------------------------
local function member(unit)
  local okC, _, class = pcall(UnitClass, unit)
  local role = NF.Roles.Get(unit)
  return {
    key = unit, unit = unit, role = role,
    class = okC and Plain(class) or "",
    name = NF.Roles.NameOf(unit) or unit,
  }
end

function Party.Members()
  local list = {}
  for i = 1, Party.SIZE do
    local u = "party" .. i
    if Plain(Try(UnitExists, u)) then list[#list + 1] = member(u) end
  end
  return list
end

function Party.Active()
  return cfg().enabled and IsInGroup() and not IsInRaid()
end

---------------------------------------------------------------------------
-- Pool + apply
---------------------------------------------------------------------------
function Party.Create()
  if #Party.buttons > 0 or not cfg().enabled then return end
  for i = 1, Party.SIZE do
    local b = UB.Create("party", "party" .. i, "NyteFrames_Party" .. i)
    b.placeFn = placeButton
    NF.RoleMenu.Attach(b)
    b:Hide()
    Party.buttons[i] = b
    local pb = UB.Create("partypet", "partypet" .. i, "NyteFrames_PartyPet" .. i, Party.PetCfg)
    pb.owner = b
    pb.placeFn = placePet
    pb:Hide()
    Party.pets[i] = pb
  end
end

-- Recompute the sort and apply it (queued until combat ends if needed).
function Party.Apply()
  NF.RunOOC("party-layout", function()
    Party.Create()
    if #Party.buttons == 0 then return end
    local members = Party.Active() and Party.Members() or {}
    local placed = NF.Sorting.Place(NF.Sorting.PartyColumns(members), 1)
    for i, b in ipairs(Party.buttons) do
      local e = placed[i]
      Party.placed[b] = e
      if e then
        UB.SetUnit(b, e.member.unit)
        UB.SetRole(b, e.member.role)
        UB.Layout(b)
        RegisterUnitWatch(b)
        applyPet(i, e.member.unit)
      else
        UnregisterUnitWatch(b)
        b:Hide()
        applyPet(i, nil)
      end
    end
    if NF.EditMode and NF.EditMode.active then NF.EditMode.RefreshPreview() end
    NF.AuraBridge.ScheduleGroup()
  end)
end

-- Size/text settings changed, or the player frame moved.
function Party.Refresh()
  for _, b in ipairs(Party.buttons) do UB.Layout(b) end
  -- turning pets on/off changes unit watch: re-apply out of combat
  if #Party.pets > 0 then Party.Apply() end
  if NF.EditMode and NF.EditMode.active then NF.EditMode.RefreshPreview() end
end

-- a pet was summoned / dismissed: refresh that owner's pet button
NF.On("UNIT_PET", function(_, unit)
  if NF.Compat.IsSecret(unit) then return end
  for _, pb in ipairs(Party.pets) do
    if pb.owner.unit == unit and pb:IsShown() then pcall(UB.UpdateAll, pb) end
  end
end)

for _, e in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_ROLES_ASSIGNED", "PLAYER_ENTERING_WORLD" }) do
  NF.On(e, function() if cfg().enabled then Party.Apply() end end)
end
