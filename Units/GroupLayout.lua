-- GroupLayout.lua: where party/raid cells go. Cells hang off the group's
-- anchor frame (Config/Movers.lua), measured from its bottom-right corner;
-- column 0 is right-most and row 0 is the bottom row. Until the group is
-- dragged, the anchor's bottom-right sits on the player frame's top-right
-- (plus spacing), shifted by the group's offset.
local _, NF = ...
local GL = {}
NF.GroupLayout = GL

-- Cell center relative to the anchor's BOTTOMRIGHT.
function GL.CellOffset(c, colFromRight, rowFromBottom)
  local sp = c.spacing or 2
  return -colFromRight * (c.width + sp) - c.width / 2,
         rowFromBottom * (c.height + sp) + c.height / 2
end

-- Size of a cols x rows block: w, h
function GL.BlockSize(c, cols, rows)
  local sp = c.spacing or 2
  return cols * c.width + (cols - 1) * sp, rows * c.height + (rows - 1) * sp
end

-- The group's default spot (a NyteCore defaultPoint): on the player frame's
-- top-right corner, so the column follows the player frame. With the player
-- frame off, the same spot measured from where it would be.
function GL.DefaultPoint(c)
  local sp = c.spacing or 2
  local ox, oy = (c.offset and c.offset.x) or 0, (c.offset and c.offset.y) or 0
  local player = NF.Frames.byKey.player
  if player then
    return { "BOTTOMRIGHT", player, "TOPRIGHT", ox, sp + oy }
  end
  local p = NF.profile.frames.player
  local px, py = NF.Movers.Center("player")
  return { "BOTTOMRIGHT", UIParent, "CENTER", px + p.width / 2 + ox, py + p.height / 2 + sp + oy }
end

-- Puts secure button b in its cell of the group anchored at `anchor`.
function GL.PlaceCell(b, anchor, c, e)
  local dx, dy = GL.CellOffset(c, e.colFromRight, e.rowFromBottom)
  b:ClearAllPoints()
  b:SetPoint("CENTER", anchor, "BOTTOMRIGHT", dx, dy)
end
