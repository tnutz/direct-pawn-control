"""Mid-fight revive, on screen: a fallen guard, live goblins, player 1 on a pawn presses Interact twice.

Stages it on the city bridge (a guard stands there by day): the party is brought over, player 1 takes the main pawn,
the guard is felled with a fatal hit (saves blocked: a reload has him back), goblins fight 9 m away, the Arisen starts
about 8 m from the body. Then two real key presses (F), and every 0.25 s: what the Arisen does, how far he is, whether
the guard is dead. A clip is recorded. Passes when the guard is alive again and the Arisen walked, not warped.
Usage: python test_revive.py <folder for the clip> [solo|split] [wall] [stance]
"""
import json
import os
import sys
import time

import bench
import daylight
import dpctest as T
import people
import shot

def lua(code):
    """findComponents now and then returns a list without get_elements: asked again."""
    for k in range(5):
        try:
            return T.lua(code)
        except T.TestError as e:
            if "get_elements" not in str(e) or k == 4:
                raise
            time.sleep(0.5)


WARP = "c:call('warp(via.vec3, app.CharacterWarpOption)', Vector3f.new(%s), nil)"
FIND = """local npc local sc=sdk.call_native_func(sdk.get_native_singleton('via.SceneManager'),sdk.find_type_definition('via.SceneManager'),'get_CurrentScene')
local R=DPC_dbg.R local me=R.players()[1]:call('get_Transform'):call('get_Position') local bd
for _,ch in pairs(sc:call('findComponents(System.Type)',sdk.typeof('app.Character')):get_elements()) do pcall(function()
 if not tostring(ch:call('get_GameObject'):call('get_Name')):find('^ch3') then return end
 local p=ch:call('get_Transform'):call('get_Position') local d=(p.x-me.x)^2+(p.z-me.z)^2 if math.abs(p.y-me.y)<0.6 and ch:call('get_IsDead')~=true and (not bd or d<bd) then npc,bd=ch,d end end) end
if not npc or bd>14400 then return 'nobody' end _G.RV={npc=npc:add_ref()} """


def arisen_near_guard():
    """Warps to the bridge and finds the guard; the world origin can shift on the way, so positions are read again."""
    # the bridge, in universal coordinates (the local origin moves with the player)
    for _ in range(2):
        T.lua("local c=DPC_dbg.R.players()[1] local t=c:call('get_Transform') local p,u=t:call('get_Position'),t:call('get_UniversalPosition') " +
              WARP % "322.5-(u.x-p.x), 32.7, -1114.0-(u.z-p.z)" + " return 1")
        time.sleep(10)
    for _ in range(3):
        near = [l for l in lua(people.LUA).split("\n") if l.startswith("ch3")]
        if near:
            r = lua(FIND + "local p=npc:call('get_Transform'):call('get_Position') local c=R.players()[1] " +
                      WARP % "p.x-2, p.y+0.5, p.z-2" + " return npc:call('get_GameObject'):call('get_Name')")
            if r != "nobody":
                time.sleep(9)
                return r
        time.sleep(4)
    raise T.TestError("no guard on the bridge (his hours?)")


def goblins():
    """The test goblins to about 4 m from the body (they spawned over the side of the bridge once)."""
    return lua("""local p=RV.npc:call('get_Transform'):call('get_Position') local n=0
      local a=sdk.get_managed_singleton('app.EnemyManager'):call('getAllEnemies') local l={}
      for i=0,a:call('get_Count')-1 do local c=a[i]:get_field('_Chara') if c:call('get_GameObject'):call('get_Name'):find('^ch220000') then local q=c:call('get_Transform'):call('get_Position')
        l[#l+1]=string.format('%.0f',math.sqrt((p.x-q.x)^2+(p.z-q.z)^2)) if (p.x-q.x)^2+(p.z-q.z)^2<1600 then n=n+1 """ +
               WARP % "p.x+2-n, p.y+0.4, p.z-3.5" + """ end end end return n..' goblins near; were at '..table.concat(l,' ')""")


def stage(split):
    T.block_saves()
    T.cmd({"cmd": "despawn"})
    T.cmd({"cmd": "coop", "on": False})
    T.cmd({"cmd": "release"})
    daylight.noon()
    print("guard:", arisen_near_guard())
    # the pawns, left behind by the long warp
    lua("""local sc=sdk.call_native_func(sdk.get_native_singleton('via.SceneManager'),sdk.find_type_definition('via.SceneManager'),'get_CurrentScene')
      local p=DPC_dbg.R.players()[1]:call('get_Transform'):call('get_Position') local i=0
      for _,c in pairs(sc:call('findComponents(System.Type)',sdk.typeof('app.Character')):get_elements()) do pcall(function()
        local n=c:call('get_GameObject'):call('get_Name') if n:find('^ch100000') or n=='ch110008' or n=='ch111011' then i=i+1 """ +
        WARP % "p.x+i, p.y+0.5, p.z+1" + """ end end) end return i""")
    time.sleep(4)
    if split:
        T.ready(split=True, p2_idx=2)
        T.cmd({"cmd": "cp", "p1": 0, "p2": 2})
    else:
        T.cmd({"cmd": "possess", "idx": 0})
    time.sleep(3)
    # everyone round the guard, then he falls
    print(lua(FIND.replace("R.players()[1]", "DPC_dbg.state.arisen_chara") + """local p=npc:call('get_Transform'):call('get_Position') local st=DPC_dbg.state
      local c=st.pawn_chara """ + WARP % "p.x+1.5, p.y+0.4, p.z+0.5" + " c=st.arisen_chara " + WARP % "p.x-5, p.y+0.4, p.z-6" + """
      local P=R.players() if P[2] and P[2]~=st.pawn_chara then c=P[2] """ + WARP % "p.x+3, p.y+0.4, p.z-3" + """ end
      local di=sdk.create_instance('app.HitController.DamageInfo'):add_ref() local hit=npc:call('get_Hit')
      di:set_field('Damage',99999.0) di:set_field('FixedDamage',99999.0) di:set_field('IsDirectDamage',true)
      di:set_field('<DamageHitController>k__BackingField',hit) di:set_field('<DamageOwnerHitController>k__BackingField',hit)
      hit:call('set_IsNoDie',false) pcall(function() hit:call('updateDamageHp(app.HitController.DamageInfo, System.Single, System.Boolean)',di,99999.0,false) end)
      local hu=npc:call('get_Human') pcall(function() hu:call('Hit_DieHandler(app.HitController.DamageInfo)',di) end) pcall(function() hu:call('Hit_DieReactionHandler(app.HitController.DamageInfo)',di) end)
      R.down_check={chara=npc,name='guard',t=os.clock(),before='',i=0,tried={}} return 'dead='..tostring(npc:call('get_IsDead'))"""))
    time.sleep(4)
    T.cmd({"cmd": "spawn", "cid": "ch220000_00", "count": 3, "dist": 9, "around": "pawn", "still": False, "tough": True})
    in_a_row = 0
    for k in range(25):
        if k == 0:  # 9 m ahead can be over the side of the bridge: the goblins are put beside the party
            print(goblins())
        in_a_row = in_a_row + 1 if T.lua("return tostring(DPC_dbg.brain.in_battle())") == "true" else 0
        if in_a_row >= 3:
            return
        time.sleep(1)
    raise T.TestError("the goblins did not start a fight")


# where the Arisen starts, from the body: along the bridge, or behind its side wall ("wall")
AWAY = "p.x-5, p.y+0.3, p.z-6.5" if "wall" in sys.argv else "p.x+5.5, p.y+0.3, p.z+5.5"

SAMPLE = """local R,st,n=DPC_dbg.R,DPC_dbg.state,RV.npc local a=st.arisen_chara local p,q=a:call('get_Transform'):call('get_Position'),n:call('get_Transform'):call('get_Position')
local n0=select(1,R.node_names(a)) return json.dump_string({d=math.sqrt((p.x-q.x)^2+(p.z-q.z)^2),node=tostring(n0):gsub('.*%.',''),dead=n:call('get_IsDead'),walk=R.rev_walk~=nil,job=R.rev_job~=nil,
label=R.int_rev and R.rev_npc_label() or '',battle=DPC_dbg.brain and DPC_dbg.brain.in_battle and DPC_dbg.brain.in_battle() or 'n/a',note=R.note and R.note.text})"""


def go(folder, mode):
    stage(mode == "split")
    clip = os.path.join(folder, "revive_%s.mp4" % mode)
    # player 1 right beside the body (the fight may have moved him)
    T.lua("local n,c=RV.npc,DPC_dbg.state.pawn_chara local p=n:call('get_Transform'):call('get_Position') " + WARP % "p.x+1.2, p.y+0.3, p.z" + " return 1")
    rec = shot.record(clip, 24)
    time.sleep(1.5)
    # and the Arisen well away from it, along the bridge (the way he faces the body's far side)
    T.lua("local n,c=RV.npc,DPC_dbg.state.arisen_chara local p=n:call('get_Transform'):call('get_Position') " + WARP % AWAY + " return 1")
    time.sleep(1.0)
    t0, rows = time.time(), []

    def sample():
        r = json.loads(T.lua(SAMPLE))
        r["t"] = round(time.time() - t0, 1)
        rows.append(r)
        return r
    if "stance" in sys.argv:  # the Fighter's shield counter (skill slot 2 on this save): ignores the stick until hit
        T.cmd({"cmd": "robot", "who": "arisen", "secs": 0.5, "actions": ["Skill2"]})
        time.sleep(0.4)
    print("before:", sample())
    if not shot.front():
        raise T.TestError("the game is not in front: no key sent")
    bench.press("F")
    time.sleep(0.7)
    print("after press 1:", sample())
    bench.press("F")
    while time.time() - t0 < 19:
        sample()
        time.sleep(0.25)
    rec.wait()
    last = None
    for r in rows:
        k = (r["node"], r["walk"], r["job"], r["dead"], r.get("note"))
        if k != last:
            print("%5.1f s  %.1f m  %-40s walk=%s dead=%s battle=%s %s" % (r["t"], r["d"], r["node"], r["walk"], r["dead"], r["battle"], r.get("note") or ""))
        last = k
    steps = max([abs(a["d"] - b["d"]) for a, b in zip(rows, rows[1:])] or [0])
    print(json.dumps({"mode": mode, "revived": rows[-1]["dead"] is False, "walked": any(r["walk"] for r in rows), "biggest_step_m": round(steps, 1), "clip": clip}))


if __name__ == "__main__":
    try:
        go(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else "solo")
    except T.TestError as e:
        print("FAILED:", e)
        sys.exit(1)
