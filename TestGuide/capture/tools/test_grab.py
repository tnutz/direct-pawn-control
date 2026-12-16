"""Single player: a played pawn's grab of a standing enemy is a grab, not a pin-down (DPC pawn_grab_as_player).

A still, unkillable goblin stands 1.2 m in front of her. Robot presses Grab; every frame the nodes of both are
recorded, and DPC's own hook on the game's rule says what the game decided. Switch off / on, N rounds.
Usage: python test_grab.py [rounds]
"""
import json
import sys
import time

import dpctest as T

REC = r"""
_G.GRB = { nodes = {}, gn = {}, t0 = os.clock(), calls0 = DPC_dbg.R.grab.calls, played0 = DPC_dbg.R.grab.played }
DPC_dbg.R.grab.last = nil
local me, R = GRB, DPC_dbg.R
local ch = DPC_dbg.state.pawn_chara
local g
local en = sdk.get_managed_singleton('app.LockOnTargetManager'):get_field('IDToWork'):call('GetEnumerator')
while en:call('MoveNext') do
  local kv = en:call('get_Current'); local w = kv:get_field('value') or kv:call('get_Value')
  local c = w and w:get_field('<Character>k__BackingField')
  if c and c:call('get_GameObject'):call('get_Name'):find('^ch220') then g = c end
end
if not g then return 'no goblin' end
local gt, ct = g:call('get_Transform'), ch:call('get_Transform')
local p, f = ct:call('get_Position'), ct:call('get_AxisZ')
g:call('warp(via.vec3, app.CharacterWarpOption)', Vector3f.new(p.x + f.x * 1.2, p.y, p.z + f.z * 1.2), nil)
re.on_frame(function()
  if _G.GRB ~= me or os.clock() - me.t0 > 8 then return end
  pcall(function()
    local a, b = R.node_names(ch)
    local s = tostring(a) .. ' / ' .. tostring(b)
    if me.nodes[#me.nodes] ~= s then me.nodes[#me.nodes + 1] = s end
    local c, d = R.node_names(g)
    s = tostring(c) .. ' / ' .. tostring(d)
    if me.gn[#me.gn] ~= s then me.gn[#me.gn + 1] = s end
  end)
end)
return 'rec'
"""


def setup():
    st = T.ready(split=False)
    if st.get("coop"):
        T.cmd({"cmd": "coop", "on": False})
        time.sleep(3)
    if not T.state().get("dpc_active"):
        T.cmd({"cmd": "possess", "idx": 2})
        time.sleep(3)
    T.cmd({"cmd": "guard", "on": True, "split": False, "dpc": True})
    T.cmd({"cmd": "despawn"})
    time.sleep(2)
    T.cmd({"cmd": "spawn", "cid": "ch220000_00", "count": 1, "dist": 3, "angle": 0, "still": True, "tough": True, "around": "pawn"})
    time.sleep(6)


def one(on):
    T.lua("DPC_dbg.cfg.pawn_grab_as_player=%s return 1" % ("true" if on else "false"))
    setup()

    def start():
        r = T.lua(REC)
        if r != "rec":
            raise T.TestError(r)
        time.sleep(0.8)
        T.cmd({"cmd": "robot", "who": "pad", "secs": 2.5, "actions": ["Grab"]})

    def read():
        r = json.loads(T.lua("local g=DPC_dbg.R.grab return json.dump_string({nodes=GRB.nodes,gn=GRB.gn,last=g.last,"
                             "calls=g.calls-GRB.calls0,played=g.played-GRB.played0,restored=g.restored,err=g.err})"))
        return r
    return T.run("grab as player %s" % ("on" if on else "off"), start, 6, read,
                 check=lambda r: None if r["calls"] else "the game never asked its grab rule; nodes %s" % r["nodes"])


if __name__ == "__main__":
    try:
        for _ in range(int(sys.argv[1]) if len(sys.argv) > 1 else 1):
            for on in (False, True):
                print(json.dumps(one(on)), flush=True)
    except T.TestError as e:
        print("FAILED:", e)
        sys.exit(1)
    finally:
        T.lua("DPC_dbg.cfg.pawn_grab_as_player=true return 1")
        T.cmd({"cmd": "despawn"})
