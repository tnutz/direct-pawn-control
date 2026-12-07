-- split_chant_ab.lua (Claude, 2026-12-01): a hands-off A/B test of player 2's chant facing in split screen.
-- Run through the agent bridge (eval of this file's text) while the game is in play (not paused) with no TestGuide
-- step that drives input. It needs: DPC 0.9.179-dev32+, DPC Split Screen 0.2.1-dev3+ (proc_view_swap), a Mage or
-- Sorcerer pawn in the party, and a Mage / Sorcerer Arisen for arrangement B.
--
-- What it does, for arrangements A (P1 Arisen, P2 caster pawn), B (P1 other pawn, P2 Arisen) and C (P1 other pawn,
-- P2 caster pawn), each with Split Screen's proc_view_swap off and then on:
--   settle: player 2's view is held 90 degrees from player 1's;
--   chant:  Shift1 + Skill1 held on player 2's character's input (written in its processor's pre-hook, after DPC);
--   spin:   still chanting, player 1's main camera is turned (AxisR written into the camera's input before LateUpdate),
--           player 2's view held still in the world;
--   rest:   buttons released.
-- Recorded each frame: player 2's chant bit (TempStatus PrevData bit 37), TargetFrontAngleDeg, aim target, the main
-- angle and player 2's view angle (both as getCameraAngleRad gives them). Verdict per run: the mean angle between the
-- chant facing and player 2's view, and between it and player 1's view, over the chanting frames.
-- Safety: saves are blocked for the whole run (MainFlowManager.setSaveDisableByPlayer, as DevBench does); co-op is
-- ended, the Arisen is put back where he stood, and Split Screen's two settings are restored at the end.
-- Results: reframework/data/agent_bridge/split_chant_ab.json (and _G.SCAB).

local S = require("DirectPawnControl/shared")
local R, cfg, st = S.R, S.cfg, S.state
local SS = _G.DPC_SplitScreen
if not SS then return "needs DPC Split Screen" end
if _G.SCAB and _G.SCAB.running then return "already running" end
-- Split Screen before 0.2.1-dev3 (scripts not reset yet): the test installs the same camera-controller swap itself,
-- with its own switch, so the A/B runs on whatever is loaded.
local HOT = SS.cfg.proc_view_swap == nil
local HS = _G.SCAB_HOTSWAP or { on = false, n = 0, restores = 0 }
_G.SCAB_HOTSWAP = HS
if HOT and not HS.installed then
    HS.installed = true
    local api = _G.DPC_API
    local function mc0()
        return sdk.get_managed_singleton("app.CameraManager"):get_field("_MainCameraControllers"):get_element(0)
    end
    sdk.hook(sdk.find_type_definition("app.PlayerInputProcessor"):get_method("update"), function(args)
        if not (HS.on and SS.active) then return end
        local ok = pcall(function()
            local pip = sdk.to_managed_object(args[2])
            local ch = pip and (pip:get_field("<Chara>k__BackingField") or pip:call("get_Chara"))
            local p = ch and api and api.player_of and api.player_of(ch)
            local v = p and p >= 2 and SS.views and SS.views.ex[p]
            if not (v and v.t and v.cam) then return end
            local mc = mc0()
            HS.mc, HS.t0, HS.c0 = mc, mc:get_field("_Transform"), mc:get_field("<Camera>k__BackingField")
            mc:set_field("_Transform", v.t); mc:set_field("<Camera>k__BackingField", v.cam)
            HS.n = HS.n + 1
            thread.get_hook_storage().scab_sw = true
        end)
        if not ok then HS.err = (HS.err or 0) + 1 end
    end, function(rv)
        local stg = thread.get_hook_storage()
        if stg.scab_sw then
            stg.scab_sw = nil
            pcall(function() HS.mc:set_field("_Transform", HS.t0); HS.mc:set_field("<Camera>k__BackingField", HS.c0) end)
            HS.restores = HS.restores + 1
        end
        return rv
    end)
end
local function set_swap(on)
    if HOT then HS.on = on else SS.cfg.proc_view_swap = on end
    if SS.cfg.arisen_aim_own_view ~= nil then SS.cfg.arisen_aim_own_view = on end -- 0.2.1-dev4
end
local OUT = "agent_bridge/split_chant_ab.json"
local T = { running = true, t0 = os.clock(), log = {}, rows = {}, runs = {}, phase = "start", frames = 0 }
_G.SCAB = T
local function now() return os.clock() - T.t0 end
local function note(s) T.log[#T.log + 1] = string.format("%.1f %s", now(), s) end
local function wrapd(a) return (a + 180.0) % 360.0 - 180.0 end
local function name_of(c) local ok, v = pcall(function() return c:call("get_GameObject"):call("get_Name") end); return ok and v or "?" end
local function addr(o) local ok, a = pcall(o.get_address, o); return ok and a or 0 end

-- saves off for the run
local function save_block(on)
    pcall(function() sdk.get_managed_singleton("app.MainFlowManager"):call("setSaveDisableByPlayer", on) end)
end
save_block(true)

local cmd_n = 0
local function cmd(t)
    cmd_n = cmd_n + 1
    t.id = string.format("scab%d_%d", math.floor(T.t0 * 10), cmd_n)
    pcall(json.dump_file, "DPC_cmd.json", t)
    note("cmd " .. tostring(t.cmd) .. " " .. tostring(t.p1 or t.idx or t.on) .. " " .. tostring(t.p2))
end

-- the party: a caster pawn (Mage 3 / Sorcerer 6 / Magick Archer 8 is not a chanter) and another pawn
local function job_of(c)
    local ok, j = pcall(function() return c:call("get_Human"):call("get_JobContext"):get_field("CurrentJob") end)
    return ok and j or nil
end
local party = {}
pcall(function()
    local pl = sdk.get_managed_singleton("app.PawnManager"):call("get_PawnCharacterList")
    for i = 0, pl:call("get_Count") - 1 do
        local c = pl:call("get_Item", i)
        party[#party + 1] = { idx = i, c = c, job = job_of(c), name = name_of(c) }
    end
end)
local caster, other
for _, p in ipairs(party) do
    if (p.job == 3 or p.job == 6) and not caster then caster = p end
end
for _, p in ipairs(party) do if p ~= caster and not other then other = p end end
T.party = {}
for _, p in ipairs(party) do T.party[#T.party + 1] = string.format("%d %s job %s", p.idx, p.name, tostring(p.job)) end
T.arisen_job = job_of(st.arisen_chara or sdk.get_managed_singleton("app.CharacterManager"):call("get_ManualPlayer"))
if not caster then T.running = false; save_block(false); return "no Mage / Sorcerer pawn in the party: " .. table.concat(T.party, ", ") end

T.saved = { split = SS.cfg.enabled, swap = SS.cfg.proc_view_swap, aim = SS.cfg.arisen_aim_own_view }
T.hot = HOT
do
    local ar = sdk.get_managed_singleton("app.CharacterManager"):call("get_ManualPlayer")
    local p = ar:call("get_Transform"):call("get_Position")
    T.home = { p.x, p.y, p.z }
end
SS.cfg.enabled = true

local ARR = {
    { key = "A", setup = { { cmd = "coop", on = true, idx = caster.idx } } },
    { key = "B", setup = { { cmd = "cp", p1 = other and other.idx or 0, p2 = "arisen" } }, needs_arisen_caster = true },
    { key = "C", setup = { { cmd = "cp", p1 = other and other.idx or 0, p2 = caster.idx } } },
}
local PH = { { "settle", 0.8 }, { "chant", 2.4 }, { "spin", 1.8 }, { "rest", 2.2 } }

-- the schedule: a list of { t, fn }
local plan, t = {}, 1.0
local function at(dt, fn) t = t + dt; plan[#plan + 1] = { t = t, fn = fn } end
for _, a in ipairs(ARR) do
    if not (a.needs_arisen_caster and not (T.arisen_job == 3 or T.arisen_job == 6)) then
        for _, c in ipairs(a.setup) do at(0.8, function() cmd(c) end) end
        at(2.5, function() T.cur_arr = a.key; note("arrangement " .. a.key) end)
        for _, swap_on in ipairs({ false, true }) do
            at(0.2, function()
                set_swap(swap_on)
                T.run = { arr = a.key, swap = swap_on, n = 0, chant = 0, e_view = 0.0, e_main = 0.0, spin_n = 0, spin_view = 0.0,
                    spin_main = 0.0, aims = {}, main0 = nil, main1 = nil, p2 = nil, why = nil }
                T.runs[#T.runs + 1] = T.run
            end)
            for _, ph in ipairs(PH) do
                at(0.0, function() T.phase = ph[1]; T.phase_t = now(); if ph[1] == "chant" then T.trig = true; T.retries = 0 end end)
                t = t + ph[2]
            end
            at(0.0, function() T.phase = "between" end)
        end
    else
        note("skipping B: the Arisen is not a Mage or Sorcerer (job " .. tostring(T.arisen_job) .. ")")
    end
end
at(0.5, function() cmd({ cmd = "coop", on = false }) end)
at(1.5, function()
    pcall(function()
        local ar = sdk.get_managed_singleton("app.CharacterManager"):call("get_ManualPlayer")
        local p = ar:call("get_Transform"):call("get_Position")
        local dx, dz = p.x - T.home[1], p.z - T.home[3]
        if dx * dx + dz * dz > 4 then ar:call("warp(via.vec3, app.CharacterWarpOption)", Vector3f.new(T.home[1], T.home[2] + 0.3, T.home[3]), nil); note("warped home") end
    end)
end)
at(0.5, function()
    SS.cfg.enabled = T.saved.split
    if HOT then HS.on = false else SS.cfg.proc_view_swap = T.saved.swap end
    if T.saved.aim ~= nil then SS.cfg.arisen_aim_own_view = T.saved.aim end
    T.phase = "done"
end)
at(3.0, function() save_block(false); T.running = false; note("saves on again") end)
T.plan_len = t

-- player 2 and his view
local function p2_char()
    local ok, pl = pcall(R.players)
    return ok and type(pl) == "table" and pl[2] or nil
end
local function p2_view_cam() return SS.cams and SS.cams[2] end

-- inject the chant on player 2's character, in its processor's pre-hook (after DPC's hooks)
local F = S.ACTION_FLAGS
local SKILL = (F.Shift1 or 0) | (F.Skill1 or 0)
sdk.hook(sdk.find_type_definition("app.PlayerInputProcessor"):get_method("update"), function(args)
    if not T.running or not (T.phase == "chant" or T.phase == "spin") then return end
    pcall(function()
        local pip = sdk.to_managed_object(args[2])
        local ch = pip and (pip:get_field("<Chara>k__BackingField") or pip:call("get_Chara"))
        local p2 = p2_char()
        if not (ch and p2 and addr(ch) == addr(p2)) then return end
        local inp = ch:call("get_Input")
        if not inp then return end
        inp:set_field("ButtonOnFlags", (inp:get_field("ButtonOnFlags") or 0) | SKILL)
        if T.trig then
            inp:set_field("ButtonTriggerFlags", (inp:get_field("ButtonTriggerFlags") or 0) | SKILL)
            T.trig = false
        end
        T.injected = (T.injected or 0) + 1
    end)
end, function(rv) return rv end)

-- before LateUpdate: hold player 2's view, turn player 1's camera in the spin phase, record, run the schedule
local next_i = 1
re.on_pre_application_entry("LateUpdateBehavior", function()
    if not T.running then return end
    local ok, err = pcall(function()
        T.frames = T.frames + 1
        local tn = now()
        while plan[next_i] and tn >= plan[next_i].t do
            local f = plan[next_i].fn
            next_i = next_i + 1
            local okf, ef = pcall(f)
            if not okf then note("step error: " .. tostring(ef)) end
        end
        local c2 = p2_view_cam()
        if c2 and SS.cam and T.phase == "settle" then c2.yaw = SS.cam.p1_yaw + math.pi / 2; T.p2_world = c2.yaw end
        if c2 and T.p2_world and (T.phase == "chant" or T.phase == "spin") then c2.yaw = T.p2_world end
        if T.phase == "spin" then
            local mc = sdk.get_managed_singleton("app.CameraManager"):get_field("_MainCameraControllers"):get_element(0)
            for _, fname in ipairs({ "<UserInput>k__BackingField", "_TargetInput" }) do
                local ui = mc:get_field(fname)
                if ui then ui:set_field("<AxisR>k__BackingField", Vector2f.new(0.9, 0.0)) end
            end
        end
        -- record
        local r = T.run
        local ch = p2_char()
        if not (r and ch and (T.phase == "chant" or T.phase == "spin")) then return end
        local ts = ch:get_field("<EachTempStatus>k__BackingField")
        local chant = ts and (((ts:get_field("PrevData") or 0) >> 37) & 1) or -1
        -- a press that did not start a chant (the first press draws the weapon; after a cast every other press is
        -- taken by the cast): press again, up to 3 times
        if T.phase == "chant" and chant ~= 1 and (now() - (T.phase_t or 0)) > 0.5 * ((T.retries or 0) + 1) and (T.retries or 0) < 3 then
            T.trig = true; T.retries = (T.retries or 0) + 1
        end
        local front = ch:call("get_TargetFrontAngleDeg") or 0
        local main = math.deg(SS.main_angle or 0)
        local tu = SS.fn and SS.fn.turn_for(ch)
        local view = tu and wrapd(main + math.deg(tu)) or nil
        local aim = ch:get_field("<AimCharacter>k__BackingField")
        r.n = r.n + 1
        r.main0 = r.main0 or main
        r.main1 = main
        if chant == 1 and view then
            local ev, em = math.abs(wrapd(front - view)), math.abs(wrapd(front - main))
            if T.phase == "chant" then r.chant = r.chant + 1; r.e_view = r.e_view + ev; r.e_main = r.e_main + em
            else r.spin_n = r.spin_n + 1; r.spin_view = r.spin_view + ev; r.spin_main = r.spin_main + em end
        end
        if aim then local an = name_of(aim); r.aims[an] = (r.aims[an] or 0) + 1 end
        if T.frames % 3 == 0 and #T.rows < 3000 then
            T.rows[#T.rows + 1] = string.format("%.2f %s %s %s ch%d front %.0f main %.0f view %s aim %s swaps %s",
                tn, r.arr, r.swap and "on" or "off", T.phase, chant, front, main, view and string.format("%.0f", view) or "-",
                aim and name_of(aim) or "-", tostring(HOT and HS.n or (SS.swap and SS.swap.n)))
        end
    end)
    if not ok then T.err = tostring(err); note("frame error: " .. tostring(err)) end
end)

-- verdicts, and the result file every second
local last_dump = 0
re.on_frame(function()
    if not T.dumped_final and (os.clock() - last_dump > 1.0 or not T.running) then
        last_dump = os.clock()
        local out = { aimfix = SS.aimfix and SS.aimfix.n, aimskips = SS.aimfix and SS.aimfix.skips, aimerr = SS.aimfix and SS.aimfix.err, hot_swap = HOT, hot_swaps = HS.n, hot_restores = HS.restores, hot_err = HS.err, party = T.party, arisen_job = T.arisen_job, log = T.log, injected = T.injected, err = T.err,
            phase = T.phase, t = now(), plan_len = T.plan_len, runs = {}, rows = T.rows }
        for _, r in ipairs(T.runs) do
            local v = {
                arr = r.arr, swap = r.swap, frames = r.n, chant_frames = r.chant, spin_frames = r.spin_n,
                chant_err_to_own_view = r.chant > 0 and r.e_view / r.chant or nil,
                chant_err_to_p1_view = r.chant > 0 and r.e_main / r.chant or nil,
                spin_err_to_own_view = r.spin_n > 0 and r.spin_view / r.spin_n or nil,
                spin_err_to_p1_view = r.spin_n > 0 and r.spin_main / r.spin_n or nil,
                p1_camera_turned = (r.main0 and r.main1) and math.abs(wrapd(r.main1 - r.main0)) or nil,
                aims = r.aims,
            }
            if r.chant + r.spin_n == 0 then v.verdict = "NO CHANT (the injected press did not start one)"
            else
                local e = ((r.e_view + r.spin_view) / (r.chant + r.spin_n))
                v.verdict = (e < 20) and "PASS faces own view" or string.format("FAIL %.0f deg from own view", e)
            end
            out.runs[#out.runs + 1] = v
        end
        pcall(json.dump_file, OUT, out)
        if not T.running then T.dumped_final = true end
    end
end)
note("started: caster " .. caster.name .. " (" .. tostring(caster.idx) .. "), other " .. tostring(other and other.name) .. ", arisen job " .. tostring(T.arisen_job))
return "started; about " .. string.format("%.0f", T.plan_len) .. " s; " .. table.concat(T.party, ", ")
