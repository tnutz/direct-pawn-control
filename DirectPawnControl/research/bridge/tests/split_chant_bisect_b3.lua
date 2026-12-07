-- split_chant_bisect_b2.lua (Claude, 2026-12-01): split_chant_bisect_b plus the LateUpdate stages: Character.lateUpdate
-- (C), Human.lateUpdate (H) of the Arisen, MainCameraController.lateUpdate (M), CharacterManager.onLateUpdate (K).
-- from split_chant_bisect_b.lua (Claude, 2026-12-01): at which point of a frame does the played Arisen's chant facing
-- (TargetFrontAngleDeg) move with player 1's camera, in split screen arrangement B? Samples it at the start and end
-- of app.Player.update, his PlayerInputProcessor.update, app.Player.lateUpdate, before LateUpdate and at frame end.
-- Saves blocked; co-op ended and the Arisen put back at the end. Output: agent_bridge/split_chant_bisect_b3.json
local S = require("DirectPawnControl/shared")
local st = S.state
local SS = _G.DPC_SplitScreen
if _G.SCBB3 and _G.SCBB3.running then return "already running" end
local T = { running = true, t0 = os.clock(), rows = {}, log = {}, phase = "start", cur = "" }
_G.SCBB3 = T
local function now() return os.clock() - T.t0 end
local function note(s) T.log[#T.log + 1] = string.format("%.1f %s", now(), s) end
local function addr(o) local ok, a = pcall(o.get_address, o); return ok and a or 0 end
pcall(function() sdk.get_managed_singleton("app.MainFlowManager"):call("setSaveDisableByPlayer", true) end)
local n = 0
local function cmd(t) n = n + 1; t.id = string.format("scbd%d_%d", math.floor(T.t0 * 10), n); pcall(json.dump_file, "DPC_cmd.json", t); note("cmd " .. t.cmd) end
local function arisen() return st.arisen_chara or sdk.get_managed_singleton("app.CharacterManager"):call("get_ManualPlayer") end
local hp = arisen():call("get_Transform"):call("get_Position"); T.home = { hp.x, hp.y, hp.z }
T.saved_split = SS.cfg.enabled; SS.cfg.enabled = true
local plan, t = {}, 0.5
local function at(dt, f) t = t + dt; plan[#plan + 1] = { t = t, f = f } end
at(0.0, function() cmd({ cmd = "coop", on = true, idx = 2 }) end)
at(1.0, function() cmd({ cmd = "cp", p1 = 0, p2 = "arisen" }) end)
at(2.5, function() T.phase = "settle" end)
for k = 1, 2 do
    at(0.8, function() T.phase = "chant"; T.trig = true; T.k = k end)
    at(1.5, function() T.phase = "spin" end)
    at(1.5, function() T.phase = "rest" end)
    at(2.2, function() T.phase = "settle" end)
end
at(0.2, function() T.phase = "end"; cmd({ cmd = "coop", on = false }) end)
at(1.5, function()
    pcall(function() arisen():call("warp(via.vec3, app.CharacterWarpOption)", Vector3f.new(T.home[1], T.home[2] + 0.3, T.home[3]), nil) end)
    SS.cfg.enabled = T.saved_split
end)
at(3.0, function() pcall(function() sdk.get_managed_singleton("app.MainFlowManager"):call("setSaveDisableByPlayer", false) end); T.running = false; T.phase = "done" end)
local function rec() return T.running and (T.phase == "chant" or T.phase == "spin") end
local function mark(label)
    if not rec() then return end
    pcall(function() T.cur = T.cur .. string.format("%s%.0f ", label, arisen():call("get_TargetFrontAngleDeg")) end)
end
local function is_arisen_obj(o) local a = arisen(); return o and a and (addr(o) == addr(a)) end
local F = S.ACTION_FLAGS
local SKILL = (F.Shift1 or 0) | (F.Skill1 or 0)
-- app.Player.update / lateUpdate: the component on the Arisen
local pl_td = sdk.find_type_definition("app.Player")
for _, mn in ipairs({ "update", "lateUpdate" }) do
    local m = pl_td:get_method(mn)
    if m then
        local tag = mn == "update" and "U" or "L"
        sdk.hook(m, function(args) mark(tag .. "<") end, function(rv) mark(tag .. ">"); return rv end)
    end
end
sdk.hook(sdk.find_type_definition("app.PlayerInputProcessor"):get_method("update"), function(args)
    if not T.running then return end
    local stg = thread.get_hook_storage()
    pcall(function()
        local pip = sdk.to_managed_object(args[2])
        local ch = pip and (pip:get_field("<Chara>k__BackingField") or pip:call("get_Chara"))
        if not is_arisen_obj(ch) then return end
        stg.scbb = true
        mark("P<")
        if rec() then
            local inp = ch:call("get_Input")
            inp:set_field("ButtonOnFlags", (inp:get_field("ButtonOnFlags") or 0) | SKILL)
            if T.trig then inp:set_field("ButtonTriggerFlags", (inp:get_field("ButtonTriggerFlags") or 0) | SKILL); T.trig = false end
        end
    end)
end, function(rv)
    local stg = thread.get_hook_storage()
    if stg.scbb then stg.scbb = nil; mark("P>") end
    return rv
end)

-- LateUpdate stages
local ar0 = arisen()
local ar_addr = addr(ar0)
local hu_addr = 0
pcall(function() hu_addr = addr(ar0:call("get_Human")) end)
local function hk(tn, mn, tag, filter)
    local td = sdk.find_type_definition(tn)
    local m = td and td:get_method(mn)
    if not m then note("no " .. tn .. "." .. mn); return end
    sdk.hook(m, function(args)
        if not rec() then return end
        if filter and sdk.to_int64(args[2]) ~= filter then return end
        thread.get_hook_storage().scbc = true
        mark(tag .. "<")
    end, function(rv)
        local stg = thread.get_hook_storage()
        if stg.scbc then stg.scbc = nil; mark(tag .. ">") end
        return rv
    end)
end
-- (not yet: unknown whether it runs on the main thread) hk("app.Character", "lateUpdate", "C", ar_addr)
-- (not yet: unknown whether it runs on the main thread) hk("app.Human", "lateUpdate", "H", hu_addr)
-- inside app.Player.update (all called from it, so main thread)
hk("app.Player", "drawLockOnPoint", "D", nil)
hk("app.HookShotThrower", "update", "S", nil)
hk("app.PlayerFrontMoveStopperOnCharacter", "update", "F", nil)
hk("app.InputRootMoveController", "update", "I", nil)
hk("app.PlayerPushAndPullableCharaHolder", "update", "Q", nil)
-- (not yet: unknown whether it runs on the main thread) hk("app.Character", "update", "c", ar_addr)
-- (not yet: unknown whether it runs on the main thread) hk("app.Human", "update", "h", hu_addr)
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
        mark("pre-LUB")
    end)
end)
re.on_pre_application_entry("EndRendering", function() mark("end") end)
re.on_frame(function()
    if not T.running and T.dumped then return end
    if rec() or T.cur ~= "" then
        pcall(function()
            local a = arisen()
            local ts = a:get_field("<EachTempStatus>k__BackingField")
            local chant = ts and (((ts:get_field("PrevData") or 0) >> 37) & 1) or -1
            local main = math.deg(SS.main_angle or 0)
            local tu = SS.fn and SS.fn.turn_for(a)
            if #T.rows < 4000 then
                T.rows[#T.rows + 1] = string.format("%.2f %d %s ch%d main %.0f view %s | %s", now(), T.k or 0, T.phase, chant, main,
                    tu and string.format("%.0f", main + math.deg(tu)) or "-", T.cur)
            end
        end)
        T.cur = ""
    end
    if (T.last or 0) + 1 < os.clock() or not T.running then
        T.last = os.clock()
        pcall(json.dump_file, "agent_bridge/split_chant_bisect_b3.json", { log = T.log, phase = T.phase, rows = T.rows })
        if not T.running then T.dumped = true end
    end
end)
return "started (about " .. string.format("%.0f", t) .. " s)"
