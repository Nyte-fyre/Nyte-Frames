-- Loads the whole addon (TOC order, incl. libs via their XML) against small
-- WoW mocks, then drives login, a fight, slash commands and logout.
-- Fails on any Lua error, any error the addon caught, or a secret value that
-- reached the SavedVariables.
--   python tests/run.py

local root = (arg and arg[0] and arg[0]:match("^(.*)[/\\]tests[/\\]")) or "."

---------------------------------------------------------------------------
-- Mocks
---------------------------------------------------------------------------
local SECRET_MT = {}
local function secret(v) return setmetatable({ v = v }, SECRET_MT) end
local function bad() error("attempted to use a secret value", 2) end
SECRET_MT.__add, SECRET_MT.__sub, SECRET_MT.__lt, SECRET_MT.__le = bad, bad, bad, bad
SECRET_MT.__concat, SECRET_MT.__eq, SECRET_MT.__index = bad, bad, function() bad() end
function issecretvalue(v) return getmetatable(v) == SECRET_MT end
function issecrettable() return false end

local inCombat = false
local frames = {}
local function newObject(kind)
  local o = { _kind = kind, _scripts = {}, _events = {}, _shown = true }
  return setmetatable(o, { __index = function(t, k)
    if type(k) == "string" and k:match("^[A-Z]") then
      return function() end
    end
    return nil
  end })
end
local FrameMethods = {}
function FrameMethods.RegisterEvent(self, e)
  if e:match("^FAKE") then error("unknown event " .. e) end
  self._events[e] = true
end
function FrameMethods.UnregisterEvent(self, e) self._events[e] = nil end
function FrameMethods.UnregisterAllEvents(self) self._events = {} end
function FrameMethods.SetScript(self, s, fn) self._scripts[s] = fn end
function FrameMethods.GetScript(self, s) return self._scripts[s] end
function FrameMethods.CreateFontString(self) return CreateFrame("FontString") end
function FrameMethods.CreateTexture(self) return CreateFrame("Texture") end
function FrameMethods.IsShown(self) return self._shown end
function FrameMethods.IsProtected() return false, false end
function FrameMethods.GetValue() return 0 end
function FrameMethods.IsTruncated() return false end
function FrameMethods.SetValue(self, v) end
function FrameMethods.SetText(self, v) self._text = v end
function FrameMethods.GetText(self) return self._text end
function FrameMethods.SetAlphaFromBoolean(self, v, a, b) self._alphaFromBool = { a, b } end
function FrameMethods.SetVertexColorFromBoolean(self) self._colorFromBool = true end
function FrameMethods.SetVertexColor(self, r, g, b, a) self._color = { r, g, b, a } end
function FrameMethods.SetTextColor(self, r, g, b) self._textColor = { r, g, b } end
function FrameMethods.GetParent(self) return self._parent end
-- like the client: no fill until SetStatusBarTexture, and each call may swap the object
function FrameMethods.GetStatusBarTexture(self) return self._fill end
function FrameMethods.SetStatusBarTexture(self) self._fill = CreateFrame("Texture") end
function FrameMethods.SetTimerDuration() end
function FrameMethods.CreateAnimationGroup(self)
  local g = newObject("AnimationGroup")
  g.CreateAnimation = function() local a = newObject("Animation")
    a.SetOffset = function(a2, x) a2._offset = x end
    a.SetDuration = function(a2, d) a2._dur = d end
    return a end
  g.Play = function(g2, _, offset) g2._playing = true g2._offset = offset or 0 g2._plays = (g2._plays or 0) + 1 end
  g.Stop = function(g2) g2._playing = false end
  g.IsPlaying = function(g2) return g2._playing end
  g.SetScript = function(g2, s, fn) g2._scripts[s] = fn end
  return g
end
function FrameMethods.GetFrameLevel() return 1 end
function FrameMethods.GetHeight(self) return self._h or 768 end
function FrameMethods.GetWidth(self) return self._w or 1024 end
function FrameMethods.SetSize(self, w, h) self._w, self._h = w, h end
function FrameMethods.SetWidth(self, w) self._w = w end
function FrameMethods.SetHeight(self, h) self._h = h end
function FrameMethods.ClearAllPoints(self) self._point = nil self._anchors = {} self._anchor = nil end
-- unit vectors of each anchor point from a frame's center
local POINTS = { CENTER = { 0, 0 }, TOP = { 0, 1 }, BOTTOM = { 0, -1 }, LEFT = { -1, 0 }, RIGHT = { 1, 0 },
  TOPLEFT = { -1, 1 }, TOPRIGHT = { 1, 1 }, BOTTOMLEFT = { -1, -1 }, BOTTOMRIGHT = { 1, -1 } }
function FrameMethods.SetPoint(self, p, rel, rp, x, y)
  self._anchors = self._anchors or {}
  if type(rel) == "number" then x, y, rel, rp = rel, rp, nil, nil end
  if type(rel) == "string" then rel = _G[rel] end
  if type(rel) == "table" then self._anchors[p] = { rel = rel, rp = rp, x = x or 0, y = y or 0 } end
  if p == "CENTER" then self._point = { x = x or 0, y = y or 0 } end
  -- the last point set decides where the frame is (enough for these tests)
  self._anchor = { p = p, rel = rel or UIParent, rp = rp or p, x = x or 0, y = y or 0 }
end
function FrameMethods.GetCenter(self)
  local a = self._anchor
  if not a or a.rel == self or not POINTS[a.p] then return 512, 384 end
  local rx, ry = a.rel:GetCenter()
  local r, q = POINTS[a.rp] or POINTS.CENTER, POINTS[a.p]
  return rx + r[1] * a.rel:GetWidth() / 2 + a.x - q[1] * self:GetWidth() / 2,
         ry + r[2] * a.rel:GetHeight() / 2 + a.y - q[2] * self:GetHeight() / 2
end
function FrameMethods.HasFocus() return false end
function FrameMethods.SetAlpha(self, a) self._alpha = a end
function FrameMethods.GetName(self) return self._name end
function FrameMethods.GetThumbTexture(self) self._thumb = self._thumb or CreateFrame("Texture") return self._thumb end
function FrameMethods.Show(self) self._shown = true if self._scripts.OnShow then self._scripts.OnShow(self) end end
function FrameMethods.Hide(self) self._shown = false end
function FrameMethods.SetShown(self, v) if v then self:Show() else self:Hide() end end
function FrameMethods.SetFormattedText(self, fmt, ...)
  for i = 1, select("#", ...) do
    local v = select(i, ...)
    if issecretvalue(v) then self._text = "<secret display>" return end
  end
  self._text = string.format(fmt, ...)
end
function FrameMethods.SetAttribute(self, k, v) self._attr = self._attr or {} self._attr[k] = v end
function FrameMethods.GetAttribute(self, k) return self._attr and self._attr[k] end
function FrameMethods.SetParent(self, p) self._parent = p end
function FrameMethods.SetMinMaxValues(self, a, b) self._min, self._max = a, b end
function FrameMethods.SetValue(self, v) self._value = v end

function CreateFrame(kind, name, parent, template)
  if template == "BrokenTemplate" then error("no template") end
  local o = newObject(kind)
  for k, v in pairs(FrameMethods) do o[k] = v end
  frames[#frames + 1] = o
  if name then _G[name] = o o._name = name end
  return o
end

-- a frame's center as an offset from the screen center
local function ctr(f)
  local x, y = f:GetCenter()
  return x - 512, y - 384
end

local addonsLoaded
local function fire(event, ...)
  if event == "ADDON_LOADED" and addonsLoaded then addonsLoaded[(...)] = true end
  for _, f in ipairs(frames) do
    if f._events[event] and f._scripts.OnEvent then f._scripts.OnEvent(f, event, ...) end
  end
end

local timers = {}
C_Timer = {
  After = function(s, fn) timers[#timers + 1] = fn end,
  NewTicker = function(s, fn) local t = { fn = fn, Cancel = function(self) self.dead = true end }
    timers[#timers + 1] = t return t end,
}
local function runTimers()
  local list = timers
  timers = {}
  for _, t in ipairs(list) do
    if type(t) == "function" then t()
    elseif not t.dead then t.fn() timers[#timers + 1] = t end
  end
end

local function bitop(a, b, f)
  local r, p = 0, 1
  while a > 0 or b > 0 do
    if f(a % 2, b % 2) then r = r + p end
    a, b, p = math.floor(a / 2), math.floor(b / 2), p * 2
  end
  return r
end
bit = {
  band = function(a, b) return bitop(a, b, function(x, y) return x == 1 and y == 1 end) end,
  bor = function(a, b) return bitop(a, b, function(x, y) return x == 1 or y == 1 end) end,
  bxor = function(a, b) return bitop(a, b, function(x, y) return x ~= y end) end,
  lshift = function(a, n) return a * 2 ^ n end,
  rshift = function(a, n) return math.floor(a / 2 ^ n) end,
}
C_UIFileAsset = { IsKnownFile = function() return true end }
UIParent = CreateFrame("Frame", "UIParent")
PlayerFrame = CreateFrame("Frame", "PlayerFrame")
TargetFrame = CreateFrame("Frame", "TargetFrame")
-- Blizzard target aura pools + a raid-style party frame with aura icons
local function iconList(n, parent) local t = {} for i = 1, n do t[i] = CreateFrame("Button") t[i]._parent = parent end return t end
TARGET_BUFFS, TARGET_DEBUFFS = iconList(3, TargetFrame), iconList(2, TargetFrame)
TargetFrame.auraPools = { EnumerateActiveByTemplate = function(self, tpl)
  local list = (tpl == "TargetBuffFrameTemplate") and TARGET_BUFFS or TARGET_DEBUFFS
  local i = 0
  return function() i = i + 1 return list[i] end
end }
function TargetFrame:UpdateAuras() end
CompactPartyFrame = CreateFrame("Frame", "CompactPartyFrame")
CompactPartyFrameMember1 = CreateFrame("Button", "CompactPartyFrameMember1")
CompactPartyFrameMember1.unit = "party1"
CompactPartyFrameMember1._attr = { ["aura-organization-type"] = 2, ["max-buffs"] = 3, ["dispel-indicator-option"] = 1, ["max-dispel-debuffs"] = 4 }
CompactPartyFrameMember1.debuffFrames = iconList(3, CompactPartyFrameMember1)
CompactPartyFrameMember1.buffFrames = iconList(3, CompactPartyFrameMember1)
CompactPartyFrameMember1.dispelDebuffFrames = iconList(1, CompactPartyFrameMember1)
function hooksecurefunc(a, b, c)
  if type(a) == "table" then
    local orig = a[b] a[b] = function(...) local r = orig(...) c(...) return r end
  else
    local orig = _G[a] _G[a] = function(...) local r = orig(...) b(...) return r end
  end
end
function CompactUnitFrame_SetUnit() end
function CreateColor(r, g, b, a) return { r = r, g = g, b = b, a = a } end
function GetThreatStatusColor(s) if s == 3 then return 1, 0, 0 end return 1, 1, 0 end
TargetFrameToT = CreateFrame("Frame", "TargetFrameToT")
UISpecialFrames = {}
BossTargetFrameContainer = CreateFrame("Frame", "BossTargetFrameContainer")
FocusFrame = CreateFrame("Frame", "FocusFrame")
PetFrame = CreateFrame("Frame", "PetFrame")
tinsert = table.insert
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
unpack = unpack or table.unpack
watched = {}
function RegisterUnitWatch(f) watched[f] = true f._shown = true end -- the game shows it while the unit exists
function UnregisterUnitWatch(f) watched[f] = nil end
StaticPopupDialogs = {}
function StaticPopup_Show(name) lastPopup = name end
function ReloadUI() end
function BreakUpLargeNumbers(v) return v end
function UnitIsGhost() return false end
function IsShiftKeyDown() return false end
STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
WOW_PROJECT_ID = 1
RAID_CLASS_COLORS = { PALADIN = { r = 0.96, g = 0.55, b = 0.73 } }
CurveConstants = { ScaleTo100 = {} }
Constants = { TraitConsts = { INSPECT_TRAIT_CONFIG_ID = -1 } }
Enum = { PowerType = { Mana = 0 },
  RaidDispelDisplayType = { Disabled = 0, DisplayAll = 1, DispellableByMe = 2 },
  RaidDispelOverlayType = { UseDebuffColor = 0, UseBlack = 1 } }
function GetBuildInfo() return "1.60.1", "70205", "Oct 2 2026", 16001 end
function GetLocale() return "enUS" end
function GetTime() return 1000 + os.clock() end
time = os.time
date = os.date
function GetRealmName() return "Realm" end
local NAMES = { player = "Nyte Fyre", party1 = "Zed Pal", party2 = "Amy Priest" }
function GetUnitName(u) return NAMES[u] end
units = { player = true, target = true, party1 = true, party2 = true, targettarget = true, targettargettarget = true }
function UnitExists(u) return units[u] or false end
function UnitName(u) if units[u] then return u == "target" and secret("Mob") or "Nyte", "Fyre" end end
function UnitGUID(u) return units[u] and ("Player-1-" .. u) or nil end
CLASSES = { party2 = "PRIEST" }
function UnitClass(u) if units[u] then local c = CLASSES[u] or "PALADIN" return c, c end end
targetIsNPC = true
function UnitIsPlayer(u) return not (u == "target" and targetIsNPC) end
function UnitLevel(u) return u == "target" and -1 or 60 end
function UnitClassification(u) return u == "target" and "worldboss" or "normal" end
function UnitHealth(u) return secret(100) end
function UnitHealthMax(u) return 100 end
function UnitHealthPercent(u) return secret(1) end
function UnitPower(u) return secret(50) end
function UnitPowerMax() return 100 end
function UnitPowerType() return 0, "MANA" end
function UnitIsDeadOrGhost() return false end
function UnitIsConnected() return true end
function UnitReaction() return 2 end
function UnitCanAttack(_, u) return u == "target" end
RAID_PLAYER = nil
TARGET_IS = nil
function UnitIsUnit(a, b) if b == "player" and a == RAID_PLAYER then return true end if b == "target" and a ~= "target" then return a == TARGET_IS end return a == b end
ROLES = {}
function UnitGroupRolesAssigned(u) return ROLES[u] or "DAMAGER" end
function UnitInRange() return secret(true), true end
THREAT = {}
function UnitThreatSituation(u) return THREAT[u] end
function UnitGetIncomingHeals() return secret(0) end
function UnitGetTotalAbsorbs() return secret(0) end
CASTING = {}
function UnitCastingInfo(u) local c = CASTING[u] if c then return c.name, "", 136243, c.startMS or 0, c.endMS or 0, false, 1, c.notInt end end
function UnitCastingDuration(u) if CASTING[u] then return { GetRemainingDuration = function() return secret(1.2) end } end end
CHANNEL = {}
function UnitChannelInfo(u) local c = CHANNEL[u] if c then return c.name, "", 136243, c.startMS, c.endMS, false, false, c.id end end
function UnitChannelDuration(u) if CHANNEL[u] then return { GetRemainingDuration = function() return 1 end } end end
function GetRaidTargetIndex() return nil end
function UnitIsGroupLeader() return false end
function AbbreviateNumbers(v) return v end
function InCombatLockdown() return inCombat end
function IsInInstance() return false, "none" end
function GetInstanceInfo() return "Elwynn", "none", 0 end
inRaid = false
function IsInRaid() return inRaid end
inGroup = true
function IsInGroup() return inGroup end
groupSize = 2
function GetNumGroupMembers() return groupSize end
function CanInspect() return true end
inspected = {}
function NotifyInspect(u) inspected[#inspected + 1] = u end
function IsEncounterInProgress() return false end
ANCHORS, ANCHOR_N = {}, 0
C_UnitAuras = {
  AddPrivateAuraAnchor = function(args)
    -- like Blizzard: the frame count is fixed now, from the parent's max-* attributes
    args.reserved = { buffs = args.parent._attr and args.parent._attr["max-buffs"],
      debuffs = args.parent._attr and args.parent._attr["max-debuffs"] }
    ANCHOR_PARENTS = ANCHOR_PARENTS or {}
    if ANCHOR_PARENTS[args.parent] then ANCHOR_REUSED = true end
    ANCHOR_PARENTS[args.parent] = true
    ANCHOR_N = ANCHOR_N + 1 ANCHORS[ANCHOR_N] = args return ANCHOR_N end,
  RemovePrivateAuraAnchor = function(id) ANCHORS[id] = nil end,
  GetAuraDataByAuraInstanceID = function(u, id)
    if inCombat then error("Auras cannot be accessed when secret") end
    return { auraInstanceID = id }
  end,
  GetAuraDataByIndex = function(u, i, f)
    if inCombat then error("Auras cannot be accessed when secret") end
    if AURAS and AURAS[u] then return AURAS[u][i] end
    return { auraInstanceID = 7, spellId = 1, name = "Buff", duration = 10 }
  end,
}
C_Spell = { IsSpellInRange = function() return true end }
C_ClassTalents = { GetActiveConfigID = function() return 1 end }
C_Traits = {
  GetConfigInfo = function() return { treeIDs = { 9 } } end,
  GetTreeNodes = function() return { 1, 2 } end,
  GetNodeInfo = function(_, id) return { ranksPurchased = id, posX = id * 4000 } end,
}
SlashCmdList = {}
-- like the client: SavedVariables are in place once ADDON_LOADED fired
addonsLoaded = {}
C_AddOns = { IsAddOnLoaded = function(name) return addonsLoaded[name] or false, addonsLoaded[name] or false end }
-- errors NyteCoreReady callbacks raise reach the error handler: fail the spec
local handlerErrors = {}
function geterrorhandler() return function(e) handlerErrors[#handlerErrors + 1] = tostring(e) end end
local printed = {}
print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end

---------------------------------------------------------------------------
-- Load files in TOC order
---------------------------------------------------------------------------
local function readFile(p)
  local f = assert(io.open(p, "rb"), "missing " .. p)
  local s = f:read("*a")
  f:close()
  return s
end

local ns = {}
local function loadLua(rel)
  local chunk, err = loadstring(readFile(root .. "/" .. rel), "@" .. rel)
  assert(chunk, err)
  chunk("NyteFrames", ns)
end
local function loadXml(rel)
  local dir = rel:match("^(.*)[/\\]") or ""
  for file in readFile(root .. "/" .. rel):gmatch('<Script%s+file="([^"]+)"') do
    loadLua(dir .. "/" .. file:gsub("\\", "/"))
  end
end
for line in readFile(root .. "/NyteFrames.toc"):gmatch("[^\r\n]+") do
  if not line:match("^%s*#") and line:match("%S") then
    local rel = line:gsub("\\", "/"):gsub("%s+$", "")
    if rel:match("%.xml$") then loadXml(rel) else loadLua(rel) end
  end
end

-- a fake Masque (registered after the TOC's LibStub, before login)
local MASQUE = { groups = {} }
do
  local lib = LibStub:NewLibrary("Masque", 1)
  function lib:Group(addon, name)
    local key = addon .. ": " .. name
    local g = MASQUE.groups[key]
    if g then return g end
    g = { buttons = {}, reskins = 0 }
    function g:AddButton(btn, regions, kind)
      self.buttons[#self.buttons + 1] = { btn = btn, regions = regions, kind = kind }
    end
    function g:ReSkin() self.reskins = self.reskins + 1 end
    MASQUE.groups[key] = g
    return g
  end
end

---------------------------------------------------------------------------
-- Drive it
---------------------------------------------------------------------------
local failed = 0
local function check(cond, msg)
  if not cond then failed = failed + 1 print_ = msg io.write("FAIL " .. msg .. "\n") end
end

-- NF_TEST_CORE = "old" / "missing" (set by tests/run.py for a second run):
-- the running NyteCore is too old, or the embed is missing. Nyte Frames
-- must print one line, build nothing, and leave Blizzard's frames alone.
if NF_TEST_CORE == "old" or NF_TEST_CORE == "missing" then
  local realPrint = print
  local lines = {}
  print = function(...) lines[#lines + 1] = table.concat({ ... }, " ") end
  if NF_TEST_CORE == "old" then
    NyteCoreCandidates = nil
    NyteCoreReady = function(fn) fn({ API = 0, version = 0, BUILD = 1 }) end
  else
    NyteCoreReady = nil
  end
  fire("ADDON_LOADED", "NyteFrames")
  fire("PLAYER_LOGIN")
  runTimers()
  print = realPrint
  local nfLines = 0
  for _, l in ipairs(lines) do if l:find("Nyte Frames", 1, true) then nfLines = nfLines + 1 end end
  check(nfLines == 1, NF_TEST_CORE .. " core: exactly one chat line (got " .. nfLines .. ")")
  check(ns.disabled ~= nil and ns.NC == nil, NF_TEST_CORE .. " core: addon disabled")
  check(ns.Frames.byKey.player == nil and _G.NyteFrames_player == nil, NF_TEST_CORE .. " core: no frames built")
  check(PlayerFrame._parent ~= ns.Blizzard.hiddenParent, NF_TEST_CORE .. " core: Blizzard frames untouched")
  check(not ns.eventFrame._events.UNIT_PET and not ns.eventFrame._events.PLAYER_REGEN_ENABLED,
    NF_TEST_CORE .. " core: no events left registered")
  lines = {}
  print = function(...) lines[#lines + 1] = table.concat({ ... }, " ") end
  SlashCmdList.NYTEFRAMES("unlock")
  print = realPrint
  check(#lines == 1 and lines[1]:find("Nyte Frames is off", 1, true), NF_TEST_CORE .. " core: /nf repeats the reason")
  check(#ns.errors == 0, "addon caught errors: " .. table.concat(ns.errors, " | "))
  io.write(string.format("load_spec (%s NyteCore): %s (%d failure(s))\n", NF_TEST_CORE,
    failed == 0 and "ok" or "FAILED", failed))
  return failed
end

-- NF_TEST_CORE = "migrate": a saved file from before NyteCore (0.18, Forever's
-- empty realm in the character key). Nothing may be lost or changed, the
-- old files are backed up once, and a second run changes nothing.
if NF_TEST_CORE == "migrate" then
  GetRealmName = function() return "" end
  local function deep(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = deep(x) end
    return t
  end
  local function same(a, b, path, out)
    if type(a) ~= type(b) then out[#out + 1] = path return end
    if type(a) ~= "table" then if a ~= b then out[#out + 1] = path end return end
    for k, v in pairs(a) do same(v, b[k], path .. "." .. tostring(k), out) end
  end
  local healer = deep(ns.DB.DEFAULTS)
  healer._schema = 2
  healer.calibrated = true
  healer.frames.player.width, healer.frames.player.pos = 233, { point = "CENTER", relPoint = "CENTER", x = -250, y = -180 }
  healer.frames.party.showPets, healer.general.borderSize = false, 3
  healer.roleOverrides = { Tanky = "TANK" }
  healer.oldUnusedKey = "kept"
  local old1 = { _schema = 1, frames = { player = { width = 150, auras = { buffs = true, debuffs = true } } } } -- schema-1 profile
  NyteFramesDB = {
    schema = 2,
    profiles = { Default = deep(ns.DB.DEFAULTS), Healer = healer, Ancient = old1 },
    chars = { ["Nyte Fyre - "] = "Healer", ["Alt Char - "] = "Default" },
    roleCache = { ["Player-1-party1"] = { role = "HEALER", t = time() } },
  }
  NyteFramesDB.profiles.Default._schema = 2
  NyteFramesCharDB = { profileName = "Healer", backup = deep(healer), savedAt = 1 }
  local before = deep(NyteFramesDB)
  local beforeChar = deep(NyteFramesCharDB)

  fire("ADDON_LOADED", "NyteFrames")
  fire("PLAYER_LOGIN")
  runTimers()
  local DB = ns.DB
  check(DB.db and NyteFramesDB == DB.db.acct, "migrate: bound to the existing NyteFramesDB")
  check(DB.ProfileName() == "Healer" and ns.profile == NyteFramesDB.profiles.Healer, "migrate: character keeps its profile (old key adopted)")
  check(NyteFramesDB.chars["Nyte Fyre - "] == "Healer" and NyteFramesDB.chars["Alt Char - "] == "Default", "migrate: old character keys left in place")
  local diffs = {}
  for name, prof in pairs(before.profiles) do
    if name ~= "Ancient" then same(prof, NyteFramesDB.profiles[name], name, diffs) end
  end
  -- calibration rescales nothing on an already calibrated profile
  check(#diffs == 0, "migrate: every saved value is still there and unchanged: " .. table.concat(diffs, ", "))
  check(NyteFramesDB.profiles.Ancient and NyteFramesDB.profiles.Ancient.frames.player.width == 150,
    "migrate: an unopened old profile is kept as it was")
  check(NyteFramesDB.profiles.Healer.oldUnusedKey == "kept", "migrate: unknown keys kept")
  check(NyteFramesDB.roleCache["Player-1-party1"] and NyteFramesDB.roleCache["Player-1-party1"].role == "HEALER", "migrate: role cache kept")
  local bk = NyteFramesBackupDB
  local bdiff = {}
  same(before, bk and bk.account or {}, "account", bdiff)
  same(beforeChar, bk and bk.chars and bk.chars[DB.CharKey()] or {}, "char", bdiff)
  check(bk and #bdiff == 0, "migrate: old files copied to NyteFramesBackupDB first: " .. table.concat(bdiff, ", "))
  check(NyteFramesDB.global.nyteFramesStore == DB.STORE_VERSION and NyteFramesCharDB.data.nyteFramesStore == DB.STORE_VERSION,
    "migrate: store version recorded")
  -- Phase 3: positions moved into NyteCore's mover store; pos kept
  local hp = NyteFramesDB.profiles.Healer
  local hm = type(hp.nyteMovers) == "table" and hp.nyteMovers["frames:player"]
  check(hm and hm.x == -250 and hm.y == -180 and hp.positionsVersion == DB.POSITIONS_VERSION,
    "migrate: saved position moved to the NyteCore mover store")
  check(hp.frames.player.pos and hp.frames.player.pos.x == -250, "migrate: the old pos is kept")
  local mx, my = ctr(ns.Frames.byKey.player)
  check(mx == -250 and my == -180, "migrate: the player frame didn't jump: " .. mx .. "," .. my)
  check(ns.NC.movers["frames:player"] and ns.NC.movers["frames:player"].frame == ns.Frames.byKey.player,
    "migrate: the player frame is a NyteCore mover")
  check(not (NyteFramesDB.profiles.Default.nyteMovers and NyteFramesDB.profiles.Default.nyteMovers["frames:player"]),
    "migrate: a never-placed profile gets no saved spot (it keeps the default)")
  -- moving it again is a no-op: a later drag isn't overwritten by the old pos
  hm.x = -260
  DB.STORE_STEPS[2](DB.db)
  DB.MovePositions(hp)
  check(hp.nyteMovers["frames:player"].x == -260, "migrate: position move runs once per profile")
  -- the pet frame's old default (on the player's cast bar) goes to the new one
  local function petProfile(x, y, version)
    return { positionsVersion = version, frames = { pet = { refPos = { x = -271, y = -250 }, pos = { x = x, y = y } } },
      nyteMovers = { ["frames:pet"] = { x = x, y = y }, ["frames:player"] = { x = -264, y = -197 } } }
  end
  local pp = petProfile(-264, -243, 1) -- a real 0.19 test-build profile
  DB.MovePositions(pp)
  check(pp.nyteMovers["frames:pet"] == nil and pp.frames.pet.refPos.x == DB.DEFAULTS.frames.pet.refPos.x
    and pp.frames.pet.pos.x == -264 and pp.nyteMovers["frames:player"].x == -264, "pet: the untouched old default moves, nothing else does")
  DB.MovePositions(pp)
  check(pp.nyteMovers["frames:pet"] == nil, "pet: running it again doesn't bring the old spot back")
  pp = petProfile(-264, -243, nil)
  DB.MovePositions(pp)
  check(pp.nyteMovers["frames:pet"] == nil, "pet: same for a profile from before NyteCore")
  pp = petProfile(-300, -400, 1)
  DB.MovePositions(pp)
  check(pp.nyteMovers["frames:pet"].x == -300, "pet: a spot the player picked is kept")
  -- a pet frame placed against the player frame follows it from now on
  local function docked(petX, pct, version)
    return { positionsVersion = version,
      frames = { pet = { width = 79, height = 58, powerHeightPct = pct }, player = { width = 190, height = 58 } },
      nyteMovers = { ["frames:pet"] = { x = petX, y = -198 }, ["frames:player"] = { x = -238, y = -198 } } }
  end
  pp = docked(-372, 15, 2)
  DB.MovePositions(pp)
  check(pp.nyteMovers["frames:pet"] == nil and pp.nyteMovers["frames:player"].x == -238 and pp.frames.pet.width == 79,
    "pet: against the player frame, it follows; sizes and the player spot kept")
  check(pp.frames.pet.powerHeightPct == 20, "pet: power bar lines up with the player's")
  pp.nyteMovers["frames:pet"], pp.frames.pet.powerHeightPct = { x = -372, y = -198 }, 15 -- set again by hand later
  DB.MovePositions(pp)
  check(pp.nyteMovers["frames:pet"] and pp.frames.pet.powerHeightPct == 15, "pet: the baselines are applied once, later choices stay")
  pp = docked(-420, 30, 2)
  DB.MovePositions(pp)
  check(pp.nyteMovers["frames:pet"].x == -420 and pp.frames.pet.powerHeightPct == 30, "pet: placed elsewhere or a custom power bar is kept")
  -- run it again: nothing changes
  local takenAt = bk.takenAt
  NyteFramesDB.profiles.Healer.frames.player.width = 240 -- a change after the move
  DB.BackupBeforeMigration()
  check(NyteFramesBackupDB.account.profiles.Healer.frames.player.width == 233 and NyteFramesBackupDB.takenAt == takenAt,
    "migrate: the backup is never overwritten")
  -- an account that ran the 0.19 phase-2 build (store 1): copied again
  -- before step 2, once
  NyteFramesDB.global.nyteFramesStore = 1
  DB.BackupBeforeMigration()
  local s2 = NyteFramesBackupDB.steps and NyteFramesBackupDB.steps[2]
  check(s2 and s2.account and s2.account.profiles.Healer.frames.player.width == 240 and NyteFramesBackupDB.account.profiles.Healer.frames.player.width == 233,
    "migrate: a store-1 account is backed up again before step 2, first backup kept")
  NyteFramesDB.profiles.Healer.frames.player.width = 250
  DB.BackupBeforeMigration()
  check(NyteFramesBackupDB.steps[2].account.profiles.Healer.frames.player.width == 240, "migrate: the step-2 backup is never overwritten")
  NyteFramesDB.global.nyteFramesStore = nil
  NyteFramesBackupDB = nil
  DB.BackupBeforeMigration()
  check(NyteFramesBackupDB.account ~= nil and NyteFramesBackupDB.chars[DB.CharKey()] == nil,
    "migrate: a character already on the new store isn't backed up again")
  -- the Ancient profile migrates (schema 1 -> 2) only when it's used
  DB.Use("Ancient")
  check(ns.profile.frames.player.auras.buffs == false and ns.profile._schema == DB.SCHEMA,
    "migrate: schema migrations still run when an old profile is opened: buffs=" .. tostring(ns.profile.frames.player.auras.buffs)
    .. " schema=" .. tostring(ns.profile._schema))
  check(#ns.errors == 0, "addon caught errors: " .. table.concat(ns.errors, " | "))
  check(#handlerErrors == 0, "errors reached the error handler: " .. table.concat(handlerErrors, " | "))
  io.write(string.format("load_spec (migrate old saved file): %s (%d failure(s))\n", failed == 0 and "ok" or "FAILED", failed))
  return failed
end

-- NF_TEST_CORE = "build7": the real NyteCore, reported as build 7, so the
-- paths for NyteCore before 0.8.0 run (plain movers, keepCorner, the
-- db.ImportProfile override, the one-button import window).
if NF_TEST_CORE == "build7" then
  local realReady = NyteCoreReady
  NyteCoreReady = function(fn) return realReady(function(nc) nc.BUILD = 7 return fn(nc) end) end
end
fire("ADDON_LOADED", "NyteFrames")
fire("PLAYER_LOGIN")
runTimers()
check(ns.NC and NyteCore == ns.NC and ns.NC.API >= ns.NYTECORE_API_NEEDED, "NyteCore elected and handed to Nyte Frames")
do
  local pb = ns.Frames.byKey.player
  local st = pb and pb.nyteStyle
  local ub = ns.NC.style.colors.unitBg
  check(st and st.bg and st.bg._color and st.bg._color[1] == ub[1] and st.bg._color[4] == ub[4],
    "unit frame backdrop is NyteCore's unitBg")
  check(st and st.edges and #st.edges == 4 and pb.borders == st.edges, "unit frame border is NyteCore's StyleFrame border")
  check(ns.Media.Flat() == ns.NC.style.barTexture, "flat texture comes from NyteCore")
end
check(NyteFramesDB and NyteFramesDB.profiles.Default, "default profile created")
check(ns.DB.DEFAULTS.frames.raid.width == 95 and NyteFramesDB.profiles.Default.frames.raid.width > 0, "raid defaults filled")
check(NyteFramesProbeDB and not NyteFramesProbeDB.enabled and NyteFramesProbeDB.static == nil, "probe is off by default and reads nothing")
SlashCmdList.NYTEFRAMES("probe on")
check(NyteFramesProbeDB.enabled and NyteFramesProbeDB.static, "/nf probe on starts it and records the static part")
check(NyteFramesProbeDB.static.ownTalents and NyteFramesProbeDB.static.ownTalents.total == 3, "own talents bucketed")

-- a fight
inCombat = true
fire("PLAYER_REGEN_DISABLED")
fire("ENCOUNTER_START", 601, "Illidari Council", 4, 25)
fire("UNIT_HEALTH", "party1")
runTimers() runTimers()
inCombat = false
fire("PLAYER_REGEN_ENABLED")
runTimers()
local pdb = NyteFramesProbeDB
check(#pdb.fights == 1, "fight recorded")
check(pdb.fights[1].bossTargets[1] == "<secret>", "secret boss target name recorded as <secret>")
check(pdb.agg["combat@none"] and pdb.agg["combat@none"].player.health.secret > 0, "combat health secret counted")
check(pdb.agg["combat@none"].player.buff1.err > 0, "combat aura error counted")
check(pdb.errs["player.buff1"] ~= nil, "first aura error message kept")

-- inspect flow (target a player now)
targetIsNPC = false
SlashCmdList.NYTEFRAMES("probe inspect")
runTimers() runTimers()
fire("INSPECT_READY", "Player-1-target")
local ins = NyteFramesProbeDB.inspects[1]
check(ins and ins.class == "PALADIN" and ins.guidMatches and ins.talents.total == 3, "inspect recorded")
local disp = NyteFramesProbeDB.static.displayPlayer
check(disp.barSetValueSecret == "ok" and disp.luaArith:match("^err"), "display tests classify")
check(NyteFramesProbeDB.agg["combat@none"].party.health.secret > 0, "party sampled in combat")
check(#NyteFramesProbeDB.events >= 3, "events logged")

for _, cmd in ipairs({ "", "help", "probe", "probe now", "probe off", "probe on", "errors", "profile", "probe reset" }) do
  SlashCmdList.NYTEFRAMES(cmd)
end
fire("PLAYER_LOGOUT")
check(NyteFramesCharDB.backup and NyteFramesCharDB.backup.frames, "per-character backup written")

-- (restoring a lost account file from the character backup is NyteCore's
-- NewDB now; its own tests cover it)
check(ns.DB.Init() == ns.DB.db, "DB.Init runs once")

-- no secret value may reach saved variables
local function scan(t, path, seen)
  seen = seen or {}
  if seen[t] then return end
  seen[t] = true
  for k, v in pairs(t) do
    if issecretvalue(k) or issecretvalue(v) then check(false, "secret saved at " .. path .. "." .. tostring(k)) end
    if type(v) == "table" and not issecretvalue(v) then scan(v, path .. "." .. tostring(k), seen) end
  end
end
scan(NyteFramesProbeDB, "NyteFramesProbeDB")
scan(NyteFramesDB, "NyteFramesDB")

-- M2 frames
local pb, tb = _G.NyteFrames_player, _G.NyteFrames_target
check(pb and tb, "player and target buttons created")
check(pb._attr.unit == "player" and pb._attr["*type2"] == "togglemenu", "secure attributes set")
check(watched[tb] and not watched[pb], "target uses unit watch")
check(pb.healthText._text == "<secret display>", "secret health reached the text via display path: " .. tostring(pb.healthText._text))
check(PlayerFrame._parent == ns.Blizzard.hiddenParent and TargetFrame._parent == ns.Blizzard.hiddenParent, "Blizzard player and target frames hidden")
check(NyteFramesDB.profiles.Default.calibrated and NyteFramesDB.profiles.Default.frames.player.pos, "calibrated")
check(NyteFramesDB.profiles.Default.frames.player.width == math.floor(195 * 768 / 1037 + 0.5), "size scaled to UI")
ns.Settings.Show("target")
check(_G.NyteCoreSettings and _G.NyteCoreSettings._shown and ns.NC.ui.settings.tab == "frames",
  "/nf opens the Nyte UI window on the Frames tab")
check(ns.NC.modules.frames and ns.NC.modules.frames.title == "Frames" and ns.NC.modules.frames.owner == ns.DB.db,
  "Frames tab registered with Nyte Frames' db")
ns.profile.frames.player.powerHeightPct = 0
ns.Frames.Refresh("player")
check(not pb.power._shown, "power 0 hides the power bar")
-- in combat a resize is queued, not applied
inCombat = true
ns.profile.frames.player.width = 300
ns.Frames.Refresh("player")
inCombat = false
fire("PLAYER_REGEN_ENABLED")

-- M3: ToT and ToToT
local tt, ttt = _G.NyteFrames_targettarget, _G.NyteFrames_targettargettarget
check(tt and ttt and watched[tt] and watched[ttt], "ToT and ToToT created with unit watch")
check(tt._scripts.OnUpdate == nil, "ToT is event-driven (no poll)")
check(type(ttt._scripts.OnUpdate) == "function", "ToToT polls")
ttt.healthText._text = nil
ttt._scripts.OnUpdate(ttt, 0.05)
check(ttt.healthText._text == nil, "poll throttled below 0.1s")
ttt._scripts.OnUpdate(ttt, 0.06)
check(ttt.healthText._text ~= nil, "poll updates after 0.1s")
tt.healthText._text = nil
fire("UNIT_TARGET", "target")
check(tt.healthText._text ~= nil, "UNIT_TARGET on target refreshes ToT")
fire("UNIT_TARGET", secret("target"))
check(TargetFrameToT._parent == ns.Blizzard.hiddenParent, "Blizzard ToT hidden")

-- M5: party frames, sorted, above the player frame
local p1, p2, p3, p4 = _G.NyteFrames_Party1, _G.NyteFrames_Party2, _G.NyteFrames_Party3, _G.NyteFrames_Party4
check(p1 and p4, "party pool of 4 created")
check(p1.unit == "party2" and p1.role == "HEALER", "priest (healer) sorted first: " .. tostring(p1.unit))
check(p2.unit == "party1" and p2.role == "DAMAGER", "paladin with no role = DPS second")
check(watched[p1] and watched[p2] and not watched[p3] and not watched[p4], "only filled slots are watched")
local pc, pl = ns.profile.frames.party, ns.profile.frames.player
local function partyOnPlayer(label)
  local _, y1 = ctr(p1)
  local x2, y2 = ctr(p2)
  local px, py = ctr(ns.Frames.byKey.player)
  check(y1 > y2, label .. ": first member sits on top")
  check(math.abs((x2 + pc.width / 2) - (px + pl.width / 2)) < 0.01, label .. ": column right edge = player right edge " .. x2 .. " " .. px)
  check(math.abs((y2 - pc.height / 2) - (py + pl.height / 2 + pc.spacing + pc.offset.y)) < 0.01, label .. ": column bottom sits just above the player frame")
end
partyOnPlayer("party")
check(pc.offset.y > 0 and pc.offset.y <= 18, "default group gap scaled from the reference: " .. pc.offset.y)
-- manual override flips the order
ns.profile.roleOverrides["Zed Pal"] = "TANK"
fire("GROUP_ROSTER_UPDATE")
check(p1.unit == "party1" and p1.role == "TANK", "override: tank first")
-- roster change in combat is queued
inCombat = true
ns.profile.roleOverrides["Zed Pal"] = nil
fire("GROUP_ROSTER_UPDATE")
check(p1.unit == "party1", "no re-sort in combat")
inCombat = false
fire("PLAYER_REGEN_ENABLED")
check(p1.unit == "party2", "re-sorted after combat")

-- party pets: one per slot, left of its owner, following the sort
do
  local pets = ns.Party.pets
  check(#pets == 4 and _G.NyteFrames_PartyPet1, "party pet pool of 4 created")
  check(pets[1].unit == "partypet2" and pets[2].unit == "partypet1", "pets follow their owners through the sort")
  check(watched[pets[1]] and watched[pets[2]] and not watched[pets[3]], "pets watched only under filled slots")
  check(pets[1]._anchors.RIGHT and pets[1]._anchors.RIGHT.rel == p1 and pets[1]._anchors.RIGHT.rp == "LEFT", "pet sits left of its owner")
  check(pets[1].compact and pets[1].key == "partypet", "pet frame uses the compact layout")
  check(pets[1]._w == math.floor(pc.width * 0.5 + 0.5) and pets[1]._h == pc.height, "pet is half the party width, same height")
  local pcfg = ns.UnitButton.Cfg(pets[1])
  check(pcfg.auras.max == 0 and not pcfg.icons.role and not pcfg.icons.status, "pets get no auras / role / status icons")
  check(pcfg.textMode == pc.textMode and pcfg.overlays == pc.overlays, "pets share the party text and overlay settings")
  -- the sort moves an owner: its pet moves with it
  ns.profile.roleOverrides["Zed Pal"] = "TANK"
  fire("GROUP_ROSTER_UPDATE")
  check(p1.unit == "party1" and pets[1].unit == "partypet1", "tank override: pet still under its owner")
  ns.profile.roleOverrides["Zed Pal"] = nil
  fire("GROUP_ROSTER_UPDATE")
  -- settings
  pc.petWidthPct = 80
  ns.Frames.Refresh("party")
  check(pets[1]._w == math.floor(pc.width * 0.8 + 0.5), "pet width follows the slider")
  pc.petWidthPct = 5
  check(ns.Party.PetWidth() == math.max(20, math.floor(pc.width * 0.2 + 0.5)), "pet width clamped to 20%")
  pc.petWidthPct = 50
  pc.showPets = false
  ns.Frames.Refresh("party")
  check(not watched[pets[1]] and not pets[1]._shown, "pets off: hidden and unwatched")
  pc.showPets = true
  ns.Frames.Refresh("party")
  check(watched[pets[1]], "pets back on")
  -- summoning in combat: unit watch shows it, no secure changes needed
  inCombat = true
  local unitBefore = pets[1].unit
  fire("UNIT_PET", "party2")
  fire("UNIT_PET", secret("party2"))
  check(pets[1].unit == unitBefore, "UNIT_PET never re-points a button in combat")
  inCombat = false
  check(ns.Party.PetUnit("party3") == "partypet3" and ns.Party.PetUnit("player") == nil, "partyN -> partypetN")
  local function placedNames()
    local t = {}
    for _, e in ipairs(ns.Settings.placed) do t[e.name] = true end
    return t
  end
  ns.Settings.Show("party")
  local onParty = placedNames()
  check(onParty.partyPets and onParty.petWidth, "pet options on the party page")
  ns.Settings.Show("raid")
  check(not placedNames().partyPets, "pet options only on the party page")
end

-- M4 / NyteCore Phase 3: unlock mode is NyteCore's movers
local NC = ns.NC
local function mover(key) return NC.movers["frames:" .. key] end
local function shown(key) local m = mover(key) return m and m.overlay and m.overlay._shown end
local function drag(key, x, y)
  local o = mover(key).overlay
  o._scripts.OnDragStart(o)
  o:ClearAllPoints()
  o:SetPoint("CENTER", UIParent, "CENTER", x, y)
  o._scripts.OnDragStop(o)
end
check(ns.EditMode == nil and _G.NyteFramesUnlockPanel == nil and ns.Snap == nil, "Nyte Frames' own unlock mode is gone")
inCombat = true
SlashCmdList.NYTEFRAMES("unlock")
check(not NC.moversUnlocked, "unlock refused in combat")
inCombat = false
SlashCmdList.NYTEFRAMES("unlock")
check(NC.moversUnlocked and ns.Movers.active, "/nf unlock unlocks NyteCore's movers")
for _, key in ipairs({ "player", "target", "targettarget", "targettargettarget", "party", "boss" }) do
  check(mover(key) and mover(key).owner == ns.DB.db and shown(key), "NyteCore mover for " .. key .. ", saved in Nyte Frames' db")
end
check(not shown("raid"), "raid block hidden while the party column shows")
-- drag the player frame: saved per profile in our db, the real frame moves
local pdx, pdy = ctr(ns.Frames.byKey.player)
drag("player", -400.4, -330.2)
local pos = ns.profile.nyteMovers["frames:player"]
check(pos and pos.x == -400 and pos.y == -330, "drag saved in profile.nyteMovers: " .. tostring(pos and pos.x) .. "," .. tostring(pos and pos.y))
local nx, ny = ctr(ns.Frames.byKey.player)
check(nx == -400 and ny == -330, "the player frame moved there: " .. nx .. "," .. ny)
partyOnPlayer("party after the player moved") -- the column still hangs off the player frame
local o = mover("player").overlay
o._scripts.OnKeyDown(o, "LEFT")
check(ns.profile.nyteMovers["frames:player"].x == -401, "arrow nudges 1px")
-- right-click resets to the default spot
o._scripts.OnMouseDown(o, "RightButton")
nx, ny = ctr(ns.Frames.byKey.player)
check(ns.profile.nyteMovers["frames:player"] == nil and nx == pdx and ny == pdy, "right-click resets the player frame")
fire("PLAYER_REGEN_DISABLED")
check(not NC.moversUnlocked and not ns.Movers.active and not o._shown, "combat locks")
inCombat = false
-- fake party preview when not grouped
inGroup = false
fire("GROUP_ROSTER_UPDATE")
SlashCmdList.NYTEFRAMES("unlock")
local fk = ns.Movers.fakes
check(#fk == 4 and fk[1]._shown and fk[1].name._text == "Brakka" and fk[2].name._text == "Lumen", "fake preview sorted T,H,D,D")
check(not watched[p1] and not watched[p2], "real party buttons released when solo")
-- dragging the party block moves it off the player frame
local fx, fy = ctr(fk[1])
local ax, ay = ctr(ns.Movers.Anchor("party"))
drag("party", ax - 200, ay)
local fx2 = ctr(fk[1])
check(ns.profile.nyteMovers["frames:party"] and math.abs(fx2 - (fx - 200)) < 0.01, "party drag moves the column: " .. fx .. " -> " .. fx2)
SlashCmdList.NYTEFRAMES("lock")
check(not fk[1]._shown and not NC.moversUnlocked, "preview hidden on lock")
-- a wider cell keeps the dragged column's bottom-right corner in place
local brx = ax - 200 + ns.Movers.Anchor("party"):GetWidth() / 2
pc.width = pc.width + 20
ns.Frames.Refresh("party")
local nax = ctr(ns.Movers.Anchor("party"))
check(math.abs(nax + ns.Movers.Anchor("party"):GetWidth() / 2 - brx) < 1, "resize keeps the column's corner")
pc.width = pc.width - 20
ns.Frames.Refresh("party")
NC:ResetMover("frames:party")
inGroup = true

-- NyteCore build 8+: growth corners, resize grips, size labels, live follow
-- (tests/run.py also runs this file with build 7 forced: plain movers)
if ns.Movers.V8() then
  check(mover("party").anchor == "BOTTOMRIGHT" and mover("boss").anchor == "BOTTOMLEFT" and mover("player").anchor == nil,
    "groups save their growth corner, single frames their center")
  check(mover("player").resize and mover("party").resize and mover("boss").resize and mover("player").onMove,
    "resize grips on every mover; the player mover tells the groups when it moves")
  local pcfg = ns.profile.frames.player
  local pw0, ph0 = pcfg.width, pcfg.height
  check(NC:SetMoverSize("frames:player", pw0 + 10, ph0 + 4) and pcfg.width == pw0 + 10 and pcfg.height == ph0 + 4,
    "resizing the player mover sets the Frames tab size")
  check(mover("player").labelFn("frames:player"):find((pw0 + 10) .. "x" .. (ph0 + 4), 1, true), "mover label shows the size")
  NC:SetMoverSize("frames:player", 10000, 1)
  check(pcfg.width == 500 and pcfg.height == 12, "mover resize keeps to the slider ranges: " .. pcfg.width .. "x" .. pcfg.height)
  pcfg.width, pcfg.height = pw0, ph0
  ns.Frames.Refresh("player")
  NC:ResetMover("frames:player")
  check(ns.profile.nyteMovers["frames:player"] == nil, "player mover back on its default")
  -- resizing the dragged party block: wider cells, the bottom-right corner stays
  SlashCmdList.NYTEFRAMES("unlock")
  local anc = ns.Movers.Anchor("party")
  local ax0, ay0 = ctr(anc)
  drag("party", ax0 - 100, ay0)
  local cx0, cy0 = ctr(anc)
  local br0x, br0y = cx0 + anc:GetWidth() / 2, cy0 - anc:GetHeight() / 2
  local pcw = pc.width
  NC:SetMoverSize("frames:party", anc:GetWidth() + 30, anc:GetHeight())
  check(pc.width == pcw + 30, "resizing the party block sets the cell width: " .. pc.width)
  local cx1, cy1 = ctr(anc)
  check(math.abs(cx1 + anc:GetWidth() / 2 - br0x) < 1 and math.abs(cy1 - anc:GetHeight() / 2 - br0y) < 1,
    "the party block's bottom-right corner stays put")
  check(ns.profile.nyteMovers["frames:party"].point == "BOTTOMRIGHT", "party position saved by its bottom-right corner")
  pc.width = pcw
  ns.Frames.Refresh("party")
  NC:ResetMover("frames:party")
  -- party on its default follows a dragged player frame live
  local po, pao = mover("player").overlay, mover("party").overlay
  mover("player").onMove("frames:player", 0, 0, "CENTER", true)
  check(pao._anchors.BOTTOMRIGHT and pao._anchors.BOTTOMRIGHT.rel == po, "while dragging, the party mover follows the player mover")
  drag("player", -350, -300)
  partyOnPlayer("party after the player was dropped")
  check(pao._anchors.CENTER and pao._anchors.CENTER.rel == anc, "after the drop the party mover sits on its block again")
  NC:ResetMover("frames:player")
  SlashCmdList.NYTEFRAMES("lock")
end

-- M6: raid frames, worked example, roles chain
local RAIDROSTER = {}
function GetRaidRosterInfo(i) local r = RAIDROSTER[i] if r then return r.name, 0, r.sub, 60, r.class, r.class, "", true, false, r.flag end end
local function addRaider(i, name, class, role, sub, flag)
  local u = "raid" .. i
  units[u] = true NAMES[u] = name CLASSES[u] = class ROLES[u] = role
  RAIDROSTER[i] = { name = name, class = class, sub = sub, flag = flag }
end
-- player's group: me + tank, healer, 2 dps
addRaider(1, "Nyte Fyre", "PALADIN", "HEALER", 1) RAID_PLAYER = "raid1"
addRaider(2, "OwnTank", "WARRIOR", "TANK", 1)
addRaider(3, "OwnHeal", "PRIEST", "HEALER", 1)
addRaider(4, "OwnMage", "MAGE", "DAMAGER", 1)
addRaider(5, "OwnRogue", "ROGUE", "DAMAGER", 1)
-- the rest: 3 tanks (one only via the MAINTANK flag), 4 healers, 7 dps
local n = 5
local function add(name, class, role, flag) n = n + 1 addRaider(n, name, class, role, 2 + (n % 3), flag) end
add("T1", "WARRIOR", "TANK") add("T2", "DRUID", "TANK") add("T3", "WARRIOR", "DAMAGER", "MAINTANK")
add("H1", "PRIEST", "HEALER") add("H2", "SHAMAN", "HEALER") add("H3", "DRUID", "HEALER") add("H4", "PALADIN", "HEALER")
for i = 1, 7 do add("D" .. i, (i % 2 == 0) and "MAGE" or "WARLOCK", "DAMAGER") end
inRaid, groupSize = true, n
-- the warrior tanks show Protection talents (the game calls every warrior TANK)
for i = 1, n do
  if CLASSES["raid" .. i] == "WARRIOR" and ROLES["raid" .. i] == "TANK" then
    NyteFramesDB.roleCache = NyteFramesDB.roleCache or {}
    NyteFramesDB.roleCache[UnitGUID("raid" .. i)] = { role = "TANK", t = time(), seq = 0 }
  end
end
fire("GROUP_ROSTER_UPDATE")
runTimers()
local cols = {}
for b, e in pairs(ns.Raid.placed) do
  if e then
    cols[e.column] = cols[e.column] or {}
    cols[e.column][e.slot] = (e.member.role or "?"):sub(1, 1)
    check(not e.member.isPlayer, "player never in a raid column")
    check(watched[b], "placed raid button is watched")
  end
end
local function colStr(c) return table.concat(cols[c] or {}) end
check(colStr(1) == "THDD", "raid col 1 = own group: " .. colStr(1))
check(colStr(2) == "TTTHH", "raid col 2: " .. colStr(2))
check(colStr(3) == "HHDDD", "raid col 3: " .. colStr(3))
check(colStr(4) == "DDDD", "raid col 4: " .. colStr(4))
check(not watched[_G.NyteFrames_Party1], "party frames off in a raid")
-- columns step left from the player frame
local r1 = ns.Raid.buttons[1]
local own = {}
for b, e in pairs(ns.Raid.placed) do if e then own[e.column] = own[e.column] or b end end
check(ctr(own[2]) < ctr(own[1]) and ctr(own[3]) < ctr(own[2]), "columns grow left")
-- wrapping: 2 columns per row puts column 3 above column 1
ns.profile.frames.raid.maxColumnsPerRow = 2
ns.Raid.Apply()
local c3
for b, e in pairs(ns.Raid.placed) do if e and e.column == 3 and e.slot == 1 then c3 = e end end
check(c3 and c3.band == 2 and c3.colFromRight == 0, "column 3 wraps above")
ns.profile.frames.raid.maxColumnsPerRow = 8
-- talents via inspect: an unassigned warrior with 31 points in Protection becomes a tank
add("Inspectme", "WARRIOR", "DAMAGER")
groupSize = n
local realNodes = C_Traits.GetNodeInfo
C_Traits.GetNodeInfo = function(_, id) return { ranksPurchased = (id == 2) and 31 or 0, posX = id * 4500 } end
inspected = {}
ns.Roles.INSPECT_GAP = 0
ns.Raid.Apply()
for _ = 1, 40 do
  ns.Roles.Pump()
  local p = ns.Roles.Pending()
  if not p then break end
  fire("INSPECT_READY", p.guid)
end
C_Traits.GetNodeInfo = realNodes
local found
for _, u in ipairs(inspected) do if NAMES[u] == "Inspectme" then found = u end end
check(found ~= nil, "unknown-role warrior gets inspected")
check(found and NyteFramesDB.roleCache[UnitGUID(found)].role == "TANK", "inspect result (31 Prot) cached by GUID as TANK")
check(#inspected > 0 and not (function() for _, u in ipairs(inspected) do if CLASSES[u] == "MAGE" then return true end end end)(), "pure DPS classes are never inspected")
-- spec swap: a tank-assigned player who swaps to DPS shows as DPS after a re-inspect
ROLES[found] = "TANK"
check(ns.Roles.Get(found) == "TANK", "assigned tank (talents agree)")
C_Traits.GetNodeInfo = function(_, id) return { ranksPurchased = (id == 2) and 31 or 0, posX = 1000 } end
fire("PLAYER_SPECIALIZATION_CHANGED", found)
check(NyteFramesDB.roleCache[UnitGUID(found)] == nil, "a spec swap forgets the old talents")
for _ = 1, 10 do
  ns.Roles.Pump()
  local p = ns.Roles.Pending()
  if not p then break end
  fire("INSPECT_READY", p.guid)
end
C_Traits.GetNodeInfo = realNodes
local swapped, src = ns.Roles.Get(found)
check(swapped == "DAMAGER" and src == "talents", "after the swap the new talents beat the stale TANK role: " .. tostring(swapped))
fire("ROLE_CHANGED_INFORM", NAMES[found], NAMES[found], "DAMAGER", "TANK")
check(ns.Roles.Get(found) == "TANK", "picking a role again wins over older talents")
ROLES[found] = "DAMAGER"
-- picking Damage in the role menu beats an older Tank talent result
NyteFramesDB.roleCache[UnitGUID(found)] = { role = "TANK", t = time() } -- from an earlier session
fire("ROLE_CHANGED_INFORM", NAMES[found], NAMES[found], "TANK", "DAMAGER")
local picked, psrc = ns.Roles.Get(found)
check(picked == "DAMAGER" and psrc == "picked", "a Damage pick beats an old Tank talent result: " .. tostring(picked))
-- the game calls every warrior TANK: without a pick this session it's not trusted
do
  add("Furywar", "WARRIOR", "TANK")
  groupSize = n
  local fw = "raid" .. n
  local r0, s0 = ns.Roles.Get(fw)
  check(r0 == "DAMAGER", "a warrior's default TANK role isn't trusted on its own: " .. tostring(r0) .. " " .. tostring(s0))
  NyteFramesDB.roleCache[UnitGUID(fw)] = { role = "DAMAGER", t = time(), seq = 999 }
  local r1, s1 = ns.Roles.Get(fw)
  check(r1 == "DAMAGER" and s1 == "talents", "Fury talents beat the game's default TANK: " .. tostring(r1))
  NyteFramesDB.roleCache[UnitGUID(fw)] = { role = "TANK", t = time(), seq = 999 }
  check(ns.Roles.Get(fw) == "TANK", "Protection talents: tank")
  NyteFramesDB.roleCache[UnitGUID(fw)] = { role = "DAMAGER", t = time(), seq = 1 }
  fire("ROLE_CHANGED_INFORM", "Furywar", "Furywar", "NONE", "TANK")
  local r2, s2 = ns.Roles.Get(fw)
  check(r2 == "TANK" and s2 == "picked", "a warrior who picks Tank this session is a tank: " .. tostring(r2))
end
-- an old-session result gets re-checked once
local q0 = #inspected
add("Respecced", "WARRIOR", "DAMAGER")
groupSize = n
local other = "raid" .. n
if other then
  NyteFramesDB.roleCache[UnitGUID(other)] = { role = "TANK", t = time() }
  ns.Roles.Get(other)
  local hit = false
  for _ = 1, 60 do
    ns.Roles.Pump()
    local p = ns.Roles.Pending()
    if not p then break end
    if p.guid == UnitGUID(other) then hit = true end
    fire("INSPECT_READY", p.guid)
  end
  check(hit, "an old cached result is re-inspected this session")
end
-- /nf role refresh queues everyone
SlashCmdList.NYTEFRAMES("role refresh")
check(ns.Roles.Pending() ~= nil or (function() ns.Roles.Pump() return ns.Roles.Pending() ~= nil end)(), "/nf role refresh starts re-inspecting")
for _ = 1, 60 do
  local p = ns.Roles.Pending()
  if p then fire("INSPECT_READY", p.guid) end
  ns.Roles.Pump()
  if not ns.Roles.Pending() then break end
end
-- manual override via /nf role
SlashCmdList.NYTEFRAMES("role D1 tank")
check(ns.profile.roleOverrides.D1 == "TANK", "/nf role sets override")
SlashCmdList.NYTEFRAMES("role D1 auto")
check(ns.profile.roleOverrides.D1 == nil, "/nf role auto clears it")
check(_G.NyteFrames_Raid1._attr["shift-type2"] == "nfRoleMenu", "shift-right-click opens the role menu")
-- in a raid, unlock previews the raid block
SlashCmdList.NYTEFRAMES("unlock")
check(ns.Movers.previewMode == "raid" and shown("raid"), "raid mover in a raid")
check(not shown("party"), "party mover hidden in raid mode")
SlashCmdList.NYTEFRAMES("lock")
inRaid = false
SlashCmdList.NYTEFRAMES("unlock")
check(ns.Movers.previewMode == "party" and shown("party"), "solo unlock previews party")
SlashCmdList.NYTEFRAMES("unlock raid")
local nfake = 0
for _, f in ipairs(ns.Movers.fakes) do if f._shown then nfake = nfake + 1 end end
check(ns.Movers.previewMode == "raid" and shown("raid") and not shown("party") and nfake == 24, "/nf unlock raid shows the fake raid: " .. nfake)
SlashCmdList.NYTEFRAMES("lock")

-- settings window: no two controls overlap on any page, columns don't collide
do
  local bad = {}
  for _, page in ipairs(ns.Settings.PAGES) do
    ns.Settings.Show(page.key)
    local P = ns.Settings.placed
    if #P < 6 then bad[#bad + 1] = page.key .. ": only " .. #P .. " controls laid out" end
    for i = 1, #P do
      local a = P[i]
      if a.x < ns.Settings.RIGHT_X and a.right > ns.Settings.RIGHT_X - 4 and a.name ~= "reset+unlock" then
        bad[#bad + 1] = page.key .. ": " .. a.name .. " runs into the right column"
      end
      for j = i + 1, #P do
        local b = P[j]
        local xOver = a.x < b.right and b.x < a.right
        local yOver = a.bottom < b.top and b.bottom < a.top
        if xOver and yOver then bad[#bad + 1] = page.key .. ": " .. a.name .. " overlaps " .. b.name end
      end
    end
  end
  check(#bad == 0, "settings pages have no overlapping controls: " .. table.concat(bad, "; "))
  -- every control on the tab is a NyteCore widget (styled by StyleFrame)
  local W = ns.Settings.widgets
  local notNyte = {}
  for name, w in pairs(W) do
    if name ~= "tabs" and w.kind and not (w.nyteStyle or (w.box and w.box.nyteStyle) or (w.slider and w.slider.nyteStyle)
        or (w.button and w.button.nyteStyle)) then
      notNyte[#notNyte + 1] = name
    end
  end
  check(#notNyte == 0, "settings controls are NyteCore widgets: " .. table.concat(notNyte, ", "))
  check(W.enabled and W.enabled.box.nyteStyle, "per-frame 'replaces the Blizzard frame' toggle kept")
  ns.Settings.Show("player")
  W.enabled._scripts.OnClick(W.enabled)
  check(ns.profile.frames.player.enabled == false, "turning a frame off saves it")
  W.enabled._scripts.OnClick(W.enabled)
  check(ns.profile.frames.player.enabled == true, "and back on")
  ns.Settings.Show("party")
  check(not ns.Settings.widgets.hlOn:IsShown(), "debuff highlight section starts collapsed")
  W.hlToggle._scripts.OnClick(W.hlToggle)
  check(ns.Settings.widgets.hlOn:IsShown() and ns.Settings.widgets.hlOn._shown, "it opens")
  W.hlToggle._scripts.OnClick(W.hlToggle)
  ns.Settings.Toggle()
  check(not _G.NyteCoreSettings._shown, "/nf toggles the window closed")
  SlashCmdList.NYTECORE("")
  check(_G.NyteCoreSettings._shown and ns.NC.ui.settings.tab == "frames", "/nyte opens it on the last tab")
  ns.NC:CloseSettings()
end

-- M7: Blizzard aura bridge, overlays, cast bars
inRaid, groupSize, inGroup = false, 2, true
fire("GROUP_ROSTER_UPDATE")
runTimers() runTimers()
local pbtn
for _, b in ipairs(ns.Party.buttons) do if b.unit == "party1" and ns.Party.placed[b] then pbtn = b end end
check(pbtn ~= nil, "party1 has a Nyte button")
local function anchorFor(owner) for id, a in pairs(ANCHORS) do if a.parent._owner == owner then return a, id end end end
local pa = anchorFor(pbtn)
check(pa and pa.isContainer and pa.unitToken == "party1", "party button is a container aura anchor for its unit")
check(pa.parent._attr["max-debuffs"] == 3 and pa.parent._attr["ignore-buffs"] == true, "party: 3 debuffs, buffs off (our settings)")
check(pa.parent._attr["aura-organization-type"] == 2, "Blizzard's own aura settings copied")
-- debuff highlight (Blizzard-drawn, works in combat)
local pat = pa.parent._attr
check(pat["dispel-indicator-option"] == 2 and pat["dispel-indicator-overlay-type"] == 0,
  "party: highlight debuffs I can dispel, in the debuff's color (default)")
check(pat["max-dispel-debuffs"] == 4, "dispel slots use Blizzard's own count (safe size)")
check(pat["display-larger-role-specific-debuffs"] == true and pat["display-only-dispellable-debuffs"] == false,
  "bigger boss debuffs on, all debuffs shown (defaults)")
local hlCfg = ns.profile.frames.party
hlCfg.overlays.dispelMode, hlCfg.overlays.dispelColor, hlCfg.overlays.dispelPulse = "all", "black", true
hlCfg.auras.onlyDispellable = true
ns.AuraBridge.MapGroup() runTimers()
local pat2 = anchorFor(pbtn).parent._attr
check(pat2["dispel-indicator-option"] == 1 and pat2["dispel-indicator-overlay-type"] == 1
  and pat2["dispel-indicator-overlay-animation"] == true and pat2["display-only-dispellable-debuffs"] == true,
  "highlight options reach Blizzard: any type, dark, pulse, only dispellable")
hlCfg.overlays.dispelHighlight = false
ns.AuraBridge.MapGroup() runTimers()
local pat3 = anchorFor(pbtn).parent._attr
check(pat3["dispel-indicator-option"] == 0 and pat3["max-dispel-debuffs"] == 0, "highlight off: Blizzard draws none")
hlCfg.overlays.dispelHighlight, hlCfg.overlays.dispelMode, hlCfg.overlays.dispelColor = true, "mine", "debuff"
hlCfg.overlays.dispelPulse, hlCfg.auras.onlyDispellable = false, false
ns.AuraBridge.MapGroup() runTimers()
local tStripAttr
for _, a in pairs(ANCHORS) do if a.unitToken == "target" then tStripAttr = a.parent._attr end end
check(tStripAttr and tStripAttr["dispel-indicator-option"] == 0, "no dispel tint on the target's icon strip")
check(pa.parent._attr["update-settings"] ~= nil, "settings update signalled")
-- target strip under the frame
local tb = _G.NyteFrames_target
local ta = nil
for _, a in pairs(ANCHORS) do if a.unitToken == "target" then ta = a end end
check(ta and ta.parent ~= tb and ta.parent._attr["max-buffs"] == 16, "target auras on a strip under the target frame")
local pl = nil
for _, a in pairs(ANCHORS) do if a.unitToken == "player" then pl = a end end
check(pl == nil, "player auras off by default (Blizzard buff bar shows them)")
local tick0 = ta.parent._attr["update-settings"]
fire("PLAYER_TARGET_CHANGED")
check(ta.parent._attr["update-settings"] ~= tick0, "a target swap makes Blizzard re-read the target strip (no stale icons)")
-- hybrid buffs: Nyte draws every buff out of combat, Blizzard's in combat
local AB = ns.AuraBridge
fire("PLAYER_REGEN_ENABLED") -- an earlier block left the addon in combat
AURAS = { target = {
  { auraInstanceID = 11, icon = 135964, applications = 1, duration = 3600, expirationTime = 4000, sourceUnit = "party1" },
  { auraInstanceID = 12, icon = 135906, applications = 3, duration = 0, expirationTime = 0, sourceUnit = "target" },
  { auraInstanceID = 13, icon = secret(135907), applications = secret(2), duration = secret(5), expirationTime = secret(9) },
} }
AB.OnAura("target")
local trow = AB.rows.target
check(trow and trow.count == 3 and trow._shown, "out of combat Nyte shows every target buff (others' and self-only too)")
check(trow.icons[2].count._text == "3" and trow.icons[1].count._text == "", "stack counts only above 1")
check(ta.parent._attr["ignore-buffs"] == true and ta.parent._attr["max-buffs"] == 16, "Blizzard skips buffs while Nyte draws them (max-buffs never changes)")
local stripY = ta.parent._owner._anchors and ta.parent._owner._anchors.TOPLEFT
check(stripY ~= nil, "debuff strip re-placed under the buff row")
fire("PLAYER_REGEN_DISABLED")
inCombat = true
AB.OnAura("target")
check(not trow._shown and ta.parent._attr["ignore-buffs"] == false and ta.parent._attr["max-buffs"] == 16,
  "in combat the row hides and Blizzard's buffs come back")
inCombat = false
fire("PLAYER_REGEN_ENABLED")
check(trow._shown and trow.count == 3 and ta.parent._attr["ignore-buffs"] == true, "after combat Nyte's row returns")
AURAS.target = {}
fire("PLAYER_TARGET_CHANGED")
check(not trow._shown and trow.count == 0, "a target with no buffs empties the row")
AURAS = nil
-- re-sort moves the anchor with the unit
local before = ANCHOR_N
ns.profile.roleOverrides["Zed Pal"] = "TANK" fire("GROUP_ROSTER_UPDATE") runTimers() runTimers()
ns.profile.roleOverrides["Zed Pal"] = nil
local pa2 = anchorFor(pbtn)
check(pa2 and pa2.unitToken == pbtn.unit, "after a re-sort the anchor follows the button's new unit")
check(not ANCHOR_REUSED, "each anchor gets a fresh holder frame (no quick reuse)")
local function overReserved()
  for _, a in pairs(ANCHORS) do
    local at = a.parent._attr
    if (at["max-buffs"] or 0) > (a.reserved.buffs or 0) or (at["max-debuffs"] or 0) > (a.reserved.debuffs or 0) then return true end
  end
  return false
end
check(not overReserved(), "no live anchor asks for more icons than Blizzard set aside")
local tStrip = ta.parent._owner
local tHolder = ns.AuraBridge.HolderOf(tStrip)
ns.profile.frames.target.auras.max = 8
ns.AuraBridge.LayoutTarget()
local tHolder2 = ns.AuraBridge.HolderOf(tStrip)
check(tHolder2 ~= tHolder and tHolder2._attr["max-debuffs"] == 8, "changing the icon count makes a new holder")
check(tHolder._attr["max-debuffs"] == 16, "the old holder's limits were never changed")
check(not overReserved(), "still within reserved icons after a settings change")
ns.profile.frames.target.auras.max = 16
ns.AuraBridge.LayoutTarget()
ns.AuraBridge.Report()
-- latency zone on the player cast bar
do
  local pcb = ns.Frames.byKey.player.castBar
  check(pcb and pcb.latency, "player cast bar has a latency zone")
  function GetNetStats() return 0, 0, 40, 150 end
  CASTING.player = { name = "Flash of Light", startMS = 10000, endMS = 11500 }
  ns.CastBar.Start(pcb)
  check(pcb.latency._shown and math.abs(pcb.latencyWidth - pcb.barWidth * 150 / 1500) < 0.01,
    "150ms lag on a 1.5s cast = a tenth of the bar, from world latency")
  check(pcb.latency._anchors.TOPRIGHT and pcb.latency._anchors.TOPRIGHT.rel == pcb.latencyLayer,
    "zone sits at the end of the cast, on its own layer")
  ns.profile.frames.player.castLatency = false
  ns.CastBar.Start(pcb)
  check(not pcb.latency._shown, "latency zone can be turned off")
  ns.profile.frames.player.castLatency = true
  CASTING.player = { name = secret("x"), startMS = secret(1), endMS = secret(2) }
  ns.CastBar.Start(pcb)
  check(not pcb.latency._shown, "secret cast times: no zone, no error")
  CASTING.player = nil
  GetNetStats = nil
  ns.CastBar.Start(pcb)
  local tcb = ns.Frames.byKey.target.castBar
  check(tcb and tcb.latency == nil, "only the player's cast bar gets one")
  -- channel ticks: positions in seconds after the bar's right edge
  local function shownTicks()
    local xs = {}
    for _, m in ipairs(pcb.ticks) do if m._shown then xs[#xs + 1] = -m._anchors.TOPRIGHT.x end end
    return xs
  end
  local function ticksAt(span, want, msg)
    local xs, ok = shownTicks(), true
    for i, sec in ipairs(want) do
      if not xs[i] or math.abs(xs[i] - pcb.barWidth * sec / span) > 1.01 then ok = false end
    end
    check(ok and #xs == #want, msg .. ": " .. #xs .. " lines at " .. table.concat(xs, ", "))
  end
  local function channel(name, id, s0, s1, event)
    CHANNEL.player = { name = name, startMS = s0, endMS = s1, id = id }
    fire(event or "UNIT_SPELLCAST_CHANNEL_START", "player", nil, id)
    ns.CastBar.Start(pcb, event or "UNIT_SPELLCAST_CHANNEL_START")
  end
  channel("Arcane Missiles", 5143, 20000, 23000)
  ticksAt(3, { 1, 2, 3 }, "Arcane Missiles rank 1: 3 missiles")
  channel("Arcane Missiles", 5144, 30000, 34000)
  ticksAt(4, { 1, 2, 3, 4 }, "Arcane Missiles rank 2: 4 missiles")
  -- pushed back 1 s: same length, the start moves earlier; the 4th missile is lost
  channel("Arcane Missiles", 5144, 29000, 33000, "UNIT_SPELLCAST_CHANNEL_UPDATE")
  ticksAt(4, { 2, 3, 4 }, "rank 2 pushed back 1 s: 3 missiles, lines moved with the bar")
  channel("Arcane Missiles", 5144, 28500, 32500, "UNIT_SPELLCAST_CHANNEL_UPDATE")
  ticksAt(4, { 2.5, 3.5 }, "pushed back again: counted from the real start")
  ns.CastBar.Start(pcb) -- a settings change mid-channel
  ticksAt(4, { 2.5, 3.5 }, "a re-read without an event keeps the schedule")
  channel("Arcane Missiles", 5144, 32500, 36500)
  ticksAt(4, { 1, 2, 3, 4 }, "recast right away: a fresh schedule")
  channel("Arcane Missiles", 8417, 40000, 45000)
  ticksAt(5, { 1, 2, 3, 4, 5 }, "Arcane Missiles rank 5: 5 missiles")
  -- a talent resists the pushback: the times don't change, nor do the lines
  channel("Arcane Missiles", 8417, 40000, 45000, "UNIT_SPELLCAST_CHANNEL_UPDATE")
  ticksAt(5, { 1, 2, 3, 4, 5 }, "resisted pushback: nothing moves")
  -- Missile Barrage: half the length, a missile every 0.5 s
  channel("Arcane Missiles", 5144, 50000, 52000)
  ticksAt(2, { 0.5, 1, 1.5, 2 }, "rank 2 with Missile Barrage: still 4 missiles")
  channel("Arcane Missiles", 5144, 49500, 51500, "UNIT_SPELLCAST_CHANNEL_UPDATE")
  ticksAt(2, { 1, 1.5, 2 }, "Missile Barrage pushed back 0.5 s: one missile lost")
  channel("Arcane Missiles", 8417, 60000, 62500)
  ticksAt(2.5, { 0.5, 1, 1.5, 2, 2.5 }, "rank 5 with Missile Barrage: 5 missiles")
  channel("Arcane Missiles", 8417, 70000, 76000)
  ticksAt(6, { 1, 2, 3, 4, 5, 6 }, "a longer channel (+1 s bonus): one more missile")
  channel("Arcane Missiles", 8417, 40000, 45000)
  -- if a client shortens the channel instead, the schedule still holds
  channel("Arcane Missiles", 8417, 40000, 43500, "UNIT_SPELLCAST_CHANNEL_UPDATE")
  ticksAt(3.5, { 1, 2, 3 }, "a shorter channel: the late ticks drop off")
  for _, t in ipairs({ { "Blizzard", 6141, 8, 8 }, { "Drain Life", 699, 5, 5 }, { "Drain Mana", 6226, 5, 5 },
      { "Drain Soul", 11675, 15, 5 }, { "Health Funnel", 3698, 10, 10 }, { "Hellfire", 11683, 15, 15 },
      { "Rain of Fire", 6219, 8, 4 }, { "Wrack", 1316697, 6, 6 }, { "Mind Flay", 17311, 3, 3 }, { "Starshards", 19296, 6, 6 },
      { "Tranquility", 8918, 10, 5 }, { "Hurricane", 17401, 10, 10 }, { "Volley", 14294, 6, 6 }, { "Mend Pet", 3111, 5, 5 } }) do
    channel(t[1], t[2], 0, t[3] * 1000)
    check(#shownTicks() == t[4], t[1] .. ": " .. t[4] .. " ticks, got " .. #shownTicks())
  end
  channel("Evocation", 12051, 0, 8000)
  check(#shownTicks() == 0, "Evocation: no lines (mana regeneration has its own clock)")
  channel("Mind Flay", 15407, 0, 3000)
  ns.profile.frames.player.castTicks = false
  ns.CastBar.Start(pcb)
  check(#shownTicks() == 0, "channel ticks can be turned off")
  ns.profile.frames.player.castTicks = true
  CHANNEL.player = { name = "Mind Control", startMS = 0, endMS = 3000, id = 605 }
  ns.CastBar.Start(pcb)
  check(#shownTicks() == 0, "a channel without ticks: no marks")
  CHANNEL.player = { name = secret("x"), startMS = secret(1), endMS = secret(2), id = secret(5143) }
  ns.CastBar.Start(pcb)
  check(#shownTicks() == 0, "secret channel info: no marks, no error")
  CHANNEL.player = { name = "Arcane Missiles", startMS = 20000, endMS = 25000, id = 8417 }
  ns.CastBar.Start(pcb)
  CHANNEL.player = nil
  CASTING.player = { name = "Frostbolt", startMS = 0, endMS = 2500 }
  ns.CastBar.Start(pcb)
  check(#shownTicks() == 0, "a normal cast after a channel: marks gone")
  CASTING.player = nil
  ns.CastBar.Start(pcb)
  check(tcb.ticks == nil, "only the player's cast bar gets channel ticks")
end
-- border thickness + name colors
do
  local pb3 = ns.Frames.byKey.player
  check(pb3.borders[1]._h == 2 and pb3.borders[3]._w == 2, "border is 2px by default")
  ns.profile.general.borderSize = 3
  ns.UnitButton.Layout(pb3)
  check(pb3.borders[2]._h == 3 and pb3.borders[4]._w == 3, "border follows the setting")
  ns.profile.general.borderSize = 9
  check(ns.UnitButton.BorderSize() == 4, "border is clamped to 4")
  ns.profile.general.borderSize = 2
  ns.UnitButton.Layout(pb3)
  for _, c in ipairs({ { "black", 0, 0, 0 }, { "gold", 1, 0.82, 0.25 }, { "gray", 0.75, 0.75, 0.75 } }) do
    ns.profile.frames.player.nameColor = c[1]
    ns.UnitButton.UpdateColors(pb3)
    local t = pb3.nameText._textColor
    check(t and t[1] == c[2] and t[2] == c[3] and t[3] == c[4], "name color " .. c[1])
  end
  ns.profile.frames.player.nameColor = "white"
  ns.UnitButton.UpdateColors(pb3)
  local okImp = ns.ImportExport.ValidateProfile
  check(ns.DB.DEFAULTS.general.borderSize == 2, "borderSize is a saved, importable setting")
end
-- mana ticks: found by timing power events, never by reading mana
do
  local MT = ns.ManaTicks
  local pb2 = ns.Frames.byKey.player
  local clock = 500
  MT.Now = function() return clock end
  local function power() MT.OnEvent("UNIT_POWER_UPDATE", "player", "MANA") end
  check(pb2.manaTick and pb2.fiveRule and pb2.manaCost, "player power bar has tick spark, 5s spark and cost shade")
  check(pb2.manaTick.move._dur == 2 and pb2.manaTick.move._offset ~= nil, "tick spark sweeps the bar every 2s")
  check(pb2.manaTick.move._offset == pb2:GetWidth() - 2 * ns.UnitButton.BorderSize(), "the spark sweeps the full bar width, not the mana fill")
  check(pb2.manaLayer ~= nil and pb2.manaTick._anchors.LEFT.rel == pb2.manaLayer, "spark rides its own layer over the bar, not the StatusBar")
  power()                       -- first tick: phase unknown
  check(not MT.state.locked and not pb2.manaTick._shown, "one tick isn't enough to lock the phase")
  clock = 502.05 power()        -- 2s later: locked
  check(MT.state.locked and pb2.manaTick._shown and pb2.manaTick.ag._playing, "two ticks 2s apart lock it and the spark runs")
  clock = 503 power()           -- a gain between ticks (potion): ignored
  check(MT.state.locked and MT.state.lastTick == 502.05, "an extra gain between ticks keeps the phase")
  -- casting a 50-mana spell (max 100) shades half the bar from the fill's edge
  C_Spell.GetSpellPowerCost = function() return { { type = 0, cost = 50 } } end
  clock = 503.5
  MT.OnEvent("UNIT_SPELLCAST_START", "player", "guid", 635)
  local bw = pb2:GetWidth() - 2 * ns.UnitButton.BorderSize()
  check(pb2.manaCost._shown and math.abs((pb2.manaCost._w or 0) - bw / 2) < 0.01, "cast cost shades the right share of the bar")
  check(pb2.manaCost._anchors.TOPRIGHT and pb2.manaCost._anchors.TOPRIGHT.rel == pb2.power:GetStatusBarTexture(), "cost shade ends at the mana fill's edge")
  clock = 505
  MT.OnEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 635)
  check(not pb2.manaCost._shown, "cost shade goes when the cast ends")
  check(pb2.fiveRule._shown and pb2.fiveRule.ag._playing and not pb2.manaTick._shown, "a paid cast starts the 5-second rule spark (tick spark waits)")
  clock = 505.2 power()         -- the cast's own cost: not a tick
  check(MT.state.lastTick == 502.05, "the cast's mana cost isn't counted as a tick")
  clock = 510.2
  pb2.fiveRule.ag._scripts.OnFinished()
  check(not pb2.fiveRule._shown and pb2.manaTick._shown, "after 5s the tick spark is back")
  -- free spell: no 5-second rule
  C_Spell.GetSpellPowerCost = function() return {} end
  MT.OnEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 1)
  check(not pb2.fiveRule._shown, "a free spell doesn't start the 5-second rule")
  -- toggles
  ns.profile.frames.player.manaTicks.ticks = false
  MT.Refresh()
  check(not pb2.manaTick._shown, "tick spark can be turned off")
  ns.profile.frames.player.manaTicks.ticks = true
  MT.Refresh()
  check(next(MT.intervals) ~= nil, "tick intervals are recorded for the probe")
  C_Spell.GetSpellPowerCost = nil
  MT.Now = function() return GetTime() end
end
-- status icon: ready check > summon > incoming res
READY, SUMMON, RES = {}, {}, {}
function GetReadyCheckStatus(u) return READY[u] end
function UnitHasIncomingResurrection(u) return RES[u] end
C_IncomingSummon = { IncomingSummonStatus = function(u) return SUMMON[u] or 0 end }
check(pbtn.statusIcon ~= nil and not pbtn.statusIcon._shown, "status icon hidden with nothing going on")
READY.party1 = "waiting"
fire("READY_CHECK", "Nyte Fyre", 30)
check(pbtn.statusKind == "ready:waiting" and pbtn.statusIcon._shown, "ready check: waiting icon")
READY.party1 = "ready"
fire("READY_CHECK_CONFIRM", "party1", true)
check(pbtn.statusKind == "ready:ready", "ready check: ready icon after confirm")
READY.party1 = "waiting"
fire("READY_CHECK_FINISHED")
check(pbtn.statusKind == "ready:notready", "no answer by the end shows not ready")
READY.party1 = nil
runTimers()
check(pbtn.statusKind == nil and not pbtn.statusIcon._shown, "ready check icons clear a few seconds after it ends")
SUMMON.party1 = 1
RES.party1 = true
ns.UnitButton.Dispatch(pbtn, "INCOMING_SUMMON_CHANGED")
check(pbtn.statusKind == "summon:1", "pending summon beats incoming res")
SUMMON.party1 = 0
ns.UnitButton.Dispatch(pbtn, "INCOMING_SUMMON_CHANGED")
check(pbtn.statusKind == "res", "incoming res icon")
RES.party1 = secret(true)
ns.UnitButton.Dispatch(pbtn, "INCOMING_RESURRECT_CHANGED")
check(pbtn.statusKind == nil, "a secret answer shows nothing (no error)")
RES.party1 = true
ns.profile.frames.party.icons.status = false
ns.UnitButton.Dispatch(pbtn, "INCOMING_RESURRECT_CHANGED")
check(not pbtn.statusIcon._shown, "status icon can be turned off")
ns.profile.frames.party.icons.status = true
RES.party1 = nil
ns.UnitButton.Dispatch(pbtn, "INCOMING_RESURRECT_CHANGED")
-- probe: UNIT_AURA payload readability (part A of debuff highlight)
inCombat = true
fire("PLAYER_REGEN_DISABLED")
fire("UNIT_AURA", "party1", { isFullUpdate = false, addedAuras = { { spellId = secret(589), name = secret("Shadow Word: Pain"),
  auraInstanceID = 99, dispelName = secret("Magic"), isHarmful = true } } })
inCombat = false
fire("PLAYER_REGEN_ENABLED")
local pctx
for ctx, units in pairs(NyteFramesProbeDB.agg) do if ctx:find("^combat") and units.partyN and units.partyN["payloadAura.spellId"] then pctx = units.partyN end end
check(pctx and pctx["payloadAura.spellId"].secret == 1 and pctx["payloadAura.auraInstanceID"].ok == 1,
  "probe records which UNIT_AURA payload fields are secret in combat")
check(pctx and pctx["payload.byInstanceID"] and pctx["payload.byInstanceID"].err == 1, "probe tries the instance id lookup (throws in combat here)")
-- threat border
THREAT.party1 = 3
pbtn._scripts.OnEvent(pbtn, "UNIT_THREAT_SITUATION_UPDATE")
check(pbtn.borders[1]._color[1] == 1 and pbtn.borders[1]._color[2] == 0, "aggro turns the border red")
THREAT.party1 = nil
-- range fade through the secret boolean
pbtn._scripts.OnEvent(pbtn, "UNIT_IN_RANGE_UPDATE")
check(pbtn._alphaFromBool and pbtn._alphaFromBool[2] == ns.profile.general.rangeAlpha, "secret range -> SetAlphaFromBoolean")
-- target cast bar with secret name / not-interruptible flag
check(tb.castBar ~= nil, "target cast bar exists")
CASTING.target = { name = secret("Shadow Bolt"), notInt = secret(true) }
tb.castBar._scripts.OnEvent(tb.castBar, "UNIT_SPELLCAST_START")
check(tb.castBar._shown and tb.castBar.backdrop._shown, "cast bar and its backdrop show a secret cast")
check(tb.castBar._fill._colorFromBool, "not-interruptible color from the secret flag")
tb.castBar._scripts.OnUpdate(tb.castBar, 0.2)
CASTING.target = nil
tb.castBar._scripts.OnEvent(tb.castBar, "UNIT_SPELLCAST_STOP")
check(not tb.castBar._shown and not tb.castBar.backdrop._shown, "cast bar and its backdrop hide when the cast ends")
check(PlayerCastingBarFrame == nil or PlayerCastingBarFrame._parent == ns.Blizzard.hiddenParent, "Blizzard player cast bar hidden")

-- M8: boss stack above the target column, target swap
check(BossTargetFrameContainer._parent == ns.Blizzard.hiddenParent, "Blizzard boss frames hidden")
local B = ns.Boss.buttons
check(#B == 5 and watched[B[1]] and watched[B[5]], "5 boss buttons with unit watch")
check(B[1].castBar ~= nil, "boss cast bars")
-- preview when no boss exists
SlashCmdList.NYTEFRAMES("unlock")
check(shown("boss") and ns.Movers.bossFakes[1] and ns.Movers.bossFakes[1]._shown, "boss stack mover and preview")
SlashCmdList.NYTEFRAMES("lock")
units.boss1, units.boss2, units.boss3 = true, true, true
TARGET_IS = "boss2"
fire("INSTANCE_ENCOUNTER_ENGAGE_UNIT")
check(ns.Boss.slot[B[1]] == 0 and ns.Boss.slot[B[3]] == 1 and ns.Boss.slot[B[2]] == 2, "targeted boss2 leaves the stack, boss3 moves down")
check(B[2]._alpha == ns.Boss.FADED and B[1]._alpha == 1, "targeted boss faded")
local _, b1y = ctr(B[1])
local _, b3y = ctr(B[3])
check(b1y < b3y, "stack grows up")
local _, tttY = ctr(ns.Frames.byKey.targettargettarget)
local tttTop = tttY + ns.profile.frames.targettargettarget.height / 2
check(b1y - ns.profile.frames.boss.height / 2 > tttTop, "stack sits above the ToT column")
-- in combat: only the fade changes
inCombat = true
TARGET_IS = "boss3"
fire("PLAYER_TARGET_CHANGED")
check(B[3]._alpha == ns.Boss.FADED and B[2]._alpha == 1, "combat swap = fade")
check(ns.Boss.slot[B[3]] == 1, "no re-pack in combat")
inCombat = false
fire("PLAYER_REGEN_ENABLED")
check(ns.Boss.slot[B[2]] == 1 and ns.Boss.slot[B[3]] == 2, "re-packed after combat")
units.boss1, units.boss2, units.boss3, TARGET_IS = nil, nil, nil, nil

-- M9: import/export + profiles
do
  local IE, DB = ns.ImportExport, ns.DB
  local LS, LD = LibStub("LibSerialize"), LibStub("LibDeflate")
  local function pack(payload, prefix)
    return (prefix or "NYTEFRAMES1:") .. LD:EncodeForPrint(LD:CompressDeflate(LS:Serialize(payload)))
  end
  ns.profile.roleOverrides = { Tanky = "TANK" }
  ns.profile.frames.player.width = 222
  ns.profile.nyteMovers = ns.profile.nyteMovers or {}
  ns.profile.nyteMovers["frames:target"] = { x = 311, y = -150 }
  local s = IE.Export(false)
  check(type(s) == "string" and s:find("^NYTE1:%x+:") ~= nil, "export is a NyteCore string (NYTE1:<checksum>:...)")
  local raw, kind = ns.NC:Import(s, "NyteFrames")
  check(raw and kind == "NyteFrames" and raw.frames.player.width == 222, "NyteCore reads it as Nyte Frames' profile")
  local r, err = IE.Decode(s)
  check(r ~= nil, "own export decodes: " .. tostring(err))
  check(r and r.profile.frames.player.width == 222, "round trip keeps sizes")
  check(r and r.profile.nyteMovers and r.profile.nyteMovers["frames:target"].x == 311, "round trip keeps mover positions")
  ns.profile.nyteMovers["frames:boss"] = { x = 12, y = 34, point = "BOTTOMLEFT" }
  local rp = IE.Decode(IE.Export(false))
  check(rp and rp.profile.nyteMovers["frames:boss"].point == "BOTTOMLEFT", "round trip keeps a mover's anchor point")
  ns.profile.nyteMovers["frames:boss"] = nil
  check(r and next(r.profile.roleOverrides) == nil and not r.hasRoles, "role overrides left out unless asked")
  local r2 = IE.Decode("  " .. IE.Export(true):gsub("(.)", "%1", 1) .. "\n")
  check(r2 and r2.hasRoles and r2.profile.roleOverrides.Tanky == "TANK", "role overrides exported when asked; whitespace ignored")
  local r2b = IE.Decode(ns.NC.dbs.NyteFrames.ExportProfile(ns.NC.dbs.NyteFrames))
  check(r2b and r2b.profile.frames.player.width == 222, "a Nyte UI Profiles tab export imports here too")

  ns.profile.frames.party.offset.x = -37
  ns.profile.layout.showGrid = true
  local exact = IE.Decode(IE.Export(true))
  check(exact and IE.Diff(exact) == 0, "export -> import is exact (no setting lost or changed)")
  ns.profile.layout.showGrid = false

  -- rejects with a clean message, and nothing changes
  local before = DB.Copy(ns.profile)
  local function rejects(str, needle, msg)
    local ok, res, e = pcall(IE.Decode, str)
    check(ok and res == nil and type(e) == "string" and (not needle or e:find(needle, 1, true)), msg .. ": " .. tostring(e))
  end
  rejects("hello", "isn't a Nyte UI export", "not a settings string")
  rejects("", "paste", "empty paste")
  rejects("NYTE9:00000000:abc", "newer version", "newer NyteCore format rejected")
  rejects(s:sub(1, 40), "damaged", "truncated string rejected")
  rejects(s:sub(1, 20) .. "x" .. s:sub(22), "damaged", "one changed character rejected")
  rejects(ns.NC:Export({ size = 1 }, "NyteBags"), "for NyteBags", "another Nyte addon's string rejected")
  rejects("NYTEFRAMES2:abc", "format 2", "old: newer format rejected")
  rejects("NYTEFRAMES1:abcdef", "damaged", "old: truncated string rejected")
  local badN = DB.Copy(ns.profile) badN.frames.party.width = "wide"
  rejects(ns.NC:Export(badN, "NyteFrames"), "frames.party.width", "new: wrong type rejected with its path")
  local badM = DB.Copy(ns.profile) badM.nyteMovers = { ["frames:player"] = { x = 99999, y = 0 } }
  rejects(ns.NC:Export(badM, "NyteFrames"), "nyteMovers", "new: bad mover position rejected")
  local badS = DB.Copy(ns.profile) badS._schema = DB.SCHEMA + 1
  rejects(ns.NC:Export(badS, "NyteFrames"), "newer Nyte Frames", "new: newer settings version rejected")
  local bad = DB.Copy(ns.profile) bad.frames.party.width = "wide"
  rejects(pack({ addon = "NyteFrames", schema = DB.SCHEMA, profile = bad }), "frames.party.width", "wrong type rejected with its path")
  local bad2 = DB.Copy(ns.profile) bad2.frames.raid.maxColumnsPerRow = 99
  rejects(pack({ addon = "NyteFrames", schema = DB.SCHEMA, profile = bad2 }), "outside", "out-of-range value rejected")
  local bad3 = DB.Copy(ns.profile) bad3.general.textMode = "loud"
  rejects(pack({ addon = "NyteFrames", schema = DB.SCHEMA, profile = bad3 }), "loud", "unknown enum rejected")
  local bad4 = DB.Copy(ns.profile) bad4.frames.target.pos = { x = 0/0, y = 1 }
  rejects(pack({ addon = "NyteFrames", schema = DB.SCHEMA, profile = bad4 }), "pos.x", "NaN position rejected")
  rejects(pack({ addon = "NyteFrames", schema = DB.SCHEMA + 1, profile = {} }), "newer Nyte Frames", "newer schema rejected")
  rejects(pack({ addon = "OtherAddon", schema = 1, profile = {} }), "isn't from Nyte Frames", "other addon rejected")
  check(ns.profile.frames.party.width == before.frames.party.width and ns.profile.general.textMode == before.general.textMode, "failed imports change nothing")

  -- unknown keys ignored, missing keys filled, old schema migrated
  local old = { frames = { player = { width = 300, auras = { buffs = true, debuffs = true } }, gizmo = {} },
    general = { sparkle = true }, _schema = 1 }
  local r3 = IE.Decode(pack({ addon = "NyteFrames", schema = 1, profile = old, name = "Old" }))
  check(r3 and r3.dropped == 2, "unknown keys counted and dropped: " .. tostring(r3 and r3.dropped))
  check(r3 and r3.profile.frames.player.auras.buffs == false, "schema 1 import migrated (player auras off)")
  check(r3 and r3.profile.frames.raid.width == DB.DEFAULTS.frames.raid.width and r3.profile.calibrated, "missing settings filled from defaults, marked calibrated")
  check(r3 and IE.Summary(r3):find("upgraded", 1, true), "preview mentions the upgrade")

  -- apply as new profile, then into current
  local mod = DB.Copy(ns.profile) mod.frames.player.width = 250
  local r4 = IE.Decode(pack({ addon = "NyteFrames", schema = DB.SCHEMA, profile = mod, name = "Shared", hasRoles = false }))
  local total, parts = IE.Diff(r4)
  check(total == 1, "preview diff counts 1 change: " .. tostring(total))
  check(IE.Apply(r4, "new", "Shared"), "apply as new profile")
  check(DB.ProfileName() == "Shared" and ns.profile.frames.player.width == 250, "switched to the imported profile")
  check(ns.profile.roleOverrides.Tanky == "TANK", "own role overrides kept when the string has none")
  check(not IE.Apply(r4, "new", "Shared"), "duplicate profile name refused")
  r4.profile.frames.player.width = 260
  check(IE.Apply(r4, "current") and ns.profile.frames.player.width == 260 and NyteFramesDB.profiles.Shared == ns.profile, "apply into current profile in place")
  inCombat = true
  check(not IE.Apply(r4, "current"), "no import in combat")
  inCombat = false
  runTimers()

  -- profile management
  check(DB.Create("Healer", "Shared") == "Healer" and NyteFramesDB.profiles.Healer.frames.player.width == 260, "copy profile")
  check(DB.Create("Fresh") and NyteFramesDB.profiles.Fresh.frames.player.width == DB.DEFAULTS.frames.player.width, "new profile from defaults")
  check(not DB.Create("Healer"), "create refuses an existing name")
  check(not DB.Create("   "), "create refuses an empty name")
  check(DB.Rename("Shared", "Main") == "Main" and DB.ProfileName() == "Main" and NyteFramesDB.chars[DB.CharKey()] == "Main", "rename the active profile follows the character")
  check(not DB.Delete("Main"), "can't delete the profile in use")
  check(DB.Delete("Fresh") and NyteFramesDB.profiles.Fresh == nil, "delete another profile")
  -- reset re-lays out at once through the db callback (calibrated to the UI size)
  check(DB.Reset("Main") and ns.profile.frames.player.width ~= 260 and ns.profile.calibrated, "reset back to the defaults")
  check(ns.profile.roleOverrides.Tanky == "TANK", "reset keeps role overrides")
  ns.NC.dbs.NyteFrames:ResetProfile()
  check(ns.profile.roleOverrides.Tanky == "TANK", "reset from the Nyte UI Profiles tab keeps role overrides too")

  -- old strings: positions move into NyteCore's movers when applied
  local legacyProf = DB.Copy(ns.profile)
  legacyProf.nyteMovers, legacyProf.positionsVersion = nil, nil
  legacyProf.frames.focus.pos = { point = "CENTER", relPoint = "CENTER", x = 444, y = -99 }
  local r5 = IE.Decode(pack({ addon = "NyteFrames", schema = DB.SCHEMA, profile = legacyProf, name = "OldShare" }))
  check(r5 and r5.legacy and IE.Summary(r5):find("OldShare", 1, true), "old NYTEFRAMES1: string still imports, with its name")
  check(IE.Apply(r5, "current") and ns.profile.nyteMovers["frames:focus"].x == 444, "old string's positions moved into nyteMovers")
  runTimers()

  -- windows (NyteCore's text window)
  local tw = IE.ShowExport()
  check(tw and tw:IsShown() and tw.editBox:GetText():find("^NYTE1:"), "/nf export shows the string in NyteCore's window")
  SlashCmdList.NYTEFRAMES("export roles")
  check(IE.Decode(tw.editBox:GetText()).hasRoles, "/nf export roles includes role overrides")
  SlashCmdList.NYTEFRAMES("import")
  check(tw:IsShown() and tw.accept:IsShown() and tw.editBox:GetText() == "", "/nf import opens an empty paste box")
  tw.editBox:SetText("junk")
  tw.accept._scripts.OnClick(tw.accept)
  check(tw:IsShown() and tw.status:GetText():find("can't import"), "junk shows an error and the window stays")
  local fromFriend = DB.Copy(mod) fromFriend.frames.player.width = 270
  tw.editBox:SetText(ns.NC:Export(fromFriend, "NyteFrames"))
  tw.accept._scripts.OnClick(tw.accept)
  check(tw:IsShown() and tw.editBox:GetText():find("Valid", 1, true) and IE.pending, "Check shows a preview in the window")
  check(ns.profile.frames.player.width ~= 270, "nothing changes before Apply")
  if ns.Movers.V8() then
    check(tw.readOnly and tw.buttons[2]:IsShown(), "build 8: a read-only preview with Apply and Back")
    tw.buttons[2]._scripts.OnClick(tw.buttons[2])
    check(tw:IsShown() and tw.editBox:GetText():find("^NYTE1:") and not tw.buttons[2]:IsShown(), "Back returns to the pasted string")
    tw.accept._scripts.OnClick(tw.accept)
    check(tw.editBox:GetText():find("Valid", 1, true), "Check again shows the preview")
    check(rawget(ns.DB.db, "ImportProfile") == nil and ns.DB.db.validate ~= nil and ns.DB.db.legacyImport ~= nil,
      "build 8: NyteCore runs Nyte Frames' checks (no override)")
  else
    check(rawget(ns.DB.db, "ImportProfile") ~= nil, "older NyteCore: import override on our db")
  end
  tw.accept._scripts.OnClick(tw.accept)
  check(not tw:IsShown() and ns.profile.frames.player.width == 270, "Apply imports into the current profile")
  runTimers()
  -- Nyte UI Profiles tab: Import as new profile runs the same checks
  local ndb = ns.NC.dbs.NyteFrames
  check(select(1, ndb:ImportProfile("junk", "X")) == nil, "Profiles tab import refuses junk")
  check(select(1, ndb:ImportProfile(ns.NC:Export(badN, "NyteFrames"), "X")) == nil and NyteFramesDB.profiles.X == nil,
    "Profiles tab import refuses bad values")
  if ns.Movers.V8() then
    check(select(1, ndb:ImportProfile(ns.NC:Export(badS, "NyteFrames"), "X")) == nil and NyteFramesDB.profiles.X == nil,
      "Profiles tab import refuses a string from a newer version")
  end
  check(ndb:ImportProfile(pack({ addon = "NyteFrames", schema = 1, profile = mod, name = "Old" }), "FromFriend") == "FromFriend"
    and NyteFramesDB.profiles.FromFriend.frames.player.width == 250 and DB.ProfileName() ~= "FromFriend",
    "Profiles tab imports an old string as a new profile without switching")
  check(NyteFramesDB.profiles.FromFriend.roleOverrides.Tanky == "TANK", "own role overrides kept on a new profile")
  DB.Use("FromFriend")
  check(DB.ProfileName() == "FromFriend" and ns.profile.frames.player.width == 250, "switch to the imported profile")
  SlashCmdList.NYTEFRAMES("profile Main")
  check(DB.ProfileName() == "Main", "/nf profile <name> switches")
  runTimers()
  check(type(NyteFramesDB.profiles.Default) == "table", "Default profile still there")
end

-- M10: Blizzard status, focus/pet, perf, event trimming
do
  check(FocusFrame._parent ~= ns.Blizzard.hiddenParent and PetFrame._parent ~= ns.Blizzard.hiddenParent, "focus/pet off by default: Blizzard's stay")
  check(ns.Frames.byKey.focus == nil, "no Nyte focus frame while off")
  local rows = ns.Blizzard.Status()
  local joined = table.concat(rows, "\n")
  check(joined:find("PlayerFrame (Nyte on): |cff9ce070hidden", 1, true) ~= nil, "status: PlayerFrame hidden")
  check(joined:find("FocusFrame (Nyte off)", 1, true) ~= nil, "status lists FocusFrame as Blizzard's")
  -- Blizzard re-parents a hidden frame: the next check hides it again
  PlayerFrame._parent = UIParent
  fire("EDIT_MODE_LAYOUTS_UPDATED") runTimers()
  check(PlayerFrame._parent == ns.Blizzard.hiddenParent, "re-parented Blizzard frame hidden again")
  -- turning focus on spawns it (after reload) and hides FocusFrame
  ns.profile.frames.focus.enabled = true
  ns.Frames.Spawn() ns.Blizzard.Apply() runTimers()
  check(ns.Frames.byKey.focus ~= nil and FocusFrame._parent == ns.Blizzard.hiddenParent, "focus on: Nyte focus frame, Blizzard's hidden")
  ns.profile.frames.pet.enabled = true
  ns.Frames.Spawn() runTimers()
  local pf, pl = ns.Frames.byKey.pet, ns.Frames.byKey.player
  NC:ResetMover("frames:pet")
  local pfx, pfy = ctr(pf)
  local plx, ply = ctr(pl)
  check(math.abs(pfx + pf:GetWidth() / 2 - (plx - pl:GetWidth() / 2)) < 1
    and math.abs(pfy - pf:GetHeight() / 2 - (ply - pl:GetHeight() / 2)) < 1, "pet frame sits flush left of the player frame, clear of the cast bar")
  check(pf.compact, "narrow pet frame: name above the health text")
  local pcf = ns.profile.frames.pet
  local pw, ph = pcf.width, pcf.height
  pcf.width, pcf.height = 150, 30
  ns.Frames.Refresh("pet")
  check(not pf.compact, "wide pet frame: one line again")
  pcf.width, pcf.height = pw, ph
  ns.Frames.Refresh("pet")
  -- hidden buttons skip work; UNIT_FLAGS only redraws on a state change
  local hb
  for _, b in ipairs(ns.Raid.buttons) do if not b._shown then hb = b break end end
  local calls = 0
  local realHealth = ns.UnitButton.UpdateHealth
  ns.UnitButton.Dispatch = (function(orig) return function(...) calls = calls + 1 return orig(...) end end)(ns.UnitButton.Dispatch)
  if hb then hb._scripts.OnEvent(hb, "UNIT_HEALTH") end
  check(hb == nil or calls == 0, "hidden raid button ignores events")
  local pb = ns.Frames.byKey.player
  local full = 0
  local origAll = ns.UnitButton.UpdateAll
  ns.UnitButton.UpdateAll = function(...) full = full + 1 return origAll(...) end
  pb.lastState = nil
  ns.UnitButton.UpdateFlags(pb)
  check(full == 0, "UNIT_FLAGS without a state change does no full redraw")
  pb.lastState = "Dead"
  ns.UnitButton.UpdateFlags(pb)
  check(full == 1, "UNIT_FLAGS after a death/revive redraws")
  ns.UnitButton.UpdateAll = origAll
  check(ns.Overlays.EVENTS.UNIT_HEALTH == nil, "heal/absorb bars don't recompute on every health tick")
  -- heal prediction must hang off the live health fill, not the bar's edge
  local function pinned(btn)
    local a = btn.healPred._anchors or {}
    local fill = btn.health:GetStatusBarTexture()
    return fill ~= nil and a.TOPLEFT and a.TOPLEFT.rel == fill and a.TOPLEFT.rp == "TOPRIGHT"
      and a.BOTTOMLEFT and a.BOTTOMLEFT.rel == fill
      and (btn.absorb._anchors or {}).TOPLEFT and btn.absorb._anchors.TOPLEFT.rel == btn.healPred:GetStatusBarTexture()
  end
  local allPinned = true
  for _, btn in ipairs(ns.UnitButton.all) do if not pinned(btn) then allPinned = false end end
  check(allPinned, "every frame's heal bar starts at the end of its health fill")
  pb.health:SetStatusBarTexture("swap")
  ns.UnitButton.Layout(pb)
  check(pinned(pb), "heal bar re-pins after the health texture is swapped")
  -- profiler
  SlashCmdList.NYTEFRAMES("perf 30")
  check(ns.Perf.on, "/nf perf starts the profiler")
  pb._scripts.OnEvent(pb, "UNIT_HEALTH")
  fire("PLAYER_TARGET_CHANGED")
  SlashCmdList.NYTEFRAMES("perf stop")
  local pr = NyteFramesProbeDB.perf and NyteFramesProbeDB.perf[1]
  check(not ns.Perf.on and pr and pr.calls >= 2, "perf results saved")
  local names = {}
  for _, r in ipairs(pr and pr.rows or {}) do names[r.name] = true end
  check(names["UNIT_HEALTH (player)"] and names.PLAYER_TARGET_CHANGED, "perf rows per event and frame")
  SlashCmdList.NYTEFRAMES("blizzard")
end

-- Masque: our own icons join groups, Blizzard's aura icons don't
do
  local cast = MASQUE.groups["Nyte Frames: Cast Bars"]
  check(cast and #cast.buttons > 0, "cast bar icons are handed to Masque")
  local first = cast and cast.buttons[1]
  check(first and first.regions.Icon and first.btn.nfSkinned == "Cast Bars", "cast icon passes its texture region")
  check(cast and cast.reskins > 0, "cast icons re-skin after layout")
  local buffs = MASQUE.groups["Nyte Frames: Buffs"]
  check(buffs and #buffs.buttons > 0, "buff row icons are handed to Masque")
  local b1 = buffs and buffs.buttons[1]
  check(b1 and b1.regions.Icon and b1.regions.Count and b1.kind == "Buff", "buff icon passes icon/cooldown/count")
  local n = buffs and #buffs.buttons or 0
  ns.Skin.Add("Buffs", b1 and b1.btn, {}, "Buff")
  check(buffs and #buffs.buttons == n, "an icon is only added once")
  -- without Masque nothing breaks
  local real = ns.Skin.Masque
  ns.Skin.Masque, ns.Skin.groups = function() return nil end, {}
  local f = CreateFrame("Frame")
  check(ns.Skin.Add("Buffs", f, {}) == false and not f.nfSkinned, "no Masque: Add is a no-op")
  ns.Skin.Resize(f)
  ns.Skin.Masque = real
end

-- level + Elite / Rare / Boss text on player and target
do
  local UBm = ns.UnitButton
  local tb, pb = ns.Frames.byKey.target, ns.Frames.byKey.player
  local realLevel, realClass = UnitLevel, UnitClassification
  local function plainText(fs) return ((fs._text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
  local function show(level, class)
    UnitLevel = function(u) if u == "target" then return level end return 60 end
    UnitClassification = function(u) if u == "target" then return class end return "normal" end
    UBm.UpdateAll(tb)
    return plainText(tb.levelText)
  end
  check(ns.profile.frames.player.showLevel and ns.profile.frames.target.showLevel, "level text is on for player and target by default")
  check(not ns.profile.frames.party.showLevel and not ns.profile.frames.targettarget.showLevel, "level text is off on small frames")
  check(show(61, "normal") == "61", "regular mob: level only")
  check(show(61, "trivial") == "61" and show(61, "minus") == "61", "trivial / minus mobs get no tag")
  check(show(62, "elite") == "62 Elite", "elite tag")
  check(show(60, "rare") == "60 Rare", "rare tag")
  check(show(60, "rareelite") == "60 Rare Elite", "rare elite tag")
  check(show(-1, "worldboss") == "?? Boss", "boss: skull level and Boss tag")
  check(show(-1, "elite") == "?? Elite", "skull-level elite")
  check(tb.levelText._shown, "target level text is shown")
  -- colors: elite gold, rare silver, boss red, level by difficulty
  show(62, "elite")
  check(tb.levelText._text:find("|cffffd100Elite|r", 1, true), "elite is gold")
  show(60, "rare")
  check(tb.levelText._text:find("|cffc7c7d9Rare|r", 1, true), "rare is silver")
  show(-1, "worldboss")
  check(tb.levelText._text:find("|cffff4040??|r |cffff4040Boss|r", 1, true), "boss level and tag are red")
  GetCreatureDifficultyColor = function(l) return l >= 65 and { r = 1, g = 0.1, b = 0.1 } or { r = 0.25, g = 0.75, b = 0.25 } end
  show(66, "normal")
  check(tb.levelText._text:find("|cffff1a1a66|r", 1, true), "high level colored by difficulty")
  show(55, "normal")
  check(tb.levelText._text:find("|cff40bf4055|r", 1, true), "low level colored by difficulty")
  GetCreatureDifficultyColor = nil
  -- secret values never error; the text just hides
  UnitLevel = function(u) return secret(60) end
  UnitClassification = function(u) return secret("elite") end
  UBm.UpdateAll(tb)
  check(not tb.levelText._shown and not tb.levelBg._shown, "secret level hides the text and plate")
  -- the name moves right of the level text and gets the rest of the width
  UnitLevel, UnitClassification = function() return 62 end, function() return "elite" end
  tb.levelText.GetStringWidth = function() return 40 end
  UBm.UpdateAll(tb)
  local nameW = tb.nameText._w
  check(tb.levelWidth == 48 and nameW == tb.nameMaxW - 48, "name width shrinks by the level text")
  check(tb.levelBg._shown and tb.levelBg._anchors.TOPLEFT.rel == tb.levelText, "dark plate sits behind the level")
  check(tb.levelBg._color[1] == 0 and tb.levelBg._color[2] == 0, "level plate is black")
  check(ns.profile.frames.target.levelPlate == 45 and math.abs(tb.levelBg._color[4] - 0.45) < 1e-9, "plate defaults to 45% opacity")
  ns.profile.frames.target.levelPlate = 80
  UBm.UpdateAll(tb)
  check(math.abs(tb.levelBg._color[4] - 0.8) < 1e-9 and tb.levelBg._shown, "plate opacity follows the setting")
  ns.profile.frames.target.levelPlate = 0
  UBm.UpdateAll(tb)
  check(not tb.levelBg._shown and tb.levelText._shown, "0% hides the plate, keeps the level")
  ns.profile.frames.target.levelPlate = 250
  UBm.UpdateAll(tb)
  check(tb.levelBg._color[4] == 1, "opacity is clamped to 100%")
  ns.profile.frames.target.levelPlate = 45
  UBm.UpdateAll(tb)
  ns.profile.frames.target.showLevel = false
  UBm.Layout(tb)
  check(not tb.levelText._shown and not tb.levelBg._shown and tb.nameText._w == tb.nameMaxW, "turning it off gives the name its width back")
  ns.profile.frames.target.showLevel = true
  tb.levelText.GetStringWidth = nil
  -- events
  UnitLevel = function() return 63 end
  ns.UnitButton.Dispatch(tb, "UNIT_LEVEL")
  check(plainText(tb.levelText) == "63 Elite", "UNIT_LEVEL updates the text")
  UnitClassification = function() return "rare" end
  ns.UnitButton.Dispatch(tb, "UNIT_CLASSIFICATION_CHANGED")
  check(plainText(tb.levelText) == "63 Rare", "UNIT_CLASSIFICATION_CHANGED updates the tag")
  local ev = {}
  for _, e in ipairs(UBm.UNIT_EVENTS) do ev[e] = true end
  check(ev.UNIT_LEVEL and ev.UNIT_CLASSIFICATION_CHANGED, "unit buttons register level / classification events")
  UnitLevel, UnitClassification = realLevel, realClass
  UBm.UpdateAll(pb)
  check(plainText(pb.levelText) == "60", "player shows its level")
  fire("PLAYER_LEVEL_UP", 61)
  UBm.UpdateAll(tb)
  check(plainText(tb.levelText) == "?? Boss", "default mock target is a boss")
end

-- localization: English fallback, a locale file fills L, the template parses
do
  local L = ns.L
  check(L["some string nobody translated"] == "some string nobody translated", "missing translation falls back to English")
  check(ns.NewLocale("deDE") == nil, "other locales' files skip themselves")
  check(ns.NewLocale("enUS") == nil, "English needs no locale file")
  local tpl = readFile(root .. "/Locales/_template.lua")
  local saved = ns.LOCALE
  ns.LOCALE = "xxXX"
  local chunk = loadstring(tpl, "@Locales/_template.lua")
  check(chunk, "translation template is valid Lua")
  if chunk then chunk("NyteFrames", ns) end
  check(rawget(L, "Offline") == "Offline" and rawget(L, "Unlock frames") == "Unlock frames", "template fills every key with itself")
  local n = 0
  for k, v in pairs(L) do
    n = n + 1
    local _, ka = k:gsub("%%[sd]", "")
    local _, va = v:gsub("%%[sd]", "")
    check(ka == va, "placeholders kept: " .. k)
  end
  check(n > 150, "template covers the UI strings (" .. n .. ")")
  -- a real translation shows up in the UI
  rawset(L, "Offline", "Getrennt")
  local printed = {}
  local realPrint = print
  print = function(s) printed[#printed + 1] = s end
  rawset(L, "list Lua errors Nyte Frames caught", "Fehlerliste")
  SlashCmdList.NYTEFRAMES("help")
  print = realPrint
  local found = false
  for _, s in ipairs(printed) do if tostring(s):find("Fehlerliste", 1, true) then found = true end end
  check(found, "slash help uses the translation")
  for k in pairs(L) do rawset(L, k, nil) end
  ns.LOCALE = saved
  check(L["Offline"] == "Offline", "translations cleared after the test")
end

check(#ns.errors == 0, "addon caught errors: " .. table.concat(ns.errors, " | "))
check(#handlerErrors == 0, "errors reached the error handler: " .. table.concat(handlerErrors, " | "))
check(#NyteCore.errors == 0, "NyteCore caught errors: " .. table.concat(NyteCore.errors, " | "))

io.write(string.format("load_spec%s: %s (%d failure(s))\n", NF_TEST_CORE == "build7" and " (NyteCore build 7)" or "", failed == 0 and "ok" or "FAILED", failed))
return failed
