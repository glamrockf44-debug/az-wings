# AZ Wings

**A Zeus mod for Eaglercraft/Minecraft** (Eaglercraft 26.3 and 26.2) by Azrael.
Big cartoon wings on your back: take off, flap, glide, dash, and blow mobs away with a wing gust.
Feathered or demon (bat) style, in 9 colors.

![Gold feathered wings mid-flap](images/gold-feather-flap.png)

## Install

1. Open <https://eaglercraft.com/play?version=26.3> and click **Launch Game**.
2. Download `AZ-Wings-1.0.0.zip` from the [latest release](https://github.com/glamrockf44-debug/az-wings/releases/latest).
3. Drag the zip onto the game window, or use **Mods > Import mod > Choose a .zip or .lua file...**, then click **Install**.
4. Join a world, press **J** (or type `/wings`), and press **F5** to see your wings.

## Keys

All keys work on a Chromebook keyboard. Change them in **Mods > AZ Wings > Settings**.

| Key | What it does |
| --- | --- |
| J | Open the AZ Wings menu |
| H | Wings on / off |
| G | Take off / land |
| Double-tap Space | Take off |
| Space | Flap up (hold it to keep flapping) |
| Shift | Dive down faster |
| Ctrl | Dash forward while flying |
| W A S D | Steer while gliding |
| R | Wing gust: a cartoon puff of wind that pushes nearby mobs back |

On touch screens, open the pause menu: it has **AZ Wings**, **Wings: ON/OFF**, **Take off** and **Gust** buttons.

## Menu tabs

| Tab | What it does |
| --- | --- |
| Wings | Wings on/off, style (Feathered or Demon), 9 colors (White, Black, Red, Gold, Purple, Blue, Pink, Green, Rainbow), size, cartoon outline, wing tips in first person |
| Flight | Take off/land, stamina bar, no fall damage, double-tap Space, hold Space to keep flapping, Ctrl dash, glide fall speed, flap power |
| Gust | Do a gust, small damage on/off, reach, spare villagers & pets, wind particles, WHOOSH! text, sounds, pause-menu buttons |
| Help | Keys and tips |

Chat: `/wings`, `/wings on|off`, `/wings color <name>`, `/wings style <feather|demon>`, `/wings size <60-160>`,
`/wings fly`, `/wings land`, `/wings gust`, `/wings stamina [on|off]`, `/wings nofall [on|off]`, `/wings status`.

## How it works

- **Wings** are drawn with WebGL on your player, with a folded idle pose and flap, glide and gust animations.
  Press F5 to see them. In first person the wing tips swing into view at the sides when you flap.
- **Flight** changes your own motion each tick: a big flap to take off, Space to flap up, a slow glide down,
  Shift to dive and Ctrl to dash. Stamina drains with flaps, dashes and gusts and refills on the ground.
- **No fall damage** while your wings are out: the mod adds a fall-damage modifier to you in your own world
  and takes it off when you put the wings away or turn the mod off.
- **Wing gust** shows a cartoon wind swirl and pushes mobs within reach away from you with a little damage
  (no blood, no weapons). Villagers and pets are spared unless you turn that off.

## Limits

- Pushing mobs, gust damage, wind particles and no fall damage use game commands, so they only work in your own
  worlds (singleplayer, or a LAN world you host). On servers the wings and swirl still show, only you see them,
  and a server's anti-cheat may not like mod flying.
- Other players never see your wings. The Zeus API cannot add parts to the player model for everyone.
- The API does not give your body rotation, so the mod estimates it from where you look and move.
- Mods can't switch to third person; press F5 yourself.

## Files

```
src/metadata.json    mod info (id az-wings, permissions gl and commands)
src/main.lua         flight, gust, menu, keys, pause-menu buttons, /wings command, HUD
src/lib/render.lua   WebGL wings (feathered and demon) and the gust swirl
src/icon.png         mod icon (original art)
INSTALL.txt          the install guide that ships in the zip
images/              screenshots
```

Build: `cd src && zip -r ../dist/AZ-Wings-1.0.0.zip metadata.json main.lua lib icon.png && cd .. && zip -j dist/AZ-Wings-1.0.0.zip INSTALL.txt`

Original code and art. No game assets are included. Not affiliated with Mojang or Microsoft.

## License

MIT, see [LICENSE](LICENSE).
