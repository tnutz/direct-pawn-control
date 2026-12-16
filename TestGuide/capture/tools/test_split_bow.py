"""Split screen: player 2 on an Archer pawn shoots where her view's centre is (DPC split_bow_point, R.sb_native).

A/B with cfg.split_bow_point off / on. Setup, checked: saves blocked, split on, player 2 on the Archer pawn, a still
and unkillable cyclops 14 m in front of her, her view turned to its body each frame (as a player holding the stick).
Each run: 5 robot shots (aim held 1.6 s, release, rest). Recorded every frame: her upper-body node (shots counted on
entering a Shoot node), her Character.AimTargetPosition's distance from her view's centre line, and the cyclops's HP
(drops are counted but any party member can cause them). Usage: python test_split_bow.py [rounds]
"""
import json
import sys
import time

import dpctest as T
import test_split_lockon as L

P2_ARCHER = 1  # party slot of the Archer pawn (ch110008) in the test save

REC = r"""
local R, SS = DPC_dbg.R, DPC_SplitScreen
_G.BWR = { rows = {}, t0 = os.clock(), gen = (_G.BWR and _G.BWR.gen or 0) + 1 }
local me = BWR
local ch = R.players()[2]
local g
for _, u in ipairs(DPC_dbg.spawner_units and DPC_dbg.spawner_units() or {}) do g = g or u end
local cm = sdk.get_managed_singleton('app.CharacterManager')
if not g then
  local en = sdk.get_managed_singleton('app.LockOnTargetManager'):get_field('IDToWork'):call('GetEnumerator')
  while en:call('MoveNext') do
    local kv = en:call('get_Current'); local w = kv:get_field('value') or kv:call('get_Value')
    local c = w and w:get_field('<Character>k__BackingField')
    if c and c:call('get_GameObject'):call('get_Name'):find('^ch250') then g = c end
  end
end
if not g then return 'no enemy' end
local hit = g:call('get_Hit')
re.on_frame(function()
  if _G.BWR ~= me or os.clock() - me.t0 > 16 then return end
  pcall(function()
    local p = ch:call('get_Transform'):call('get_Position'); local q = g:call('get_Transform'):call('get_Position')
    SS.cams[2].yaw = math.atan(-(q.x - p.x), -(q.z - p.z)); SS.cams[2].elev = 0.05
    local up = select(2, R.node_names(ch)) or ''
    local off
    local at = ch:call('get_AimTargetPosition')
    if at and at:get_field('_HasValue') then
      local a = at:get_field('_Value')
      local v = SS.views.ex[2]
      if v and v.t then
        local cp = v.t:call('get_Position'); local z = v.t:call('get_AxisZ')
        local fx, fy, fz = -z.x, -z.y, -z.z
        local dx, dy, dz = a.x - cp.x, a.y - cp.y, a.z - cp.z
        local s = dx * fx + dy * fy + dz * fz
        off = math.sqrt(math.max(0, dx * dx + dy * dy + dz * dz - s * s))
      end
    end
    me.rows[#me.rows + 1] = { up = up:gsub('.*%.', ''), off = off, hp = hit:call('get_Hp') }
  end)
end)
return 'rec'
"""


def setup():
    st = T.ready(split=True, p2_idx=P2_ARCHER)
    p2 = [p for p in st["players"] if p["pn"] == 2]
    if not p2 or p2[0]["name"] != "ch110008":
        T.cmd({"cmd": "coop", "on": False})
        time.sleep(3)
        st = T.ready(split=True, p2_idx=P2_ARCHER)
        p2 = [p for p in st["players"] if p["pn"] == 2]
        if not p2 or p2[0]["name"] != "ch110008":
            raise T.TestError("player 2 is not the Archer: %s" % p2)
    if not L.enemy_near(st, 18):
        T.cmd({"cmd": "despawn"})
        time.sleep(2)
        T.cmd({"cmd": "spawn", "cid": "ch250000_00", "count": 1, "dist": 14, "angle": 0, "still": True, "tough": True, "around": "pawn"})
        time.sleep(8)
        if not L.enemy_near(T.state(), 18):
            raise T.TestError("no cyclops near player 2")


def summarize(rows):
    rows = rows or []
    shots, hits, prev_up, prev_hp, offs = 0, 0, "", None, []
    for r in rows:
        if "Shoot" in r["up"] and "Shoot" not in prev_up:
            shots += 1
        if prev_hp is not None and r["hp"] < prev_hp - 0.5:
            hits += 1
        prev_up, prev_hp = r["up"], r["hp"]
        if r.get("off") is not None and ("Aim" in r["up"] or "Shoot" in r["up"]):
            offs.append(r["off"])
    offs.sort()
    return {"frames": len(rows), "shots": shots, "hp_drops": hits,  # any attacker: the party joins in, so not a hit count
            "aim_off_med": round(offs[len(offs) // 2], 2) if offs else None, "aim_frames": len(offs)}


def one(on):
    T.lua("DPC_dbg.cfg.split_bow_point=%s return 1" % ("true" if on else "false"))

    def start():
        if not L.enemy_near(T.state(), 18):
            setup()
        r = T.lua(REC)
        if r != "rec":
            raise T.TestError("recorder: %s" % r)
        time.sleep(0.8)
        for _ in range(5):
            T.cmd({"cmd": "robot", "who": "pad", "secs": 1.6, "buttons": ["RTrigTop"]})
            time.sleep(2.4)

    def read():
        return summarize(json.loads(T.lua("return json.dump_string(BWR.rows)") or "null"))
    return T.run("bow point %s" % ("on" if on else "off"), start, 1, read,
                 check=lambda r: None if r.get("shots") else "no shot recorded")


if __name__ == "__main__":
    try:
        setup()
        for _ in range(int(sys.argv[1]) if len(sys.argv) > 1 else 1):
            for on in (False, True):
                print(json.dumps(one(on)), flush=True)
                time.sleep(2)
    except T.TestError as e:
        print("FAILED:", e)
        sys.exit(1)
    finally:
        try:
            T.lua("DPC_dbg.cfg.split_bow_point=true return 1")
        except Exception:
            pass
