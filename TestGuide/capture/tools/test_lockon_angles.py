"""Single player, a played caster: how the lock-on depends on where the enemy stands around the camera, DPC's rebuild on / off.

The cyclops is put 9 m from the Mage pawn at an angle from the camera's forward direction; the Arisen is put right beside her, so
with the rebuild off the game measures from (nearly) the same spot: the "off" column is the game's own rule. Equal columns =
a loss at some angle is the game's, not DPC's. Usage: test_lockon_angles.py [angles...]
"""
import json
import sys
import time

import dpctest as T
import test_solo_lockon as S

PLACE = """local cm=sdk.get_primary_camera():call('get_WorldMatrix') local p=DPC_dbg.state.pawn_chara:call('get_Transform'):call('get_Position')
local u local en=sdk.get_managed_singleton('app.LockOnTargetManager'):get_field('IDToWork'):call('GetEnumerator')
while en:call('MoveNext') do local kv=en:call('get_Current') local w=kv:get_field('value') or kv:call('get_Value')
 local c=w and w:get_field('<Character>k__BackingField') if c and c:call('get_GameObject'):call('get_Name'):find('^ch250') then u=c end end
local yaw=math.atan(-cm[2].x,-cm[2].z)+math.rad(%f)
u:call('warp(via.vec3, app.CharacterWarpOption)', Vector3f.new(p.x+math.sin(yaw)*9, p.y+0.5, p.z+math.cos(yaw)*9), nil)
DPC_dbg.state.arisen_chara:call('warp(via.vec3, app.CharacterWarpOption)', Vector3f.new(p.x+1, p.y+0.3, p.z+1), nil) return 1"""


def one(ang, on):
    T.lua("DPC_dbg.cfg.%s=%s return 1" % (SWITCH, "true" if on else "false"))

    def start():
        T.lua(PLACE % ang)
        time.sleep(1.5)
        if T.lua("local ENEMY='ch250' " + S.REC) != "rec":
            raise T.TestError("recorder")
        time.sleep(0.4)
        T.cmd({"cmd": "robot", "who": "pad", "secs": 7, "actions": ["Skill1"]})

    def read():
        rows = json.loads(T.lua("return json.dump_string(SLR.rows)") or "null") or []
        n = len(rows)
        if n < 400:
            return {"frames": n}
        return {"frames": n, "angle": ang, "fix": on, "held": round(sum(r["held"] for r in rows) / n, 2), "hit": int(T.lua("return SLR.hit")),
                "cam_off_start_end": [round(rows[0]["off"]), round(rows[-1]["off"])]}
    return T.run("angle %d fix %s" % (ang, on), start, 13, read,
                 check=lambda r: "no full chant" if r["frames"] < 400 else "she was hit" if r["hit"] else None)


SWITCH = "pawn_lockon_from_pawn"
if __name__ == "__main__":
    try:
        S.setup()
        for a in [int(x) for x in sys.argv[1:]] or [0, 60, 110, 180]:
            for on in (False, True):
                r = one(a, on)
                print(json.dumps(r.get("result") if r["ok"] else r), flush=True)
    except T.TestError as e:
        print("FAILED:", e)
        sys.exit(1)
    finally:
        T.lua("DPC_dbg.cfg.%s=true return 1" % SWITCH)
