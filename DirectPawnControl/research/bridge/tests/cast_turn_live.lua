-- cast_turn_live.lua (Claude, 2026-12-01): does a held fire spell turn with the camera, on the Arisen and on a
-- possessed caster pawn (no co-op)? Reported: the Arisen turns with the camera the whole time, a played pawn only until the first chant is over, then fires where it faces.
-- Decompile: app.Player.update (0x4b0fd6f..) re-aims the Arisen along the camera every frame while his EachTempStatus
-- has bit 36 (now or last frame) and not bit 51; pawns have no app.Player.
-- Hands-off, through the agent bridge, game in play, outdoors, co-op off, a Mage or Sorcerer pawn in the party.
-- For the Arisen (if he has the spell) and then the possessed caster pawn: hold Shift1 + the slot of Salamander (62) or
-- Firestorm (24) for 2.8 s (the chant), let go (the spell fires and its flame runs), then turn the camera slowly (AxisR 0.35
-- before LateUpdate) for 3.5 s.
-- Recorded each frame: the character's facing and the camera's yaw, EachTempStatus bits 36 / 37 / 51 (now, prev),
-- skill state. Verdict per character: how far the facing followed the camera while it turned with bit 36 set.
-- Saves blocked; released and warped back at the end. Results: agent_bridge/cast_turn_live.json (_G.CTL).

local S = require("DirectPawnControl/shared")
local R, cfg, st = S.R, S.cfg, S.state
if _G.CTL and _G.CTL.running then return "already running" end
local OUT = "agent_bridge/cast_turn_live.json"
local T = { running = true, t0 = os.clock(), log = {}, rows = {}, runs = {}, frames = 0 }
_G.CTL = T
local function now() return os.clock() - T.t0 end
local function note(s) T.log[#T.log + 1] = string.format("%.1f %s", now(), s) end
local function save_block(on) pcall(function() sdk.get_managed_singleton("app.MainFlowManager"):call("setSaveDisableByPlayer", on) end) end
save_block(true)
local cmd_n = 0
local function cmd(t)
    cmd_n = cmd_n + 1
    t.id = string.format("ctl%d_%d", math.floor(T.t0 * 10), cmd_n)
    pcall(json.dump_file, "DPC_cmd.json", t)
    note("cmd " .. tostring(t.cmd) .. " " .. tostring(t.idx or t.on or ""))
end
local function arisen() return sdk.get_managed_singleton("app.CharacterManager"):call("get_ManualPlayer") end
local function addr(o) local ok, a = pcall(o.get_address, o); return ok and a or 0 end
local function wrapd(a) return (a + 180.0) % 360.0 - 180.0 end
local function yaw_of(v) return math.deg(math.atan(v.x, v.z)) end
local function job_of(c) local ok, j = pcall(function() return c:call("get_Human"):call("get_JobContext"):get_field("CurrentJob") end); return ok and j or nil end
local function skills_of(c, job)
    local out = {}
    pcall(function()
        local sc = c:call("get_Human"):call("get_SkillContext")
        for i = 0, 3 do out[i + 1] = sc:call("getSkillID", job, i) end
    end)
    return out
end
local WANT = { [62] = "Salamander", [24] = "Firestorm" }
local function fire_slot(c)
    local job = job_of(c)
    local sk = skills_of(c, job)
    for i = 1, 4 do if WANT[sk[i]] then return i, WANT[sk[i]], job, sk end end
    return nil, nil, job, sk
end
do local p = arisen():call("get_Transform"):call("get_Position"); T.home = { p.x, p.y, p.z } end
-- a caster pawn
local caster
pcall(function()
    local pl = sdk.get_managed_singleton("app.PawnManager"):call("get_PawnCharacterList")
    for i = 0, pl:call("get_Count") - 1 do
        local c = pl:call("get_Item", i)
        local j = job_of(c)
        if (j == 3 or j == 6) and not caster then caster = { idx = i, c = c, job = j } end
    end
end)
local a_slot, a_name, a_job, a_sk = fire_slot(arisen())
T.arisen = string.format("job %s skills %s fire slot %s (%s)", tostring(a_job), table.concat(a_sk, ","), tostring(a_slot), tostring(a_name))
local p_slot, p_name, p_sk
if caster then p_slot, p_name, _, p_sk = fire_slot(caster.c) end
T.pawn = caster and string.format("idx %d job %d skills %s fire slot %s (%s)", caster.idx, caster.job, table.concat(p_sk, ","), tostring(p_slot), tostring(p_name)) or "no Mage / Sorcerer pawn"
note("arisen " .. T.arisen .. " | pawn " .. T.pawn)

local plan, t = {}, 0.5
local function at(dt, fn) t = t + dt; plan[#plan + 1] = { t = t, fn = fn } end
at(0.0, function() cmd({ cmd = "coop", on = false }) end)
at(1.0, function() cmd({ cmd = "release" }) end)
local function run_for(who, slot, name)
    -- the first press only draws the weapon: a short one first
    at(1.5, function()
        local ch = who == "Arisen" and arisen() or st.pawn_chara
        T.cur = { who = who, ch = ch, slot = slot, name = name, flags = (S.ACTION_FLAGS.Shift1 or 0) | (S.ACTION_FLAGS["Skill" .. slot] or 0) }
        T.phase = "prime"; T.trig = true
        if who ~= "Arisen" then R.rbf = { f = T.cur.flags, until_t = os.clock() + 0.3 } end
    end)
    at(0.3, function() T.phase = "gap" end)
    at(1.0, function()
        local ch = T.cur.ch
        T.run = { who = who, spell = name, n = 0, turn_n = 0, turn_b36 = 0, cam0 = nil, cam1 = nil, face0 = nil, face1 = nil, err_sum = 0.0, bits_seen = {} }
        T.runs[#T.runs + 1] = T.run
        T.cur = { who = who, ch = ch, slot = slot, name = name, flags = T.cur.flags }
        T.phase = "cast"; T.trig = true; T.phase_t = now()
        if who ~= "Arisen" then R.rbf = { f = T.cur.flags, until_t = os.clock() + 6.0 } end
        note("cast " .. who .. " " .. tostring(name) .. " slot " .. tostring(slot) .. " addr " .. string.format("0x%x", addr(ch)))
    end)
    -- the chant is held until it is ready, then let go: the flame runs after the release
    at(2.8, function() T.phase = "release"; if who ~= "Arisen" and R.rbf then R.rbf.until_t = 0 end end)
    at(0.3, function() T.phase = "turn" end)
    at(3.5, function() T.phase = "rest" end)
    at(1.5, function() T.phase = nil; T.cur = nil end)
end
if a_slot then run_for("Arisen", a_slot, a_name) else at(0.1, function() note("Arisen has no Salamander / Firestorm: skipped") end) end
if caster and p_slot then
    at(0.5, function() cmd({ cmd = "possess", idx = caster.idx }) end)
    at(3.0, function() note("possessed " .. tostring(st.active) .. " pawn idx " .. tostring(st.pawn_idx)) end)
    run_for("pawn", p_slot, p_name)
    at(0.5, function() cmd({ cmd = "release" }) end)
else
    at(0.1, function() note("no caster pawn with Salamander / Firestorm: pawn part skipped") end)
end
at(1.5, function()
    pcall(function()
        local ar = arisen(); local p = ar:call("get_Transform"):call("get_Position")
        if (p.x - T.home[1]) ^ 2 + (p.z - T.home[3]) ^ 2 > 4 then ar:call("warp(via.vec3, app.CharacterWarpOption)", Vector3f.new(T.home[1], T.home[2] + 0.3, T.home[3]), nil); note("warped home") end
    end)
end)
at(1.0, function() save_block(false); T.running = false; note("done, saves on again") end)
T.plan_len = t

-- the Arisen's press, in his processor's pre-hook
sdk.hook(sdk.find_type_definition("app.PlayerInputProcessor"):get_method("update"), function(args)
    local c = T.cur
    if not (T.running and c and c.who == "Arisen" and (T.phase == "prime" or T.phase == "cast" or T.phase == "turn")) then return end
    pcall(function()
        local pip = sdk.to_managed_object(args[2])
        local ch = pip and (pip:get_field("<Chara>k__BackingField") or pip:call("get_Chara"))
        if not (ch and addr(ch) == addr(c.ch)) then return end
        local inp = ch:call("get_Input")
        inp:set_field("ButtonOnFlags", (inp:get_field("ButtonOnFlags") or 0) | c.flags)
        if T.trig then inp:set_field("ButtonTriggerFlags", (inp:get_field("ButtonTriggerFlags") or 0) | c.flags); T.trig = false end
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
        local mc = sdk.get_managed_singleton("app.CameraManager"):get_field("_MainCameraControllers"):get_element(0)
        if T.phase == "turn" then
            for _, fname in ipairs({ "<UserInput>k__BackingField", "_TargetInput" }) do
                local ui = mc:get_field(fname)
                if ui then ui:set_field("<AxisR>k__BackingField", Vector2f.new(0.35, 0.0)) end
            end
        end
        local r, c = T.run, T.cur
        if not (r and c and c.ch and T.phase) or T.phase == "prime" or T.phase == "gap" then return end
        if T.phase == "release" or T.phase == "turn" then
            local sk0 = 0
            pcall(function() sk0 = c.ch:call("get_Human"):call("get_CustomSkillState") or 0 end)
            if sk0 ~= 0 then r.flame_frames = (r.flame_frames or 0) + 1 end
        end
        local cam = yaw_of(mc:call("get_AxisZ"))
        local face = yaw_of(c.ch:call("get_Transform"):call("get_AxisZ"))
        local ts = c.ch:get_field("<EachTempStatus>k__BackingField")
        local d, pd = ts and ts:get_field("Data") or 0, ts and ts:get_field("PrevData") or 0
        local function b(x, n) return (x >> n) & 1 end
        local bits = string.format("%d%d%d/%d%d%d", b(d, 36), b(d, 37), b(d, 51), b(pd, 36), b(pd, 37), b(pd, 51))
        r.bits_seen[T.phase .. " " .. bits] = (r.bits_seen[T.phase .. " " .. bits] or 0) + 1
        local sk = 0
        pcall(function() sk = c.ch:call("get_Human"):call("get_CustomSkillState") or 0 end)
        r.n = r.n + 1
        if T.phase == "turn" then
            r.turn_n = r.turn_n + 1
            r.cam0 = r.cam0 or cam; r.face0 = r.face0 or face
            r.cam1, r.face1 = cam, face
            if b(d, 36) == 1 or b(pd, 36) == 1 then r.turn_b36 = r.turn_b36 + 1 end
            r.err_sum = r.err_sum + math.abs(wrapd(face - cam))
        end
        if T.frames % 4 == 0 and #T.rows < 1500 then
            T.rows[#T.rows + 1] = string.format("%.2f %s %s cam %.0f face %.0f diff %.0f bits %s skill %s", now(), r.who, T.phase, cam, face, wrapd(face - cam), bits, tostring(sk))
        end
    end)
    if not ok then T.err = tostring(err); note("frame error: " .. tostring(err)) end
end)
local last = 0
re.on_frame(function()
    if not T.dumped and (os.clock() - last > 1.0 or not T.running) then
        last = os.clock()
        local out = { log = T.log, rows = T.rows, err = T.err, t = now(), plan_len = T.plan_len, arisen = T.arisen, pawn = T.pawn,
            version = S.VERSION, running = T.running, runs = {} }
        for _, r in ipairs(T.runs) do
            local cam_turn = (r.cam0 and r.cam1) and wrapd(r.cam1 - r.cam0) or nil
            local face_turn = (r.face0 and r.face1) and wrapd(r.face1 - r.face0) or nil
            out.runs[#out.runs + 1] = { who = r.who, spell = r.spell, frames = r.n, turn_frames = r.turn_n, turn_frames_bit36 = r.turn_b36,
                camera_turned = cam_turn, facing_turned = face_turn, mean_face_minus_cam = r.turn_n > 0 and r.err_sum / r.turn_n or nil,
                bits_seen = r.bits_seen, skill_frames_after_release = r.flame_frames,
                verdict = (cam_turn and face_turn) and (math.abs(face_turn) > 0.7 * math.abs(cam_turn) and "turns with the camera" or "does NOT turn with the camera") or "no data" }
        end
        pcall(json.dump_file, OUT, out)
        if not T.running then T.dumped = true end
    end
end)
note("started")
return "started; about " .. string.format("%.0f", T.plan_len) .. " s; arisen " .. T.arisen .. " | pawn " .. T.pawn
