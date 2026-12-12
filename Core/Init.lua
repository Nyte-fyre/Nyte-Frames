-- Init.lua: namespace, event bus, slash commands.
local ADDON, NF = ...
NF.ADDON = ADDON
NF.VERSION = "0.19.0"
_G.NyteFrames = NF -- for /dump and other addons; nothing secure reads it

-- Chat prefix in the suite accent (NyteCore's style.hex.accent). Chat can
-- print before NyteCore is ready, so the same accent is the fallback.
local ACCENT_FALLBACK = "ff8a7dff"
function NF.Print(...)
  local parts = {}
  for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
  local hex = NF.NC and NF.NC.style.hex.accent or ACCENT_FALLBACK
  print("|c" .. hex .. "Nyte Frames|r: " .. table.concat(parts, " "))
end

-- Errors the addon caught itself (pcall'd handlers). Shown by /nf errors and
-- kept in the probe DB so a test session reports them even without BugSack.
NF.errors = {}
function NF.Error(where, err)
  local msg = tostring(where) .. ": " .. tostring(err)
  if #NF.errors < 200 then NF.errors[#NF.errors + 1] = msg end
  if NF.Probe and NF.Probe.RecordError then NF.Probe.RecordError(msg) end
end

---------------------------------------------------------------------------
-- Event bus. Every handler runs in pcall so one broken module can't stop
-- the others. Modules subscribe with NF.On(event, fn) and unsubscribe with
-- NF.Off(event, fn).
---------------------------------------------------------------------------
local frame = CreateFrame("Frame")
local handlers = {}
NF.eventFrame = frame

function NF.On(event, fn)
  local list = handlers[event]
  if not list then
    list = {}
    handlers[event] = list
    local ok = pcall(frame.RegisterEvent, frame, event)
    if not ok then
      handlers[event] = nil
      return false
    end
  end
  list[#list + 1] = fn
  return true
end

function NF.Off(event, fn)
  local list = handlers[event]
  if not list then return end
  for i = #list, 1, -1 do
    if list[i] == fn then table.remove(list, i) end
  end
  if #list == 0 then
    handlers[event] = nil
    frame:UnregisterEvent(event)
  end
end

frame:SetScript("OnEvent", function(_, event, ...)
  local list = handlers[event]
  if not list then return end
  local perf = NF.Perf and NF.Perf.on
  local t0 = perf and NF.Perf.Now()
  for i = 1, #list do
    local ok, err = pcall(list[i], event, ...)
    if not ok then NF.Error(event, err) end
  end
  if perf then NF.Perf.Add(event, NF.Perf.Now() - t0) end
end)

---------------------------------------------------------------------------
-- Startup
---------------------------------------------------------------------------
-- NyteCore is embedded in Libs\NyteCore (the newest copy of any Nyte addon
-- runs). It holds its election at PLAYER_LOGIN, so nothing here reads the
-- NyteCore global directly: startup waits for NyteCoreReady and checks the
-- API level this addon was written against. Too old or missing: one chat
-- line, no frames, no events, and Blizzard's frames stay as they are.
NF.NYTECORE_API_NEEDED = 1

-- Turns the addon off for this session. /nf then only repeats the reason.
function NF.Disable(msg)
  NF.disabled = msg
  NF.Print(msg)
  frame:UnregisterAllEvents()
  for k in pairs(handlers) do handlers[k] = nil end
end

local function startup()
  NF.DB.Init() -- settings on NyteCore's NewDB (backs up the old files first)
  NF.Media.Init()
  NF.Settings.Register()
  NF.Compat.Run()
  NF.Probe.Start()
  NF.Roles.Init()
  NF.Movers.Init()
  NF.Frames.Spawn()
  NF.Blizzard.Apply()
end

NF.On("PLAYER_LOGIN", function()
  if type(_G.NyteCoreReady) ~= "function" then
    NF.Disable(NF.L["NyteCore is missing from the Libs folder, so Nyte Frames is off. Reinstall Nyte Frames."])
    return
  end
  _G.NyteCoreReady(function(NC)
    local api = type(NC) == "table" and tonumber(NC.API or NC.version) or 0
    if api < NF.NYTECORE_API_NEEDED then
      NF.Disable(NF.L["needs NyteCore API %d or newer, but the running copy is API %s (build %s), so Nyte Frames is off. Update any Nyte addon to get a newer NyteCore."]
        :format(NF.NYTECORE_API_NEEDED, tostring(api), tostring(type(NC) == "table" and NC.BUILD or "?")))
      return
    end
    NF.NC = NC
    startup()
  end)
end)

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
local commands = {}
NF.commands = commands

-- command, description (descriptions are translated; L is filled after
-- this file loads, so it's looked up when help runs)
NF.HELP = {
  { "/nf", "open the Frames tab of the Nyte UI window (/nyte)" },
  { "/nf unlock | lock", "move frames (the same as /nyte unlock)" },
  { "/nf unlock raid | party", "unlock with the raid block or the party column" },
  { "/nf role [name] tank|healer|dps|auto", "set a role (Shift+right-click a frame too)" },
  { "/nf role refresh", "re-check everyone's talents (after a respec)" },
  { "/nf role check", "your target's role and where it came from" },
  { "/nf probe", "probe status (off unless you turn it on)" },
  { "/nf probe now", "take an out-of-combat snapshot now" },
  { "/nf probe inspect", "inspect your target's talents (role detection test)" },
  { "/nf probe on | off", "start / stop recording (saved; it fills the taint log)" },
  { "/nf probe reset", "clear everything the probe recorded" },
  { "/nf auras", "status of the Blizzard aura icons on Nyte frames" },
  { "/nf errors", "list Lua errors Nyte Frames caught" },
  { "/nf blizzard", "which Blizzard frames are hidden / showing" },
  { "/nf perf [seconds]", "profile Nyte Frames' CPU use (default 60s)" },
  { "/nf profiles", "Nyte UI profiles tab (switch, copy, rename, delete, reset)" },
  { "/nf profile [name]", "show the active profile, or switch to [name]" },
  { "/nf export [roles]", "copy this profile's exact settings as a string ([roles] adds role overrides)" },
  { "/nf import", "paste a settings string, preview it, apply it to this profile" },
}

commands.help = function()
  local L = NF.L
  NF.Print(L["v%s commands:"]:format(NF.VERSION))
  for _, h in ipairs(NF.HELP) do
    print(string.format("  %-20s - %s", h[1], L[h[2]]))
  end
  print(L["Type /reload to save probe data."])
end

commands.config = function() NF.Settings.Toggle() end
-- unlocking is NyteCore's (one set of movers for every Nyte addon);
-- "/nf unlock raid" shows the raid block instead of the party column
commands.unlock = function(rest)
  rest = (rest or ""):lower()
  NF.Movers.Unlock((rest == "raid" or rest == "party") and rest or nil)
end
commands.role = function(rest) NF.RoleMenu.Command(rest) end
commands.auras = function(rest)
  if (rest or ""):lower() == "dump" then NF.AuraBridge.Dump() else NF.AuraBridge.Report() end
end
commands.lock = function() NF.Movers.Lock() end
commands.settings = commands.config

commands.errors = function()
  if #NF.errors == 0 then NF.Print(NF.L["no errors caught this session."]) return end
  NF.Print(NF.L["%d error(s) this session:"]:format(#NF.errors))
  for i = 1, math.min(#NF.errors, 10) do print("  " .. NF.errors[i]) end
end

commands.profile = function(rest)
  rest = (rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if rest ~= "" then
    if not NyteFramesDB.profiles[rest] then
      NF.Print(NF.L["no profile named '%s'."]:format(rest) .. " " .. NF.L["Profiles: %s"]:format(table.concat(NF.DB.List(), ", ")))
      return
    end
    if InCombatLockdown() then NF.Print(NF.L["can't switch profiles in combat."]) return end
    NF.DB.Use(rest) -- the db callback re-lays everything out
    NF.Print(NF.L["now using profile '%s'."]:format(rest))
    return
  end
  NF.Print(NF.L["profile '%s', schema %s"]:format(NF.DB.ProfileName(), tostring(NF.DB.SCHEMA)) ..
    (NF.DB.restoredFromCharacter and (" " .. NF.L["(restored from the per-character backup)"]) or "") ..
    ". " .. NF.L["Profiles: %s"]:format(table.concat(NF.DB.List(), ", ")))
end
commands.profiles = function() NF.NC:OpenSettings("profiles") end
-- strings are NyteCore's (the same as Nyte UI > Profiles > Share); old
-- NYTEFRAMES1: strings still import
commands.export = function(rest)
  NF.ImportExport.ShowExport(((rest or ""):lower():find("role") ~= nil) or nil)
end
commands.import = function() NF.ImportExport.ShowImport() end

commands.perf = function(rest) NF.Perf.Command(rest) end
commands.blizzard = function()
  NF.Print(NF.L["Blizzard frames:"])
  for _, line in ipairs(NF.Blizzard.Status()) do print(line) end
end

commands.probe = function(rest)
  NF.Probe.Command(rest)
end

local function slash(msg)
  if NF.disabled then NF.Print(NF.disabled) return end
  msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
  local cmd, rest = msg:match("^(%S+)%s*(.*)$")
  cmd = cmd and cmd:lower() or "config"
  local fn = commands[cmd] or commands.help
  local ok, err = pcall(fn, rest or "")
  if not ok then
    NF.Error("/nf " .. cmd, err)
    NF.Print(NF.L["that command hit an error: %s"]:format(tostring(err)))
  end
end

SLASH_NYTEFRAMES1 = "/nf"
SLASH_NYTEFRAMES2 = "/nyteframes"
SlashCmdList.NYTEFRAMES = slash
