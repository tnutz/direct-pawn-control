import sys,time,json,os
F=sys.argv[1]
import ss_live as L, dpctest as T, winshot, daylight, test_revive as V
T.block_saves(1800); T.cmd({"cmd":"guard","on":False}); T.cmd({"cmd":"coop","on":False}); T.cmd({"cmd":"release"}); daylight.noon()
print("guard:",V.arisen_near_guard())
PARTY="local p=DPC_dbg.state.arisen_chara:call('get_Transform'):call('get_Position') for i,e in ipairs(DPC_dbg.R.party_all()) do local c=e.chara "+V.WARP%"p.x+i*0.8, p.y+0.4, p.z+1"+" end return 1"
KILL="""local di=sdk.create_instance('app.HitController.DamageInfo'):add_ref() local npc=RV.npc local hit=npc:call('get_Hit')
di:set_field('Damage',99999.0) di:set_field('FixedDamage',99999.0) di:set_field('IsDirectDamage',true)
di:set_field('<DamageHitController>k__BackingField',hit) di:set_field('<DamageOwnerHitController>k__BackingField',hit)
hit:call('set_IsNoDie',false) pcall(function() hit:call('updateDamageHp(app.HitController.DamageInfo, System.Single, System.Boolean)',di,99999.0,false) end)
local hu=npc:call('get_Human') pcall(function() hu:call('Hit_DieHandler(app.HitController.DamageInfo)',di) end) pcall(function() hu:call('Hit_DieReactionHandler(app.HitController.DamageInfo)',di) end) return 'dead '..tostring(npc:call('get_IsDead'))"""
Q="""local R,D=DPC_dbg.R,DPC_dbg local a,n=D.state.arisen_chara:call('get_Transform'):call('get_Position'),RV.npc:call('get_Transform'):call('get_Position') return json.dump_string({rev=R.int_rev and R.rev_npc_label() or 'none',best=R.int_rev_best~=nil,played=R.ar_is_played() and true or false,walk=R.rev_walk~=nil,job=R.rev_job~=nil,arisen_m=math.floor(10*math.sqrt((a.x-n.x)^2+(a.z-n.z)^2))/10,dead=RV.npc:call('get_IsDead'),battle=D.brain.in_battle(),ctl=DPC_dbg.brain.mode,wakestones='?'})"""
T.lua(PARTY); time.sleep(4)
s=L.arrange("P2 Arisen"); print(json.dumps(s["p"]))
print(V.lua(V.FIND.replace("R.players()[1]","DPC_dbg.state.arisen_chara")+"return npc:call('get_GameObject'):call('get_Name')"), T.lua(KILL)); time.sleep(3)
def place(): T.lua("local p=RV.npc:call('get_Transform'):call('get_Position') local c=DPC_dbg.state.pawn_chara "+V.WARP%"p.x+1.2, p.y+0.3, p.z"+" c=DPC_dbg.state.arisen_chara "+V.WARP%"p.x+5.5, p.y+0.3, p.z+5.5"+" return 1"); time.sleep(2)
place(); print("P2 on Arisen:",T.lua(Q))
T.lua("_G.SSp=DPC_dbg.R.ar_is_played DPC_dbg.R.ar_is_played=function() return false end return 1"); time.sleep(1.5)
print("control, as released (not pressed):",T.lua(Q)); T.lua("DPC_dbg.R.ar_is_played=_G.SSp return 1"); time.sleep(1.5)
for i in range(2): T.lua("pcall(DPC_dbg.R.rev_npc_press,os.clock()) return 1"); time.sleep(.7)
for i in range(4): print("after two presses:",T.lua(Q)); time.sleep(1.5)
winshot.grab(1600).save(os.path.join(F,"revive_p2arisen.jpg"),quality=88)
s=L.arrange("pawns"); print(json.dumps(s["p"])); place(); print("both on pawns:",T.lua(Q))
winshot.grab(1600).save(os.path.join(F,"revive_pawns.jpg"),quality=88)
T.lua("pcall(DPC_dbg.R.rev_npc_press,os.clock()) return 1"); time.sleep(.7); T.lua("pcall(DPC_dbg.R.rev_npc_press,os.clock()) return 1")
for i in range(8): print(T.lua(Q)); time.sleep(1.5)
