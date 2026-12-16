"""Files that are broken, huge, endless or not files at all: python3 tests/files.py. Needs no Hyprland."""
import json, os, pathlib, shutil, subprocess as sp, sys, tempfile, time
ROOT = pathlib.Path(__file__).resolve().parents[1]; T = pathlib.Path(tempfile.mkdtemp(prefix="pinch-files-")); bad = []
env = os.environ | {"XDG_STATE_HOME": str(T / "state"), "XDG_CONFIG_HOME": str(T / "config"), "XDG_CACHE_HOME": str(T / "cache"), "HYPRLAND_INSTANCE_SIGNATURE": "none"}
F = T / "state/omarchy-pinch/settings.lua"; M = T / "config/omarchy-pinch/motions"; F.parent.mkdir(parents=True); M.mkdir(parents=True)
def ok(c, what):
    print(("ok  " if c else "NO  ") + what, flush=True)
    if not c: bad.append(what)
def status():
    t = time.time(); p = sp.run([ROOT / "bin/pinch", "status"], env=env, capture_output=True, text=True, timeout=30)
    return (json.loads(p.stdout) if p.returncode == 0 and p.stdout else None), time.time() - t
sp.run(["g++", "-std=c++23", "-fsanitize=address,undefined", ROOT / "tests/host.cpp", "-o", T / "host", "-llua"], check=True)

# The settings file, through both of its readers: the panel's and the one inside Hyprland.
NEW = 'return {\n  ["dangle.swing"] = 1.7,\n  ["light"] = false,\n  ["motion"] = "tube",\n  ["on"] = true,\n  ["size"] = 120,\n}\n'
CASES = [("as Pinch writes it", NEW, 120), ("as an early version wrote it", 'return { on = true, motion = "tube", size = 120 }', 120), ("on one line, no comma at the end", 'return {["size"] = 120}', 120),
    ("empty", "", None), ("cut off half way", NEW[:60], None), ("not a table", "return 5", None), ("a program", "while true do end", None), ("a program inside the table", 'return { ["size"] = (function() while true do end end)() }', None),
    ("a call", 'return { ["size"] = os.exit() }', None), ("a memory hog", 'return { ["size"] = ("x"):rep(1e10) }', None), ("something after the table", NEW + "os.exit()", None), ("infinity", 'return { ["size"] = 1e999 }', None), ("a hexadecimal number", 'return { ["size"] = 0x78 }', None),
    ("two thousand settings", "return {" + "".join(f'["a.k{i}"] = 1,' for i in range(999)) + "}", None), ("20 KB of spaces", "return { " + " " * 20000 + '["size"] = 120 }', None), ("bytes that are no text", "return { \x00\xff }", None)]
for what, text, size in CASES:
    F.write_bytes(text.encode("latin-1")); g, took = status(); n = sp.run([T / "host", "settings", F], capture_output=True, text=True, timeout=10).stdout.split("\n")
    want = 215 if size is None else size
    ok(g and g["settings"]["size"] == want and (n[0] == "refused" if size is None else n[0] == "read" and "size 120" in n) and took < 2, f"settings, {what}: {'left at the first ones' if size is None else 'read'} by both")
F.write_text('return { ["size"] = 9999, ["ms"] = -4, ["on"] = "yes", ["motion"] = 7, ["nonsense"] = 3 }'); g, _ = status(); s = g["settings"]
ok((s["size"], s["ms"], s["on"], s["motion"], "nonsense" in s) == (400, 40, False, "dangle", False), "settings of the wrong kind or out of range are put right")
F.unlink(); os.mkfifo(F); g, took = status(); n = sp.run([T / "host", "settings", F], capture_output=True, text=True, timeout=10).stdout
ok(g and took < 2 and n == "refused", "a pipe in place of the settings is not waited on"); F.unlink()
sp.run([ROOT / "bin/pinch", "set", "dangle.swing", "1.7"], env=env, check=True); ok(status()[0]["settings"]["dangle.swing"] == 1.7 and "dangle.swing 1.7" in sp.run([T / "host", "settings", F], capture_output=True, text=True).stdout, "what is set is read back by both")

# Motions, as the panel reads them to make its list.
GOOD = "return { name = 'Fine', frame = function(m) return { box = m.full } end }"
for n, body in {"endless": "while true do end", "hog": "local t = {} for i = 1, 1e9 do t[i] = table.create(100000) end " + GOOD, "doubling": "local s = 'x' for i = 1, 60 do s = s .. s end " + GOOD, "loop": "local k = { id = 'a', name = 'A', min = 0, max = 1, default = 0 } k.step = k return { name = 'x', knobs = { k }, frame = function() end }",
    "order": "return { name = 'x', order = {}, frame = function() end }", "shout": "local s = 'x' for i = 1, 20 do s = s .. s end return { name = s, frame = function() end }", "huge": "--" + "x" * (1 << 20) + "\n" + GOOD, "fine": GOOD}.items(): (M / f"{n}.lua").write_text(body)
os.mkfifo(M / "pipe.lua"); g, took = status(); why = {b["id"]: b["why"] for b in g["broken"]} if g else {}
for n, w in why.items(): print(f"    {n}: {w[:90]}")
ok(g and set(why) == {"endless", "hog", "doubling", "loop", "order", "shout", "huge", "pipe"}, f"eight bad motions are named as broken, in {took:.1f} s"); ok(g and {"fine", "dangle", "crunch"} <= {m["id"] for m in g["motions"]}, "and the good ones are still there"); ok(took < 5, "soon enough for the panel")
for i in range(300): (M / f"endless{i}.lua").write_text("while true do end")
g, took = status(); ok(took < 12 and g and "dangle" in {m["id"] for m in g["motions"]}, f"three hundred endless ones take {took:.1f} s at most, and Pinch's own are still there")
shutil.rmtree(T); print("all good" if not bad else f"{len(bad)} FAILED"); sys.exit(bool(bad))
