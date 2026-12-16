"""Split screen: player 2's view never goes under the ground or into a wall (Split Screen 0.2.2-dev18 camera collision).

Reported 2026-12-11: player 2's camera went under the ground while looking up and chanting. The worst case is
the lowest look (elev -0.5, looking up) while she chants (the spell aim framing puts the camera lower and further back).
Each run: player 2 chants Flagration; her view's pitch is held at each value below in turn while the recorder measures,
every frame, how far the view camera is above the ground under it (a ray straight down from 3 m above the camera;
negative = under the ground). Runs with cam_collide on and off. Usage: python test_split_camfloor.py
"""
import json
import sys
import time

import dpctest as T

REC = r"""
local SS = DPC_SplitScreen
_G.CF = { rows = {}, t0 = os.clock(), gen = (_G.CF and _G.CF.gen or 0) + 1, elev = ELEV }
local me = CF
local function ground_below(x, y, z)
  local q = sdk.create_instance('via.physics.CastRayQuery'); local r = sdk.create_instance('via.physics.CastRayResult')
  q:call('clearOptions'); q:call('enableAllHits'); q:call('enableNearSort')
  q:call('setRay(via.vec3, via.vec3)', Vector3f.new(x, y + 3, z), Vector3f.new(x, y - 30, z))
  local scene = sdk.call_native_func(sdk.get_native_singleton('via.SceneManager'), sdk.find_type_definition('via.SceneManager'), 'get_CurrentScene()')
  sdk.call_native_func(sdk.get_native_singleton('via.physics.System'), sdk.find_type_definition('via.physics.System'),
    'castRay(via.Scene, via.physics.CastRayQuery, via.physics.CastRayResult)', scene, q, r)
  for i = 0, (r:call('get_NumContactPoints') or 0) - 1 do
    local l = r:call('getContactCollidable(System.UInt32)', i):call('get_FilterInfo'):call('get_Layer')
    if l == 1 or l == 22 then return r:call('getContactPoint(System.UInt32)', i):get_field('Position').y end
  end
  return nil
end
re.on_frame(function()
  if _G.CF ~= me or os.clock() - me.t0 > 9 then return end
  pcall(function()
    SS.cams[2].elev = me.elev
    local p = SS.views.ex[2].t:call('get_Position')
    local _, n1 = DPC_dbg.R.node_names(DPC_dbg.R.players()[2])
    local gy = ground_below(p.x, p.y, p.z)
    if gy then me.rows[#me.rows + 1] = { c = p.y - gy, chant = (n1 or ''):find('Firestorm') ~= nil } end
  end)
end)
return 'rec'
"""


def one(elev, collide):
    T.lua("DPC_SplitScreen.cfg.cam_collide=%s return 1" % ("true" if collide else "false"))

    def start():
        if T.lua("local ELEV=%f " % elev + REC) != "rec":
            raise T.TestError("recorder")
        time.sleep(0.5)
        T.cmd({"cmd": "robot", "who": "pad", "secs": 6, "actions": ["Skill1"]})

    def read():
        rows = json.loads(T.lua("return json.dump_string(CF.rows)") or "null") or []
        ch = [r["c"] for r in rows if r["chant"]]
        return {"frames": len(rows), "chant_frames": len(ch), "min_clear": round(min(ch), 2) if ch else None,
                "under": sum(1 for c in ch if c < 0.05)}
    return T.run("camfloor elev %.2f collide %s" % (elev, collide), start, 10, read,
                 check=lambda r: None if r.get("chant_frames") else "no chant recorded")


if __name__ == "__main__":
    try:
        T.ready(split=True)
        for collide in ((True,) if "--on" in sys.argv else (False, True)):
            for elev in (-0.5, -0.25, 0.0):
                print(json.dumps(one(elev, collide)), flush=True)
                time.sleep(2)
    except T.TestError as e:
        print("FAILED:", e)
        sys.exit(1)
    finally:
        try:
            T.lua("DPC_SplitScreen.cfg.cam_collide=true return 1")
        except Exception:
            pass
