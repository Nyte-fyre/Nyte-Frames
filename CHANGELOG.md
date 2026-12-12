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
- Moving frames: unlock mode is now NyteCore's, shared with every Nyte addon: one set of movers, one grid and snap, one Movers tab (`/nyte unlock`, or `/nf unlock` as before). Drag, arrow keys nudge (Shift = 10), right-click resets. Positions are still saved per profile
- `/nf unlock raid` (or Unlock frames on the Raid page) shows the raid block instead of the party column
- Your frames stay where they were: saved positions move to the new store once (the old values are kept, and the settings file is backed up again first)
- The party / raid block still hangs off the player frame until you drag it; once dragged it stays put on its own
- Sizes are set on the Frames tab (the mover no longer has a resize corner)
- Settings strings are now Nyte UI strings (`NYTE1:...`), the same ones the Nyte UI Profiles tab makes. They carry a version and a checksum, and a damaged, cut-off or wrong-addon string gives a plain error instead of importing
- `/nf export` shows the string in the shared copy window; `/nf export roles` adds your role overrides. `/nf import` pastes a string, shows what would change, and Apply puts it into your current profile. The Frames tab has Export... and Import... buttons
- To keep an import as its own profile, use Nyte UI > Profiles > Import as new profile. It runs the same checks as `/nf import`
- Old `NYTEFRAMES1:` strings still import (from `/nf import` and from the Profiles tab); their frame positions are moved over like your own
- Strings now include frame positions from the shared movers
- The old Nyte Frames profiles / import window is gone; everything it did is in the Nyte UI Profiles tab or the commands above
- Pet frame: in new or reset profiles it's now as tall as the player frame, narrower, and flush against its left side instead of on top of the player's cast bar (a size you already have saved is kept). A narrow pet frame shows the name above the health text. It follows the player frame until you drag it. A pet frame you moved elsewhere stays where it is; one placed right against the player frame now follows it too
- Pet frame: its power bar is now the same height as the player's (20%) unless you picked another height
- Party and raid: new "Sort members" option on the Party and Raid pages. Roles (my group first) is the old behaviour and stays the default. Also: Roles (everyone together, raid only), Groups (Blizzard order: one column per group, 1 to 8, in roster order) and Class (Blizzard's class order; in a raid each class starts its own column)
- Fixed: Fury and Arms warriors showed as tanks. The game gives every warrior the Tank role when nobody picked one, so that role now only counts if the warrior picked it this session; otherwise their talents decide (Protection = tank). Until their talents are read (out of combat, a couple of seconds each), a warrior shows as DPS
- `/nf role check`: your target's role and where it came from (override, picked, assigned, raid flag, talents, class)
- Player cast bar: channels (Arcane Missiles, Blizzard, Drain Life / Soul / Mana, Health Funnel, Hellfire, Rain of Fire, Wrack, Mind Flay, Starshards, Tranquility, Hurricane, Volley, Mend Pet) show a line for every tick. When damage pushes the channel back, the lines jump with the bar and the lost ticks drop off; when a talent resists the pushback, nothing moves. Missile Barrage's faster Arcane Missiles get lines every half second. Option: "Channel ticks on cast bar" on the Player page
- Fixed: an empty dark box stayed under the player, target and boss frames when nothing was being cast
- The API probe is now off by default (it read hidden combat values to classify them, which filled the taint log). `/nf probe on` starts it again and stays on until `/nf probe off`; recorded data is kept
- NyteCore 0.9.0: the Nyte UI settings window and the copy / paste window can be resized (drag the bottom-right corner; right-click it for the default size)
- With NyteCore 0.8.0 or newer (older NyteCore keeps the behaviour above):
  - Every mover has a resize grip and W / H boxes. They change the same width and height as the Frames tab (for party, raid and boss: the size of one frame in the block), and the label on the mover shows the size
  - Party, raid and boss blocks keep their growth corner when they change size, through NyteCore itself
  - While you drag the player frame, the party / raid block follows it live (until you've dragged the block itself)
  - Moving the target column re-places the boss stack as soon as you drop it
  - Import from Nyte UI > Profiles runs Nyte Frames' checks (and reads old NYTEFRAMES1: strings) through NyteCore; resetting a profile keeps role overrides through NyteCore
  - `/nf import`: the preview is read-only, with Apply and Back (to the pasted string)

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
