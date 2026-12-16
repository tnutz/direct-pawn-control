"""dpctest.py: scripted DPC / Split Screen tests on the game PC, with checks so a spoiled run is never read as a result.

Written 2026-12-11 after a day of tests spoiled by things nobody checked for: the save block's clock was wrong (saves
were not blocked), the pause menu was open (robot presses did nothing), a visiting pawn started a hire talk (split
screen went to one view mid-test), the played pawn was killed (possession dropped), a "still" griffin flew 700 m off.

Every step here checks the game rather than assuming:
  saves     block_saves() writes bench/saveblock.json (DevBench.lua) and waits until the game reports the block on;
            save_files() / no_new_save() compare the save files' times, so a test can prove nothing was saved.
  ready     ready() closes the pause menu, refuses talks (DPC test guard), makes the party unkillable, starts co-op and
            split if asked, and fails loudly with the reason when it cannot.
  runs      run() resets the guard's counters, runs the test, and marks the run spoiled if any frame broke a
            condition (talk, pause, split off, possession lost). Spoiled runs are retried, never compared.
  restart   restart() kills only DD2.exe, starts it through Steam and loads the latest save (saves stay blocked).

Usage (python, from this folder):  python dpctest.py state | ready [--split] | block | unblock | restart
In-game half: DirectPawnControl testbench.lua ("guard" and "state" commands, dev builds) and TestGuide/DevBench.lua.
"""
import glob
import json
import os
import subprocess
import sys
import time
import uuid

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bench  # noqa: E402  (focus_game, press)

GAME = r"<game folder>"
DATA = os.path.join(GAME, "reframework", "data")
BENCH = os.path.join(DATA, "bench")

def _saves():
    "the game's save folder: the Steam account that saved last (no account number in this file, it becomes public)"
    found = glob.glob(os.path.join(os.environ.get("DD2_STEAM", r"C:\Games\Steam"), "userdata", "*", "2054970", "remote", "win64_save"))
    return max(found, key=lambda d: max([os.path.getmtime(e.path) for e in os.scandir(d)] or [0]), default="")


SAVES = _saves()
MODKIT = r"<repo>\dd2-modkit"


class TestError(Exception):
    pass


# ---------------------------------------------------------------------------------------------------------------- io
def _write_json(path, obj):
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(obj, f)
    for _ in range(20):  # the game may have the file open for a moment
        try:
            os.replace(tmp, path)
            return
        except PermissionError:
            time.sleep(0.05)
    raise TestError("could not write " + path)


def _read_json(path):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


def game_pid():
    out = subprocess.run(["tasklist", "/FI", "IMAGENAME eq DD2.exe", "/FO", "CSV", "/NH"], capture_output=True, text=True).stdout
    for line in out.splitlines():
        if "DD2.exe" in line:
            return int(line.split('","')[1])
    return None


def heartbeat():
    d = _read_json(os.path.join(BENCH, "heartbeat.json"))
    if d:
        d["age"] = time.time() - d.get("wall", 0)
    return d


def lua(code, timeout=8.0):
    """Run Lua in the game (DD2 Agent Bridge) and return its value. Retries the bridge's file race."""
    sys.path.insert(0, MODKIT)
    from dd2_modkit.bridge.client import DD2BridgeClient
    c = DD2BridgeClient()
    last = None
    for _ in range(5):
        try:
            r = c.send_request("eval", {"code": code}, timeout=timeout)
            res = r.get("result") or {}
            if r.get("error") or res.get("error"):
                raise TestError("lua error: %s" % (r.get("error") or res.get("error")))
            return res.get("return_value")
        except PermissionError as e:
            last = e
            time.sleep(0.2)
    raise TestError("bridge busy: %s" % last)


def cmd(d, timeout=6.0, tries=3):
    """Send one DPC command file entry and wait for its ack (by id). Returns the ack.
    Read-only commands (state) are sent again if the ack never comes: the game's write of the ack can fail while this
    side has the file open ("rename: Access is denied", seen 2026-12-11)."""
    for attempt in range(tries if d.get("cmd") == "state" else 1):
        e = dict(d)
        e["id"] = "t-" + uuid.uuid4().hex[:8]
        _write_json(os.path.join(DATA, "DPC_cmd.json"), e)
        t0 = time.time()
        while time.time() - t0 < timeout:
            a = _read_json(os.path.join(DATA, "DPC_cmd_ack.json"))
            if a and a.get("id") == e["id"]:
                if not str(a.get("result", "")).startswith(("ok", "guard on", "guard off", "guard counters")):
                    raise TestError("%s -> %s" % (d.get("cmd"), a.get("result")))
                return a
            time.sleep(0.25)
    raise TestError("no ack for %s (is DPC loaded and the game in the world?)" % d.get("cmd"))


def state():
    return cmd({"cmd": "state"}).get("state") or {}


# ------------------------------------------------------------------------------------------------------------- saves
def block_saves(secs=900):
    """Block saving for secs (renew by calling again). Waits until the game says the block is on."""
    _write_json(os.path.join(BENCH, "saveblock.json"),
                {"on": True, "until": int(time.time()) + secs, "mode": "flag", "run": "dpctest"})
    t0 = time.time()
    while time.time() - t0 < 6:
        h = heartbeat()
        if h and h["age"] < 3 and h.get("save_block") == "flag":
            return True
        time.sleep(0.5)
    raise TestError("save block not confirmed by the game (heartbeat: %s)" % heartbeat())


def unblock_saves():
    _write_json(os.path.join(BENCH, "saveblock.json"), {"on": False, "until": 0, "mode": "flag", "run": "dpctest"})


def save_files():
    out = {}
    for n in os.listdir(SAVES):
        out[n] = os.path.getmtime(os.path.join(SAVES, n))
    return out


def no_new_save(before):
    now = save_files()
    changed = [n for n, t in now.items() if before.get(n) != t]
    if changed:
        raise TestError("save files changed during the test: %s" % changed)
    return True


# ----------------------------------------------------------------------------------------------------------- restart
def restart(slot=0):
    """Kill DD2.exe only, start it through Steam, load the latest save. Saves are blocked before and after."""
    p = game_pid()
    if not p:  # it crashed or was closed: nothing can confirm the block yet, so leave it ready for the start to read
        _write_json(os.path.join(BENCH, "saveblock.json"),
                    {"on": True, "until": int(time.time()) + 900, "mode": "flag", "run": "dpctest"})
    else:
        try:
            block_saves()
        except TestError:
            # frozen: nothing can confirm. Only when its last beat (45 s old or more) had saves blocked and no save file
            # changes meanwhile; the block is in the file for the next start.
            h, before = heartbeat(), save_files()
            time.sleep(5)
            h2 = heartbeat()
            if not (h and h2 and h2["age"] > 45 and h2["clock"] == h["clock"] and h2.get("save_block") == "flag" and no_new_save(before)):
                raise
        subprocess.run(["taskkill", "/PID", str(p), "/F"], capture_output=True)
        for _ in range(30):
            if not game_pid():
                break
            time.sleep(1)
    try:
        os.replace(os.path.join(BENCH, "heartbeat.json"), os.path.join(BENCH, "heartbeat.prev.json"))
    except OSError:
        pass
    _write_json(os.path.join(BENCH, "autoload.json"), {"mode": "keys", "slot": slot, "id": "dpctest-%d" % time.time()})
    os.startfile("steam://rungameid/2054970")
    t0 = time.time()
    np = None
    while time.time() - t0 < 120 and not np:
        np = game_pid()
        time.sleep(2)
    if not np:
        raise TestError("the game did not start")
    title_t, pressed = None, False
    while time.time() - t0 < 420:
        h = heartbeat()
        if h and h["age"] < 10:
            if h.get("save_block") != "flag":
                block_saves()
            if h.get("in_game") and h.get("player"):
                time.sleep(8)  # the world settles; DPC's world guard waits a second too
                block_saves()
                return np
            if h.get("title"):
                title_t = title_t or time.time()
                if not pressed and time.time() - title_t > 3:
                    pressed = True
                    bench.focus_game(np)
                    for k in [{"wait": 10}, {"key": "ENTER"}, {"wait": 4}, {"key": "ENTER"}, {"wait": 3}, {"key": "SPACE"}]:
                        if "wait" in k:
                            time.sleep(k["wait"])
                        else:
                            bench.press(k["key"])
                            time.sleep(0.6)
        time.sleep(2)
    raise TestError("restart: not in the world after 7 minutes (heartbeat %s)" % heartbeat())


# ------------------------------------------------------------------------------------------------------------- ready
_LAST = {"split": False}


P2_NAMES = {1: "ch110008", 2: "ch111011"}  # party slots in the test save: the Archer, the Mage


def top_up():
    """Full health and stamina for every player: a tired caster's robot press starts no chant."""
    lua("""for _, ch in pairs(DPC_dbg.R.players()) do
        pcall(function() ch:call('get_StaminaManager'):call('recoverRemainingAmountAndMaxValueCompletely') end)
        pcall(function() ch:call('get_Hit'):call('recoverHpAndMaxHpCompletely', false) end)
    end return 1""")


def ready(split=False, p2_idx=2, allow_restart=True):
    """Bring the game to a testable state, or raise with the reason. Returns the state. In split, player 2 is put on
    party slot p2_idx even when co-op already runs with someone else."""
    _LAST.update(split=split, p2_idx=p2_idx)
    block_saves()
    st = state()
    if st.get("pause"):
        bench.focus_game(game_pid())
        bench.press("ESC")
        time.sleep(1.5)
        st = state()
        if st.get("pause"):
            raise TestError("the game stays paused (pause types %s)" % st.get("pause"))
    if st.get("talking"):  # the game's own stop first (ends a visiting pawn's hire talk), a restart if that fails
        lua("sdk.get_managed_singleton('app.TalkEventManager'):call('requestStopAll') return 1")
        time.sleep(3)
        st = state()
    if st.get("talking"):
        if not allow_restart:
            raise TestError("a talk is running (camera %s)" % st.get("camera"))
        restart()
        st = state()
    cmd({"cmd": "guard", "on": False})  # counters start clean below
    p2 = [p["name"] for p in st.get("players") or [] if p["pn"] == 2]
    if split and st.get("coop") and P2_NAMES.get(p2_idx) not in p2:
        cmd({"cmd": "coop", "on": False})
        time.sleep(3)
        st = state()
    if split and not st.get("coop"):
        cmd({"cmd": "coop", "idx": p2_idx})
        time.sleep(3)
        st = state()
    if split:
        t0 = time.time()
        while not st.get("split") and time.time() - t0 < 10:
            time.sleep(1)
            st = state()
        if not st.get("split"):
            raise TestError("split screen did not start (why: %s, camera %s)" % (st.get("split_why"), st.get("camera")))
        p2 = [p["name"] for p in st.get("players") or [] if p["pn"] == 2]
        if P2_NAMES.get(p2_idx) not in p2:
            raise TestError("player 2 is %s, not party slot %s" % (p2, p2_idx))
    cmd({"cmd": "guard", "on": True, "split": bool(split)})
    top_up()
    return state()


def draw_weapon():
    """After a load the weapon is put away and the first skill press only draws it (as in the base game): press once."""
    cmd({"cmd": "robot", "who": "pad", "secs": 0.2, "actions": ["Skill1"]})
    time.sleep(4)


def run(name, start, secs, read=None, retries=2, check=None):
    """One test run. start(): starts it (commands, Lua). After secs, read() returns the result.
    The run counts only if no frame broke the guard's conditions, and check(result) (if given) returns None; else it
    returns a reason and the run is retried (a robot press that never turned into the action, say)."""
    for attempt in range(retries + 1):
        cmd({"cmd": "guard", "reset": True})
        before = save_files()
        top_up()
        start()
        time.sleep(secs)
        g = state().get("guard") or {}
        no_new_save(before)
        breaks = {k: v for k, v in (g.get("breaks") or {}).items() if v}
        if not g.get("on"):
            breaks["guard off"] = 1
        result = None
        if not breaks:
            result = read() if read else None
            why = check(result) if check else None
            if why:
                breaks["check: " + str(why)] = 1
        if not breaks:
            return {"name": name, "ok": True, "result": result, "frames": g.get("frames"), "refused_talks": g.get("refused")}
        print("[dpctest] %s spoiled (%s), attempt %d; players: %s" % (name, breaks, attempt + 1, [
            (p["pn"], p["name"], p["hp"], p["node"]) for p in state().get("players") or []]), flush=True)
        ready(split=_LAST["split"], p2_idx=_LAST.get("p2_idx", 2))
    return {"name": name, "ok": False, "breaks": breaks, "result": result}


if __name__ == "__main__":
    a = sys.argv[1] if len(sys.argv) > 1 else "state"
    try:
        if a == "state":
            print(json.dumps(state(), indent=1))
        elif a == "ready":
            print(json.dumps(ready(split="--split" in sys.argv), indent=1))
        elif a == "block":
            print(block_saves())
        elif a == "unblock":
            unblock_saves()
            print("unblocked")
        elif a == "restart":
            print("pid", restart())
        else:
            print(__doc__)
    except TestError as e:
        print("FAILED:", e)
        sys.exit(1)
