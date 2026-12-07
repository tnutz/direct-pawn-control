-- split_cast_turn.lua (Claude, 2026-12-01): in split screen, does player 2's caster pawn turn with HIS view while his
-- spell's flame runs (DPC 0.9.179-dev37 pawn_spell_turn for players 2+)? Hands-off, through the agent bridge, game in
-- play, outdoors, two controllers connected, co-op off, a Mage / Sorcerer pawn with Firestorm or Salamander.
-- Arrangement A (player 1 on the Arisen, player 2 on the caster pawn), split screen on. For pawn_spell_turn on, then off:
-- a short press (weapon), hold the spell 2.8 s (chant), let go (the flame runs), then player 2's view turns slowly
-- (Split Screen's cams[2].yaw, +0.5 rad/s) for 3.5 s while player 1's camera is left alone.
-- Verdict: how far his facing turned against how far player 2's view turned, and against player 1's camera.
-- Saves blocked; co-op ended, Split Screen's setting and the switch put back, the Arisen warped back.
-- Results: agent_bridge/split_cast_turn.json (_G.SCT).
local S = require("DirectPawnControl/shared")
local R, cfg, st = S.R, S.cfg, S.state
local SS = _G.DPC_SplitScreen
if not SS then return "needs DPC Split Screen" end
if _G.SCT and _G.SCT.running then return "already running" end
local OUT = "agent_bridge/split_cast_turn.json"
local T = { running = true, t0 = os.clock(), log = {}, rows = {}, runs = {}, frames = 0 }
_G.SCT = T
local function now() return os.clock() - T.t0 end
local function note(s) T.log[#T.log + 1] = string.format("%.1f %s", now(), s) end
local function save_block(on) pcall(function() sdk.get_managed_singleton("app.MainFlowManager"):call("setSaveDisableByPlayer", on) end) end
save_block(true)
local cmd_n = 0
local function cmd(t)
    cmd_n = cmd_n + 1
    t.id = string.format("sct%d_%d", math.floor(T.t0 * 10), cmd_n)
    pcall(json.dump_file, "DPC_cmd.json", t)
    note("cmd " .. tostring(t.cmd) .. " " .. tostring(t.idx or t.on or ""))
end
local function arisen() return sdk.get_managed_singleton("app.CharacterManager"):call("get_ManualPlayer") end
local function wrapd(a) return (a + 180.0) % 360.0 - 180.0 end
local function yaw_of(v) return math.deg(math.atan(v.x, v.z)) end
local function job_of(c) local ok, j = pcall(function() return c:call("get_Human"):call("get_JobContext"):get_field("CurrentJob") end); return ok and j or nil end
local WANT = { [62] = "Salamander", [24] = "Firestorm" }
local caster
pcall(function()
    local pl = sdk.get_managed_singleton("app.PawnManager"):call("get_PawnCharacterList")
    for i = 0, pl:call("get_Count") - 1 do
        local c = pl:call("get_Item", i)
        local j = job_of(c)
        if (j == 3 or j == 6) and not caster then
            local sc = c:call("get_Human"):call("get_SkillContext")
            for s = 0, 3 do local id = sc:call("getSkillID", j, s); if WANT[id] and not caster then caster = { idx = i, c = c, job = j, slot = s + 1, name = WANT[id] } end end
        end
    end
end)
if not caster then T.running = false; save_block(false); return "no Mage / Sorcerer pawn with Firestorm or Salamander" end
do local p = arisen():call("get_Transform"):call("get_Position"); T.home = { p.x, p.y, p.z } end
T.saved = { split = SS.cfg.enabled, turn = cfg.pawn_spell_turn }
local FL = (S.ACTION_FLAGS.Shift1 or 0) | (S.ACTION_FLAGS["Skill" .. caster.slot] or 0)
local function claim_pads()
    if R.tp_on() then note("two controllers already on"); return end
    local devs = R.tp_devs()
    if #devs < 2 then note("only " .. #devs .. " controller(s) connected"); return end
    R.tp.p1, R.tp.p2, R.tp.restored, R.tp.wait_release = devs[1]:get_address(), devs[2]:get_address(), true, nil
    note("claimed two controllers; tp_on " .. tostring(R.tp_on()))
end
local plan, t = {}, 0.5
local function at(dt, fn) t = t + dt; plan[#plan + 1] = { t = t, fn = fn } end
at(0.0, function() SS.cfg.enabled = true; cmd({ cmd = "coop", on = true, idx = caster.idx }) end)
at(2.5, claim_pads)
at(2.5, function()
    local pl = R.players()
    T.setup = string.format("split %s; P1 %s, P2 %s; caster idx %d %s slot %d", tostring(SS.active),
        pl[1] and (pl[1]:get_address() == arisen():get_address() and "Arisen" or "pawn") or "-",
        pl[2] and (pl[2]:get_address() == caster.c:get_address() and "the caster" or "other") or "-", caster.idx, caster.name, caster.slot)
    note("setup " .. T.setup)
end)
for _, on in ipairs({ true, false }) do
    at(0.2, function() cfg.pawn_spell_turn = on; T.phase = "prime"; R.rbf = { f = FL, until_t = os.clock() + 0.3 }; note("pawn_spell_turn " .. tostring(on)) end)
    at(1.3, function()
        T.run = { turn_on = on, n = 0 }
        T.runs[#T.runs + 1] = T.run
        T.phase = "chant"; R.rbf = { f = FL, until_t = os.clock() + 2.8 }
    end)
    at(2.8, function() T.phase = "release"; if R.rbf then R.rbf.until_t = 0 end end)
    at(0.3, function() T.phase = "turn"; T.v_t = os.clock() end)
    at(3.5, function() T.phase = "rest" end)
    at(1.5, function() T.phase = nil end)
end
at(0.3, function() cfg.pawn_spell_turn = T.saved.turn; cmd({ cmd = "coop", on = false }) end)
at(1.5, function()
    SS.cfg.enabled = T.saved.split
    pcall(function()
        local ar = arisen(); local p = ar:call("get_Transform"):call("get_Position")
        if (p.x - T.home[1]) ^ 2 + (p.z - T.home[3]) ^ 2 > 4 then ar:call("warp(via.vec3, app.CharacterWarpOption)", Vector3f.new(T.home[1], T.home[2] + 0.3, T.home[3]), nil); note("warped home") end
    end)
end)
at(1.0, function() save_block(false); T.running = false; note("done, saves on again") end)
T.plan_len = t

local next_i, last_t = 1, os.clock()
re.on_pre_application_entry("LateUpdateBehavior", function()
    if not T.running then return end
    local ok, err = pcall(function()
        T.frames = T.frames + 1
        local nowc = os.clock(); local dt = math.min(0.1, nowc - last_t); last_t = nowc
        while plan[next_i] and now() >= plan[next_i].t do
            local f = plan[next_i].fn; next_i = next_i + 1
            local okf, ef = pcall(f); if not okf then note("step error: " .. tostring(ef)) end
        end
        local c2 = SS.cams and SS.cams[2]
        if T.phase == "turn" and c2 and c2.yaw then c2.yaw = c2.yaw + 0.5 * dt end
        local r = T.run
        if not (r and T.phase and T.phase ~= "prime") then return end
        local ch = caster.c
        local face = yaw_of(ch:call("get_Transform"):call("get_AxisZ"))
        local mc = sdk.get_managed_singleton("app.CameraManager"):get_field("_MainCameraControllers"):get_element(0)
        local main = yaw_of(mc:call("get_AxisZ"))
        local view = c2 and c2.yaw and math.deg(c2.yaw) or nil
        local sk = 0
        pcall(function() sk = ch:call("get_Human"):call("get_CustomSkillState") or 0 end)
        r.n = r.n + 1
        if T.phase == "turn" then
            r.f0 = r.f0 or face; r.f1 = face
            r.v0 = r.v0 or view; r.v1 = view
            r.m0 = r.m0 or main; r.m1 = main
            if sk ~= 0 then r.skill_n = (r.skill_n or 0) + 1 end
        end
        if T.frames % 5 == 0 and #T.rows < 1200 then
            T.rows[#T.rows + 1] = string.format("%.2f turn %s %s face %.0f view %s main %.0f skill %s turns %s", now(), tostring(r.turn_on), T.phase,
                face, view and string.format("%.0f", view) or "-", main, tostring(sk), tostring(R.spell_turns))
        end
    end)
    if not ok then T.err = tostring(err); note("frame error: " .. tostring(err)) end
end)
local last = 0
re.on_frame(function()
    if not T.dumped and (os.clock() - last > 1.0 or not T.running) then
        last = os.clock()
        local out = { log = T.log, rows = T.rows, err = T.err, t = now(), plan_len = T.plan_len, setup = T.setup, version = S.VERSION,
            running = T.running, runs = {} }
        for _, r in ipairs(T.runs) do
            local ft = (r.f0 and r.f1) and wrapd(r.f1 - r.f0) or nil
            local vt = (r.v0 and r.v1) and wrapd(r.v1 - r.v0) or nil
            local mt = (r.m0 and r.m1) and wrapd(r.m1 - r.m0) or nil
            out.runs[#out.runs + 1] = { pawn_spell_turn = r.turn_on, frames = r.n, flame_frames_while_turning = r.skill_n,
                facing_turned = ft, p2_view_turned = vt, p1_camera_turned = mt,
                verdict = (ft and vt) and (math.abs(ft) > 0.7 * math.abs(vt) and "turns with player 2's view" or "does NOT turn with player 2's view") or "no data" }
        end
        pcall(json.dump_file, OUT, out)
        if not T.running then T.dumped = true end
    end
end)
note("started: caster idx " .. caster.idx .. " " .. caster.name)
return "started; about " .. string.format("%.0f", T.plan_len) .. " s; caster idx " .. caster.idx .. " " .. caster.name
