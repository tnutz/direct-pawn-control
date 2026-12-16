"""Frame rate over a few seconds, from inside the game. fps(6) -> (average fps, worst frame in ms)"""
import json
import time

import dpctest as T


def fps(secs=6):
    T.lua("_G.FPS2={n=0,t0=os.clock(),worst=0,last=os.clock()} local me=FPS2 re.on_frame(function() if FPS2~=me then return end "
          "local t=os.clock() me.worst=math.max(me.worst,t-me.last) me.last=t me.n=me.n+1 me.t=t-me.t0 end) return 1")
    time.sleep(secs)
    r = json.loads(T.lua("local r={n=FPS2.n,t=FPS2.t,w=FPS2.worst} _G.FPS2=nil return json.dump_string(r)"))
    return round(r["n"] / r["t"], 1), round(r["w"] * 1000)


if __name__ == "__main__":
    print(fps())
