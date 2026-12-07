-- cast_start_live.lua (Claude, 2026-12-02): how soon after the spell press does the character follow the camera? Reported (solo): on the Arisen the camera aims him as soon as the chant starts; on a pawn the stick turns only the camera for a moment.
-- Hands-off, through the agent bridge, game in play, outdoors, co-op off, a Mage / Sorcerer pawn with Firestorm or
-- Salamander. Runs: the Arisen; the possessed pawn as built; the possessed pawn with pawn_spell_turn_chant on.
-- Each: a short press (weapon), then the spell pressed and held 2.5 s with the camera turning (AxisR 0.5) from the press,
-- then let go. Each frame: time since the press, camera yaw, facing yaw, the target facing, chant bit 37, skill state.
-- Verdict per run: when the facing first tracked the camera (within 10 degrees and staying there), and the mean gap
-- over 0.2-1.5 s. Saves blocked; settings put back; released and warped back. Results: agent_bridge/cast_start_live.json.


local S = require("DirectPawnControl/shared")
local R, cfg, st = S.R, S.cfg, S.state
if _G.CSL and _G.CSL.running then return "already running" end
if cfg.pawn_chant_turn == nil and cfg.pawn_spell_turn_chant == nil then return "needs DPC 0.9.179-dev39+" end
local OUT = "agent_bridge/cast_start_live.json"
local T = { running = true, t0 = os.clock(), log = {}, rows = {}, runs = {}, frames = 0 }
_G.CSL = T
local function now() return os.clock() - T.t0 end
local function note(s) T.log[#T.log + 1] = string.format("%.1f %s", now(), s) end
local function save_block(on) pcall(function() sdk.get_managed_singleton("app.MainFlowManager"):call("setSaveDisableByPlayer", on) end) end
save_block(true)
local cmd_n = 0
local function cmd(t)
    cmd_n = cmd_n + 1
    t.id = string.format("csl%d_%d", math.floor(T.t0 * 10), cmd_n)
    pcall(json.dump_file, "DPC_cmd.json", t)
    note("cmd " .. tostring(t.cmd) .. " " .. tostring(t.idx or t.on or ""))
end
local function arisen() return sdk.get_managed_singleton("app.CharacterManager"):call("get_ManualPlayer") end
local function addr(o) local ok, a = pcall(o.get_address, o); return ok and a or 0 end
local function wrapd(a) return (a + 180.0) % 360.0 - 180.0 end
local function yaw_of(v) return math.deg(math.atan(v.x, v.z)) end
local function job_of(c) local ok, j = pcall(function() return c:call("get_Human"):call("get_JobContext"):get_field("CurrentJob") end); return ok and j or nil end
local WANT = { [62] = "Salamander", [24] = "Firestorm" }
local function fire_slot(c)
    local j = job_of(c)
    local found
    pcall(function()
        local sc = c:call("get_Human"):call("get_SkillContext")
        for s = 0, 3 do local id = sc:call("getSkillID", j, s); if WANT[id] and not found then found = s + 1 end end
    end)
    return found, j
end
do local p = arisen():call("get_Transform"):call("get_Position"); T.home = { p.x, p.y, p.z } end
local caster
pcall(function()
    local pl = sdk.get_managed_singleton("app.PawnManager"):call("get_PawnCharacterList")
    for i = 0, pl:call("get_Count") - 1 do
        local c = pl:call("get_Item", i)
        local slot, j = fire_slot(c)
        if (j == 3 or j == 6) and slot and not caster then caster = { idx = i, c = c, slot = slot } end
    end
end)
local a_slot = fire_slot(arisen())
T.saved = { cut = cfg.pawn_chant_cut, chant = cfg.pawn_chant_turn, chant39 = cfg.pawn_spell_turn_chant, spell = cfg.pawn_spell_turn }

local plan, t = {}, 0.5
local function at(dt, fn) t = t + dt; plan[#plan + 1] = { t = t, fn = fn } end
at(0.0, function() cmd({ cmd = "coop", on = false }) end)
at(1.0, function() cmd({ cmd = "release" }) end)
local function run_for(label, who, slot, chant_turn, strafe)
    at(1.5, function()
        cfg.pawn_spell_turn_chant = chant_turn; cfg.pawn_chant_turn = chant_turn
        local ch = who == "Arisen" and arisen() or st.pawn_chara
        T.cur = { who = who, ch = ch, chant_turn = chant_turn, strafe = strafe, flags = (S.ACTION_FLAGS.Shift1 or 0) | (S.ACTION_FLAGS["Skill" .. slot] or 0) }
        T.phase = "prime"; T.trig = true
        if who ~= "Arisen" then R.rbf = { f = T.cur.flags, until_t = os.clock() + 0.3 } end
    end)
    at(0.3, function()
        T.phase = "gap"
        if who == "Arisen" then -- sheathe, so his chant starts from normal locomotion as a pawn's does (PrepareMagicTurn)
            pcall(function() T.cur.ch:call("get_Human"):call("get_HumanActionSelector"):call("requestSheatheWeapon(System.Boolean)", false) end)
        end
    end)
    -- turn the character ~150 degrees away from the camera before the press (what is noticed in play: the camera
    -- pointing elsewhere when the chant starts). PrepareMagicTurn (0x4a34590) works out its turn once, at its start,
    -- from TargetAngleCtrl.Front
    at(0.2, function()
        pcall(function()
            local mc = sdk.get_managed_singleton("app.CameraManager"):get_field("_MainCameraControllers"):get_element(0)
            local cam = yaw_of(mc:call("get_AxisZ"))
            cfg.pawn_spell_turn = false; cfg.pawn_chant_turn = false; cfg.pawn_spell_turn_chant = false -- DPC's turn off while turned away
            T.cur.ch:call("set_TargetFrontAngleDeg(System.Single)", wrapd(cam + 150.0) + 0.0)
            T.away = cam + 150.0
        end)
    end)
    at(1.5, function()
        T.run = { label = label, start_gap = nil, n = 0, first_track = nil, gap_sum = 0.0, gap_n = 0, t_press = os.clock(), chant_at = nil, skill_at = nil }
        T.runs[#T.runs + 1] = T.run
        cfg.pawn_spell_turn = T.saved.spell ~= false; cfg.pawn_chant_turn = T.cur.chant_turn; cfg.pawn_spell_turn_chant = T.cur.chant_turn
        cfg.pawn_chant_cut = T.cur.strafe == true; cfg.pawn_chant_strafe = T.cur.strafe == true; T.strafes0 = R.chant_strafes or 0
        T.phase = "hold"; T.trig = true
        if who ~= "Arisen" then R.rbf = { f = T.cur.flags, until_t = os.clock() + 2.5 } end
        note("press " .. label)
    end)
    at(2.5, function() T.phase = "after"; if who ~= "Arisen" and R.rbf then R.rbf.until_t = 0 end
        if T.run then T.run.strafes = (R.chant_strafes or 0) - (T.strafes0 or 0) end end)
    at(2.5, function() T.phase = nil; T.cur = nil; cfg.pawn_chant_strafe = false; cfg.pawn_chant_cut = T.saved.cut ~= false end)
end
if a_slot and _G.CSL_ARISEN then run_for("Arisen", "Arisen", a_slot, false) end
if caster then
    at(0.5, function() cmd({ cmd = "possess", idx = caster.idx }) end)
    at(3.0, function() note("possessed " .. tostring(st.active)) end)
    run_for("pawn, chant turn (dev40)", "pawn", caster.slot, true)
    run_for("pawn, chant turn + strafe (pawn_chant_strafe)", "pawn", caster.slot, true, true)
    at(0.5, function() cmd({ cmd = "release" }) end)
else
    at(0.1, function() note("no caster pawn with Firestorm / Salamander") end)
end
at(1.5, function()
    cfg.pawn_chant_turn = T.saved.chant; cfg.pawn_spell_turn_chant = T.saved.chant39; cfg.pawn_spell_turn = T.saved.spell
    pcall(function()
        local ar = arisen(); local p = ar:call("get_Transform"):call("get_Position")
        if (p.x - T.home[1]) ^ 2 + (p.z - T.home[3]) ^ 2 > 4 then ar:call("warp(via.vec3, app.CharacterWarpOption)", Vector3f.new(T.home[1], T.home[2] + 0.3, T.home[3]), nil); note("warped home") end
    end)
end)
at(1.0, function() save_block(false); T.running = false; note("done, saves on again") end)
T.plan_len = t

sdk.hook(sdk.find_type_definition("app.PlayerInputProcessor"):get_method("update"), function(args)
    local c = T.cur
    if not (T.running and c and c.who == "Arisen" and (T.phase == "prime" or T.phase == "hold")) then return end
    pcall(function()
        local pip = sdk.to_managed_object(args[2])
        local ch = pip and (pip:get_field("<Chara>k__BackingField") or pip:call("get_Chara"))
        if not (ch and addr(ch) == addr(c.ch)) then return end
        local inp = ch:call("get_Input")
        inp:set_field("ButtonOnFlags", (inp:get_field("ButtonOnFlags") or 0) | c.flags)
        if T.trig then inp:set_field("ButtonTriggerFlags", (inp:get_field("ButtonTriggerFlags") or 0) | c.flags); T.trig = false end
    end)
end, function(rv) return rv end)

-- the action names the played pawn's selector is asked for during the hold (the same method DPC already hooks to drop
-- idle sit-downs: HumanActionSelector.requestAction(String, UInt32)); names only, nothing changed
do
    local sel_td = sdk.find_type_definition("app.HumanActionSelector")
    local m = sel_td and sel_td:get_method("requestAction(System.String, System.UInt32)")
    if m then
        sdk.hook(m, function(args)
            local r, c = T.run, T.cur
            if not (T.running and r and c and c.who ~= "Arisen" and T.phase == "hold") then return end
            if sdk.to_int64(args[2]) ~= (st.pawn_sel_addr or -1) then return end
            pcall(function()
                local so = sdk.to_managed_object(args[3])
                local nm = so and so:call("ToString") or "?"
                r.req = r.req or {}
                if #r.req < 30 then r.req[#r.req + 1] = string.format("%.2f %s", os.clock() - r.t_press, nm) end
            end)
        end, function(rv) return rv end)
    end
end

local next_i = 1
re.on_pre_application_entry("LateUpdateBehavior", function()
    if not T.running then return end
    local ok, err = pcall(function()
        T.frames = T.frames + 1
        while plan[next_i] and now() >= plan[next_i].t do
            local f = plan[next_i].fn; next_i = next_i + 1
            local okf, ef = pcall(f); if not okf then note("step error: " .. tostring(ef)) end
        end
        local mc = sdk.get_managed_singleton("app.CameraManager"):get_field("_MainCameraControllers"):get_element(0)
        if T.phase == "hold" then
            for _, fname in ipairs({ "<UserInput>k__BackingField", "_TargetInput" }) do
                local ui = mc:get_field(fname)
                if ui then ui:set_field("<AxisR>k__BackingField", Vector2f.new(0.5, 0.0)) end
            end
        end
        local r, c = T.run, T.cur
        if r and c and T.phase == "after" then
            local sk2 = 0
            pcall(function() sk2 = c.ch:call("get_Human"):call("get_CustomSkillState") or 0 end)
            if sk2 ~= 0 then r.fire_frames = (r.fire_frames or 0) + 1 end
            pcall(function() local n = c.ch:call("get_ActionManager"):get_field("Fsm"):call("getCurrentNodeName", 1); r.after_nodes = r.after_nodes or {}; r.after_nodes[n] = true end)
            return
        end
        if not (r and c and T.phase == "hold") then return end
        local tp = os.clock() - r.t_press
        local cam = yaw_of(mc:call("get_AxisZ"))
        local face = yaw_of(c.ch:call("get_Transform"):call("get_AxisZ"))
        local tgt = c.ch:call("get_TargetFrontAngleDeg") or 0
        local ts = c.ch:get_field("<EachTempStatus>k__BackingField")
        local d = ts and ts:get_field("Data") or 0
        local chant = (d >> 37) & 1
        local sk = 0
        pcall(function() sk = c.ch:call("get_Human"):call("get_CustomSkillState") or 0 end)
        if chant == 1 and not r.chant_at then r.chant_at = tp end
        if sk ~= 0 and not r.skill_at then r.skill_at = tp end
        local gap = math.abs(wrapd(face - cam))
        r.start_gap = r.start_gap or gap
        if r.face_prev and not r.body_from and tp > 0.05 and math.abs(wrapd(face - r.face_prev)) > 0.8 then r.body_from = tp end
        r.face_prev = face
        r.n = r.n + 1
        if gap < 10 then r.track_since = r.track_since or tp else r.track_since = nil end
        if r.track_since and not r.first_track and tp - r.track_since > 0.25 then r.first_track = r.track_since end
        if tp >= 0.2 and tp <= 1.5 then r.gap_sum = r.gap_sum + gap; r.gap_n = r.gap_n + 1 end
        local n0, n1 = "-", "-"
        pcall(function() local fsm = c.ch:call("get_ActionManager"):get_field("Fsm"); n0 = fsm:call("getCurrentNodeName", 0) or "-"; n1 = fsm:call("getCurrentNodeName", 1) or "-" end)
        if n0 ~= r.last_n0 or n1 ~= r.last_n1 then
            r.nodes = r.nodes or {}
            if #r.nodes < 40 then r.nodes[#r.nodes + 1] = string.format("%.2f %s | %s", tp, tostring(n0), tostring(n1)) end
            r.last_n0, r.last_n1 = n0, n1
        end
        local tcs = "-"
        pcall(function()
            local tc = c.ch:get_field("<TurnController>k__BackingField")
            tcs = string.format("tc tmp %.2f max %.2f start %.0f turn %.0f fin %s req %s", tc:get_field("TempMaxAdditionalAngleDegPerFrame") or -9,
                tc:get_field("MaxAdditionalAngleDegPerFrame") or -9, tc:get_field("StartAngleDeg") or 0, tc:get_field("TurnAngle") or 0,
                tostring(tc:get_field("<IsFinishedTurnWithMotion>k__BackingField")), tostring(tc:get_field("IsStartRequested")))
        end)
        if T.frames % 3 == 0 and #T.rows < 1500 then
            T.rows[#T.rows + 1] = string.format("%.2f %s cam %.0f face %.0f target %.0f gap %.0f chant %d skill %s %s %s", tp, r.label, cam, face, tgt, gap, chant, tostring(sk), tostring(n0):match("[^.]+$") or "-", tcs)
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
            out.runs[#out.runs + 1] = { label = r.label, frames = r.n, chant_bit_at = r.chant_at, skill_state_at = r.skill_at,
                tracks_camera_from = r.first_track, mean_gap_0_2_to_1_5 = r.gap_n > 0 and r.gap_sum / r.gap_n or nil,
                body_turns_from = r.body_from, strafe_requests = r.strafes, skill_frames_after_release = r.fire_frames,
                layer1_after_release = r.after_nodes and (function() local t = {} for k in pairs(r.after_nodes) do t[#t + 1] = tostring(k) end return t end)() or nil, gap_at_press = r.start_gap, action_nodes = r.nodes, requested = r.req }
        end
        pcall(json.dump_file, OUT, out)
        if not T.running then T.dumped = true end
    end
end)
note("started")
return "started; about " .. string.format("%.0f", T.plan_len) .. " s"
