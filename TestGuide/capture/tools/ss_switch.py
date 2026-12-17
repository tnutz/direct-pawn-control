"""The switch that froze the game once (2026-12-16): player 2 to the Arisen and back, again and again. python ss_switch.py <rounds>"""
import sys,time
import dpctest as T
n=int(sys.argv[1]); T.block_saves(1800); T.lua("DPC_SplitScreen.cfg.enabled=false return 1"); t0=time.time()
for i in range(n):
    if i%10==0: T.block_saves(1800)
    T.cmd({"cmd":"coop","on":False}); time.sleep(1); T.cmd({"cmd":"release"}); time.sleep(1)
    T.cmd({"cmd":"coop","on":True,"idx":1}); time.sleep(1.5); T.cmd({"cmd":"cp","p1":0,"p2":"arisen"}); time.sleep(2)
    h=T.heartbeat()
    if h["age"]>6: print("FROZEN in round",i+1); sys.exit(2)
    if i%5==4: print("round",i+1,"ok, %.0f s"%(time.time()-t0),flush=True)
print("no freeze in",n,"rounds")
