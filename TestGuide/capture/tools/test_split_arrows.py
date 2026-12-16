"""Split screen: player 2's ARROWS land where her view's centre is, near and far.

test_split_bow.py proves the aim point; this follows the arrows themselves. Every frame: each app.Shell whose owner is
player 2's character, its position, and how far it is from the line through the middle of her view (frozen at the frame
the arrow appears, because the aim camera eases back after the shot). An arrow's result is that distance at its last
seen position or at the target's depth, whichever comes first. A still, unkillable cyclops stands at each range; her
view is held on its chest, off its legs' centre, so a level arrow would not pass.
Usage: python test_split_arrows.py [range ...]   (default 6 15 30)
"""
import json
import math
import sys
import time

import dpctest as T

P2_ARCHER = 1

REC = r"""
local R, SS = DPC_dbg.R, DPC_SplitScreen
_G.ARW = { arrows = {}, t0 = os.clock(), frames = 0, errs = 0 }
local me, live = ARW, {}
local ch = R.players()[2]
local ca = ch:get_address()
local g
local en = sdk.get_managed_singleton('app.LockOnTargetManager'):get_field('IDToWork'):call('GetEnumerator')
while en:call('MoveNext') do
  local kv = en:call('get_Current'); local w = kv:get_field('value') or kv:call('get_Value')
  local c = w and w:get_field('<Character>k__BackingField')
  if c and c:call('get_GameObject'):call('get_Name'):find('^ch250') then g = c end
end
if not g then return 'no enemy' end
local sm = sdk.get_managed_singleton('app.ShellManager')
re.on_frame(function()
  if _G.ARW ~= me or os.clock() - me.t0 > 25 then return end
  local ok, e = pcall(function()
    me.frames = me.frames + 1
    local v = SS.views.ex[2]
    local cp, z = v.t:call('get_Position'), v.t:call('get_AxisZ')
    local q = g:call('get_Transform'):call('get_Position')
    local dx, dy, dz = q.x - cp.x, q.y + HEIGHT - cp.y, q.z - cp.z
    local flat = math.sqrt(dx * dx + dz * dz)
    SS.cams[2].yaw = math.atan(-dx, -dz)
    SS.cams[2].elev = -math.atan(dy, flat)
    local l = sm:get_field('ShellList')
    for i = 0, l:call('get_Count') - 1 do
      local s = l:call('get_Item', i)
      local oc = s and s:get_field('<OwnerCharacter>k__BackingField')
      if oc and oc:get_address() == ca then
        local p = s:get_field('<Transform>k__BackingField'):call('get_Position')
        local a = live[s:get_address()]
        if not a then
          a = { c = { cp.x, cp.y, cp.z }, f = { -z.x, -z.y, -z.z }, pts = {}, target = flat,
                name = s:call('get_GameObject'):call('get_Name') }
          live[s:get_address()] = a; me.arrows[#me.arrows + 1] = a
        end
        if #a.pts < 400 then a.pts[#a.pts + 1] = { p.x, p.y, p.z } end
      end
    end
  end)
  if not ok then me.errs = me.errs + 1; me.err = tostring(e) end
end)
return 'rec'
"""


def off_line(a, p):
    d = [p[i] - a["c"][i] for i in range(3)]
    s = sum(d[i] * a["f"][i] for i in range(3))
    return s, math.sqrt(max(0.0, sum(x * x for x in d) - s * s))


def summarize(r):
    out = []
    for a in r.get("arrows") or []:
        pts = a["pts"]
        if len(pts) < 2:
            out.append({"short": len(pts)})
            continue
        s, off = off_line(a, pts[-1])
        start = off_line(a, pts[0])[1]
        out.append({"depth": round(s, 1), "off_m": round(off, 2), "off_deg": round(math.degrees(math.atan2(off, s)), 2),
                    "start_off": round(start, 2), "n": len(pts), "name": a["name"]})
    return {"frames": r.get("frames"), "errs": r.get("errs"), "err": r.get("err"), "arrows": out}


CLEAR = r"""
-- the first direction (degrees from her facing) with no world geometry (layers 1 / 22) between her bow, at four
-- spots around her, and a point HEIGHT above the ground DIST away: an arrow stopped by a rock says nothing about aim
local ch = DPC_dbg.R.players()[2]
local tr = ch:call('get_Transform'); local p, f = tr:call('get_Position'), tr:call('get_AxisZ')
local q = sdk.create_instance('via.physics.CastRayQuery'):add_ref(); local r = sdk.create_instance('via.physics.CastRayResult'):add_ref()
q:call('clearOptions'); q:call('enableAllHits'); q:call('enableNearSort')
local scene = sdk.call_native_func(sdk.get_native_singleton('via.SceneManager'), sdk.find_type_definition('via.SceneManager'), 'get_CurrentScene()')
local function hit(a, b)
  q:call('setRay(via.vec3, via.vec3)', a, b)
  sdk.call_native_func(sdk.get_native_singleton('via.physics.System'), sdk.find_type_definition('via.physics.System'),
    'castRay(via.Scene, via.physics.CastRayQuery, via.physics.CastRayResult)', scene, q, r)
  local y
  for i = 0, (r:call('get_NumContactPoints') or 0) - 1 do
    local l = r:call('getContactCollidable(System.UInt32)', i):call('get_FilterInfo'):call('get_Layer')
    if l == 1 or l == 22 then y = r:call('getContactPoint(System.UInt32)', i):get_field('Position').y; break end
  end
  r:call('clear')
  return y
end
for k = 0, 35 do
  local deg = k * 10
  local a = math.rad(deg)
  local fx, fz = f.x * math.cos(a) + f.z * math.sin(a), -f.x * math.sin(a) + f.z * math.cos(a)
  local tx, tz = p.x + fx * DIST, p.z + fz * DIST
  local gy = hit(Vector3f.new(tx, p.y + 25, tz), Vector3f.new(tx, p.y - 25, tz))
  if gy and math.abs(gy - p.y) < 3 then
    local ok = true
    for _, s in ipairs({ -1.2, -0.4, 0.4, 1.2 }) do
      for _, h in ipairs({ 1.2, 2.2 }) do
        if hit(Vector3f.new(p.x + fz * s, p.y + h, p.z - fx * s), Vector3f.new(tx, gy + HEIGHT, tz)) then ok = false end
      end
    end
    if ok then return tostring(deg) end
  end
end
return 'none'
"""


def clear_angle(dist, height=3.5):
    a = T.lua(CLEAR.replace("DIST", str(dist)).replace("HEIGHT", str(height)))
    if a == "none":
        raise T.TestError("no clear line of %s m from where she stands" % dist)
    return int(a)


def setup(dist):
    st = T.ready(split=True, p2_idx=P2_ARCHER)
    T.cmd({"cmd": "despawn"})
    time.sleep(2)
    T.cmd({"cmd": "spawn", "cid": "ch250000_00", "count": 1, "dist": dist, "angle": clear_angle(dist), "still": True, "tough": True,
           "around": "pawn"})
    time.sleep(8)
    st = T.state()
    if not st.get("enemies"):
        raise T.TestError("no cyclops")


def one(dist, height=3.5, shots=4):
    def start():
        r = T.lua(REC.replace("HEIGHT", str(height)))
        if r != "rec":
            raise T.TestError("recorder: %s" % r)
        time.sleep(1.0)
        for _ in range(shots):
            T.cmd({"cmd": "robot", "who": "pad", "secs": 1.6, "buttons": ["RTrigTop"]})
            time.sleep(2.8)

    def read():
        return summarize(json.loads(T.lua("return json.dump_string(ARW)")))
    return T.run("arrows at %s m" % dist, start, 1.5, read,
                 check=lambda r: None if r["arrows"] else "no arrow seen")


if __name__ == "__main__":
    bad = 0
    for d in [float(x) for x in sys.argv[1:]] or [6.0, 15.0, 30.0]:
        try:
            setup(d)
            print(json.dumps(one(d)), flush=True)
        except T.TestError as e:
            print("FAILED at %s m: %s" % (d, e))
            bad = 1
    sys.exit(bad)
