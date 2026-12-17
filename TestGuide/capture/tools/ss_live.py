"""One shared screen, live: every arrangement of two players. python ss_live.py <folder>"""
import json, os, sys, time
import dpctest as T, winshot, daylight
F=sys.argv[1]
STAT="""local R,D=DPC_dbg.R,DPC_dbg local o={ver=DPC_LOADED,views=R.views_now() and #R.views_now() or 0,coop=D.coop.active,cp=R.cp and R.cp.on or false,brain=tostring(D.brain.mode),hint=R.hint,p={}}
for _,e in ipairs(DPC_API.players()) do local c=e.chara local q=c:call('get_Transform'):call('get_Position') o.p[#o.p+1]={e.player,e.info.name,c==D.state.arisen_chara and 'ARISEN' or 'pawn',string.format('%.1f %.1f',q.x,q.z),math.floor(c:call('get_Hit'):call('get_Hp'))} end
o.err=R.dev_errors and #R.dev_errors or nil return json.dump_string(o)"""
def stat(): return json.loads(T.lua(STAT))
def shot(n): winshot.grab(1600).save(os.path.join(F,n+".jpg"),quality=88)
def arrange(a):
    T.cmd({"cmd":"coop","on":False}); time.sleep(2); T.cmd({"cmd":"release"}); time.sleep(2)
    T.cmd({"cmd":"coop","on":True,"idx":0 if a!="P2 Arisen" else 1}); time.sleep(3)
    if a=="P2 Arisen": T.cmd({"cmd":"cp","p1":0,"p2":"arisen"})
    if a=="pawns": T.cmd({"cmd":"cp","p1":0,"p2":1})
    time.sleep(4); return stat()
if __name__=="__main__":
    os.makedirs(F,exist_ok=True); T.block_saves(1800)
    print(T.lua("DPC_SplitScreen.cfg.enabled=false return tostring(DPC_dbg.cfg.coop_two_pads)"))
    daylight.noon(); T.ready(split=False)
    for a in ("P1 Arisen","P2 Arisen","pawns"):
        s=arrange(a); print(a,json.dumps(s)); T.top_up()
        T.cmd({"cmd":"spawn","cid":"ch220000_00","count":3,"dist":7,"around":"pawn","still":True,"tough":True}); time.sleep(5)
        shot(a.replace(" ","_")+"_enemies")
        T.cmd({"cmd":"robot","who":"pad","secs":3,"actions":["Skill1"]}); T.cmd({"cmd":"robot","who":"arisen","secs":3,"actions":["Skill1"]}) if a!="pawns" else None
        time.sleep(1.5); shot(a.replace(" ","_")+"_skill"); time.sleep(4); print("  after",json.dumps(stat())); T.cmd({"cmd":"despawn"}); time.sleep(2)
