"""The settings panel, opened and used with a mouse in the rig: python3 tests/panel.py [OUTDIR]"""
import json, os, pathlib, shutil, sys, time
sys.path.insert(0, str(pathlib.Path(__file__).parent)); import rig
OUT = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else rig.BUILD / "panel"); rig.build(); bad = []
def ok(c, what):
    print(("ok  " if c else "NO  ") + what, flush=True)
    if not c: bad.append(what)
with rig.Rig(OUT, plugin=False) as r:
    (r.out / "state/omarchy").mkdir(); shutil.copytree(pathlib.Path.home() / ".local/state/omarchy/current", r.out / "state/omarchy/current")
    c = r.out / "cache/omarchy-pinch"; c.mkdir(parents=True); shutil.copy(rig.BUILD / "pinch.so", c / "pinch.so")      # saves building it again
    mine = r.out / "cfg/omarchy-pinch/motions"; mine.mkdir(parents=True)
    shell = pathlib.Path("/usr/share/omarchy/shell"); conf = r.out / "config"; conf.mkdir()
    for p in shell.iterdir():
        if p.name != "shell.qml": (conf / p.name).symlink_to(p)
    (conf / "shell.qml").write_text(f'''import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
ShellRoot {{ PanelWindow {{ anchors {{ top: true; left: true; right: true }} implicitHeight: 30; color: Commons.Color.bar.background
  PluginBarApi {{ id: api; pluginId: "brownfamilysports.pinch"; moduleName: "brownfamilysports.pinch"; foreground: Commons.Color.foreground; barForeground: Commons.Color.foreground; background: Commons.Color.bar.background; urgent: Commons.Color.urgent; fontFamily: Style.font.family; barSize: 30 }}
  Item {{ id: host; anchors.right: parent.right; anchors.rightMargin: 300; width: 40; height: 30 }}
  Component.onCompleted: {{ var c = Qt.createComponent("file://{rig.ROOT}/BarWidget.qml"); if (c.status !== Component.Ready) {{ console.log("BROKEN " + c.errorString()); return }}
    var w = c.createObject(host, {{ height: 30, bar: api }}); w.anchors.fill = host; w.popupOpenChanged.connect(function() {{ console.log("OPEN " + w.popupOpen) }}) }} }} }}''')
    r.env |= {"OMARCHY_PATH": "/usr/share/omarchy"}; r.run("quickshell", "-p", str(conf), "--no-color", wait=3)
    get = lambda: json.loads(__import__("subprocess").run([str(rig.ROOT / "bin/pinch"), "status"], env=r.env, capture_output=True, text=True).stdout)
    def click(x, y, wait=.7): r.move(x - 3, y); time.sleep(.05); r.move(x, y); time.sleep(.15); r.ev("hl.plugin.rig.button(true)"); time.sleep(.05); r.ev("hl.plugin.rig.button(false)"); time.sleep(wait)
    def pull(x0, x1, y):
        r.move(x0, y); time.sleep(.1); r.ev("hl.plugin.rig.button(true)"); r.glide((x0, y), (x1, y), .4); r.ev("hl.plugin.rig.button(false)"); time.sleep(.8)
    click(1280, 15, 1.2); r.snap("open"); g = get(); ok(g["settings"]["motion"] == "dangle" and not g["settings"]["on"], "opens switched off, on Dangle")
    click(1431, 68, 2.5); g = get(); ok(g["settings"]["on"] and g["live"] and g["live"]["on"], f"the switch loads it into Hyprland {g['problem']}")
    pull(1216, 1300, 200); g = get(); ok(g["settings"]["size"] > 100, f"the size bar drags: {g['settings']['size']} px")
    pull(1228, 1280, 230); g = get(); ok(g["settings"]["ms"] > 250, f"the time bar drags: {g['settings']['ms']} ms")
    pull(1247, 1340, 260); g = get(); ok(g["settings"].get("dangle.swing", 1) > 1.4, f"so does Dangle's own bar: swing {g['settings'].get('dangle.swing')}")
    click(1430, 374); ok(get()["settings"]["light"] is False, "the light switches off")
    r.snap("used"); click(1349, 136); g = get(); ok(g["settings"]["motion"] == "tube" and g["live"]["motion"] == "tube", "a motion is picked, and is live at once"); r.snap("tube")
    (mine / "wobble.lua").write_text('return { name = "Wobble", order = 60, about = "Dropped in a folder a second ago", knobs = { { id = "much", name = "How much", min = 0, max = 10, step = 1, default = 4 } }, frame = function(m) return { box = kit.mixbox(m.full, m.tiny, kit.shut(m)), turn = m.set.much * math.sin(m.time * 20) * m.u } end }')
    click(1280, 15, .8); click(1280, 15, 1.2); click(1153, 170); g = get(); ok(g["settings"]["motion"] == "wobble", "a new file in the folder is a new button"); r.snap("wobble")
    (mine / "broken.lua").write_text("return { name = 'Broken' }"); click(1280, 15, .8); click(1280, 15, 1.2); r.snap("broken"); ok("frame function" in json.dumps(get()["broken"]), "a broken file is named in the panel")
    click(1431, 68, 1.5); ok(get()["settings"]["on"] is False and r.alive(), "and it switches off")
    # An update: an older build is running, and switching on again has to put this one in its place.
    sh = __import__("subprocess"); so = c / "pinch.so"; r.ctl("plugin", "unload", str(so))
    sh.run([str(rig.ROOT / "native/build.sh"), str(so)], env=os.environ | {"EXTRA": '-UPINCH_BUILD -DPINCH_BUILD="old"'}, check=True)
    assert r.ctl("plugin", "load", str(so)) == "ok"; was = r.status()["build"]; os.utime(so, (1, 1)); click(1431, 68, 1); t0 = time.time()
    while time.time() - t0 < 60 and not (r.status() if r.ctl("pinch").startswith("{") else {"build": was})["build"] != was: time.sleep(.5)
    time.sleep(1); ok(was == "old" and r.status()["build"] != was and r.status()["on"] and r.alive() and r.ctl("plugin", "list").count("Plugin pinch ") == 1, f"switching on replaces an older build that is running: {r.status()['build']}")
    log = (r.out / "hypr.log").read_text(); w = [l for l in log.splitlines() if "WARN scene" in l or "BROKEN" in l or "rror:" in l]; ok(not w, f"the panel logged no errors {w[:3]}")
print("all good" if not bad else f"{len(bad)} FAILED")
sys.exit(bool(bad))
