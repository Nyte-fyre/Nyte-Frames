-- Sorting.lua: roster -> ordered columns for party and raid frames.
-- PURE LUA. No WoW API calls, so tests/sorting_spec.lua can run it offline.
--
-- A member is a table: { key = <unique id>, name = "Name", class = "PRIEST",
--   role = "TANK" | "HEALER" | "DAMAGER" | nil, subgroup = 1..8, isPlayer = bool,
--   index = roster position (raidN / partyN number) }
-- Unknown roles sort as DPS.
--
-- Sort modes (party.sortMode / raid.sortMode):
--   "role"    my group in the first column, everyone else tank / healer / DPS
--   "roleAll" everyone (my group too) tank / healer / DPS
--   "group"   Blizzard's way: one column per group, 1 to 8, in roster order
--   "class"   one or more columns per class, each class starting a new column
-- In a party, "role" and "roleAll" are the same; "group" is party1 to party4.

local _, NF = ...
NF = NF or {}

local Sorting = {}
NF.Sorting = Sorting

Sorting.COLUMN_SIZE = 5
Sorting.ROLE_ORDER = { TANK = 1, HEALER = 2, DAMAGER = 3 }
Sorting.MODES = { role = true, roleAll = true, group = true, class = true }
-- Blizzard's class order (CLASS_SORT_ORDER); classes not listed go last
Sorting.CLASS_ORDER = {}
for i, c in ipairs({ "WARRIOR", "DEATHKNIGHT", "PALADIN", "MONK", "PRIEST", "SHAMAN", "DRUID",
    "ROGUE", "MAGE", "WARLOCK", "HUNTER", "DEMONHUNTER", "EVOKER" }) do
  Sorting.CLASS_ORDER[c] = i
end

local function roleRank(role)
  return Sorting.ROLE_ORDER[role] or 3
end

-- Tank, healer, DPS; then class; then name; then key (always a strict order).
function Sorting.Compare(a, b)
  local ra, rb = roleRank(a.role), roleRank(b.role)
  if ra ~= rb then return ra < rb end
  local ca, cb = a.class or "", b.class or ""
  if ca ~= cb then return ca < cb end
  local na, nb = a.name or "", b.name or ""
  if na ~= nb then return na < nb end
  return tostring(a.key or "") < tostring(b.key or "")
end

local function classRank(c) return Sorting.CLASS_ORDER[c or ""] or 99 end

-- Class (Blizzard's order), then role, then name.
function Sorting.CompareClass(a, b)
  local ca, cb = classRank(a.class), classRank(b.class)
  if ca ~= cb then return ca < cb end
  if (a.class or "") ~= (b.class or "") then return (a.class or "") < (b.class or "") end
  return Sorting.Compare(a, b)
end

-- Roster order (raidN / partyN), then key.
function Sorting.CompareIndex(a, b)
  local ia, ib = tonumber(a.index) or 99, tonumber(b.index) or 99
  if ia ~= ib then return ia < ib end
  return tostring(a.key or "") < tostring(b.key or "")
end

local function sorted(list, cmp)
  local out = {}
  for i = 1, #list do out[i] = list[i] end
  table.sort(out, cmp or Sorting.Compare)
  return out
end

local function mode(m) return Sorting.MODES[m] and m or "role" end

-- Party (not in a raid): one column, player excluded.
function Sorting.PartyColumns(members, sortMode)
  local others = {}
  for _, m in ipairs(members) do
    if not m.isPlayer then others[#others + 1] = m end
  end
  sortMode = mode(sortMode)
  local cmp = (sortMode == "group" and Sorting.CompareIndex) or (sortMode == "class" and Sorting.CompareClass) or nil
  return { sorted(others, cmp) }
end

-- Appends list to columns in chunks of columnSize.
local function chunk(columns, list, columnSize)
  local col
  for i, m in ipairs(list) do
    if (i - 1) % columnSize == 0 then
      col = {}
      columns[#columns + 1] = col
    end
    col[#col + 1] = m
  end
end

-- Raid: column 1 = the player's own group (player excluded); everyone else is
-- one list sorted tank/healer/DPS and chunked into columns of COLUMN_SIZE.
-- Returned in order right-most first: columns[1] sits above the player frame,
-- columns[2] to its left, and so on.
function Sorting.RaidColumns(members, playerSubgroup, columnSize, sortMode)
  columnSize = columnSize or Sorting.COLUMN_SIZE
  sortMode = mode(sortMode)
  if sortMode ~= "role" then
    local others = {}
    for _, m in ipairs(members) do
      if not m.isPlayer then others[#others + 1] = m end
    end
    local columns = {}
    if sortMode == "roleAll" then
      chunk(columns, sorted(others), columnSize)
    elseif sortMode == "group" then
      local groups = {}
      for _, m in ipairs(others) do
        local g = tonumber(m.subgroup) or 9
        groups[g] = groups[g] or {}
        table.insert(groups[g], m)
      end
      for g = 1, 9 do
        if groups[g] then chunk(columns, sorted(groups[g], Sorting.CompareIndex), columnSize) end
      end
    else -- class: each class starts its own column
      local list, start = sorted(others, Sorting.CompareClass), 1
      while start <= #list do
        local c, stop = list[start].class, start
        while stop < #list and list[stop + 1].class == c do stop = stop + 1 end
        local seg = {}
        for i = start, stop do seg[#seg + 1] = list[i] end
        chunk(columns, seg, columnSize)
        start = stop + 1
      end
    end
    if #columns == 0 then columns[1] = {} end
    return columns
  end
  if not playerSubgroup then
    for _, m in ipairs(members) do
      if m.isPlayer then playerSubgroup = m.subgroup break end
    end
  end
  local own, rest = {}, {}
  for _, m in ipairs(members) do
    if not m.isPlayer then
      if playerSubgroup and m.subgroup == playerSubgroup then
        own[#own + 1] = m
      else
        rest[#rest + 1] = m
      end
    end
  end
  local columns = { sorted(own) }
  chunk(columns, sorted(rest), columnSize)
  return columns
end

function Sorting.Columns(members, inRaid, playerSubgroup, columnSize, sortMode)
  if inRaid then
    return Sorting.RaidColumns(members, playerSubgroup, columnSize, sortMode)
  end
  return Sorting.PartyColumns(members, sortMode)
end

-- Grid placement for columns. Column 1 is right-most. When more than
-- maxPerRow columns exist, the overflow wraps onto a band above the first
-- (band 2 starts again at the right). Within a column, row 1 is the TOP slot
-- and rows grow downward toward the player frame; the column's bottom edge
-- sits on the anchor, so a short column still touches the player frame.
-- Returns a list of { member = m, column = c, band = b, slot = s,
--   colFromRight = 0-based, rowFromBottom = 0-based } in display order.
function Sorting.Place(columns, maxPerRow, columnSize)
  columnSize = columnSize or Sorting.COLUMN_SIZE
  maxPerRow = (maxPerRow and maxPerRow > 0) and maxPerRow or #columns
  local placed = {}
  for c, col in ipairs(columns) do
    local band = math.floor((c - 1) / maxPerRow) + 1
    local colFromRight = (c - 1) % maxPerRow
    local n = #col
    for s, m in ipairs(col) do
      placed[#placed + 1] = {
        member = m, column = c, band = band, slot = s,
        colFromRight = colFromRight,
        -- bottom row = 0; a column of n shows member 1 on top
        rowFromBottom = (n - s) + (band - 1) * columnSize,
      }
    end
  end
  return placed
end

return Sorting
