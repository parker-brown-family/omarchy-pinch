"""What is really on the screen, read back from finished frames: the tile is under the hand in each one, keeps its shape,
does not jump when it is let go or caught again, and leaves nothing behind.  python3 tests/pixels.py [OUTDIR]"""
import os, pathlib, sys, time
sys.path.insert(0, str(pathlib.Path(__file__).parent)); import rig
OUT = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else rig.BUILD / "pixels"); rig.build(); bad = []
DESK = (("RIG", 2560, 1600, 0, 0, 1.6, 0), ("RIG2", 1920, 1080, 1600, 0, 1, 3))
def ok(c, what):
    print(("ok  " if c else "NO  ") + what, flush=True)
    if not c: bad.append(what)
def tile(r, name, colour, at):
    r.move(*at); f = r.out / f"{name}.qml"; f.write_text(f'import QtQuick\nimport QtQuick.Window\nWindow {{ visible: true; width: 500; height: 400; color: "{colour}"; title: "{name}" }}'); r.run("qml6", str(f), wait=.8)
def where(r, line):           # the tile's box on the desktop, from the raw pixels of the screen it was on
    hx, hy, x0, y0, x1, y1 = map(float, line.split())
    if r: return 1600 + hy, 1920 - hx, 1600 + y0, 1920 - x1, 1600 + y1, 1920 - x0      # RIG2 hangs on its side
    return hx / 1.6, hy / 1.6, x0 / 1.6, y0 / 1.6, x1 / 1.6, y1 / 1.6
with rig.Rig(OUT, DESK) as r:
    tile(r, "m", "#ff00ff", (400, 500)); tile(r, "b", "#204020", (400, 500)); tile(r, "c", "#203040", (2100, 900)); time.sleep(.5)
    grip = lambda: (lambda c: (c["at"][0] + c["size"][0] / 2, c["at"][1] + c["size"][1] / 2, *c["size"]))(r.windows()["m"])
    # 1. under the hand, frame by frame, with Pinch because it holds the tile by its middle
    for screen, sweep in (("RIG", (800, 250, 500, 250)), ("RIG2", (2140, 500, 350, 350))):
        r.set(motion="pinch", size=120, ms=200, light=False); x, y, w, h = grip(); f = r.out / f"seek-{screen}.txt"
        r.move(x, y); r.down(); r.glide((x, y), sweep[:2], .3); r.ev("hl.plugin.rig.sweep(%d, %d, %d, %d, 1.6, 1000, 4)" % sweep); time.sleep(1)
        r.ev(f"hl.plugin.rig.seek('{screen}', '{f}', 100)"); time.sleep(3.2); r.up(); time.sleep(.7)
        seen = [where(screen == "RIG2", l) for l in f.read_text().splitlines()]; seen = [s for s in seen if s[4] > s[2]][3:]     # the first few were drawn before the dot
        off = sorted(max(abs((x0 + x1) / 2 - hx), abs((y0 + y1) / 2 - hy)) for hx, hy, x0, y0, x1, y1 in seen)
        ok(len(seen) > 60 and off[-1] < 2.5, f"{screen}: in {len(seen)} finished frames the tile is never more than {off[-1]:.1f} px from the hand")
        want = w / h; got = [(x1 - x0) / (y1 - y0) for _, _, x0, y0, x1, y1 in seen]; long = [max(x1 - x0, y1 - y0) for _, _, x0, y0, x1, y1 in seen]
        ok(all(abs(g / want - 1) < .06 for g in got) and all(abs(l - 120) < 5 for l in long), f"{screen}: and it is the size asked for and the window's own shape: {min(long):.0f} to {max(long):.0f} px, {min(got):.2f} for {want:.2f}")
    # 2. nothing jumps when a pick-up turns into a landing or the other way round. Slowed down, so each look is a small step.
    for m in ("pinch", "dangle"):
        r.set(motion=m, size=120, ms=400, slow=8, light=False); x, y, w, h = grip(); r.move(x, y); at = []
        def look(secs):
            t0 = time.time()
            while time.time() - t0 < secs:
                d = r.status()["drawn"]
                if d: at.append((time.time(), d[2:]))
        r.down(); look(.5); r.up(); look(.25); r.down(); look(.6); r.up(); look(.3); r.down(); look(3.4); r.up(); look(.8); r.down(); look(.4); r.up(); look(3.5); r.set(motion=m, slow=1); time.sleep(.4)
        step = max(max(abs(p - q) for p, q in zip(a[1], b[1])) / max(1, (b[0] - a[0]) * 1000 / 8) for a, b in zip(at, at[1:]))
        ok(len(at) > 200 and step < 40, f"{m}: let go early and caught again, it never jumps: at most {step:.0f} px in a hundredth of a second, slowed eight times")
    # 3. nothing is left on the screen
    r.ev('hl.plugin.rig.stain()'); time.sleep(.6); n = r.leftovers("stain"); ok(n > 2000, f"a mark left on purpose is seen: {n} pixels")
    r.set(motion="dangle", size=180, ms=200, light=True); corner = lambda: (lambda c: (c["at"][0] + 25, c["at"][1] + 25))(r.windows()["m"])      # held by a corner, so the window itself covers none of the light
    go = lambda: (r.move(*corner()), r.down(), r.glide(corner(), (800, 300), .3), time.sleep(.5))
    go(); r.up(); time.sleep(1.2); n = r.leftovers("drop"); ok(n < 200, f"after a drop nothing is left behind: {n} pixels")
    go(); r.move(1500, 900); time.sleep(.4); so = str(rig.BUILD / "pinch.so"); r.ctl("plugin", "unload", so); time.sleep(.3); n = r.leftovers("unload"); ok(n < 200 and r.alive(), f"taken out of Hyprland mid-drag it leaves nothing behind: {n} pixels")
    r.ctl("plugin", "load", so); time.sleep(.6); r.up(); time.sleep(.6); r.set(motion="dangle", size=180, ms=200); go(); ok(r.status()["carrying"] == 1, "put back in, the next drag works"); r.move(1500, 900); time.sleep(.4)
    r.procs[next(i for i, p in enumerate(r.procs) if "m.qml" in str(p.args))].kill(); time.sleep(1.5); n = r.leftovers("closed"); ok(n < 200 and r.alive(), f"the window closing in your hand leaves nothing behind: {n} pixels"); r.up()
print("all good" if not bad else f"{len(bad)} FAILED"); sys.exit(bool(bad))
