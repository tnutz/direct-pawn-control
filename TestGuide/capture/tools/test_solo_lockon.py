"""Single player, a played pawn: the game's lock-on measures enemy parts from her, not the Arisen (R.lop / R.lkv, dev19).

Setup, checked: saves blocked, co-op off, the Mage pawn (a Mage) possessed, a still and unkillable cyclops 10 m from her, the
Arisen warped 25 m away just before each run (his AI walks him back; distance is logged). Each run: a robot Flagration
of 7 s. Recorded every frame of the chant: her lock-on list, and whether the cyclops leg's distance in the game's lock-on
entry matches its distance from her (within 1 m) or from the Arisen. Usage: python test_solo_lockon.py [rounds]
"""
import json
import sys
import time

import dpctest as T
import test_split_lockon as L

REC = r"""
local R = DPC_dbg.R
_G.SLR = { rows = {}, t0 = os.clock(), gen = (_G.SLR and _G.SLR.gen or 0) + 1 }
local me = SLR
local st = DPC_dbg.state
local leg
local m = sdk.get_managed_singleton('app.LockOnTargetManager')
local en = m:get_field('IDToWork'):call('GetEnumerator')
while en:call('MoveNext') do
  local kv = en:call('get_Current'); local w = kv:get_field('value') or kv:call('get_Value')
  local c = w and w:get_field('<Character>k__BackingField')
  if c and c:call('get_GameObject'):call('get_Name'):find('^ch250') and tostring(w:get_field('LockOnJointName')) == 'R_Leg_Ankle' then leg = w end
end
if not leg then return 'no cyclops' end
me.hit = 0
local function d(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2) end
re.on_frame(function()
  if _G.SLR ~= me or os.clock() - me.t0 > 14 then return end
  pcall(function()
    local pw, ar = st.pawn_chara, st.arisen_chara
    local _, n1 = R.node_names(pw)
    local n0 = R.node_names(pw)
    if tostring(n0):find('Damage') or tostring(n0):find('Caught') then me.hit = me.hit + 1 end
    if not (n1 and n1:find('Firestorm')) then return end
    -- the entry stores DirectionFromPlayer = part - "player": "player" + direction lands on the part (its joint)
    local dir = leg:get_field('<DirectionFromPlayer>k__BackingField')
    local j = leg:get_field('<Character>k__BackingField'):call('get_Transform'):call('getJointByName', 'R_Leg_Ankle'):call('get_Position')
    local pp, ap = pw:call('get_Transform'):call('get_Position'), ar:call('get_Transform'):call('get_Position')
    local cm = sdk.get_primary_camera():call('get_WorldMatrix') -- the view looks along -Z
    local vx, vz = j.x - cm[3].x, j.z - cm[3].z
    local off = math.deg(math.acos(math.max(-1, math.min(1, (-cm[2].x * vx - cm[2].z * vz) / (math.sqrt(cm[2].x ^ 2 + cm[2].z ^ 2) * math.sqrt(vx * vx + vz * vz) + 1e-6)))))
    local ep = Vector3f.new(pp.x + dir.x, pp.y + dir.y, pp.z + dir.z)
    local ea = Vector3f.new(ap.x + dir.x, ap.y + dir.y, ap.z + dir.z)
    local dp, da = d(ep, j), d(ea, j)
    local tl = DPC_dbg.native.lock and DPC_dbg.native.lock:get_field('Targets')
    me.rows[#me.rows + 1] = { from = (dp < 1.5 and dp < da) and 'pawn' or ((da < 1.5) and 'arisen' or 'other'),
      held = tl and tl:call('get_Count') > 0 or false, apart = d(pp, ap), off = off }
  end)
end)
return 'rec'
"""


def setup():
    st = T.ready(split=False)
    if st.get("coop"):
        T.cmd({"cmd": "coop", "on": False})
        time.sleep(3)
    st = T.state()
    if not st.get("dpc_active"):
        T.cmd({"cmd": "possess", "idx": 2})
        time.sleep(3)
    T.cmd({"cmd": "guard", "on": True, "split": False, "dpc": True})
    st = T.state()
    if not L.enemy_near(st):
        T.cmd({"cmd": "despawn"})
        time.sleep(2)
        T.cmd({"cmd": "spawn", "cid": "ch250000_00", "count": 1, "dist": 10, "angle": 0, "still": True, "tough": True, "around": "pawn"})
        time.sleep(8)
        if not L.enemy_near(T.state()):
            raise T.TestError("no cyclops near the played pawn")
    T.draw_weapon()


def one():
    def start():
        st = T.state()
        if not L.enemy_near(st):
            setup()
        pw = [p for p in T.state()["players"] if p["pn"] == 1][0]["pos"]
        # the Arisen 60 m behind her (away from the cyclops)
        e = T.state()["enemies"][0]["pos"]
        dx, dz = pw[0] - e[0], pw[2] - e[2]
        n = (dx * dx + dz * dz) ** 0.5 or 1
        T.lua("DPC_dbg.state.arisen_chara:call('warp(via.vec3, app.CharacterWarpOption)', Vector3f.new(%f,%f,%f), nil) return 1"
              % (pw[0] + dx / n * 25, pw[1] + 1.0, pw[2] + dz / n * 25))
        # the cyclops 9 m in front of her camera: the lock-on looks where the player looks (0% and 38% held on 2026-12-12
        # with the camera left elsewhere by the test before)
        T.lua("""local cm=sdk.get_primary_camera():call('get_WorldMatrix') local p=DPC_dbg.state.pawn_chara:call('get_Transform'):call('get_Position')
            local l=math.sqrt(cm[2].x^2+cm[2].z^2) local u
            local en=sdk.get_managed_singleton('app.LockOnTargetManager'):get_field('IDToWork'):call('GetEnumerator')
            while en:call('MoveNext') do local kv=en:call('get_Current') local w=kv:get_field('value') or kv:call('get_Value')
              local c=w and w:get_field('<Character>k__BackingField') if c and c:call('get_GameObject'):call('get_Name'):find('^ch250') then u=c end end
            u:call('warp(via.vec3, app.CharacterWarpOption)', Vector3f.new(p.x-cm[2].x/l*9, p.y+0.5, p.z-cm[2].z/l*9), nil) return 1""")
        time.sleep(1.5)
        if T.lua("local ENEMY='ch250' " + REC) != "rec":
            raise T.TestError("recorder")
        time.sleep(0.5)
        T.cmd({"cmd": "robot", "who": "pad", "secs": 7, "actions": ["Skill1"]})

    def read():
        rows = json.loads(T.lua("return json.dump_string(SLR.rows)") or "null") or []
        n = len(rows)
        if not n:
            return {"frames": 0}
        c = {}
        for r in rows:
            c[r["from"]] = c.get(r["from"], 0) + 1
        return {"frames": n, "measured_from": c, "cam_off_deg": [round(min(r["off"] for r in rows)), round(max(r["off"] for r in rows))], "hit": T.lua("return SLR.hit"), "held": round(sum(1 for r in rows if r["held"]) / n, 2),
                "apart_min": round(min(r["apart"] for r in rows)), "apart_max": round(max(r["apart"] for r in rows))}
    return T.run("solo lock-on", start, 14, read, check=lambda r: "no full chant recorded" if r.get("frames", 0) < 400 else "she was hit" if int(r["hit"]) else
                 "the cyclops was out of her camera's view" if r["cam_off_deg"][1] > 45 else None)


if __name__ == "__main__":
    try:
        setup()
        for _ in range(int(sys.argv[1]) if len(sys.argv) > 1 else 2):
            print(json.dumps(one()), flush=True)
            time.sleep(2)
    except T.TestError as e:
        print("FAILED:", e)
        sys.exit(1)
