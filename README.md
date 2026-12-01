# ❄️ Snowdesk – snow for your Mac desktop

Snow, icicles and a snow blower for your Mac desktop.

## Features
- Snow falls across the whole screen – clicks pass straight through, you can keep working.
- Snow piles up on top of your open app windows (Stage Manager thumbnails, widgets and the menu bar are ignored).
- Move a window sideways and the snow slides off its edge; yank it up or down quickly and the snow gets shaken off.
- Wipe snow away and knock icicles off with your mouse.
- Icicles grow along the top of the screen, under thick snow and on the bottom edges of windows. Once fully grown they drop after 1–4 minutes, shatter and leave small bluish ice piles.
- A snow shovel regularly clears the snow off your windows.
- An orange snow-clearing truck with a snow blower drives along the bottom and blows the snow forward, out of the screen.
- Shovel and snow blower have their own intervals and never run at the same time.

## Menu bar (❄️)
Pause snowfall · Intensity (Light / Normal / Blizzard) · Send snow blower / snow shovel · Clear automatically · Clear everything now · Shovel every … / Snow blower every … · Melt all snow · Quit

(The menu itself is in German.)

## Install
Requirements: macOS 11 or later and Apple's Command Line Tools (`xcode-select --install`).

Download the repo, then double-click / run:

```bash
./installieren.command
```

The script builds `Schnee.app` with `swiftc` and puts it in `~/Applications`, then starts it.
