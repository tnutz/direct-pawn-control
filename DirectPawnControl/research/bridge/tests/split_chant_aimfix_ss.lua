-- split_chant_aimfix_ss.lua (Claude, 2026-12-01): split_chant_aimfix_b with the fix taken verbatim from
-- DPC_SplitScreen.lua 0.2.1-dev4 (arisen_aim_fix), run against the loaded 0.2.1-dev3 through shims.
-- from split_chant_aimfix_b.lua (Claude, 2026-12-01): A/B of the aim fix for the played Arisen in split screen B.
-- app.Player.update builds his aim point from the camera (CameraManager.getCameraForAim: the current camera's joint),
-- calls set_AimTargetPosition, then sets TargetAngleCtrl.Front (AngleDeg +0x20, IsSet +0x24) to atan2 toward that point
-- (0x4b10181..0x4b10226). The fix, in a Player.update post-hook: when the game did that this frame, rebuild the point
-- from player 2's view (same distance past the Arisen along the ray, calibrated from the game's own point) and rewrite
-- the aim point and the facing. Rounds: 1 draw, 2 off, 3-5 on (a chant starts on alternate presses).
-- from split_chant_bisect_b.lua (Claude, 2026-12-01): at which point of a frame does the played Arisen's chant facing
-- (TargetFrontAngleDeg) move with player 1's camera, in split screen arrangement B? Samples it at the start and end
-- of app.Player.update, his PlayerInputProcessor.update, app.Player.lateUpdate, before LateUpdate and at frame end.
-- Saves blocked; co-op ended and the Arisen put back at the end. Output: agent_bridge/split_chant_aimfix_ss.json
local S = require("DirectPawnControl/shared")
local st = S.state
local SS = _G.DPC_SplitScreen
if _G.SCAF3 and _G.SCAF3.running then return "already running" end
local T = { running = true, t0 = os.clock(), rows = {}, log = {}, phase = "start", cur = "" }
_G.SCAF3 = T
local function now() return os.clock() - T.t0 end
local function note(s) T.log[#T.log + 1] = string.format("%.1f %s", now(), s) end
local function addr(o) local ok, a = pcall(o.get_address, o); return ok and a or 0 end
pcall(function() sdk.get_managed_singleton("app.MainFlowManager"):call("setSaveDisableByPlayer", true) end)
local n = 0
local function cmd(t) n = n + 1; t.id = string.format("scag%d_%d", math.floor(T.t0 * 10), n); pcall(json.dump_file, "DPC_cmd.json", t); note("cmd " .. t.cmd) end
local function arisen() return st.arisen_chara or sdk.get_managed_singleton("app.CharacterManager"):call("get_ManualPlayer") end
local hp = arisen():call("get_Transform"):call("get_Position"); T.home = { hp.x, hp.y, hp.z }
T.saved_split = SS.cfg.enabled; SS.cfg.enabled = true
local plan, t = {}, 0.5
local function at(dt, f) t = t + dt; plan[#plan + 1] = { t = t, f = f } end
at(0.0, function() cmd({ cmd = "coop", on = true, idx = 2 }) end)
at(1.0, function() cmd({ cmd = "cp", p1 = 0, p2 = "arisen" }) end)
at(2.5, function() T.phase = "settle" end)
for k = 1, 5 do
    at(0.8, function() T.phase = "chant"; T.trig = true; T.k = k; T.fix_on = (k >= 3) end)
    at(1.5, function() T.phase = "spin" end)
    at(1.5, function() T.phase = "rest" end)
    at(2.2, function() T.phase = "settle" end)
end
at(0.2, function() T.phase = "end"; T.fix_on = false; cmd({ cmd = "coop", on = false }) end)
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

-- shims: the same names DPC_SplitScreen.lua 0.2.1-dev4 uses, from the loaded Split Screen (0.2.1-dev3)
local SX = {}
local SSx = _G.DPC_SplitScreen
setmetatable(SX, { __index = function(_, k) if k == "active" then return SSx.active end end })
local cfg = { arisen_aim_own_view = false }
local swap = SSx.swap or { on = false }
local api = _G.DPC_API
local function view_of_player(ch) local p = api.player_of(ch); return p and p >= 2 and SSx.views.ex[p] or nil end
local function main_ctrl() return sdk.get_managed_singleton("app.CameraManager"):get_field("_MainCameraControllers"):get_element(0) end
local aimfix = { n = 0, skips = 0, err = 0 }
_G.SCAF_AIMFIX = aimfix
local function hyaw(x, z) return math.deg(math.atan(x, z)) end
local function wrapd(a) return (a + 180.0) % 360.0 - 180.0 end
local function arisen_aim_fix()
    if not (SX.active and cfg.arisen_aim_own_view ~= false) or swap.on then return end
    local cm = sdk.get_managed_singleton("app.CharacterManager")
    local a = cm and cm:call("get_ManualPlayer")
    local v = a and view_of_player(a)
    if not (v and v.t) then return end
    if a:read_byte(0x7e0) == 0 then return end
    local tac = a:get_field("<TargetAngleCtrl>k__BackingField")
    local front = tac and tac:get_field("Front")
    if not front then return end
    local fdeg = front:get_field("<AngleDeg>k__BackingField")
    local tr = a:call("get_Transform")
    local cl, cu = tr:call("get_Position"), tr:call("get_UniversalPosition")
    if not (fdeg and cl and cu) then return end
    local ox, oy, oz = cu.x - cl.x, cu.y - cl.y, cu.z - cl.z
    local ax, ay, az = a:read_double(0x7e8) - ox, a:read_double(0x7f0) - oy, a:read_double(0x7f8) - oz
    if math.abs(wrapd(hyaw(ax - cl.x, az - cl.z) - fdeg)) > 1.0 then aimfix.skips = aimfix.skips + 1; return end
    local mc = main_ctrl()
    if not mc then return end
    local t0 = mc:get_field("_Transform")
    -- the game's ray (the main camera) and the player's view, both through the controller's own getters
    local mp, mf = mc:call("get_Position"), mc:call("get_AxisZ")
    mc:set_field("_Transform", v.t)
    local okv, vp, vf = pcall(function() return mc:call("get_Position"), mc:call("get_AxisZ") end)
    mc:set_field("_Transform", t0)
    if not (okv and vp and vf and mp and mf) then return end
    local K = ((ax - mp.x) * mf.x + (ay - mp.y) * mf.y + (az - mp.z) * mf.z) - ((cl.x - mp.x) * mf.x + (cl.y - mp.y) * mf.y + (cl.z - mp.z) * mf.z)
    local d2 = (cl.x - vp.x) * vf.x + (cl.y - vp.y) * vf.y + (cl.z - vp.z) * vf.z + K
    local nx, ny, nz = vp.x + vf.x * d2, vp.y + vf.y * d2, vp.z + vf.z * d2
    a:write_double(0x7e8, nx + ox); a:write_double(0x7f0, ny + oy); a:write_double(0x7f8, nz + oz)
    front:set_field("<AngleDeg>k__BackingField", hyaw(nx - cl.x, nz - cl.z))
    aimfix.n = aimfix.n + 1
end
T.fix = function(on) cfg.arisen_aim_own_view = on and true or false; arisen_aim_fix(); T.fx = string.format("fixes %d skips %d", aimfix.n, aimfix.skips) end
local function is_arisen_obj(o) local a = arisen(); return o and a and (addr(o) == addr(a)) end
local F = S.ACTION_FLAGS
local SKILL = (F.Shift1 or 0) | (F.Skill1 or 0)
-- app.Player.update / lateUpdate: the component on the Arisen
local pl_td = sdk.find_type_definition("app.Player")
for _, mn in ipairs({ "update", "lateUpdate" }) do
    local m = pl_td:get_method(mn)
    if m then
        local tag = mn == "update" and "U" or "L"
        sdk.hook(m, function(args) mark(tag .. "<") end, function(rv)
            if tag == "U" and T.running then
                local okx, ex = pcall(function() T.fix(T.fix_on) end)
                if not okx then T.fixerr = tostring(ex) end
            end
            mark(tag .. ">"); return rv
        end)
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
                    tu and string.format("%.0f", main + math.deg(tu)) or "-", T.cur .. " | " .. tostring(T.fx) .. " on " .. tostring(T.fix_on) .. " n " .. tostring(T.fix_n) .. " err " .. tostring(T.fixerr))
            end
        end)
        T.cur = ""
    end
    if (T.last or 0) + 1 < os.clock() or not T.running then
        T.last = os.clock()
        pcall(json.dump_file, "agent_bridge/split_chant_aimfix_ss.json", { log = T.log, phase = T.phase, rows = T.rows })
        if not T.running then T.dumped = true end
    end
end)
return "started (about " .. string.format("%.0f", t) .. " s)"
