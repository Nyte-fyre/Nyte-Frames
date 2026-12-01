-- Media.lua: LibSharedMedia registration and lookups, and the bridge to
-- NyteCore's style tokens. Every color, texture, font size and border in
-- Nyte Frames' own chrome comes from NyteCore (NF.NC.style) through here,
-- so Nyte Frames looks like every other Nyte addon. NF.NC is set at login,
-- before Media.Init and before any frame is built (Core/Init.lua).
--
-- Game colors (class, reaction, power, threat, debuff type, role letters)
-- stay where they are: they mean something in the game, they aren't chrome.
local _, NF = ...
local Media = {}
NF.Media = Media

local LSM = LibStub and LibStub("LibSharedMedia-3.0", true)
Media.LSM = LSM

local function S() return NF.NC.style end
Media.Style = S

-- The flat bar / backdrop texture (NyteCore's barTexture, WHITE8X8).
function Media.Flat() return S().barTexture end

function Media.Init()
  if LSM then
    LSM:Register("statusbar", "Nyte Flat", Media.Flat())
    LSM:Register("background", "Nyte Flat", Media.Flat())
  end
end

function Media.Texture(name)
  return (LSM and name and LSM:Fetch("statusbar", name, true)) or Media.Flat()
end

-- User-picked LSM font for unit frames; NyteCore's font otherwise.
function Media.Font(name)
  return (LSM and name and LSM:Fetch("font", name, true)) or NF.NC:Font()
end

-- r, g, b, a of a style color; alpha overrides the token's own.
function Media.Color(name, alpha)
  local c = S().colors[name] or S().colors.text
  return c[1], c[2], c[3], alpha or c[4] or 1
end

-- "|cffRRGGBB" for a style color, worked out from the token itself so every
-- token works (style.hex only lists a few).
function Media.Hex(name)
  local r, g, b = Media.Color(name)
  return string.format("|cff%02x%02x%02x", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5),
    math.floor(b * 255 + 0.5))
end

-- text wrapped in a style color: Media.Wrap("textDim", "note")
function Media.Wrap(name, text)
  return Media.Hex(name) .. tostring(text) .. "|r"
end

-- Font size token: "title" / "section" / "small", or nil for body.
local SIZES = { title = "fontSizeTitle", section = "fontSizeSection", small = "fontSizeSmall" }
function Media.Size(token)
  return S()[SIZES[token] or "fontSize"]
end

-- The shared text shadow (NyteCore's StyleFont uses 1, -1 in the border color).
function Media.Shadow(fs)
  fs:SetShadowOffset(1, -1)
  fs:SetShadowColor(Media.Color("border"))
end

-- Outline for small overlay numbers (aura counts, level): the style audit
-- keeps OUTLINE for those, plain shadow everywhere else.
Media.NUMBER_OUTLINE = "OUTLINE"
