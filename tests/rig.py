"""A Hyprland nobody can see, with the plugin in it and a mouse that is not there.
It has its own runtime folder, no seat and only virtual screens, so it cannot touch the desktop you are using."""
import json, os, pathlib, shutil, signal, subprocess as sp, sys, time
ROOT = pathlib.Path(__file__).resolve().parent.parent
BUILD = pathlib.Path(os.environ.get("XDG_CACHE_HOME", pathlib.Path.home() / ".cache")) / "omarchy-pinch/tests"
RT = pathlib.Path(f"/run/user/{os.getuid()}/pz")
FLAGS = "pixman-1 libdrm hyprland pangocairo libinput libudev wayland-server xkbcommon lua".split()

def build():
    BUILD.mkdir(parents=True, exist_ok=True)
    flags = sp.run(["pkg-config", "--cflags", *FLAGS], capture_output=True, text=True, check=True).stdout.split()
    def make(out, src, cmd):
        if not out.exists() or any(p.stat().st_mtime > out.stat().st_mtime for p in [*src, pathlib.Path("/usr/bin/Hyprland")]): sp.run(cmd, check=True)
    make(BUILD / "pinch.so", (ROOT / "native").iterdir(), [str(ROOT / "native/build.sh"), str(BUILD / "pinch.so")])
    make(BUILD / "driver.so", [ROOT / "tests/driver.cpp"], ["g++", "-O1", "-shared", "-fPIC", "-std=c++2b", "--no-gnu-unique", "-fno-access-control", str(ROOT / "tests/driver.cpp"), "-o", str(BUILD / "driver.so"), *flags])
    make(BUILD / "gpu.so", [ROOT / "tests/headless-gpu.cpp"], ["g++", "-shared", "-fPIC", "-O1", str(ROOT / "tests/headless-gpu.cpp"), "-o", str(BUILD / "gpu.so"), "-ldl"])

class Rig:
    """screens: [(name, w, h, x, y, scale, transform)]"""
    def __init__(self, out, screens=(("RIG", 1600, 1000, 0, 0, 1, 0),), extra="", anim=3.0, plugin=True):
        self.out = pathlib.Path(out).resolve(); shutil.rmtree(self.out, ignore_errors=True); self.out.mkdir(parents=True)
        signal.signal(signal.SIGTERM, lambda *_: sys.exit("stopped"))     # so __exit__ always runs
        shutil.rmtree(RT, ignore_errors=True); RT.mkdir(mode=0o700)
        self.env = {k: v for k, v in os.environ.items() if k in ("HOME", "PATH", "LANG", "USER")} | dict(
            XDG_RUNTIME_DIR=str(RT), HYPRLAND_HEADLESS_ONLY="1", HYPRLAND_NO_SD_VARS="1", PINCH_RIG="1", QT_QPA_PLATFORM="wayland", XCURSOR_SIZE="24",
            XDG_CONFIG_HOME=str(self.out / "cfg"), XDG_CACHE_HOME=str(self.out / "cache"), XDG_STATE_HOME=str(self.out / "state"))
        self.state = self.out / "state/omarchy-pinch/settings.lua"; self.state.parent.mkdir(parents=True); self.procs = []; self.screens, self.plugin = screens, plugin
        mons = "\n".join(f'hl.monitor({{ output = "{n}", mode = "{w}x{h}@60", position = "{x}x{y}", scale = "{s}", transform = {t} }})' for n, w, h, x, y, s, t in screens)
        (self.out / "h.lua").write_text(mons + f'''
hl.config({{ general = {{ gaps_in = 5, gaps_out = 10, border_size = 2, layout = "dwindle", col = {{ active_border = "rgba(e0a458ff)", inactive_border = "rgba(595959aa)" }} }},
  decoration = {{ rounding = 14, rounding_power = 2.6, active_opacity = 0.97, inactive_opacity = 0.92, blur = {{ enabled = true, size = 5, passes = 2 }}, shadow = {{ enabled = true, range = 26 }} }},
  misc = {{ disable_hyprland_logo = true, disable_splash_rendering = true, force_default_wallpaper = 0, disable_watchdog_warning = true }}, animations = {{ enabled = true }},
  dwindle = {{ force_split = 2, preserve_split = true, use_active_for_splits = true, split_width_multiplier = 0.7 }}, xwayland = {{ enabled = false }} }})
hl.curve("q", {{ type = "bezier", points = {{ {{0.23, 1}}, {{0.32, 1}} }} }})
hl.animation({{ leaf = "windows", enabled = true, speed = {anim}, bezier = "q" }})
hl.bind("SUPER + mouse:272", hl.dsp.window.drag(), {{ mouse = true }})
{extra}''')
    def __enter__(self):
        self.log = open(self.out / "hypr.log", "w")
        try:
            self.procs.append(sp.Popen(["Hyprland", "--config", str(self.out / "h.lua")], env=self.env | dict(LD_PRELOAD=str(BUILD / "gpu.so"), LIBSEAT_BACKEND="seatd", SEATD_SOCK="/nonexistent"), stdout=self.log, stderr=self.log, cwd=self.out))
            for _ in range(100):
                time.sleep(.1); s = list(RT.glob("hypr/*/.socket.sock")); w = [p for p in RT.glob("wayland-*") if p.suffix != ".lock"]
                if s and w: break
            else: sys.exit("no compositor; see hypr.log")
            self.env |= dict(HYPRLAND_INSTANCE_SIGNATURE=s[0].parent.name, WAYLAND_DISPLAY=w[0].name)
            assert self.env["HYPRLAND_INSTANCE_SIGNATURE"] != os.environ.get("HYPRLAND_INSTANCE_SIGNATURE")
            for n, *_ in self.screens: self.ctl("output", "create", "headless", n)
            time.sleep(.5)
            assert self.ctl("plugin", "load", str(BUILD / "driver.so")) == "ok"
            if self.plugin: r = self.ctl("plugin", "load", str(BUILD / "pinch.so")); assert r == "ok", r
            time.sleep(.5); e = self.ctl("configerrors"); assert not e or "no errors" in e, e
            return self
        except BaseException: self.__exit__(); raise
    def __exit__(self, *_):
        for p in reversed(self.procs): p.terminate()
        time.sleep(.4)
        for p in self.procs: p.kill()
        [shutil.copy(p, self.out / "hyprland.log") for p in RT.glob("hypr/*/hyprland.log")]; shutil.rmtree(RT, ignore_errors=True)
    def ctl(self, *a): return sp.run(["hyprctl", *a], env=self.env, capture_output=True, text=True, timeout=10).stdout.strip()
    def ev(self, x):
        r = self.ctl("eval", x); assert r == "ok", f"{x} -> {r}"
    def set(self, **k):
        self.state.write_text("return { " + ", ".join(f'["{a.replace("__", ".")}"] = ' + (f'"{b}"' if isinstance(b, str) else str(b).lower()) for a, b in k.items()) + " }"); return self.ctl("pinch", "reload")
    def status(self): return json.loads(self.ctl("pinch"))
    def alive(self): return self.procs[0].poll() is None and self.ctl("version") != ""
    def run(self, *a, wait=1.2): p = sp.Popen(a, env=self.env, stdout=self.log, stderr=self.log); self.procs.append(p); time.sleep(wait); return p
    def picture(self, name, png):
        f = self.out / (name + ".qml"); f.write_text(f'import QtQuick\nimport QtQuick.Window\nWindow {{ visible: true; width: 600; height: 500; color: "#0d1117"; title: "{name}"; Image {{ width: parent.width; fillMode: Image.PreserveAspectFit; mipmap: true; source: "file://{png}" }} }}'); return self.run("qml6", str(f))
    def wall(self, png):
        (self.out / "wall.qml").write_text(f'import Quickshell\nimport Quickshell.Wayland\nimport QtQuick\nVariants {{ model: Quickshell.screens\nPanelWindow {{ required property var modelData; screen: modelData; WlrLayershell.layer: WlrLayer.Background; exclusionMode: ExclusionMode.Ignore; anchors {{ top: true; bottom: true; left: true; right: true }} Image {{ anchors.fill: parent; fillMode: Image.PreserveAspectCrop; source: "file://{png}" }} }} }}'); self.run("qs", "-p", str(self.out / "wall.qml"), wait=1.5)
    def windows(self): return {c["title"]: c for c in json.loads(self.ctl("clients", "-j"))}
    def move(self, x, y): self.ev(f"hl.plugin.rig.move({x:.1f}, {y:.1f})")
    def glide(self, a, b, secs):
        t0 = time.time()
        while (t := (time.time() - t0) / secs) < 1:
            k = t * t * (3 - 2 * t); self.move(a[0] + (b[0] - a[0]) * k, a[1] + (b[1] - a[1]) * k); time.sleep(.012)
        self.move(*b)
    def down(self): self.ev("hl.plugin.rig.super(true)"); self.ev("hl.plugin.rig.button(true)")
    def up(self): self.ev("hl.plugin.rig.button(false)"); self.ev("hl.plugin.rig.super(false)")
    def snap(self, name, screen="RIG", how="snap"):
        s = next(x for x in self.screens if x[0] == screen); raw = self.out / (name + ".rgba"); self.ev(f"hl.plugin.rig.{how}('{screen}', '{raw}')")
        for _ in range(60):
            time.sleep(.05)
            if raw.exists(): break
        else: raise AssertionError("no frame came from " + screen)
        png = self.out / (name + ".png"); sp.run(["magick", "-size", f"{s[1]}x{s[2]}", "-depth", "8", f"rgba:{raw}", "-alpha", "off", str(png)], check=True); raw.unlink(); return png
    def leftovers(self, name, screen="RIG"):
        """Pixels on the screen now that would not be there if it were all drawn again."""
        a = self.snap(name + "-now", screen, "peek")
        for _ in range(4): b = self.snap(name + "-redrawn", screen)      # what is read back is a few frames old
        return int(float(sp.run(["magick", "compare", "-metric", "AE", "-fuzz", "6%", str(a), str(b), str(self.out / (name + "-left.png"))], capture_output=True, text=True).stderr.split()[0]))
