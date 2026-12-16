"""Split screen: player 2's Flagration lock-on holds a part of a large enemy while the Arisen is far away (R.lkv).

A/B with DirectPawnControl cfg.split_lock_own_view off / on. Setup, all checked: saves blocked, split on, player 2 on
the Mage pawn (a Mage with Flagration in slot 1) more than 80 m from the Arisen, a still and unkillable cyclops within 15 m of
her, her view turned to it. Each run: a robot chant of 7 s; the recorder logs, for every frame of the chant, the parts
in her lock-on list, the ring count and her facing. A run counts only if the test guard saw no talk, pause, split-off
or lost possession. Usage: python test_split_lockon.py [rounds]
"""
import json
import sys
import time

import dpctest as T

REC = r"""
local R, SS = DPC_dbg.R, DPC_SplitScreen
_G.LKR = { rows = {}, t0 = os.clock(), gen = (_G.LKR and _G.LKR.gen or 0) + 1 }
local me = LKR
local ch = R.players()[2]
local g
for _, u in ipairs(DPC_dbg.spawner_units and DPC_dbg.spawner_units() or {}) do g = g or u end
local m = sdk.get_managed_singleton('app.LockOnTargetManager')
local en = m:get_field('IDToWork'):call('GetEnumerator')
while en:call('MoveNext') do
  local kv = en:call('get_Current'); local w = kv:get_field('value') or kv:call('get_Value')
  local c = w and w:get_field('<Character>k__BackingField')
  if c and c:call('get_GameObject'):call('get_Name'):find('^' .. ENEMY) then g = c end
end
if not g then return 'no enemy' end
local function aim()
  local p = ch:call('get_Transform'):call('get_Position'); local q = g:call('get_Transform'):call('get_Position')
  SS.cams[2].yaw = math.atan(-(q.x - p.x), -(q.z - p.z)); SS.cams[2].elev = 0.15
end
re.on_frame(function()
  if _G.LKR ~= me or os.clock() - me.t0 > 16 then return end
  pcall(function()
    if os.clock() - me.t0 < 1.0 then aim() end
    local n0, n1 = R.node_names(ch)
    if tostring(n0):find('Damage') or tostring(n0):find('Caught') then me.hit = (me.hit or 0) + 1 end
    local node = (n1 or ''):gsub('.*%.', '')
    if not node:find('Firestorm') then return end
    local tl = DPC_dbg.native.lock:get_field('Targets')
    local ps = {}
    for i = 0, tl:call('get_Count') - 1 do ps[#ps + 1] = tostring(tl:call('get_Item', i):get_field('LockOnJointName')) end
    local f = ch:call('get_Transform'):call('get_AxisZ')
    me.rows[#me.rows + 1] = { node = node, parts = table.concat(ps, ','), ring = R.cs and R.cs.last and #R.cs.last or 0,
                              yaw = math.deg(math.atan(f.x, f.z)) }
  end)
end)
return 'rec'
"""


def summarize(rows):
    rows = rows or []
    n = len(rows)
    if not n:
        return {"frames": 0}
    held = sum(1 for r in rows if r["parts"])
    flips = sum(1 for a, b in zip(rows, rows[1:]) if bool(a["parts"]) != bool(b["parts"]))
    turn = sum(abs((b["yaw"] - a["yaw"] + 180) % 360 - 180) for a, b in zip(rows, rows[1:]))
    parts = {}
    for r in rows:
        for p in filter(None, r["parts"].split(",")):
            parts[p] = parts.get(p, 0) + 1
    return {"frames": n, "part_held": round(held / n, 2), "flips": flips, "turn_deg": round(turn),
            "cast": any(r["node"].startswith("JobMagicUser_Cast") for r in rows),
            "ring_up": round(sum(1 for r in rows if r["ring"]) / n, 2), "parts": parts}


def enemy_near(st, m=15):
    ps = {p["pn"]: p for p in st["players"]}
    p2 = (ps.get(2) or ps[1])["pos"]  # player 2, or in single player the one played character
    return [e for e in (st.get("enemies") or []) if ((e["pos"][0] - p2[0]) ** 2 + (e["pos"][2] - p2[2]) ** 2) ** 0.5 < m]


def setup(enemy="ch250000_00"):
    st = T.ready(split=True)
    if (st.get("p12") or 0) < 80:  # a fixed open spot 99 m from where the test save starts the Arisen (walking stalled at 41 m)
        # (the Arisen back at the save's start: an earlier test may have left him by her spot)
        T.lua("DPC_dbg.R.players()[1]:call('warp(via.vec3, app.CharacterWarpOption)', Vector3f.new(3.3, 3.2, -29.8), nil) return 1")
        T.lua("DPC_dbg.R.players()[2]:call('warp(via.vec3, app.CharacterWarpOption)', Vector3f.new(71.0, 6.5, 43.0), nil) return 1")
        time.sleep(3)
        st = T.state()
        if (st.get("p12") or 0) < 80:
            raise T.TestError("player 2 is only %.0f m from the Arisen" % (st.get("p12") or 0))
    T.cmd({"cmd": "despawn"})
    time.sleep(2)
    T.cmd({"cmd": "spawn", "cid": enemy, "count": 1, "dist": 10, "angle": 0, "still": True, "tough": True, "around": "pawn"})
    time.sleep(8)
    st = T.state()
    T.draw_weapon()
    if not enemy_near(st):
        raise T.TestError("no test enemy within 15 m of player 2: %s" % st.get("enemies"))
    return st


def one(on, enemy_prefix="ch250"):
    T.lua("DPC_dbg.cfg.split_lock_own_view=%s return 1" % ("true" if on else "false"))

    def start():
        st = T.state()  # the cyclops stands still, but the chant or a hit can move player 2: same setup every run
        if not enemy_near(st) or (st.get("p12") or 0) < 80:
            setup()
        r = T.lua("local ENEMY='%s' " % enemy_prefix + REC)
        if r != "rec":
            raise T.TestError("recorder: %s" % r)
        time.sleep(1.2)
        T.cmd({"cmd": "robot", "who": "pad", "secs": 7, "actions": ["Skill1"]})

    def read():
        return summarize(json.loads(T.lua("return json.dump_string(LKR.rows)") or "[]"))
    return T.run("lock-on " + ("on" if on else "off"), start, 14, read,
                 check=lambda r: "no full chant recorded" if not (r.get("frames", 0) >= 400 and r.get("cast")) else
                 "she was hit" if T.lua("return LKR.hit or 0") not in (0, "0") else None)


if __name__ == "__main__":
    rounds = int(sys.argv[1]) if len(sys.argv) > 1 else 1
    try:
        setup()
        out = []
        for _ in range(rounds):
            for on in (False, True):
                r = one(on)
                print(json.dumps(r), flush=True)
                out.append(r)
                time.sleep(3)
    except T.TestError as e:
        print("FAILED:", e)
        sys.exit(1)
    finally:
        try:
            T.lua("DPC_dbg.cfg.split_lock_own_view=true return 1")
        except Exception:
            pass
