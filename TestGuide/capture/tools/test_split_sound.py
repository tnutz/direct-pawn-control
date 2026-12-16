"""Split screen: does the sound crackle when the players are far apart? Listens to the PC's own output (no microphone).

Player 2 (the Mage pawn) chants and casts Flagration in three settings: near the Arisen; far (about 100 m) with DPC's ranking fix;
far with the game's own ranking (CalcPriorityAtPlayerPos on, as before 0.9.180-dev17). From the recording:
  clicks/s   samples whose jump is over 12 times what the 5 ms around them does and loud enough to hear
  holes/s    the sound falling to silence for 2-40 ms between loud parts (a voice cut off and on)
  glitches   gaps Windows itself reports
The recording is measured and deleted. Other programs' sound would count too. Usage: test_split_sound.py [rounds]
"""
import json
import os
import subprocess
import sys
import tempfile
import time

import numpy as np

import dpctest as T

HERE = os.path.dirname(os.path.abspath(__file__))


def measure(path, rate, ch):
    x = np.fromfile(path, dtype="<f4").reshape(-1, ch)
    m = x[:, :2].mean(axis=1) if ch >= 2 else x[:, 0]
    secs = len(m) / rate
    d = np.abs(np.diff(m, 2))
    w = int(rate * 0.005)
    local = np.sqrt(np.convolve(d * d, np.ones(w) / w, "same")) + 1e-7
    med = np.median(local[local > 1e-6]) if (local > 1e-6).any() else 1e-6
    # a click: one jump far above its own surroundings with itself taken out
    out = np.sqrt(np.maximum(local ** 2 - d * d / w, 0)) + 1e-7
    idx = np.flatnonzero((d > 12 * out) & (d > 0.004))
    clicks = int((np.diff(idx) > w).sum() + 1) if len(idx) else 0
    b = int(rate * 0.001)
    e = np.sqrt((m[:len(m) // b * b].reshape(-1, b) ** 2).mean(axis=1))
    loud = np.median(e)
    q = e < max(loud * 0.02, 1e-5)
    holes, i = 0, 0
    while i < len(q):
        if q[i]:
            j = i
            while j < len(q) and q[j]:
                j += 1
            if 2 <= j - i <= 40 and i > 10 and j < len(q) - 10 and e[i - 10:i].mean() > loud * 0.3 and e[j:j + 10].mean() > loud * 0.3:
                holes += 1
            i = j
        i += 1
    return {"secs": round(secs, 1), "rms": round(float(np.sqrt((m * m).mean())), 4), "peak": round(float(np.abs(m).max()), 3),
            "clicks_per_s": round(clicks / secs, 2), "holes_per_s": round(holes / secs, 2), "texture": float("%.2g" % med)}


# the Arisen's place and one about 100 m off, for the save in use (another save: DPC_SPOTS="x, y, z;x, y, z")
SPOTS = os.environ.get("DPC_SPOTS", "50.1, 1.2, -110.6;157.0, 0.5, -111.7").split(";")


def place(far):
    # the Arisen at the test save's start, wherever the test before left him
    T.lua("DPC_dbg.R.players()[1]:call('warp(via.vec3, app.CharacterWarpOption)', Vector3f.new(%s), nil) return 1" % SPOTS[0])
    time.sleep(2)
    if far:
        T.lua("DPC_dbg.R.players()[2]:call('warp(via.vec3, app.CharacterWarpOption)', Vector3f.new(%s), nil) return 1" % SPOTS[1])
    else:
        T.lua("local p=DPC_dbg.R.players()[1]:call('get_Transform'):call('get_Position') "
              "DPC_dbg.R.players()[2]:call('warp(via.vec3, app.CharacterWarpOption)', Vector3f.new(p.x+3, p.y+0.5, p.z), nil) return 1")
    time.sleep(5)


def self_check():
    """The detector on made-up sound: clean noise and tones give nothing, 20 added clicks and 20 cut-outs are found."""
    rng = np.random.default_rng(1)
    n = 480000
    t = np.arange(n) / 48000
    m = 0.05 * np.sin(2 * np.pi * 220 * t) + 0.03 * np.sin(2 * np.pi * 1330 * t) + np.convolve(rng.normal(0, 0.02, n), np.ones(6) / 6, "same")
    bad = m.copy()
    for i in range(20):
        bad[10000 + i * 20000] += 0.2
        bad[20000 + i * 20000:20000 + i * 20000 + 480] = 0
    r = []
    for v in (m, bad):
        f = os.path.join(tempfile.gettempdir(), "dpc_self.f32")
        np.stack([v, v], 1).astype("<f4").tofile(f)
        r.append(measure(f, 48000, 2))
        os.remove(f)
    ok = r[0]["clicks_per_s"] == 0 and r[0]["holes_per_s"] == 0 and r[1]["clicks_per_s"] >= 1.8 and r[1]["holes_per_s"] >= 1.8
    print("detector self check:", "ok" if ok else "BAD", [(x["clicks_per_s"], x["holes_per_s"]) for x in r], flush=True)
    if not ok:
        raise T.TestError("the detector does not detect")


def one(name, far, old, act, follow=True):
    T.lua("DPC_SplitScreen.cfg.sound_follow=%s return 1" % ("true" if follow else "false"))
    place(far)
    d = T.state()["p12"]
    if (far and d < 60) or (not far and d > 25):
        raise T.TestError("players %.0f m apart in '%s'" % (d, name))
    out = os.path.join(tempfile.gettempdir(), "dpc_loop.f32")
    res = {}

    def start():
        T.lua("_G.SNDT=(_G.SNDT or 0)+1 local me=SNDT local old=%s _G.SNDP={n=0,on=0} local t0=os.clock() "
              "re.on_pre_application_entry('BeginRendering',function() if SNDT~=me or os.clock()-t0>14 then return end "
              "local d=DPC_dbg.R.pf_drv() if old then d:get_method('set_CalcPriorityAtPlayerPos(System.Boolean)'):call(nil,true) end "
              "SNDP.n=SNDP.n+1 pcall(function() local l=d:get_method('getListenerPosition'):call(nil,0) local P=DPC_dbg.R.players() "
              "for i=1,2 do local q=P[i]:call('get_Transform'):call('get_Position') local k='d'..i SNDP[k]=SNDP[k] or {} "
              "table.insert(SNDP[k],math.sqrt((l.x-q.x)^2+(l.y-q.y)^2+(l.z-q.z)^2)) end end) if d:get_method('get_CalcPriorityAtPlayerPos'):call(nil) then SNDP.on=SNDP.on+1 end end) return 1"
              % ("true" if old else "false"))
        p = subprocess.Popen(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", os.path.join(HERE, "loopback.ps1"),
                              "-Secs", "10", "-Out", out], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        time.sleep(2.0)
        T.lua("_G.SNN={} local me=SNN local t0=os.clock() re.on_frame(function() if SNN~=me or os.clock()-t0>9 then return end "
              "local a,b=DPC_dbg.R.node_names(DPC_dbg.R.players()[2]) if tostring(b):find('Firestorm') then me.chant=true end end) return 1")
        if act == "run":  # both run in circles: footsteps, cloth and gear of two players, the middle moving all the time
            T.cmd({"cmd": "robot", "who": "pad", "secs": 8, "actions": ["Dash"], "stick": [0.6, 0.8]})
            T.cmd({"cmd": "robot", "who": "arisen", "secs": 8, "stick": [0.6, 0.8], "actions": ["Dash"]})
        elif act == "cast":  # ("idle": nobody does anything, the background: wind, music, other programs)
            T.cmd({"cmd": "robot", "who": "pad", "secs": 7, "actions": ["Skill1"]})
        so, se = p.communicate(timeout=40)
        if p.returncode or not so.strip():
            raise T.TestError("recorder: %s" % se[-300:])
        rate, ch, frames, gl = (int(v) for v in so.split())
        res.clear()
        res.update(measure(out, rate, ch), glitches=gl)
        os.remove(out)

    def read():
        return {"act": act, "listener_to_p1_p2": json.loads(T.lua("local function med(t) table.sort(t) return math.floor(t[#t//2+1]*10)/10 end "
                "return json.dump_string({med(SNDP.d1),med(SNDP.d2)})")), "chant": T.lua("return tostring(SNN.chant)"), "apart": round(d), "apart_end": round(T.state()["p12"]), "game_ranking_frames": T.lua("return SNDP.on..'/'..SNDP.n"), **res}
    return T.run(name, start, 0.5, read, check=lambda r: "silence" if r.get("rms", 0) < 1e-5 else
                 "no chant" if act == "cast" and r["chant"] != "true" else None)


if __name__ == "__main__":
    try:
        self_check()
        T.ready(split=True, p2_idx=2)
        T.draw_weapon()
        for _ in range(int(sys.argv[1]) if len(sys.argv) > 1 else 1):
            for act in (("idle", "cast") if "--compare" in sys.argv else ("cast", "run")):
                for a in (("near", False, False, act), ("far, follow", True, False, act), ("far, middle", True, False, act, False)):
                    print(json.dumps(one(*a)), flush=True)
    except T.TestError as e:
        print("FAILED:", e)
        sys.exit(1)
    finally:
        T.lua("DPC_SplitScreen.cfg.sound_follow=true return 1")
