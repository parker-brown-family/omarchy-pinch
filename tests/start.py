"""What the bar runs as it starts, `pinch start`, tried on the rig: python3 tests/start.py"""
import pathlib, shutil, subprocess as sp, sys, time
sys.path.insert(0, str(pathlib.Path(__file__).parent)); import rig
rig.build(); bad = []
def ok(c, what):
    print(("ok  " if c else "NO  ") + what, flush=True)
    if not c: bad.append(what)
with rig.Rig(rig.BUILD / "start", plugin=False) as r:
    tool = str(rig.ROOT / "bin/pinch"); c = r.out / "cache/omarchy-pinch"; c.mkdir(parents=True); so = c / "pinch.so"; shutil.copy(rig.BUILD / "pinch.so", so)
    mark, problem = r.state.parent / "carrying", r.state.parent / "problem"
    def start(n=1): ps = [sp.Popen([tool, "start"], env=r.env, stdout=r.log, stderr=r.log) for _ in range(n)]; [p.wait(60) for p in ps]; time.sleep(.3)
    here = lambda: r.ctl("plugin", "list").count("Plugin pinch ")
    start(); ok(here() == 0, "never switched on, it does nothing")
    r.state.write_text('return { on = true }'); start(3); ok(here() == 1 and not mark.exists() and not problem.exists(), "left on, three screens start it once")
    r.ctl("plugin", "unload", str(so)); time.sleep(.5); mark.touch(); start()
    ok(here() == 0 and not mark.exists() and "went down" in problem.read_text() and "false" in r.state.read_text(), "after a crash it stays off and says why")
    start(); ok(here() == 0, "and stays off the next time too")
    sp.run([tool, "on"], env=r.env, stdout=r.log, stderr=r.log, timeout=90); ok(here() == 1 and not problem.exists(), "until it is switched on again")
    was = r.status()["build"]; new = c / "new"; new.write_bytes(b"not a plugin"); new.rename(so); start(); ok(here() == 1 and r.status()["build"] == was, "one that is running is left alone")
    sp.run([tool, "unload"], env=r.env, stdout=r.log, stderr=r.log); time.sleep(.5); ok(here() == 0 and r.alive(), "`pinch unload` takes it out")
print("all good" if not bad else f"{len(bad)} FAILED"); sys.exit(bool(bad))
