import sys,time,json
import ss_live as L, dpctest as T
from test_revive import WARP
T.block_saves(1800)
# the stick goes in where a real controller's values are read, for the player whose reading it is
T.lua("""local R=DPC_dbg.R if not _G.FK then _G.FK={v=0,t=0,np=R.np_aim,p1=R.tp_p1,seen=0}
R.np_aim=function(sl,now,...) if sl.pad and os.clock()<FK.t then sl.pad.rx=FK.v FK.seen=FK.seen+1 end return FK.np(sl,now,...) end
R.tp_p1=function(...) local p=FK.p1(...) if R.cp and R.cp.ar2 and os.clock()<FK.t then p=p or {b=0,lx=0.0,ly=0.0,ry=0.0} local q={} for k,v in pairs(p) do q[k]=v end q.rx=FK.v q.ry=q.ry or 0.0 FK.seen=FK.seen+1 return q end return p end end return 1""")
Q="""local R,D=DPC_dbg.R,DPC_dbg local l=R.flick_log local t for _,e in ipairs(DPC_API.players()) do if e.player==2 then local c=e.chara if c==D.state.arisen_chara then t=(R.art_target and R.art_target()) or R.ta.p1 else t=R.s2.pin or R.s2.tgt end end end
return (t and string.format('%x',t:get_address()&0xfffff) or '-')..' seen '..FK.seen..' | '..tostring(l[#l])"""
try:
  for a in ("pawns","P2 Arisen"):
    L.arrange(a); T.cmd({"cmd":"guard","on":False}); T.top_up()
    T.lua("local P={} for _,e in ipairs(DPC_API.players()) do P[e.player]=e.chara end local p=P[1]:call('get_Transform'):call('get_Position') local c=P[2] "+WARP%"p.x+1.5, p.y+0.4, p.z"+" return 1"); time.sleep(2)
    T.cmd({"cmd":"spawn","cid":"ch220000_00","count":4,"dist":7,"around":"pawn","still":True,"tough":True}); time.sleep(5); print("==",a,T.lua(Q))
    for d in (1,1,-1,-1,1,-1):
        T.lua("FK.v=%d.0 FK.t=os.clock()+0.15 return 1"%d); time.sleep(.9); print("  flick",d,T.lua(Q)[:230])
    T.cmd({"cmd":"despawn"}); time.sleep(2)
finally: T.lua("if _G.FK then DPC_dbg.R.np_aim=FK.np DPC_dbg.R.tp_p1=FK.p1 _G.FK=nil end return 1")
