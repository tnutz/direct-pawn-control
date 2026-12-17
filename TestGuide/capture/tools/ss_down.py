import sys,time,json,os
F=sys.argv[1]
import ss_live as L, dpctest as T, winshot
T.block_saves(1800)
def grab():
    for i in range(12):
        try: return winshot.grab()
        except T.TestError: time.sleep(1)
    raise SystemExit("no picture for 12 s")
KILL="""local ch; for _,e in ipairs(DPC_API.players()) do if e.player==%d then ch=e.chara end end
local di=sdk.create_instance('app.HitController.DamageInfo'):add_ref() local hit=ch:call('get_Hit')
di:set_field('Damage',99999.0) di:set_field('FixedDamage',99999.0) di:set_field('IsDirectDamage',true)
di:set_field('<DamageHitController>k__BackingField',hit) di:set_field('<DamageOwnerHitController>k__BackingField',hit)
hit:call('set_IsNoDie',false) pcall(function() hit:call('updateDamageHp(app.HitController.DamageInfo, System.Single, System.Boolean)',di,99999.0,false) end)
local hu=ch:call('get_Human') pcall(function() hu:call('Hit_DieHandler(app.HitController.DamageInfo)',di) end) pcall(function() hu:call('Hit_DieReactionHandler(app.HitController.DamageInfo)',di) end)
return 'hp '..tostring(hit:call('get_Hp'))..' dead '..tostring(ch:call('get_IsDead'))"""
INFO="""local R=DPC_dbg.R local o={} for n=1,4 do o[#o+1]=tostring(R.down_of(n)) end return table.concat(o,',')..' | players '..#DPC_API.players()..' | note '..tostring(R.note and R.note.text)"""
REV="for _,e in ipairs(DPC_API.players()) do if e.chara:call('get_IsDead')==true or e.chara:call('get_Hit'):call('get_Hp')<=0 then DPC_dbg.R.revive_pawn(e.chara) end end return 1"
for a,p in (("P1 Arisen",2),("P2 Arisen",1),("pawns",1),("pawns",2)):
    L.arrange(a); T.cmd({"cmd":"guard","on":False}); print(a,"player",p,T.lua(KILL%p)); time.sleep(5)
    print("  ",T.lua(INFO)); print("  ",json.dumps(L.stat()["p"]))
    im=grab(); w,h=im.size; im.crop((int(w*.25),0,int(w*.75),h)).resize((1280,int(1280*h/(w*.5)))).save(os.path.join(F,"down_%s_%d.jpg"%(a.replace(" ","_"),p)),quality=90)
    T.lua(REV); time.sleep(6); print("   revived:",T.lua(INFO))
