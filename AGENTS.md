# Pinch

Super and left-drag shrinks a tile to a tiny copy under the pointer; letting go opens it where it lands.

## Adding a motion (most requests)

Read `motions/README.md`. A motion is one Lua file; `bin/pinch new`, `check` and `draw` make it, test it and show it to you without a desktop. Nothing else in the repository changes. If a motion needs something the kit lacks, add it to `lua/kit.lua`, where the next motion can use it too, before you think of touching the C++.

## The parts

- `motions/` the motions. `lua/kit.lua` what they can call. `lua/host.lua` runs one, for Hyprland and for `bin/pinch` alike.
- `native/pinch.cpp` the plugin inside Hyprland: when a drag starts and stops, drawing, the landing light. `native/lua_host.hpp` the limits a motion runs under. `native/mesh.hpp` the geometry. A shell plugin cannot change how a window is drawn, which is why this half exists.
- `BarWidget.qml` the settings panel. It draws what `bin/pinch status` says, so it needs no change for a new motion or knob.
- `bin/pinch` owns the settings file (`~/.local/state/omarchy-pinch/settings.lua`). It looks like Lua and is read as data, never run, by two readers that must agree: `MotionHost::settings` and `parse` in `lua/bench.lua`. `tests/files.py` gives both the same files. `bin/pinch` also owns the build, and `start`, which the bar runs as it starts.

## Testing

Never on the live desktop. `tests/rig.py` starts a Hyprland with virtual screens and a mouse that is not there, in its own runtime folder.

```bash
lua tests/pendulum.lua && bin/pinch check
```
```bash
g++ -std=c++23 -fsanitize=address,undefined tests/host.cpp -o /tmp/pinch-host -llua && /tmp/pinch-host "$PWD" /tmp/pinch-host-config
```
```bash
python3 tests/files.py && python3 tests/check.py && python3 tests/panel.py && python3 tests/pixels.py && python3 tests/start.py
```

`pixels.py` reads finished frames: what the plugin says about itself is not proof of what is on the screen. `tests/pace.py` prints what each frame costs and has no pass or fail. The rig fakes a graphics path for NVIDIA in `tests/headless-gpu.cpp`.

## Know before you change it

- The drag is Hyprland's. The plugin never moves a window; `tests/check.py` proves drops land the same with and without it. `landing()` repeats the dwindle rules only to draw the light, so a Hyprland update that changes `DwindleAlgorithm.cpp`'s `addTarget` needs it read again.
- Hyprland's frames are uneven: its tick runs every millisecond, sometimes just before a whole frame's worth of mouse arrives. So a motion has to give the same result however time is cut up, and `CCarry::tick(true)` places the tile again as each frame is drawn. Both bugs a person found by feel came from here.
- The boxes Pinch gives Hyprland keep one size while a tile is carried (`steady()`), because buffers are reused only at exactly the same size. Run `tests/pace.py` after touching them: late frames should be 0, as in an ordinary drag.
- A changed `native/` goes live when the switch is turned off and on; `bin/pinch on` swaps a running older build for the new one.
- A crash here ends the whole session. Loading a changed build into the running Hyprland is the person's click on the switch, not a test step.
- A motion is somebody's untested code running inside the compositor. `native/lua_host.hpp` limits its time and memory and takes nothing it returns on trust; `tests/host.cpp` has a motion for each way one has been found to misbehave. Add yours there.
- `~/.local/state/omarchy-pinch/carrying` exists while Pinch is being loaded and while a tile is in the air. If it is there when the bar starts and Pinch is not loaded, Hyprland went down with it, so Pinch switches itself off and the panel says why. That is what keeps a bad build from locking someone out.
- `pinch start` never replaces a build that is running. Only the switch does.
