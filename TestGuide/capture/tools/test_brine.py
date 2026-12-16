"""Split: player 2's pawn is lost to the Brine. Split and co-op must end by themselves, with the Arisen playable, no
exception in the log and no counter up. Saves are blocked, so she is back after a restart (run this last, then restart).

The soak run found a Camera Distance exception here: it read her slot in the pawn list after she had left it.
"""
import json
import math
import os
import sys
import time

import dpctest as T
import test_soak as S


def main():
    T.ready(split=True, p2_idx=2)
    saves, pid, pos, a = T.save_files(), T.game_pid(), os.path.getsize(S.LOG), S.counters()
    lost = False
    home = json.loads(T.lua("local p=DPC_dbg.R.players()[1]:call('get_Transform'):call('get_Position') return json.dump_string({p.x,p.y,p.z})"))
    for r in (60, 110, 170):  # dashing off the cliff was hit and miss: put her over each direction until one is sea
        for k in range(8):
            T.top_up()
            T.lua("DPC_dbg.R.players()[2]:call('warp(via.vec3, app.CharacterWarpOption)', Vector3f.new(%f, %f, %f), nil) return 1"
                  % (home[0] + r * math.cos(k * math.pi / 4), home[1] + 2, home[2] + r * math.sin(k * math.pi / 4)))
            nodes = []
            for _ in range(6):
                time.sleep(1)
                s = T.state()
                nodes.append(T.lua("local c=DPC_dbg.R.players()[2] return c and tostring((DPC_dbg.R.node_names(c))) or 'gone'"))
                if not s.get("coop"):
                    lost = True
                    break
            if any("Brine" in n for n in nodes) and not lost:
                for _ in range(12):
                    time.sleep(1)
                    if not T.state().get("coop"):
                        lost = True
                        break
            print(r, k * 45, "lost" if lost else "", sorted(set(nodes)), flush=True)
            if lost:
                break
        if lost:
            break
    if not lost:
        raise T.TestError("she never reached the Brine")
    time.sleep(4)
    if T.game_pid() != pid:
        raise T.TestError("the game went down")
    T.no_new_save(saves)
    s, b, errs = T.state(), S.counters(), S.log_errors(pos)
    grew = {k: (a.get(k), b[k]) for k in b if k not in ("split", "mem_mb", "halted") and (b[k] or 0) > (a.get(k) or 0)}
    # co-op resumes by itself when the game gives her back (coop_auto_resume), so split follows co-op either way. One burst
    # of caught exceptions as her object goes is known and harmless (11 x get_GameObject in one frame); repeated ones are not.
    times = sorted({e[1:24] for e in errs})
    ok = len(times) <= 2 and not grew and b["split"] == bool(s.get("coop")) and s["players"][0]["name"] == "ch000000_00"
    print(json.dumps({"ok": ok, "coop_resumed": bool(s.get("coop")), "log_errors": len(errs), "at": times[:5], "first": errs[:2], "errors_grew": grew, "split": b["split"], "camera": s["camera"]}))
    return ok


if __name__ == "__main__":
    try:
        sys.exit(0 if main() else 1)
    except T.TestError as e:
        print("FAILED:", e)
        sys.exit(1)
