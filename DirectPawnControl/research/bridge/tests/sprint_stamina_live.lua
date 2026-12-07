-- sprint_stamina_live.lua (Claude, 2026-12-02): does sprinting cost a possessed pawn stamina? Reported: it does not seem to. Hands-off, through the agent bridge, game in play, OUTSIDE a town (towns make
-- dashing free: HumanStaminaController.isInfinityDashTownArea), co-op off.
-- The Arisen sprints 3 s (stick + Dash written into his input in his processor's pre-hook), rests 3 s; then pawn 0 is
-- possessed and sprints 3 s the same way (DPC's robot flags for the Dash, the stick written in his processor's pre-hook).
-- Each frame: stamina, IsDash, the locomotion speed type, HumanStaminaController.getActionTypeForConsumeStamina.
-- Saves blocked; released and warped back. Results: agent_bridge/sprint_stamina_live.json (_G.SSL).

local S = require("DirectPawnControl/shared")
local R, cfg, st = S.R, S.cfg, S.state
if _G.SSL and _G.SSL.running then return "already running" end
local OUT = "agent_bridge/sprint_stamina_live.json"
local T = { running = true, t0 = os.clock(), log = {}, rows = {}, runs = {}, frames = 0 }
_G.SSL = T
local function now() return os.clock() - T.t0 end
local function note(s) T.log[#T.log + 1] = string.format("%.1f %s", now(), s) end
local function save_block(on) pcall(function() sdk.get_managed_singleton("app.MainFlowManager"):call("setSaveDisableByPlayer", on) end) end
save_block(true)
local cmd_n = 0
local function cmd(t)
    cmd_n = cmd_n + 1
    t.id = string.format("ssl%d_%d", math.floor(T.t0 * 10), cmd_n)
    pcall(json.dump_file, "DPC_cmd.json", t)
    note("cmd " .. tostring(t.cmd))
end
local function arisen() return sdk.get_managed_singleton("app.CharacterManager"):call("get_ManualPlayer") end
local function addr(o) local ok, a = pcall(o.get_address, o); return ok and a or 0 end
do local p = arisen():call("get_Transform"):call("get_Position"); T.home = { p.x, p.y, p.z } end
local DASH = S.ACTION_FLAGS.Dash or 32
local function stamina(ch)
    local v, mx = nil, nil
    pcall(function() local sm = ch:call("get_StaminaManager"); v = sm:call("get_RemainingAmount"); mx = sm:call("get_MaxValue") end)
    return v, mx
end
local function consume_type(ch)
    local tval = nil
    pcall(function()
        local sc = ch:call("get_Human"):call("get_HumanStaminaCtrl")
        tval = sc and sc:call("getActionTypeForConsumeStamina")
    end)
    return tval
end
local plan, t = {}, 0.5
local function at(dt, fn) t = t + dt; plan[#plan + 1] = { t = t, fn = fn } end
at(0.0, function() cmd({ cmd = "coop", on = false }) end)
at(1.0, function() cmd({ cmd = "release" }) end)
local function run_for(who)
    at(1.5, function()
        local ch = who == "Arisen" and arisen() or st.pawn_chara
        local s0 = stamina(ch)
        T.cur = { who = who, ch = ch }
        T.run = { who = who, s0 = s0, n = 0, types = {}, dash = 0, speed = {} }
        T.runs[#T.runs + 1] = T.run
        T.phase = "sprint"
        if who ~= "Arisen" then R.rbf = { f = DASH, until_t = os.clock() + 3.0 } end
        note("sprint " .. who .. " stamina " .. tostring(s0))
    end)
    at(3.0, function() T.phase = "rest"; T.run.s1 = stamina(T.cur.ch); if R.rbf then R.rbf.until_t = 0 end end)
    at(3.0, function() T.run.s2 = stamina(T.cur.ch); T.phase = nil; T.cur = nil end)
end
run_for("Arisen")
at(0.5, function() cmd({ cmd = "possess", idx = 0 }) end)
at(3.0, function() note("possessed " .. tostring(st.active)) end)
run_for("pawn")
at(0.5, function() cmd({ cmd = "release" }) end)
at(1.5, function()
    pcall(function()
        local ar = arisen(); local p = ar:call("get_Transform"):call("get_Position")
        if (p.x - T.home[1]) ^ 2 + (p.z - T.home[3]) ^ 2 > 4 then ar:call("warp(via.vec3, app.CharacterWarpOption)", Vector3f.new(T.home[1], T.home[2] + 0.3, T.home[3]), nil); note("warped home") end
    end)
end)
at(1.0, function() save_block(false); T.running = false; note("done, saves on again") end)
T.plan_len = t

sdk.hook(sdk.find_type_definition("app.PlayerInputProcessor"):get_method("update"), function(args)
    local c = T.cur
    if not (T.running and c and T.phase == "sprint") then return end
    pcall(function()
        local pip = sdk.to_managed_object(args[2])
        local ch = pip and (pip:get_field("<Chara>k__BackingField") or pip:call("get_Chara"))
        if not (ch and addr(ch) == addr(c.ch)) then return end
        local inp = ch:call("get_Input")
        inp:set_field("_AxisL", Vector2f.new(0.0, 1.0))
        inp:call("set_AxisMagnitudeL(System.Single)", 1.0)
        if c.who == "Arisen" then inp:set_field("ButtonOnFlags", (inp:get_field("ButtonOnFlags") or 0) | DASH) end
    end)
end, function(rv) return rv end)

local next_i = 1
re.on_pre_application_entry("LateUpdateBehavior", function()
    if not T.running then return end
    local ok, err = pcall(function()
        T.frames = T.frames + 1
        while plan[next_i] and now() >= plan[next_i].t do
            local f = plan[next_i].fn; next_i = next_i + 1
            local okf, ef = pcall(f); if not okf then note("step error: " .. tostring(ef)) end
        end
        local r, c = T.run, T.cur
        if not (r and c and T.phase == "sprint") then return end
        local hu = c.ch:call("get_Human")
        local dash = hu and hu:call("get_IsDash")
        local sp = -1
        pcall(function() sp = c.ch:call("get_DiscreteLocomotionSpeedType") or -1 end)
        local ty = consume_type(c.ch)
        r.n = r.n + 1
        if dash then r.dash = r.dash + 1 end
        r.speed[tostring(sp)] = (r.speed[tostring(sp)] or 0) + 1
        r.types[tostring(ty)] = (r.types[tostring(ty)] or 0) + 1
        if T.frames % 6 == 0 and #T.rows < 600 then
            local s = stamina(c.ch)
            T.rows[#T.rows + 1] = string.format("%.2f %s stamina %s dash %s speed %s type %s", now(), r.who, tostring(s), tostring(dash), tostring(sp), tostring(ty))
        end
    end)
    if not ok then T.err = tostring(err); note("frame error: " .. tostring(err)) end
end)
local last = 0
re.on_frame(function()
    if not T.dumped and (os.clock() - last > 1.0 or not T.running) then
        last = os.clock()
        local out = { log = T.log, rows = T.rows, err = T.err, t = now(), plan_len = T.plan_len, version = S.VERSION, running = T.running, runs = {} }
        for _, r in ipairs(T.runs) do
            out.runs[#out.runs + 1] = { who = r.who, stamina_before = r.s0, stamina_after_sprint = r.s1, stamina_after_rest = r.s2,
                frames = r.n, dash_frames = r.dash, speed_types = r.speed, consume_types = r.types }
        end
        pcall(json.dump_file, OUT, out)
        if not T.running then T.dumped = true end
    end
end)
note("started")
return "started; about " .. string.format("%.0f", T.plan_len) .. " s"
