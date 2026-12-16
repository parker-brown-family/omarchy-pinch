"""Everything the plugin has to survive, on a copy of a two-screen desk (one scaled, one on its side). python3 tests/check.py [OUTDIR]"""
import json, os, pathlib, random, subprocess as sp, sys, time
sys.path.insert(0, str(pathlib.Path(__file__).parent)); import rig
OUT = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else rig.BUILD / "out"); rig.build()
DESK = (("RIG", 2560, 1600, 0, 0, 1.6, 0), ("RIG2", 1920, 1080, 1600, 0, 1, 3)); MARK = lambda r: r.state.parent / "carrying"
bad = []
def ok(c, what):
    print(("ok  " if c else "NO  ") + what, flush=True)
    if not c: bad.append(what)
def shape(r): return {t: (*c["at"], *c["size"], c["floating"], c["monitor"]) for t, c in r.windows().items()}
def tiles(r, n):
    colours = "#7a3b2e #2e5a7a #3f7a2e #6d2e7a #7a6d2e".split()
    for i in range(n):
        f = r.out / f"t{i}.qml"; f.write_text(f'import QtQuick\nimport QtQuick.Window\nWindow {{ visible: true; width: 500; height: 400; title: "t{i}"; color: "{colours[i % 5]}"; Text {{ anchors.centerIn: parent; text: "{i}"; font.pixelSize: 160; color: "white" }} }}')
        r.run("qml6", str(f), wait=.7)
def drag(r, a, b, secs=.25, rest=.12):
    r.move(*a); r.down(); r.glide(a, b, secs); time.sleep(rest); aim = r.status()["landing"] if r.plugin else None; r.up(); return aim
def settled(r): time.sleep(.45); return r.status()["carrying"] == 0 and not MARK(r).exists()

# 1. The same drops with and without the plugin leave the same desktop, and the light told the truth each time.
random.seed(7); spots = [(random.randrange(60, 1540), random.randrange(60, 940)) if random.random() < .6 else (random.randrange(1660, 2620), random.randrange(60, 1860)) for _ in range(24)]
got = {}
for plugin in (True, False):
    with rig.Rig(OUT / f"same{int(plugin)}", DESK, plugin=plugin) as r:
        r.move(400, 500); tiles(r, 4); got[plugin] = [shape(r)]; wrong = []
        if plugin: r.set(motion="dangle", ms=120)
        here = (400, 500)
        for i, s in enumerate(spots):
            before = shape(r); held = next((t for t, (x, y, w, h, *_ ) in before.items() if x <= here[0] < x + w and y <= here[1] < y + h), None)
            aim = drag(r, here, s); time.sleep(.5); now = shape(r); got[plugin].append(now)
            if plugin and held and aim:
                x, y, w, h = now[held][:4]
                if abs(aim[0] + aim[2] / 2 - x - w / 2) > 12 or abs(aim[1] + aim[3] / 2 - y - h / 2) > 12 or abs(aim[2] - w) > 24 or abs(aim[3] - h) > 24: wrong.append((i, held, aim, now[held]))
            elif plugin and held: wrong.append((i, held, aim))
            here = s
        if plugin: ok(not wrong, f"the light showed the true landing place in all {len(spots)} drops {wrong[:2]}"); ok(r.alive(), "still running")
same = [i for i, (a, b) in enumerate(zip(got[True], got[False])) if a != b]
ok(not same, f"{len(spots)} drops land exactly where they do without the plugin {same}")
if same: print(got[True][same[0]], got[False][same[0]], sep="\n")

# 2. Everything else that can happen to a tile in the air.
with rig.Rig(OUT / "break", DESK) as r:
    r.move(400, 500); tiles(r, 3)
    inv = lambda: "true" in r.ctl("getoption", "cursor:invisible").lower() or "int: 1" in r.ctl("getoption", "cursor:invisible")
    for m in ("pinch", "swallow", "tube", "crunch", "dangle"):
        r.set(motion=m, ms=200)
        for a, b in (((400, 500), (2100, 1500)), ((2100, 1500), (300, 200))): drag(r, a, b)
        ok(settled(r) and r.alive() and not r.status()["error"], f"{m}: across both screens and back")
    # The tile has to be under the hand in every frame. It once showed a frame-old place one time in ten, which reads as a stutter.
    r.move(800, 200); r.down(); r.ev("hl.plugin.rig.sweep(800, 200, 600, 300, 1.6, 1000, 3)"); time.sleep(2.7); p = r.status()["pace"]; r.up(); time.sleep(.6); settled(r)
    ok(p["frames"] > 100 and p["off_px"] < 1 and p["late"] < p["frames"] * .03, f"carried smoothly: {p['frames']} frames, {p['late']} late, never more than {p['off_px']} px from the hand")
    # Which way Dangle leans, read from the corners that were drawn. The sums alone once said one thing and the screen another.
    for where, a, b in (("the laptop", (300, 400), (1300, 400)), ("the tall screen", (1700, 900), (2600, 900))):
        for a, b in ((a, b), (b, a)):
            way = 1 if b[0] > a[0] else -1; r.move(400, 500); r.down(); r.glide((400, 500), a, .4); time.sleep(5); t0 = time.time(); lean = []
            while (t := time.time() - t0) < .8:
                r.move(a[0] + (b[0] - a[0]) * t, a[1])
                if t > .15: d = r.status()["drawn"]; lean.append((d[2] - d[4]) * way)
            r.up(); settled(r)
            ok(len(lean) > 5 and min(lean) > 0, f"Dangle trails a hand going {'right' if way > 0 else 'left'} on {where}: {min(lean)} to {max(lean)} px behind")
    r.move(400, 500); r.down(); r.up(); ok(settled(r), "a click without a drag puts the tile back")
    r.down(); time.sleep(.3); ok(inv() and r.status()["carrying"] == 1 and MARK(r).exists(), "the pointer is hidden while carrying, and the marker is there")
    r.up(); time.sleep(.06); r.down(); time.sleep(.05); ok(r.status()["carrying"] == 1, "caught again while it is still landing"); r.up(); ok(settled(r) and not inv(), "and it lands, with the pointer back")
    for i in range(25): r.down(); r.up()
    ok(settled(r) and r.alive(), "25 clicks as fast as they come")
    r.set(motion="nope"); drag(r, (400, 500), (1300, 500)); ok(settled(r) and "no motion called" in r.status()["error"], "a motion that is not there still lets you drag")
    mine = r.out / "cfg/omarchy-pinch/motions"; mine.mkdir(parents=True); (mine / "stuck.lua").write_text("return { name = 'Stuck', frame = function(m) if m.u > .5 then while true do end end return { box = m.full } end }")
    r.set(motion="stuck"); drag(r, (1300, 500), (400, 500)); ok(settled(r) and "too long" in r.status()["error"] and r.alive(), "a motion that never finishes is cut off mid-drag and the drag goes on")
    (mine / "wave.lua").write_text("return { name = 'Wave', frame = function(m) local s = kit.shut(m) local b = kit.mixbox(m.full, m.tiny, s) return { cols = 12, rows = 12, at = function(u, v) return b.x + b.w * u + s * 6 * math.sin(v * 6 + m.time * 9), b.y + b.h * v end } end }")
    r.set(motion="wave"); drag(r, (400, 500), (1300, 500)); ok(settled(r) and not r.status()["error"], "a new motion file dropped in the folder just works")
    r.set(motion="dangle"); r.set(on=False); drag(r, (1300, 500), (400, 500)); ok(r.status()["carrying"] == 0 and r.alive(), "switched off, it keeps out of the way"); r.set(on=True, slow=6)
    r.move(400, 500); r.down(); r.glide((400, 500), (2130, 1870), .5); time.sleep(1.2); r.snap("corner", "RIG2"); r.glide((2130, 1870), (1590, 500), .4); time.sleep(.6); r.snap("edge-left"); r.snap("edge-right", "RIG2"); r.up(); time.sleep(2)
    r.set(slow=1); r.move(400, 500); r.down(); time.sleep(.3); r.ctl("reload"); time.sleep(.4); r.up(); ok(settled(r) and not inv(), "the config is reloaded mid-drag")
    r.move(400, 500); r.down(); time.sleep(.3); r.ctl("dispatch", "hl.dsp.focus({ workspace = '5' })"); time.sleep(.3); r.up(); ok(settled(r) and r.alive(), "the workspace is switched mid-drag"); r.ctl("dispatch", "hl.dsp.focus({ workspace = '1' })"); time.sleep(.5)
    t = r.windows(); who = next(iter(t)); r.ctl("dispatch", f"hl.dsp.window.float({{ action = 'toggle', window = 'title:{who}' }})"); time.sleep(.6); c = r.windows()[who]
    if c["floating"]:
        a = (c["at"][0] + 80, c["at"][1] + 80); r.move(*a); r.down(); r.glide(a, (a[0] + 60, a[1] + 40), .2); ok(r.status()["carrying"] == 0, "a floating window is dragged the ordinary way"); r.up()
    else: ok(False, "could not float a window to test it")
    def grab_any():
        c = next(c for c in r.windows().values() if not c["floating"] and c["monitor"] in (0, 1)); p = (c["at"][0] + 60, c["at"][1] + 60); r.move(*p); r.down(); time.sleep(.3); return c, r.status()["carrying"]
    c, n = grab_any(); sp.run(["kill", str(c["pid"])]); time.sleep(.7); ok(n == 1 and r.alive() and r.status()["carrying"] == 0 and not MARK(r).exists() and not inv(), "the window closes while it is being carried"); r.up()
    c, n = grab_any(); r.ctl("plugin", "unload", str(rig.BUILD / "pinch.so")); time.sleep(.5); ok(n == 1 and r.alive() and not inv() and not MARK(r).exists(), "the plugin is unloaded mid-drag"); r.up(); time.sleep(.3)
    ok(r.ctl("plugin", "load", str(rig.BUILD / "pinch.so")) == "ok", "and loads again"); r.set(motion="dangle"); drag(r, (400, 500), (1200, 300)); ok(settled(r) and r.alive(), "and works again")
print("all good" if not bad else f"{len(bad)} FAILED"); sys.exit(bool(bad))
