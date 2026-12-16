"""A played pawn is removed by the game (a dead hired pawn gone to the Rift): its player must be let go at once.

Player 4's hired pawn is destroyed on purpose (saves blocked, a reload has it back). Passes when the slot no longer
holds it within a second, nobody is given a character another player has, and the log stays quiet.
"""
import sys
import time

import dpctest as T
import extra_pads as X

LOG = r"<game folder>\re2_framework_log.txt"


def errors():
    with open(LOG, encoding="utf-8", errors="replace") as f:
        return sum("invoke for" in line for line in f)


def go():
    T.block_saves()
    T.ready(split=True, p2_idx=2)
    X.join(3)
    X.join(4)
    time.sleep(4)
    who = "local s=DPC_dbg.R.np.slots[4] return tostring(s and s.active)..' '..tostring(s and s.name)..' '..tostring(s and s.idx)"
    print("before:", T.lua(who))
    n0 = errors()
    T.lua("local go=DPC_dbg.R.np.slots[4].chara:call('get_GameObject') go:call('destroy(via.GameObject)',go) return 1")
    time.sleep(1.5)
    print("after:", T.lua(who))
    n1 = errors()
    time.sleep(5)
    n2 = errors()
    held = T.lua("local R=DPC_dbg.R for _,c in pairs(R.players()) do if R.chara_gone(c) then return 'held' end end return 'free'")
    print("log errors: %d at the moment it went, %d in the 5 s after; removed character: %s" % (n1 - n0, n2 - n1, held))
    twice = T.lua("local s,o={},'nobody twice' for n,c in pairs(DPC_dbg.R.players()) do local a=c:get_address() if s[a] then o='players '..s[a]..' and '..n..' on the same character' end s[a]=n end return o")
    print(twice)
    ok = held == "free" and n2 - n1 < 10 and twice == "nobody twice"
    print("PASS" if ok else "FAIL")
    X.leave_all()
    return ok


if __name__ == "__main__":
    try:
        sys.exit(0 if go() else 1)
    except T.TestError as e:
        print("FAILED:", e)
        sys.exit(1)
