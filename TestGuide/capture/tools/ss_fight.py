"""Sticks and buttons in a fight on one screen: player 2's made-up controller (DPC's robot), player 1 real keys, player 3 a made-up pad."""
import sys,time,json,os,random
F=sys.argv[1]
import ss_live as L, dpctest as T, winshot, bench, shot, extra_pads as X
NODE="""local R,D=DPC_dbg.R,DPC_dbg local o={} local pc=R.primary_cam and R.primary_cam() or sdk.get_primary_camera() local m=pc:call('get_WorldMatrix')
o.cam={math.floor(m[3].x*10)/10,math.floor(m[3].z*10)/10,math.floor(math.deg(math.atan(m[2].x,m[2].z)))}
local function nm(t) return t and tostring(t:call('get_GameObject'):call('get_Name'))..string.format('@%x',t:get_address()&0xffff) or '-' end
for _,e in ipairs(DPC_API.players()) do local c=e.chara local a,b=R.node_names(c) a,b=tostring(a):gsub('.*%.',''),tostring(b):gsub('.*%.','') local q=c:call('get_Transform'):call('get_Position')
 local t if c==D.state.arisen_chara then t=(R.art_target and R.art_target()) or R.ta.p1 elseif c==D.state.pawn_chara then t=D.coop.tgt elseif R.s2 and R.s2.active and R.s2.chara==c then t=R.s2.pin or R.s2.tgt else for _,s in pairs(R.np.slots) do if s.active and s.chara==c then t=s.pin or s.tgt end end end
 local ok,n=pcall(nm,t) o[#o+1]=e.player..' '..e.info.name..' '..(b:find('Job') and b or a)..' tgt='..(ok and n or '?')..string.format(' %.1f,%.1f',q.x,q.z) end return json.dump_string({cam=o.cam,p={table.unpack(o)},views=R.views_now() and 1 or 0})"""
def q(tag): print("  %-26s %s"%(tag,T.lua(NODE)),flush=True)
def pad2(secs,**k): T.cmd(dict({"cmd":"robot","who":"pad","secs":secs},**k))
def fight(a,three=False):
    s=L.arrange(a)
    if three: X.join(3); time.sleep(4); s=L.stat()
    print("==",a,"+3" if three else "",json.dumps(s["p"])); T.cmd({"cmd":"guard","on":False}); T.top_up()
    T.cmd({"cmd":"spawn","cid":"ch220000_00","count":4,"dist":7,"around":"pawn","still":True,"tough":True}); time.sleep(5); q("enemies there")
    p2ar=a=="P2 Arisen"
    def two(secs,**k):
        if p2ar: T.cmd(dict({"cmd":"robot","who":"arisen","secs":secs},**{x:y for x,y in k.items() if x!="rstick"}))
        else: pad2(secs,**k)
    if not p2ar:
        pad2(.15,rstick=[1,0]); time.sleep(.8); q("P2 stick flick right"); pad2(.15,rstick=[-1,0]); time.sleep(.8); q("P2 stick flick left")
    two(1.0,stick=[0,1]); time.sleep(1.2); q("P2 walks")
    for act in ("AttackS","AttackL","Skill1","Skill2"): two(.8,actions=[act]); time.sleep(.5); q("P2 "+act); time.sleep(1.8)
    if shot.front():
        for key in ("W","Q","SPACE"): bench.press(key); time.sleep(.35); q("P1 key "+key); time.sleep(1)
    if three:
        X.pad(3,.15,0,0,1,0,[]); time.sleep(.8); q("P3 stick flick"); X.pad(3,1,0,1,0,0,[]); time.sleep(1.2); q("P3 walks")
        for act in ("AttackS","Skill1"): X.pad(3,.8,0,0,0,0,[act]); time.sleep(.5); q("P3 "+act); time.sleep(1.8)
    winshot.grab(1920).save(os.path.join(F,"fight_%s%s.jpg"%(a.replace(" ","_"),"_3" if three else "")),quality=88)
    T.cmd({"cmd":"despawn"}); time.sleep(2)
T.block_saves(1800)
for a,t in ((("P1 Arisen",0),("P2 Arisen",0),("pawns",0)) if len(sys.argv)<3 else (("P1 Arisen",1),("pawns",1))): fight(a,bool(t))
