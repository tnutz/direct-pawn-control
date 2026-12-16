"""Stability: fast character switches in co-op, menus opened and closed in split, then a long split fight.

Every part ends with the same questions: did the game stay up (same process), did split stay up, did DPC or Split
Screen log or count an error, was a save written. Key presses go out only while the game is the window in front.
Usage: python test_soak.py [minutes of fight]
"""
import ctypes
import json
import os
import sys
import time

import bench
import dpctest as T

LOG = os.path.join(os.path.dirname(os.path.dirname(T.DATA)), "re2_framework_log.txt")


def log_errors(pos):
    with open(LOG, encoding="utf-8", errors="replace") as f:
        f.seek(pos)
        t = f.read()
    bad = [l.strip()[:260] for l in t.splitlines() if ("[error]" in l.lower() or "error in " in l.lower() or "exception" in l.lower())]
    return bad


def front():
    pid = ctypes.c_ulong()
    u = ctypes.windll.user32
    u.GetWindowThreadProcessId(u.GetForegroundWindow(), ctypes.byref(pid))
    return pid.value == T.game_pid()


def press(k):
    if not front():
        bench.focus_game(T.game_pid())
        time.sleep(0.5)
    if not front():
        raise T.TestError("the game is not the window in front: no keys sent")
    bench.press(k)


def counters():
    return json.loads(T.lua("local S,R=DPC_SplitScreen,DPC_dbg.R return json.dump_string({split=S.active==true,split_errors=S.st.errors,"
                            "halted=S.halted,guard_steps=S.guard and S.guard.steps,lod=S.lodv and S.lodv.err,grass=S.grass and S.grass.err,"
                            "lkv=R.lkv and R.lkv.err,sbn=R.sbn and R.sbn.err,sb=R.sb and R.sb.err,eb=R.eb and R.eb.err,"
                            "lis=R.lis and R.lis.errs,dodge=R.dodge and R.dodge.err,cring=R.cring and R.cring.err,mem_mb=collectgarbage('count')/1024})"))


def part(name, fn):
    pid, saves, pos = T.game_pid(), T.save_files(), os.path.getsize(LOG)
    a = counters()
    extra = fn() or {}
    time.sleep(2)
    if T.game_pid() != pid:
        raise T.TestError("%s: the game went down" % name)
    T.no_new_save(saves)
    b = counters()
    grew = {k: (a.get(k) or 0, b[k]) for k in b if k not in ("split", "mem_mb", "halted") and (b[k] or 0) > (a.get(k) or 0)}
    errs = log_errors(pos)
    ok = b["split"] and not b.get("halted") and not grew and not errs
    print(json.dumps({"part": name, "ok": bool(ok), "errors_grew": grew, "log_errors": errs[:6], "n_log_errors": len(errs),
                      "lua_mb": [round(a["mem_mb"]), round(b["mem_mb"])], **extra}), flush=True)
    return ok


def switches():
    done = 0
    for _ in range(40):
        try:
            T.cmd({"cmd": "cp_next", "player": 1})
            done += 1
        except T.TestError:
            pass
        time.sleep(0.35)
    return {"switches": done}


def menus():
    opened = 0
    for k in ("ESC", "TAB", "M"):
        for _ in range(6):
            press(k)
            time.sleep(2.0)
            p = T.lua("return tostring(sdk.get_managed_singleton('app.PauseManager'):get_field('CurrentPauseTypes'))")
            opened += p != "0"
            press("ESC" if k != "TAB" else "TAB")
            time.sleep(1.8)
            for _ in range(3):
                if T.lua("return tostring(sdk.get_managed_singleton('app.PauseManager'):get_field('CurrentPauseTypes'))") == "0":
                    break
                press("ESC")
                time.sleep(1.5)
    time.sleep(4)
    return {"menus_open": opened, "of": 18, "pause_after": T.state().get("pause")}


def fight(minutes):
    def f():
        T.lua("_G.FPS={n=0,t0=os.clock(),worst=0,last=os.clock()} local me=FPS re.on_frame(function() if FPS~=me then return end "
              "local t=os.clock() me.worst=math.max(me.worst,t-me.last) me.last=t me.n=me.n+1 me.t=t-me.t0 end) return 1")
        end, i = time.time() + minutes * 60, 0
        acts = [{"actions": ["Skill1"], "secs": 7}, {"actions": ["AttackS"], "secs": 3}, {"stick": [0.5, 0.9], "actions": ["Dash"], "secs": 5},
                {"actions": ["Skill2"], "secs": 6}, {"stick": [-0.7, -0.7], "secs": 4}, {"actions": ["Jump"], "secs": 1}]
        home = json.loads(T.lua("local p=DPC_dbg.R.players()[1]:call('get_Transform'):call('get_Position') return json.dump_string({p.x,p.y,p.z})"))
        while time.time() < end:
            if i % 8 == 0:
                T.block_saves()
                T.cmd({"cmd": "despawn"})
                time.sleep(1.5)
                T.cmd({"cmd": "spawn", "cid": "ch220000_00", "count": 4, "dist": 9, "around": "pawn", "tough": True})
            T.top_up()
            # back to the starting spot before each action: the first run dashed player 2 off a cliff into the Brine
            T.lua("local P=DPC_dbg.R.players() if P[2] then P[2]:call('warp(via.vec3, app.CharacterWarpOption)', "
                  "Vector3f.new(%f, %f, %f), nil) end return 1" % (home[0] + 2, home[1] + 0.3, home[2]))
            time.sleep(0.7)
            a = acts[i % len(acts)]
            T.cmd({"cmd": "robot", "who": "pad", **a})
            time.sleep(a["secs"] + 0.5)
            if not T.state().get("split"):
                raise T.TestError("split fight: split ended after %d actions (last: %s)" % (i + 1, a))
            i += 1
        T.cmd({"cmd": "despawn"})
        r = json.loads(T.lua("return json.dump_string(FPS)"))
        return {"minutes": minutes, "fps": round(r["n"] / r["t"], 1), "worst_frame_ms": round(r["worst"] * 1000),                 "guard": T.state()["guard"]}
    return f


if __name__ == "__main__":
    ok = True
    try:
        T.ready(split=True, p2_idx=2)
        ok &= part("40 fast switches", switches)
        T.ready(split=True, p2_idx=2)
        ok &= part("menus", menus)
        T.ready(split=True, p2_idx=2)
        ok &= part("split fight", fight(float(sys.argv[1]) if len(sys.argv) > 1 else 6))
    except T.TestError as e:
        print("FAILED:", e)
        ok = False
    sys.exit(0 if ok else 1)
