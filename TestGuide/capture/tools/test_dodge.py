"""A played pawn's just-dodge follows the Arisen's rules (DPC pawn_dodge_parity, R.dodge_hook). Solo, the main pawn.

The main pawn's action tree holds every vocation (official party pawns only load their own), so it can play both:
  Thief   Formless Feint (Job04AbsoluteAvoidanceAvoid): the game's own executeJustAvoid is called on her live action,
          from inside that action's own update, as the game does when a hit comes in. (Never on an action taken from the
          tree's list: that is only a template, and calling it crashed the game, 2026-12-12.) Counted: calls to WorkRateSystem.setWorkRate within 0.1 s of it (the slow motion; the game gives
          it only to ManualPlayer), and that ManualPlayer is the Arisen again afterwards.
  Fighter Hindsight Slash (Job01HindsightSlashAvoidance.start): how often ForceJustAvoidance is left on (the game sets
          it at random for party pawns; the Arisen only gets a just dodge by timing).
Also recorded: which thread the swap runs on, against the frame thread. Saves blocked; skills are enabled in memory
only. Usage: python test_dodge.py [tries]
"""
import json
import sys
import time

import dpctest as T

HOOKS = r"""
if not _G.DDG then
  _G.DDG = { wr = 0, inside = false, thr = {}, force = {}, ej = 0 }
  local D = DDG
  sdk.hook(sdk.find_type_definition('app.Job04AbsoluteAvoidanceAvoid'):get_method('executeJustAvoid(System.Boolean)'),
    function(a) D.inside = true; D.ej = D.ej + 1; D.thr[#D.thr + 1] = tostring(thread.get_id())
      local mp = sdk.get_managed_singleton('app.CharacterManager'):get_field('<ManualPlayer>k__BackingField')
      D.mp_in = mp and mp:call('get_GameObject'):call('get_Name') end,
    function(r) D.inside = false; return r end)
  sdk.hook(sdk.find_type_definition('app.Job04AbsoluteAvoidanceAvoid'):get_method('update(via.behaviortree.ActionArg)'),
    function(a) thread.get_hook_storage().av = a[2] end,
    function(r) local p = thread.get_hook_storage().av
      local me = _G.DGN
      if p and me and me.want and not me.fired then
        local o = sdk.to_managed_object(p)
        local c = o and o:get_field('<Character>k__BackingField')
        if c and c:get_address() == me.ca then me.fired = true; me.ft = os.clock()
          me.ok, me.e = pcall(function() o:call('executeJustAvoid(System.Boolean)', false) end); me.e = tostring(me.e) end
      end
      return r end)
  for _, m in ipairs(sdk.find_type_definition('app.WorkRateSystem'):get_methods()) do
    if m:get_name() == 'setWorkRate' then sdk.hook(m, function() if _G.DGN and DGN.fired and os.clock() - (DGN.ft or 0) < 0.1 then D.wr = D.wr + 1 end end, function(r) return r end) end
  end
  sdk.hook(sdk.find_type_definition('app.Job01HindsightSlashAvoidance'):get_method('start(via.behaviortree.ActionArg)'),
    function(a) thread.get_hook_storage().dd = a[2]; D.hthr = tostring(thread.get_id()) end,
    function(r) local p = thread.get_hook_storage().dd
      if p then local o = sdk.to_managed_object(p); o:add_ref(); D.last_h = o end return r end)
  re.on_frame(function() D.frame_thr = tostring(thread.get_id())
    if D.last_h then D.force[#D.force + 1] = D.last_h:get_field('ForceJustAvoidance') == true; D.last_h = nil end end)
end
return 1
"""

ACT = r"""
local R, ch = DPC_dbg.R, DPC_dbg.state.pawn_chara
_G.DGN = { n = {}, t0 = os.clock(), fired = false } local me = DGN
me.want, me.ca = FIRE, ch:get_address()
re.on_frame(function()
  if _G.DGN ~= me or os.clock() - me.t0 > 3 then return end
  local a, b = R.node_names(ch); local s = tostring(a) .. '/' .. tostring(b)
  if me.n[#me.n] ~= s then me.n[#me.n + 1] = s end
end)
ch:call('get_ActionManager'):call('requestActionCore(app.ActionManager.Priority, System.String, System.UInt32)', 0, 'NAME', 0)
return 'ok'
"""


def setup():
    st = T.ready(split=False)
    if st.get("coop"):
        T.cmd({"cmd": "coop", "on": False})
        time.sleep(3)
    T.cmd({"cmd": "possess", "idx": 0})
    time.sleep(4)
    n = T.lua("return DPC_dbg.state.pawn_chara:call('get_GameObject'):call('get_Name')")
    if not n.startswith("ch100000"):
        raise T.TestError("the main pawn is not the played character: %s" % n)
    T.lua(HOOKS)
    T.lua("local s=DPC_dbg.state.pawn_chara:call('get_Human'):call('get_SkillContext') for _,k in ipairs({8,42}) do "
          "s:call('setCustomSkillEnable(app.HumanCustomSkillID, app.HumanCustomSkillLevelNo)',k,1) end return 1")
    T.cmd({"cmd": "guard", "on": True, "split": False, "dpc": True})


def act(name, fire):
    r = T.lua(ACT.replace("NAME", name).replace("FIRE", "true" if fire else "false"))
    if r != "ok":
        raise T.TestError(r)
    time.sleep(3.2)
    return json.loads(T.lua("return json.dump_string({n=DGN.n,fired=DGN.fired,ok=DGN.ok,e=DGN.e})"))


def one(on, tries):
    T.lua("DPC_dbg.cfg.pawn_dodge_parity=%s DDG.wr=0 DDG.ej=0 DDG.force={} DDG.thr={} return 1" % ("true" if on else "false"))
    time.sleep(0.5)
    names = {}
    for _ in range(tries):
        T.top_up()
        names["thief"] = act("Job04_AbsoluteAvoidanceAvoid", True)
    for _ in range(tries):
        T.top_up()
        names["fighter"] = act("Job01_HindsightSlashStart", False)
    d = json.loads(T.lua("local D,R=DDG,DPC_dbg.R.dodge local mp=sdk.get_managed_singleton('app.CharacterManager'):get_field('<ManualPlayer>k__BackingField') "
                         "return json.dump_string({slow_calls=D.wr,just=D.ej,force=D.force,thr=D.thr,hthr=D.hthr,frame=D.frame_thr,"
                         "slow=R.slow,norandom=R.norandom,err=R.err,last_err=R.last_err,cleared=R.cleared,mp_in=D.mp_in,mp_after=mp:call('get_GameObject'):call('get_Name')})"))
    d["nodes"] = names
    return {"parity": on, **d}


if __name__ == "__main__":
    try:
        setup()
        for on in (False, True):
            print(json.dumps(one(on, int(sys.argv[1]) if len(sys.argv) > 1 else 3)), flush=True)
    except T.TestError as e:
        print("FAILED:", e)
        sys.exit(1)
    finally:
        T.lua("DPC_dbg.cfg.pawn_dodge_parity=true return 1")
