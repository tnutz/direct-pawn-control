-- split_chant_trace_b2.lua (Claude, 2026-12-01): as split_chant_trace_b.lua, plus an A/B of overriding
-- CharacterManager.<CameraFront> with player 2's view (round 1 off, round 2 on).
-- split_chant_trace_b.lua (Claude, 2026-12-01): where does the played Arisen's chant facing come from in split
-- screen arrangement B (P1 on a pawn, P2 on the Arisen)? Saves blocked; co-op ended and the Arisen put back at the end.
-- Per frame: TargetFront before / after each run of the Arisen's processor, every set_TargetFrontAngleDeg call
-- (value, inside a processor or not), getCameraAngleRad calls (inside the Arisen's processor or not, value), and
-- the value before LateUpdate. Output: agent_bridge/split_chant_trace_b3.json
local S = require("DirectPawnControl/shared")
local R, st = S.R, S.state
local SS = _G.DPC_SplitScreen
if _G.SCTB3 and _G.SCTB3.running then return "already running" end
local T = { running = true, t0 = os.clock(), rows = {}, log = {}, phase = "start", fr = {} }
_G.SCTB3 = T
local function now() return os.clock() - T.t0 end
local function note(s) T.log[#T.log + 1] = string.format("%.1f %s", now(), s) end
local function addr(o) local ok, a = pcall(o.get_address, o); return ok and a or 0 end
pcall(function() sdk.get_managed_singleton("app.MainFlowManager"):call("setSaveDisableByPlayer", true) end)
local n = 0
local function cmd(t) n = n + 1; t.id = string.format("sctd%d_%d", math.floor(T.t0 * 10), n); pcall(json.dump_file, "DPC_cmd.json", t); note("cmd " .. t.cmd) end
local ar = sdk.get_managed_singleton("app.CharacterManager"):call("get_ManualPlayer")
local hp = ar:call("get_Transform"):call("get_Position"); T.home = { hp.x, hp.y, hp.z }
T.saved_split = SS.cfg.enabled; SS.cfg.enabled = true
local caster_idx = tonumber(_G.SCTB3_CASTER) or 2
local plan, t = {}, 0.5
local function at(dt, f) t = t + dt; plan[#plan + 1] = { t = t, f = f } end
at(0.0, function() cmd({ cmd = "coop", on = true, idx = caster_idx }) end)
at(1.0, function() cmd({ cmd = "cp", p1 = 0, p2 = "arisen" }) end)
at(2.5, function() T.phase = "settle" end)
-- twice: the first press may only draw the weapon
for k = 1, 4 do
    at(0.8, function() T.phase = "chant"; T.trig = true; T.k = k; T.cf_on = (k == 4) end)
    at(1.8, function() T.phase = "spin" end)
    at(1.8, function() T.phase = "rest" end)
    at(2.2, function() T.phase = "settle" end)
end
at(0.2, function() T.phase = "end"; T.cf_on = false; cmd({ cmd = "coop", on = false }) end)
at(1.5, function()
    pcall(function()
        local a = sdk.get_managed_singleton("app.CharacterManager"):call("get_ManualPlayer")
        a:call("warp(via.vec3, app.CharacterWarpOption)", Vector3f.new(T.home[1], T.home[2] + 0.3, T.home[3]), nil)
    end)
    SS.cfg.enabled = T.saved_split
end)
at(3.0, function() pcall(function() sdk.get_managed_singleton("app.MainFlowManager"):call("setSaveDisableByPlayer", false) end); T.running = false; T.phase = "done" end)

local F = S.ACTION_FLAGS
local SKILL = (F.Shift1 or 0) | (F.Skill1 or 0)
local function arisen() return st.arisen_chara or sdk.get_managed_singleton("app.CharacterManager"):call("get_ManualPlayer") end
local function rec() return (T.phase == "chant" or T.phase == "spin") end
local in_pip = 0
local pip_td = sdk.find_type_definition("app.PlayerInputProcessor")
sdk.hook(pip_td:get_method("update"), function(args)
    if not T.running then return end
    local stg = thread.get_hook_storage()
    pcall(function()
        local pip = sdk.to_managed_object(args[2])
        local ch = pip and (pip:get_field("<Chara>k__BackingField") or pip:call("get_Chara"))
        local a = arisen()
        if not (ch and a and addr(ch) == addr(a)) then return end
        stg.sctb = true
        in_pip = in_pip + 1
        if rec() then
            local inp = ch:call("get_Input")
            inp:set_field("ButtonOnFlags", (inp:get_field("ButtonOnFlags") or 0) | SKILL)
            if T.trig then inp:set_field("ButtonTriggerFlags", (inp:get_field("ButtonTriggerFlags") or 0) | SKILL); T.trig = false end
            local fr = T.fr; fr.pips = (fr.pips or 0) + 1
            fr.pre = fr.pre or string.format("%.0f", ch:call("get_TargetFrontAngleDeg"))
            fr.ssch = SS.proc and SS.proc.ch and addr(SS.proc.ch) == addr(a)
            fr.sw = SS.swap and SS.swap.on
        end
    end)
end, function(rv)
    local stg = thread.get_hook_storage()
    if stg.sctb then
        stg.sctb = nil
        in_pip = in_pip - 1
        if rec() then pcall(function() T.fr.post = string.format("%.0f", arisen():call("get_TargetFrontAngleDeg")) end) end
    end
    return rv
end)
-- (no hook on set_TargetFrontAngleDeg: action code may call it from worker threads, where Lua hooks crash)
local m_set = nil

-- the override: after CharacterManager.onUpdate computes <CameraFront>, while T.cf_on, point it from player 2's
-- view camera to the Arisen (flattened), the same way it looks to be built (camera position -> player position)
local CF = { n = 0 }
T.CF = CF
local cm_td = sdk.find_type_definition("app.CharacterManager")
sdk.hook(cm_td:get_method("onUpdate"), function(args) end, function(rv)
    if not T.running then return rv end
    pcall(function()
        local cm = sdk.get_managed_singleton("app.CharacterManager")
        local cf = cm:get_field("<CameraFront>k__BackingField")
        CF.raw = string.format("%.2f %.2f %.2f", cf.x, cf.y, cf.z)
        if T.cf_on then
            -- the game's point is about d metres ahead of the main camera (flattened); put it d metres ahead of
            -- player 2's view camera instead, at the same height
            local mc = sdk.get_managed_singleton("app.CameraManager"):get_field("_MainCameraControllers"):get_element(0)
            local mp = mc:get_field("_Transform"):call("get_Position")
            local d = math.sqrt((cf.x - mp.x) ^ 2 + (cf.z - mp.z) ^ 2)
            local v = SS.views and SS.views.ex[2]
            local cp, z = v.t:call("get_Position"), v.t:call("get_AxisZ")
            local fx, fz = -z.x, -z.z
            local l = math.sqrt(fx * fx + fz * fz)
            if l > 0.01 and d > 0.1 then
                cm:set_field("<CameraFront>k__BackingField", Vector3f.new(cp.x + fx / l * d, cf.y, cp.z + fz / l * d))
                CF.n = CF.n + 1
                CF.d = d
            end
        end
    end)
    return rv
end)
local m_cam = sdk.find_type_definition("app.PlayerInputProcessorDetail"):get_method("getCameraAngleRad")
sdk.hook(m_cam, function(args) end, function(rv)
    if T.running and rec() then
        pcall(function()
            local v = math.deg(sdk.to_float(rv))
            T.fr.cams = (T.fr.cams or "") .. string.format("%s%.0f ", in_pip > 0 and "p" or "o", v)
        end)
    end
    return rv
end)
local next_i = 1
re.on_pre_application_entry("LateUpdateBehavior", function()
    if not T.running then return end
    pcall(function()
        local tn = now()
        while plan[next_i] and tn >= plan[next_i].t do local f = plan[next_i].f; next_i = next_i + 1; local ok, e = pcall(f); if not ok then note("err " .. tostring(e)) end end
        local c2 = SS.cams and SS.cams[2]
        if c2 and SS.cam and T.phase == "settle" then c2.yaw = SS.cam.p1_yaw + math.pi / 2; T.p2w = c2.yaw end
        if c2 and T.p2w and rec() then c2.yaw = T.p2w end
        if T.phase == "spin" then
            local mc = sdk.get_managed_singleton("app.CameraManager"):get_field("_MainCameraControllers"):get_element(0)
            for _, f in ipairs({ "<UserInput>k__BackingField", "_TargetInput" }) do local ui = mc:get_field(f); if ui then ui:set_field("<AxisR>k__BackingField", Vector2f.new(0.9, 0.0)) end end
        end
        if rec() then
            local a = arisen()
            local ts = a:get_field("<EachTempStatus>k__BackingField")
            local chant = ts and (((ts:get_field("PrevData") or 0) >> 37) & 1) or -1
            local main = math.deg(SS.main_angle or 0)
            local tu = SS.fn and SS.fn.turn_for(a)
            local fr = T.fr
            local node = "?"
            pcall(function() node = a:call("get_ActionManager"):get_field("Fsm"):call("getCurrentNodeName", 0) end)
            T.rows[#T.rows + 1] = string.format("%.2f %d %s ch%d main %.0f view %s | pips %s pre %s post %s late %.0f | sets %s| cams %s| ss %s sw %s | %s | cf %s on %s n %d",
                tn, T.k or 0, T.phase, chant, main, tu and string.format("%.0f", main + math.deg(tu)) or "-", tostring(fr.pips), tostring(fr.pre), tostring(fr.post),
                a:call("get_TargetFrontAngleDeg"), fr.sets or "", fr.cams or "", tostring(fr.ssch), tostring(fr.sw), tostring(node), tostring(CF.raw) .. " d " .. string.format("%.1f", CF.d or 0), tostring(T.cf_on), CF.n)
        end
        T.fr = {}
    end)
end)
re.on_frame(function()
    if T.dumped then return end
    if (T.last or 0) + 1 < os.clock() or not T.running then
        T.last = os.clock()
        pcall(json.dump_file, "agent_bridge/split_chant_trace_b3.json", { log = T.log, phase = T.phase, rows = T.rows, has_set_hook = m_set ~= nil })
        if not T.running then T.dumped = true end
    end
end)
return "started (about " .. string.format("%.0f", t) .. " s)"
