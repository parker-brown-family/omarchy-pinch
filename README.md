# Pinch

Hold Super, drag a tile, and it shrinks into your hand. It swings as you carry it and springs open where you drop it.

![A tile picked up with Super and the mouse shrinks to the pointer, swings as it is carried, and opens where it is dropped](preview.gif)

Made for [Omarchy](https://omarchy.org). Dragging itself is unchanged: a tile lands exactly where it would have without Pinch.

## Install

```bash
omarchy plugin add https://github.com/parker-brown-family/omarchy-pinch --enable
```

Then open Pinch from the bar and switch it on. The first time takes about fifteen seconds, because half of Pinch runs
inside Hyprland and has to be built for the exact Hyprland you have. If you leave it on, it starts by itself with the bar.

## The settings

| Motion | |
|---|---|
| **Dangle** | hangs from the pointer and swings with your hand, as a real pendulum |
| **Pinch** | shrinks straight into your hand |
| **Swallow** | the part you hold goes first and pulls the rest in |
| **Tube off** | collapses to a bright line, like an old television |
| **Crunch** | three squeezes, like a can in a fist |

**Size** is how big the tile is in your hand, and **Time** is how long it takes to shrink and to open. Below them are the
bars that belong to the motion you picked. Dangle has three: how far it swings, how heavy it feels, and how soon it settles.
**Light the landing spot** shows where the tile will land while you carry it.

Right-click the icon to switch Pinch on or off without opening anything.

## Make your own motion

A motion is one Lua file that says where the tile is in each frame. This writes one that already works:

```bash
~/.config/omarchy/plugins/brownfamilysports.pinch/bin/pinch new wobble
```

It shows up in the panel by itself, with a bar for every setting it declares, and an edit is live on the next drag.
[motions/README.md](motions/README.md) has the rest, including how to check a motion and draw it without touching your desktop.

## Remove

Switch it off and take it out of Hyprland, then remove the plugin:

```bash
~/.config/omarchy/plugins/brownfamilysports.pinch/bin/pinch unload
```
```bash
omarchy plugin remove brownfamilysports.pinch
```

If you skip the first line, Pinch goes on working until you next log in.

Three folders of Pinch's own are left. Delete them if you are done with it; the last one holds any motions you made.

```bash
rm -r ~/.local/state/omarchy-pinch ~/.cache/omarchy-pinch
```
```bash
rm -r ~/.config/omarchy-pinch
```

## What it needs and what it touches

- Omarchy with Hyprland 0.57, and `g++`, `pkg-config`, `lua`, `jq` and Hyprland's own headers. Omarchy comes with all of them.
  Two more are used if they are there: `rsvg-convert` to draw a motion of your own, and `notify-send` to say that Pinch has switched itself off.
- It writes only to the three folders above. It does not edit your Hyprland or Omarchy settings, ask for a password or go online.
- After a Hyprland update it builds itself again. If that fails, dragging works the ordinary way and the panel says why.
- After a Pinch update, switch it off and on once to get the new version.
- If Hyprland ever goes down while Pinch is starting or holding a tile, Pinch stays off the next time and says so.

## Good to know

- Floating windows drag as they always did.
- The landing light knows Hyprland's dwindle layout. In other layouts the tile still shrinks, and no light is shown.
- A motion runs inside Hyprland, so it gets no files and no network, and it is cut off if it takes too long or too much memory.
  Read one before you use it all the same.

## Licence

[MIT](LICENSE). The pictures in the preview are from the [Cosmic Hope](https://github.com/parker-brown-family/omarchy-cosmic-hope-theme) theme, also MIT.
