"""Three and four players fighting for minutes, every layout, with a picture of each. python test_four.py <folder> [minutes]

Player 1 on the keyboard (real key presses), player 2 the test robot, players 3 and 4 made-up controllers: all move,
attack and use skills the whole time, cameras turned to the enemy. The layout changes every 30 s. Fails when the game
stops answering, Split Screen or DPC counts an error, a player is lost, or someone never moved or never attacked.
"""
import json
import os
import random
import sys
import time

import bench
import daylight
import dpctest as T
import extra_pads as X
import fps
import shot
import steer

STAT = """local R,SS=DPC_dbg.R,DPC_SplitScreen local P=R.players() local o={kind=tostring(SS.kind),err=SS.st.errors,last=tostring(SS.st.last_error),grass=SS.st.grass_err,p={}}
for i=1,4 do if P[i] then local p=P[i]:call('get_Transform'):call('get_Position') o.p[i]={x=p.x,z=p.z,node=(function() local b,u=R.node_names(P[i]) b,u=tostring(b):gsub('.*%.',''),tostring(u):gsub('.*%.','') return u:find('Job') and u or b end)(),hp=P[i]:call('get_Hit'):call('get_Hp')} end end
return json.dump_string(o)"""
# around the place the save loads at (0.2.2-dev80: fixed numbers belonged to one save)
SPOTS = ("local P=DPC_dbg.R.players() _G.T4=_G.T4 or (function() local p=P[1]:call('get_Transform'):call('get_Position') return {p.x,p.y,p.z} end)() "
         "local s={{0,0},{3,2},{-2,4},{-5,0}} for i=1,4 do if P[i] then P[i]:call('warp(via.vec3, app.CharacterWarpOption)',"
         "Vector3f.new(T4[1]+s[i][1],T4[2]+0.6,T4[3]+s[i][2]),nil) end end return 1")


P2 = {"next": 0}


def act():
    """A second of everybody doing something."""
    sk = lambda: random.choice(["AttackS", "AttackL", "Skill1", "Skill2", "Skill3", "Skill4"])
    st = lambda: random.uniform(-1, 1)
    if time.time() >= P2["next"]:  # the Mage of this save has one skill, slot 1, a long cast: held for 5 s
        P2["next"] = time.time() + 7
        T.cmd({"cmd": "robot", "who": "pad", "secs": 5, "actions": ["Skill1"]})
    for n in (3, 4):
        if T.lua("return tostring(XPAD and XPAD.devs[%d]~=nil)" % n) == "true":
            X.pad(n, 0.9, st(), st(), 0, 0, [sk()])
    if shot.front():
        bench.press(random.choice(["Q", "E", "F", "W", "SPACE"]))


def phase(name, n, layout, secs, folder, seen):
    T.lua("DPC_SplitScreen.cfg.%s=%d return 1" % ("layout" if n == 2 else "layout%d" % n, layout))
    T.block_saves()
    T.top_up()
    T.lua(SPOTS)  # together again: fights drift apart
    if shot.front():  # the map opened and closed: every camera stops and comes back
        bench.press("M")
        time.sleep(3)
        bench.press("ESC")
        time.sleep(3)
    end = time.time() + secs
    shots = 0
    heal = time.time() + 6
    while time.time() < end:
        act()
        if time.time() > heal:  # robots don't dodge: a pawn killed for good leaves the party and ends the test
            heal = time.time() + 6
            T.top_up()
        s = json.loads(T.lua(STAT))
        ps = [p for p in (s["p"].values() if isinstance(s["p"], dict) else s["p"]) if p]
        if len(ps) != n:
            raise T.TestError("%s: %d players, expected %d" % (name, len(ps), n))
        for i, p in enumerate(ps):
            e = seen.setdefault((n, i + 1), {"nodes": set(), "xs": []})
            e["nodes"].add(p["node"])
            e["xs"].append((p["x"], p["z"]))
        if shots == 0 and time.time() > end - secs * 0.5:
            shots = 1
            shot.shot(os.path.join(folder, "c_%s.jpg" % name), 2560)
            if name in ("2side", "3across", "4grid", "4across"):
                shot.record(os.path.join(folder, "c_%s.mp4" % name), 12)
        time.sleep(0.5)
    print("%-10s kind=%s split errors=%s %s  %s" % (name, s["kind"], s["err"], s["last"], fps.fps(4)), flush=True)
    return s["err"]


def enemies():
    T.cmd({"cmd": "spawn", "cid": "ch250000_00", "count": 1, "dist": 14, "around": "pawn", "still": False, "tough": True})
    T.cmd({"cmd": "spawn", "cid": "ch220000_00", "count": 3, "dist": 9, "around": "pawn", "still": False, "tough": True})


def go(folder, minutes):
    T.restart()
    T.block_saves()
    T.ready(split=True, p2_idx=2)
    daylight.noon()
    T.lua(SPOTS)
    time.sleep(6)
    seen, errs = {}, 0
    enemies()
    steer.steer("ch250000", 3600)
    phase("2side", 2, 2, 45, folder, seen)
    X.join(3)
    time.sleep(3)
    for name, lay in (("3across", 2), ("3grid", 3)):
        errs = phase(name, 3, lay, 45, folder, seen)
    X.join(4)
    time.sleep(3)
    k, t0 = 0, time.time()
    while time.time() - t0 < minutes * 60:
        name, lay = (("4grid", 1), ("4across", 2))[k % 2]
        errs = phase(name if k < 2 else "%s_%d" % (name, k), 4, lay, 45, folder, seen)
        if k % 4 == 3:
            enemies()
        k += 1
    bad = []
    for (n, i), e in sorted(seen.items()):
        span = max(abs(a[0] - b[0]) + abs(a[1] - b[1]) for a in e["xs"] for b in e["xs"][::5])
        fights = sorted(x for x in e["nodes"] if "Job" in x)
        print("%d players, player %d: moved over %.0f m, %d different attack moves: %s" % (n, i, span, len(fights), ", ".join(fights)[:150]))
        if span < 1 or (not fights and i > 1):
            bad.append((n, i))
    print(json.dumps({"split_errors": errs, "idle_players": bad, "pass": errs == 0 and not bad}))


if __name__ == "__main__":
    try:
        go(sys.argv[1], float(sys.argv[2]) if len(sys.argv) > 2 else 6)
    except T.TestError as e:
        print("FAILED:", e)
        sys.exit(1)
