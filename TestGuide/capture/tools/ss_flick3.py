import sys,time,json
import ss_live as L, dpctest as T
from test_revive import WARP
T.block_saves(1800)
# the stick goes in where a real controller's values are read, for the player whose reading it is
# stick and buttons go in where the second seat's controller has been read (R.cp_pad_route)
T.lua("""local R=DPC_dbg.R if not _G.FK then _G.FK={v=0,b=0,t=0,tb=0,rt=R.cp_pad_route,seen=0,sets=0}
R.cp_pad_route=function(...) local r=FK.rt(...) local s=R.s2 if s and s.pad then for _,q in ipairs({s.raw or {},s.pad}) do if os.clock()<FK.t then q.rx=FK.v end if os.clock()<FK.tb then q.b=(q.b or 0)|FK.b end end FK.seen=FK.seen+1 end return r end end return 1""")
Q="""local R,D=DPC_dbg.R,DPC_dbg local l=R.flick_log local t for _,e in ipairs(DPC_API.players()) do if e.player==2 then local c=e.chara if c==D.state.arisen_chara then t=(R.art_target and R.art_target()) or R.ta.p1 else t=R.s2.pin or R.s2.tgt end end end
return (t and string.format('%x',t:get_address()&0xfffff) or '-')..' art sets '..tostring(R.art and R.art.sets)..' | '..tostring(l[#l])"""
try:
  for a in ("P2 Arisen",):
    L.arrange(a); T.cmd({"cmd":"guard","on":False}); T.top_up()
    T.lua("local P={} for _,e in ipairs(DPC_API.players()) do P[e.player]=e.chara end local p=P[1]:call('get_Transform'):call('get_Position') local c=P[2] "+WARP%"p.x+1.5, p.y+0.4, p.z"+" return 1"); time.sleep(2)
    T.cmd({"cmd":"spawn","cid":"ch220000_00","count":4,"dist":7,"around":"pawn","still":True,"tough":True}); time.sleep(5); print("==",a,T.lua(Q))
    for d in (1,1,-1,-1,1,-1):
        T.lua("FK.v=%d.0 FK.t=os.clock()+0.15 return 1"%d); time.sleep(.9); print("  flick",d,T.lua(Q)[:230])
    for b,n in ((0x2000,"R3"),(0x2000,"R3"),(0x40,"Square"),(0x10,"Triangle"),(0x40,"Square")):
        T.lua("FK.b=%d FK.tb=os.clock()+0.12 return 1"%b); time.sleep(.5); print("  ",n,T.lua(Q)[:120], T.lua("return tostring(DPC_dbg.R.note and DPC_dbg.R.note.text)")); time.sleep(.6)
    import winshot,os; winshot.grab(1920).save(os.path.join(sys.argv[1],"p2ar_target.jpg"),quality=88)
    T.cmd({"cmd":"despawn"}); time.sleep(2)
finally: T.lua("if _G.FK then DPC_dbg.R.cp_pad_route=FK.rt _G.FK=nil end return 1")
