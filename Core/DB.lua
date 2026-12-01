-- DB.lua: defaults, schema migrations, and profiles on NyteCore's NewDB.
--
-- NyteFramesDB (account):   { schema, profiles = { [name] = profile }, chars = { [charKey] = profileName }, global }
-- NyteFramesCharDB (char):  { profileName, backup = <copy of the active profile>, savedAt, data }
-- NyteFramesBackupDB:       copy of both from before the move to NyteCore (never read)
--
-- The per-character backup exists because this client has a known bug where
-- account-wide SavedVariables sometimes fail to load. If the account file
-- comes back empty, NyteCore restores the active profile from the character file.
--
-- DEFAULTS is the single source of truth: profiles are filled from it, and
-- import validation (milestone 9) checks types against it.
local _, NF = ...
local DB = {}
NF.DB = DB

DB.SCHEMA = 2
DB.DEFAULT_PROFILE = "Default"

-- Reference screen the default layout was measured on (author's screenshot).
-- Positions are stored as offsets from UIParent's CENTER in reference pixels
-- and scaled by UIParent height / REF_H the first time a frame is placed;
-- after that, real offsets are saved on drag.
DB.REF_W, DB.REF_H = 1917, 1037

local function frameDefaults(t)
  local base = {
    enabled = true,
    width = 120, height = 40,
    pos = nil,                 -- { point, relPoint, x, y } once placed/dragged
    refPos = { x = 0, y = 0 }, -- center offset in reference pixels
    powerHeightPct = 20,       -- 0 hides the power bar
    textMode = nil,            -- nil = use general.textMode
    nameColor = "white",       -- white | black | gold | gray | class | reaction
    showName = true, showHealthText = true, showPowerText = false,
    showLevel = false,         -- level + Elite / Rare / Boss before the name (player/target/focus/boss)
    levelPlate = 45,           -- opacity % of the dark plate behind the level text (0 = none)
    auras = {
      buffs = true, debuffs = true, max = 8, size = 18, growth = "RIGHT",
      onlyMine = false, hideLong = false, dispellableFirst = false, filter = {},
      bigBossDebuffs = true, onlyDispellable = false,
    },
    castBar = false,
    castLatency = true,        -- player cast bar: red latency zone at the end
    overlays = { healPrediction = true, healMineOnly = false, absorbs = true,
                 threat = true, dispelHighlight = true, dispelMode = "mine", dispelColor = "debuff",
                 dispelPulse = false, dispelBorder = false, rangeFade = false },
    icons = { raidTarget = true, leader = true, role = false, status = true }, -- status: ready check / summon / res
    -- player power bar only: regen tick spark, 5-second rule spark, cast cost shade
    manaTicks = { ticks = true, fiveSecond = true, cost = true },
  }
  for k, v in pairs(t) do base[k] = v end
  return base
end

DB.DEFAULTS = {
  general = {
    textMode = "percent",      -- "number" | "percent" | "both" for every non-player frame
    abbreviate = true,         -- 12.3k / 1.2m
    texture = "Nyte Flat",
    font = "Friz Quadrata TT",
    fontSize = 11,
    rangeAlpha = 0.45,
    smallPowerPct = 10,        -- default split for party/raid
    largePowerPct = 20,        -- default split for player/target
    hideBlizzardCastBar = true,
    blizzardAuras = true,      -- show Blizzard's own aura icons on our frames (works in combat)
    borderSize = 2,            -- frame border thickness (1px lines can vanish at fractional UI scales)
  },
  frames = {
    player = frameDefaults({ width = 195, height = 60, refPos = { x = -271, y = -201 },
      showPowerText = true, showLevel = true, castBar = true,
      auras = { buffs = false, debuffs = false, max = 16, size = 20, growth = "RIGHT",
        onlyMine = false, hideLong = false, dispellableFirst = false, filter = {},
        bigBossDebuffs = true, onlyDispellable = false } }),
    target = frameDefaults({ width = 195, height = 60, refPos = { x = 289, y = -201 },
      castBar = true, showLevel = true, auras = { buffs = true, debuffs = true, max = 16, size = 20, growth = "RIGHT",
        onlyMine = false, hideLong = false, dispellableFirst = false, filter = {},
        bigBossDebuffs = true, onlyDispellable = false } }),
    targettarget = frameDefaults({ width = 120, height = 32, refPos = { x = 287, y = -114 },
      powerHeightPct = 15, auras = { buffs = false, debuffs = false, max = 0, size = 14, growth = "RIGHT",
        onlyMine = false, hideLong = false, dispellableFirst = false, filter = {},
        bigBossDebuffs = true, onlyDispellable = false } }),
    targettargettarget = frameDefaults({ width = 120, height = 32, refPos = { x = 287, y = -78 },
      powerHeightPct = 15, auras = { buffs = false, debuffs = false, max = 0, size = 14, growth = "RIGHT",
        onlyMine = false, hideLong = false, dispellableFirst = false, filter = {},
        bigBossDebuffs = true, onlyDispellable = false } }),
    focus = frameDefaults({ enabled = false, width = 150, height = 40, refPos = { x = 520, y = -201 } }),
    pet = frameDefaults({ enabled = false, width = 120, height = 26, refPos = { x = -271, y = -250 },
      powerHeightPct = 15 }),
    -- party/raid: Blizzard raid-frame scale (~95x45 per member in the reference)
    party = frameDefaults({ width = 95, height = 45, powerHeightPct = 10, spacing = 2,
      showPets = true,           -- hunter / warlock pets left of their owner
      petWidthPct = 50,          -- pet frame width as % of the party frame
      -- shift of the whole group from its spot above the player frame; the
      -- reference screenshot has the group frames ~20px above the player frame
      offset = { x = 0, y = 18 },
      overlays = { healPrediction = true, healMineOnly = false, absorbs = true, threat = true,
                   dispelHighlight = true, dispelMode = "mine", dispelColor = "debuff",
                 dispelPulse = false, dispelBorder = false, rangeFade = true },
      icons = { raidTarget = true, leader = true, role = true, status = true },
      auras = { buffs = false, debuffs = true, max = 3, size = 14, growth = "LEFT",
        onlyMine = false, hideLong = true, dispellableFirst = true, filter = {},
        bigBossDebuffs = true, onlyDispellable = false } }),
    raid = frameDefaults({ width = 95, height = 45, powerHeightPct = 10, spacing = 2,
      offset = { x = 0, y = 18 },
      maxColumnsPerRow = 8,
      overlays = { healPrediction = true, healMineOnly = false, absorbs = true, threat = true,
                   dispelHighlight = true, dispelMode = "mine", dispelColor = "debuff",
                 dispelPulse = false, dispelBorder = false, rangeFade = true },
      icons = { raidTarget = true, leader = true, role = true, status = true },
      auras = { buffs = false, debuffs = true, max = 3, size = 14, growth = "LEFT",
        onlyMine = false, hideLong = true, dispellableFirst = true, filter = {},
        bigBossDebuffs = true, onlyDispellable = false } }),
    boss = frameDefaults({ width = 195, height = 40, spacing = 4, castBar = true,
      offset = { x = 0, y = 0 },
      auras = { buffs = false, debuffs = true, max = 6, size = 16, growth = "RIGHT",
        onlyMine = true, hideLong = false, dispellableFirst = false, filter = {},
        bigBossDebuffs = true, onlyDispellable = false } }),
  },
  roleOverrides = {},          -- [characterName] = "TANK" | "HEALER" | "DAMAGER"
  layout = { grid = 16, showGrid = false, snap = true },
}

---------------------------------------------------------------------------
-- Table helpers
---------------------------------------------------------------------------
local function deepCopy(v)
  if type(v) ~= "table" then return v end
  local t = {}
  for k, x in pairs(v) do t[k] = deepCopy(x) end
  return t
end
DB.Copy = deepCopy

-- Fill missing keys from defaults; drop values whose type no longer matches.
local function fill(dst, defaults)
  for k, dv in pairs(defaults) do
    local v = dst[k]
    if v == nil then
      dst[k] = deepCopy(dv)
    elseif type(dv) == "table" and type(v) == "table" then
      fill(v, dv)
    elseif type(dv) ~= type(v) and dv ~= nil then
      dst[k] = deepCopy(dv)
    end
  end
  return dst
end
DB.Fill = fill

---------------------------------------------------------------------------
-- Migrations: MIGRATIONS[n] upgrades a profile from schema n-1 to n.
---------------------------------------------------------------------------
DB.MIGRATIONS = {
  -- 2: player auras now draw under the player frame; Blizzard's buff bar
  -- already shows them, so start with them off
  [2] = function(profile)
    local a = profile.frames and profile.frames.player and profile.frames.player.auras
    if a then a.buffs, a.debuffs = false, false end
  end,
}

function DB.Migrate(profile, fromSchema)
  local v = tonumber(fromSchema) or 1
  while v < DB.SCHEMA do
    v = v + 1
    local m = DB.MIGRATIONS[v]
    if m then m(profile) end
  end
  profile._schema = DB.SCHEMA
  return profile
end

---------------------------------------------------------------------------
-- Profiles: NyteCore's NewDB on the same files.
--
-- NyteFramesDB / NyteFramesCharDB already have the layout NyteCore uses
-- ({ schema, profiles, chars } and { profileName, backup, savedAt }, the
-- same _schema stamps), so NewDB binds them in place: no profile is
-- converted, renamed or dropped. NyteCore adds `global` and `char.data`,
-- moves the character key from "Name - " (Forever's empty realm) to
-- "Name - server N" (the old entry is read once and left in place), and
-- writes the per-character backup on logout.
--
-- Before the first bind, the old files are copied into NyteFramesBackupDB
-- (its own SavedVariable, never read by the addon). STORE_VERSION numbers
-- the storage format; each step runs once and is recorded, so running the
-- migration again changes nothing.
---------------------------------------------------------------------------
DB.STORE_VERSION = 1 -- 1 = NyteCore NewDB (Nyte Frames 0.19)

-- The NyteCore db object (set in DB.Init).
DB.db = nil

function DB.CharKey()
  if DB.db and DB.db.charKey then return DB.db.charKey end
  return NF.NC and NF.NC.CharKey() or "?"
end
local charKey = DB.CharKey

-- Copies the old saved settings into NyteFramesBackupDB before NyteCore
-- touches them: the account file once, and each character's file the first
-- time that character logs in on the new build. Never overwrites a backup.
function DB.BackupBeforeMigration()
  local bk = NyteFramesBackupDB
  if type(bk) ~= "table" then
    bk = {}
    NyteFramesBackupDB = bk
  end
  bk.note = bk.note or "Copy of Nyte Frames' settings from before it moved to NyteCore (0.19). Not read by the addon."
  bk.chars = type(bk.chars) == "table" and bk.chars or {}
  local acct = NyteFramesDB
  local fromVersion = type(acct) == "table" and tonumber(acct.global and acct.global.nyteFramesStore) or 0
  if bk.account == nil and fromVersion < DB.STORE_VERSION and type(acct) == "table" then
    bk.account = deepCopy(acct)
    bk.takenAt = time and time() or 0
    bk.takenBy = NF.VERSION
  end
  local key = charKey()
  if bk.chars[key] == nil and type(NyteFramesCharDB) == "table" and next(NyteFramesCharDB) ~= nil
      and not (NyteFramesCharDB.data and NyteFramesCharDB.data.nyteFramesStore) then
    bk.chars[key] = deepCopy(NyteFramesCharDB)
  end
end

-- Steps after the bind, by store version. Each one is safe to repeat.
DB.STORE_STEPS = {
  [1] = function(db)
    -- nothing in the profiles changes shape; the step records that this
    -- account and this character are on the NyteCore store
  end,
}

local function runStoreSteps(db)
  local g = db.global
  local v = tonumber(g.nyteFramesStore) or 0
  while v < DB.STORE_VERSION do
    v = v + 1
    local step = DB.STORE_STEPS[v]
    if step then
      local ok, err = pcall(step, db)
      if not ok then NF.Error("store migration " .. v, err) break end
    end
    g.nyteFramesStore = v
  end
  db.char.nyteFramesStore = DB.STORE_VERSION
end

-- Points NF.profile at the db's active profile and repairs values whose type
-- no longer matches the defaults (Nyte Frames always did this; NyteCore's
-- own fill only adds missing keys).
local function adopt(db)
  local p = db.profile
  fill(p, DB.DEFAULTS)
  DB.profile, DB.profileName = p, db.profileName
  NF.profile = p
  DB.keptRoles = p.roleOverrides
end

function DB.Init()
  if DB.db then return DB.db end
  DB.BackupBeforeMigration()
  local db = NF.NC:NewDB("NyteFrames", DB.DEFAULTS, { schema = DB.SCHEMA, migrations = DB.MIGRATIONS })
  DB.db = db
  DB.restoredFromCharacter = db.restoredFromCharacter
  runStoreSteps(db)
  adopt(db)
  db:RegisterCallback(function(_, event)
    if event == "reset" and DB.keptRoles and DB.keptRoles ~= db.profile.roleOverrides then
      -- role overrides are about people, not looks: a reset keeps them
      -- (NyteCore's ResetProfile has no keepOnReset yet)
      db.profile.roleOverrides = DB.keptRoles
    end
    adopt(db)
    if event == "switch" or event == "copy" or event == "reset" then DB.Changed(event) end
  end)
  return db
end

-- Switches this character to profile `name` (created from the defaults if
-- it doesn't exist). The db callback re-lays everything out.
function DB.Use(name)
  local ok, err = DB.db:SetProfile(name)
  if not ok then return nil, err end
  adopt(DB.db)
  return NF.profile
end

function DB.ProfileName() return DB.db and DB.db.profileName or DB.DEFAULT_PROFILE end

-- Sorted profile names.
function DB.List() return DB.db:ListProfiles() end

-- Trimmed name, or nil + message. Names must be new unless allowSame matches.
function DB.ValidName(name, allowSame)
  if type(name) ~= "string" then return nil, NF.L["type a profile name first."] end
  name = name:gsub("^%s+", ""):gsub("%s+$", "")
  if name == "" then return nil, NF.L["type a profile name first."] end
  if #name > 32 then return nil, NF.L["profile names are 32 characters at most."] end
  if NyteFramesDB.profiles[name] and name ~= allowSame then return nil, NF.L["a profile named '%s' already exists."]:format(name) end
  return name
end

-- Replace a profile's contents in place (keeps the table, so NF.profile stays valid).
function DB.Replace(dst, src)
  for k in pairs(dst) do dst[k] = nil end
  for k, v in pairs(src) do dst[k] = v end
  return dst
end

-- New profile from defaults (source nil) or a copy of another profile.
function DB.Create(name, sourceName)
  local n, err = DB.ValidName(name)
  if not n then return nil, err end
  if sourceName and type(NyteFramesDB.profiles[sourceName]) ~= "table" then
    return nil, NF.L["no profile named '%s'."]:format(tostring(sourceName))
  end
  n, err = DB.db:NewProfile(n, sourceName)
  if not n then return nil, err end
  fill(NyteFramesDB.profiles[n], DB.DEFAULTS)
  return n
end

function DB.Rename(old, new)
  if type(NyteFramesDB.profiles[old]) ~= "table" then return nil, NF.L["no profile named '%s'."]:format(tostring(old)) end
  local n, err = DB.ValidName(new, old)
  if not n then return nil, err end
  n, err = DB.db:RenameProfile(old, n)
  if not n then return nil, err end
  DB.profileName = DB.db.profileName
  return n
end

function DB.Delete(name)
  if name == DB.ProfileName() then return nil, NF.L["that's the profile you're using; switch to another one first."] end
  if type(NyteFramesDB.profiles[name]) ~= "table" then return nil, NF.L["no profile named '%s'."]:format(tostring(name)) end
  return DB.db:DeleteProfile(name)
end

-- Back to defaults; role overrides are kept (they're about people, not looks).
-- The active profile re-lays out through the db callback.
function DB.Reset(name)
  name = name or DB.ProfileName()
  local p = NyteFramesDB.profiles[name]
  if type(p) ~= "table" then return nil, NF.L["no profile named '%s'."]:format(tostring(name)) end
  local roles = p.roleOverrides
  local ok, err = DB.db:ResetProfile(name)
  if not ok then return nil, err end
  p.roleOverrides = roles or {}
  if p == NF.profile then DB.keptRoles = p.roleOverrides end
  return true
end

-- After the active profile changed wholesale (switch, import, reset): rescale
-- defaults if needed, re-lay everything out, and offer a reload for the parts
-- that only apply on load (which frames replace Blizzard's).
function DB.Changed(why)
  NF.RunOOC("profile-changed", function()
    if NF.Frames then
      NF.Frames.Calibrate()
      pcall(NF.Frames.Refresh)
      pcall(NF.Frames.UpdateAll)
    end
    if NF.Party then pcall(NF.Party.Apply) end
    if NF.Raid then pcall(NF.Raid.Apply) end
    if NF.Boss then pcall(NF.Boss.Apply) end
    if NF.AuraBridge then pcall(NF.AuraBridge.ScheduleGroup) pcall(NF.AuraBridge.LayoutTarget) end
    if NF.Settings and NF.Settings.RefreshIfShown then NF.Settings.RefreshIfShown() end
    if NF.Blizzard then
      NF.Blizzard.PromptReload("Nyte Frames: settings changed (" .. tostring(why) .. "). Reload the UI so every frame picks them up?")
    end
  end)
end

-- Writes the per-character backup now (NyteCore also does it on logout).
function DB.Backup()
  if DB.db then DB.db:Backup() end
end
