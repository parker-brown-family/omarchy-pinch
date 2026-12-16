"""Is it smooth? Carries a tile round both screens with a steady hand and prints what each frame cost.  python3 tests/pace.py [MOTION] [--json]"""
import pathlib, statistics as st, sys, time
sys.path.insert(0, str(pathlib.Path(__file__).parent)); import rig
rig.build(); OUT = rig.BUILD / "pace"; DESK = (("RIG", 2560, 1600, 0, 0, 1.6, 0), ("RIG2", 1920, 1080, 1600, 0, 1, 3))
def run(plugin=True, motion="dangle", light=True, secs=4, size=180, hz=1000):
    with rig.Rig(OUT, DESK, plugin=plugin) as r:
        for i, at in enumerate(((400, 500), (400, 500), (1200, 700), (2100, 900))):
            r.move(*at); f = r.out / f"t{i}.qml"
            f.write_text(f'import QtQuick\nimport QtQuick.Window\nWindow {{ visible: true; color: "#c0202830"; title: "t{i}"; Column {{ Repeater {{ model: 60; Text {{ text: "line " + index + "  the quick brown fox jumps over the lazy dog"; color: "white"; font.pixelSize: 15 }} }} }} }}'); r.run("qml6", str(f), wait=.7)
        if plugin: r.set(motion=motion, size=size, ms=200, light=light)
        r.move(800, 200); time.sleep(.5); r.down(); time.sleep(.1); r.ev(f"hl.plugin.rig.sweep(800, 200, 600, 300, 1.6, {hz}, {secs + 1})"); time.sleep(.7)
        f = OUT / "cost.txt"; r.ev(f"hl.plugin.rig.cost('{f}')"); time.sleep(secs - .5); r.ev("hl.plugin.rig.cost('')"); pace = r.status()["pace"] if plugin else None; r.up(); time.sleep(.5)
        rows = [l.split() for l in f.read_text().splitlines()]; out = {}
        for s in ("RIG", "RIG2"):
            m = [[float(x) for x in l[1:]] for l in rows if l[0] == s]
            if len(m) < 5: continue
            gaps = [b[0] - a[0] for a, b in zip(m, m[1:])]
            out[s] = dict(fps=round(1000 / st.mean(gaps), 1), gap_sd=round(st.pstdev(gaps), 2), worst=round(max(gaps), 1), gpu=round(st.median(x[2] for x in m), 2), gpu_max=round(max(x[2] for x in m), 2), cpu=round(st.median(x[1] for x in m), 2), redrawn=round(st.mean(x[3] for x in m), 3))
        return out, pace
if __name__ == "__main__":
    for label, kw in [x for x in (("ordinary drag", dict(plugin=False)), ("pinch", {}), ("pinch, no light", dict(light=False)), ("pinch, 125 Hz mouse", dict(hz=125))) if len(sys.argv) < 2 or sys.argv[1] in x[0]]:
        o, p = run(**kw); print(label, p or ""); [print("   ", s, v) for s, v in o.items()]
