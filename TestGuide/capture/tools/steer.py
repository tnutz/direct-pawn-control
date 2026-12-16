"""Players 2-4's view cameras kept on the nearest enemy of a kind, as a person with a stick would (tests, clips)."""
import dpctest as T

LUA = r"""
local SS, ID, SECS = DPC_SplitScreen, '%s', %f
_G.STEER = { t = os.clock() + SECS } local me = STEER
re.on_frame(function()
  if _G.STEER ~= me or os.clock() > me.t then return end
  pcall(function()
    local a = sdk.get_managed_singleton('app.EnemyManager'):call('getAllEnemies')
    local P = DPC_dbg.R.players()
    for n = 2, 4 do local ch, cam = P[n], SS.cams[n] if ch and cam then
      local p = ch:call('get_Transform'):call('get_Position') local best, bd
      for i = 0, a:call('get_Count') - 1 do local c = a[i]:get_field('_Chara')
        if c:call('get_GameObject'):call('get_Name'):find(ID) and (c:call('get_Hit'):call('get_Hp') or 0) > 0 then
          local q = c:call('get_Transform'):call('get_Position') local d = (q.x-p.x)^2 + (q.z-p.z)^2
          if not bd or d < bd then best, bd = q, d end end end
      if best and bd > 1 then
        local want = math.atan(-(best.x-p.x), -(best.z-p.z)) local el = 0.10 - math.atan(best.y + 1.5 - p.y - 1.5, math.sqrt(bd))
        el = math.max(-0.5, math.min(0.6, el))
        local d = (want - cam.yaw + math.pi) %% (2*math.pi) - math.pi
        cam.yaw = cam.yaw + d * 0.12 cam.elev = cam.elev + (el - cam.elev) * 0.12
      end end end
  end)
end) return 1"""


def steer(enemy="ch253000", secs=30):
    T.lua(LUA % (enemy, secs))
