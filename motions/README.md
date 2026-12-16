# Making a motion

A motion is one Lua file that says where the tile is, each frame. Put it in `~/.config/omarchy-pinch/motions/`
(or in this folder, if it should ship). It appears in the settings panel by itself, with a slider for each knob it
declares, and an edit is live on the next drag. There is nothing to build and nothing to register.

```bash
bin/pinch new wobble
```
```bash
bin/pinch check wobble
```
```bash
bin/pinch draw wobble /tmp/wobble.png
```

`new` writes a working file. `check` plays a whole drag against it and says what is wrong. `draw` makes a picture of
eighteen moments of that drag, so you can look at the motion without touching anyone's desktop. Do all three before
you select it.

## The file

```lua
return {
  name = "Wobble",
  about = "One line for the settings panel",
  order = 60,                                  -- where it sits in the list
  knobs = { { id = "amount", name = "Amount", min = 0, max = 2, step = .1, default = 1 } },
  frame = function(m)
    return { box = kit.mixbox(m.full, m.tiny, kit.shut(m)) }
  end,
}
```

## What `frame` is given

| | |
|---|---|
| `m.u` | 0 is the full tile, 1 is tiny. Runs 0 to 1 as it is picked up, stays 1 while carried, runs 1 to 0 as it lands. |
| `m.landing` | true on the way back up. Let go early and `m.u` simply runs backwards with this still false. |
| `m.full` | the box it left, or the box it is landing in: `x`, `y`, `w`, `h` |
| `m.tiny` | the tiny box, centred on the pointer |
| `m.hand` | the pointer: `x`, `y`, and its speed `vx`, `vy` in pixels a second |
| `m.grab` | where in the tile it was taken hold of: `x`, `y`, each 0 to 1 |
| `m.dt`, `m.time` | seconds since the last frame, and since it was picked up |
| `m.set` | the values of your knobs |
| `m.mem` | an empty table that is yours for the length of this one drag |

Positions are desktop pixels and `y` grows downward.

## What `frame` gives back

Either a **box**, which can be turned:

```lua
return { box = b, turn = 12, about = m.hand }   -- degrees clockwise, around a point (its own middle if left out)
```

or an **`at` function**, for a shape that bends. It says where the window's own point `u, v` goes (0, 0 is the top
left, 1, 1 the bottom right), and it is asked for a grid of `cols` by `rows` points:

```lua
return { cols = 2, rows = 48, at = function(u, v) return x, y end }
```

Either can add `rim` (the lit edge, worked out for you if left out), `glow` (white light over the tile), `fade`
(1 is solid) and `pin` (the dot at the pointer). All run 0 to 1.

## The kit

`kit.shut(m)` is how shut the tile is, eased so both directions start fast and settle. `kit.elapsed(m)` runs 0 to 1 in
both directions. `kit.mix`, `kit.mixbox`, `kit.clamp` and `kit.ease` do what they say. `kit.hung(m)` is the tiny box
hung from the pointer by its top edge. `kit.pendulum { … }` is the physics Dangle uses, and any motion can have one.
They are all in `lua/kit.lua`, and short.

## Two rules, and `check` holds you to both

1. At `m.u == 0` the shape is exactly `m.full`, or the window jumps.
2. At `m.u == 1` it looks the same whether `m.landing` is true or false, or it jumps as you let go.

A motion cannot read files or start programs. One that errors or runs too long is dropped in mid-drag for a plain
shrink, and the settings panel says why.
