"""Controller rumble for a possessed pawn: her hits and shots must be accepted by the game, the Arisen's dropped.

The Archer pawn is possessed next to four goblins and shoots; parity off and on. Counts the game's own answers:
UserPadManager.requestVibration returns a request object when it takes one and nothing when it refuses.
"""
import json
import sys
import time

import dpctest as T

# With the fix on, DPC's hook runs before this one: the pawn's requests then carry the Arisen's object, and his own are
# skipped, for which the engine hands back "true". So the pawn's accepted requests = arisen took - dpc_dropped.
# swap: calls that saw someone else as ManualPlayer. A handful in 50000 is the lock-on rebuild's main-thread swap (R.lop).
HOOK = """_G.RT={pawn={ask=0,took=0},arisen={ask=0,took=0},other={ask=0,took=0},thr={},swap=0,n0=DPC_dbg.R.rmb.n_pawn,d0=DPC_dbg.R.rmb.n_drop}
local go=function(c) return c:call('get_GameObject'):get_address() end
RT.p,RT.a=go(DPC_dbg.state.pawn_chara),go(DPC_dbg.state.arisen_chara)
if not _G.RTH then _G.RTH={}
 local m=sdk.find_type_definition('app.UserPadManager'):get_method('requestVibration(app.VibrationPresetRequestData, via.GameObject)')
 sdk.hook(m,function(a) local g=sdk.to_int64(a[4]) local t=thread.get_id()
   local k = g==RT.p and 'pawn' or g==RT.a and 'arisen' or 'other' RTH[t]=k RT[k].ask=RT[k].ask+1 RT.thr[tostring(t)]=true
   local mp=sdk.get_managed_singleton('app.CharacterManager'):get_field('<ManualPlayer>k__BackingField')
   if mp and mp:get_address()~=DPC_dbg.state.arisen_chara:get_address() then RT.swap=RT.swap+1 end
  end,function(r) local t=thread.get_id() local k=RTH[t] RTH[t]=nil
   if k and (sdk.to_int64(r)&1)==1 then RT[k].took=RT[k].took+1 end return r end)
end return 1"""


def main():
    T.ready(split=False, p2_idx=1)
    T.cmd({"cmd": "coop", "on": False})
    time.sleep(1)
    T.cmd({"cmd": "possess", "idx": 1})
    time.sleep(2)
    T.cmd({"cmd": "guard", "on": True, "split": False, "dpc": True})
    ok = True
    for on in (False, True):
        T.cmd({"cmd": "despawn"})
        time.sleep(1.5)
        T.cmd({"cmd": "spawn", "cid": "ch220000_00", "count": 4, "dist": 3, "around": "pawn", "tough": True})
        time.sleep(1.5)
        T.lua("DPC_dbg.cfg.pawn_rumble_follow=%s return 1" % ("true" if on else "false"))
        time.sleep(0.3)
        T.lua(HOOK)
        T.top_up()
        for acts in (["AttackS"], ["AttackL"], ["Skill1"], ["Skill2"]):
            T.cmd({"cmd": "robot", "who": "pad", "secs": 5, "actions": acts})
            time.sleep(5.5)
        r = json.loads(T.lua("local n=0 for _ in pairs(RT.thr) do n=n+1 end return json.dump_string({pawn=RT.pawn,arisen=RT.arisen,other=RT.other,"
                             "swap=RT.swap,threads=n,dpc_pawn=DPC_dbg.R.rmb.n_pawn-RT.n0,dpc_dropped=DPC_dbg.R.rmb.n_drop-RT.d0})"))
        mine = r["arisen"]["took"] - r["dpc_dropped"] if on else r["pawn"]["took"]
        good = (r["dpc_pawn"] if on else r["pawn"]["ask"]) > 0 and r["swap"] < 20 and (mine > 0) == on and mine < 200
        r["pawn_accepted"] = mine
        ok &= good
        print(json.dumps({"follow": on, "ok": good, **r}), flush=True)
    T.cmd({"cmd": "despawn"})
    return ok


if __name__ == "__main__":
    try:
        sys.exit(0 if main() else 1)
    except T.TestError as e:
        print("FAILED:", e)
        sys.exit(1)
