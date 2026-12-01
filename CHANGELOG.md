# Changelog

## Unreleased (NyteCore retrofit)

- Nyte Frames now carries NyteCore, the shared Nyte UI library, inside its own folder (Libs/NyteCore). Nothing extra to install; with several Nyte addons, the newest NyteCore runs
- Look: every color, texture, font size and border in Nyte Frames' own chrome comes from NyteCore's style, so it matches the other Nyte addons. Buttons, checkboxes and panels get the shared 1 px border and the shared hover / pressed / selected colors
- Unit frame and cast bar borders are pixel-snapped, so thin borders no longer vanish at some UI scales. Your border thickness setting still applies
- Name color "Gold" uses the suite gold (very slightly warmer)
- If the running NyteCore is too old, Nyte Frames prints one line and stays off, and Blizzard's frames stay as they are
- Settings: Nyte Frames' options are now the **Frames** tab of the shared Nyte UI window (`/nyte`). `/nf` still opens it on the Frames tab, and `/nf <command>` works as before. Every option is still there; the debuff highlight options moved from the side panel into a section you can open under the columns
- Profiles: Nyte Frames' profiles show up in the Nyte UI **Profiles** tab (switch, create, copy, rename, reset, delete, one profile for every Nyte addon). `/nf profiles` opens it. Resetting a profile still keeps your role overrides
- Saved settings: your existing profiles are used as they are, nothing is converted or removed. Before the first load on this version, a copy of the old settings is kept in `NyteFramesBackupDB`
- `/nf export` / `/nf import` still use the Nyte Frames window for now
- Moving frames: unlock mode is now NyteCore's, shared with every Nyte addon: one set of movers, one grid and snap, one Movers tab (`/nyte unlock`, or `/nf unlock` as before). Drag, arrow keys nudge (Shift = 10), right-click resets. Positions are still saved per profile
- `/nf unlock raid` (or Unlock frames on the Raid page) shows the raid block instead of the party column
- Your frames stay where they were: saved positions move to the new store once (the old values are kept, and the settings file is backed up again first)
- The party / raid block still hangs off the player frame until you drag it; once dragged it stays put on its own
- Sizes are set on the Frames tab (the mover no longer has a resize corner)

## v0.18.0

- Party pets: Hunter and Warlock pets get a small frame left of their owner, moving with them when the party re-sorts
- Party page: "Show pets" and a pet width slider (% of the party frame)

## v0.17.0 (first public release)

- Player, target, target of target (and its target), focus, pet, party, raid (25) and boss frames
- Party and raid sorted tank, healer, DPS; roles follow the group role picker, talents and raid flags
- Heal prediction, absorbs, threat border, range fade, raid marker, leader, ready check / summon / res icons
- Debuff highlight through Blizzard's aura display (works in combat)
- Cast bars with a latency zone; mana tick and five-second-rule sparks
- Level and Elite / Rare / Rare Elite / Boss tag on the player and target frames
- Unlock mode with drag, resize, grid and snap; profiles with import/export
- Border thickness, name colors, text formats, LibSharedMedia textures and fonts
- Optional Masque skins; translatable
