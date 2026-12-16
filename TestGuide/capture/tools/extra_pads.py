"""Players 3 and 4 without controllers: made-up pads given to DPC in memory (R.tp_devs / R.tp_read wrapped).

join(n)           player n (3, 4...) joins as if he held L3 + R3 on a new controller, and takes the next free pawn
pad(n, secs, ...) his sticks and buttons for a while: lx ly rx ry, actions=["AttackS", "Skill1"] (with the skill shift)
leave_all()       the made-up controllers go; DPC's own functions are put back
"""
import json

import dpctest as T

INSTALL = r"""
local R = DPC_dbg.R
if not _G.XPAD then
  _G.XPAD = { devs = {}, devs0 = R.tp_devs, read0 = R.tp_read }
  R.tp_devs = function(...)
    local l = XPAD.devs0(...) or {}
    local o = {}
    for _, d in ipairs(l) do o[#o + 1] = d end
    for n = 3, 8 do if XPAD.devs[n] then o[#o + 1] = XPAD.devs[n] end end
    return o
  end
  R.tp_read = function(d, ...)
    if type(d) ~= 'table' or not d.xpad then return XPAD.read0(d, ...) end
    local v = d.v
    if v and os.clock() < v.t then return { b = v.b, lx = v.lx, ly = v.ly, rx = v.rx, ry = v.ry } end
    return { b = 0, lx = 0.0, ly = 0.0, rx = 0.0, ry = 0.0 }
  end
end
return 1"""


def join(n):
    T.lua(INSTALL)
    r = T.lua("""local n=%d local d={xpad=true, a=0x7E570000+n, call=function() end} d.get_address=function() return d.a end
        XPAD.devs[n]=d if DPC_dbg.R.np.slots[n] then return 'already' end
        local ok,e=pcall(DPC_dbg.R.np_join,d) return tostring(ok)..' '..tostring(e)..' '..tostring(DPC_dbg.R.np.slots[n] and DPC_dbg.R.np.slots[n].name)""" % n)
    if "true true" not in r and r != "already":
        raise T.TestError("player %d could not join: %s" % (n, r))
    return r


def pad(n, secs, lx=0.0, ly=0.0, rx=0.0, ry=0.0, actions=()):
    return T.lua("""local R=DPC_dbg.R local m=0
        for _,a in ipairs({%s}) do local k=R.bind_mask(a) or 0 m=m|k
          for _,e in ipairs(R.bind.list) do if e.name==a and e.pad==k and e.pre then
            for _,e2 in ipairs(R.bind.list) do if e2.a==e.pre then m=m|e2.pad break end end end end end
        XPAD.devs[%d].v={b=m,lx=%f,ly=%f,rx=%f,ry=%f,t=os.clock()+%f} return tostring(m)"""
                 % (",".join(json.dumps(a) for a in actions), n, lx, ly, rx, ry, secs))


def leave_all():
    T.lua("""if XPAD then DPC_dbg.R.np_end('test over') DPC_dbg.R.tp_devs=XPAD.devs0 DPC_dbg.R.tp_read=XPAD.read0 _G.XPAD=nil end return 1""")
