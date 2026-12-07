-- split_cam_up.lua (Claude, 2026-12-01): hands-off check of how far player 1's camera can look up and down in split
-- screen, with Camera Distance's crane on and off there (Camera Distance 2.9.21-dev1 coop_crane_split).
-- Reported: player 1's camera does not look up as far as it should, and a dip in front of a Cyclops. Suspect: the crane
-- (rise and look down when something pushes the camera in) still ran in split screen; looking up lowers the camera
-- into the ground, the ground pushes it in, and the crane tilts it back down.
-- Run through the agent bridge (eval of this file's text) while the game is in play, not paused, outdoors.
-- Arrangement B (player 1 on a pawn, player 2 on the Arisen), Split Screen on. For crane-in-split ON then OFF:
--   up 3 s:   AxisR (0, +1) written into the main camera's input before LateUpdate (as split_chant_ab's spin does)
--   down 3 s: AxisR (0, -1)
--   back 1.5 s: AxisR (0, +1) to come back level
-- Recorded: the main camera's look angle (deg above level, from its forward axis), the crane's extra look-down, wall hit.
-- Verdict: where the view settles while held up, crane off minus on (expected > 5 deg if the crane was the cause).
-- Safety: saves blocked for the run; co-op ended, Arisen warped back if he moved > 2 m; Split Screen's enabled flag and
-- Camera Distance's coop_crane_split put back. Results: reframework/data/agent_bridge/split_cam_up.json (_G.SCUP).

local S = require("DirectPawnControl/shared")
local R = S.R
local SS, CD = _G.DPC_SplitScreen, _G.CameraDistance_API
if not SS then return "needs DPC Split Screen" end
if not (CD and CD.crane and CD.get("coop_crane_split") ~= nil) then return "needs Camera Distance 2.9.21-dev1+" end
if _G.SCUP and _G.SCUP.running then return "already running" end
local OUT = "agent_bridge/split_cam_up.json"
local T = { running = true, t0 = os.clock(), log = {}, rows = {}, runs = {}, phase = "start", frames = 0 }
_G.SCUP = T
local function now() return os.clock() - T.t0 end
local function note(s) T.log[#T.log + 1] = string.format("%.1f %s", now(), s) end
local function save_block(on)
    pcall(function() sdk.get_managed_singleton("app.MainFlowManager"):call("setSaveDisableByPlayer", on) end)
end
save_block(true)
local cmd_n = 0
local function cmd(t)
    cmd_n = cmd_n + 1
    t.id = string.format("scup%d_%d", math.floor(T.t0 * 10), cmd_n)
    pcall(json.dump_file, "DPC_cmd.json", t)
    note("cmd " .. tostring(t.cmd) .. " " .. tostring(t.p1 or t.on) .. " " .. tostring(t.p2))
end
local other = 1
-- two controllers without the L3 + R3 claim (as the fake game does): the first connected device is player 1's
local function claim_pads()
    if R.tp_on() then note("two controllers already on"); return end
    local devs = R.tp_devs()
    if #devs < 2 then note("only " .. #devs .. " controller(s) connected"); return end
    R.tp.p1, R.tp.p2, R.tp.restored, R.tp.wait_release = devs[1]:get_address(), devs[2]:get_address(), true, nil
    note("claimed two controllers; tp_on " .. tostring(R.tp_on()))
end
T.saved = { split = SS.cfg.enabled, crane_split = CD.get("coop_crane_split"), crane = CD.get("coop_crane") }
do
    local ar = sdk.get_managed_singleton("app.CharacterManager"):call("get_ManualPlayer")
    local p = ar:call("get_Transform"):call("get_Position")
    T.home = { p.x, p.y, p.z }
end
SS.cfg.enabled = true

local plan, t = {}, 1.0
local function at(dt, fn) t = t + dt; plan[#plan + 1] = { t = t, fn = fn } end
at(0.5, function() cmd({ cmd = "coop", on = true, idx = 0 }) end)
at(2.5, claim_pads)
at(1.0, function() cmd({ cmd = "cp", p1 = other, p2 = "arisen" }) end)
at(3.0, function() local c = R.cp or {}; note(string.format("arrangement: mode %s side %s ar2 %s tp_on %s split %s", tostring(c.mode),
    tostring(c.arisen_side), tostring(c.ar2), tostring(R.tp_on()), tostring(SS.active))) end)
for _, crane_split in ipairs({ true, false }) do
    at(0.2, function()
        CD.set("coop_crane_split", crane_split)
        T.run = { crane_split = crane_split, n = 0, up_max = -90, down_min = 90, crane_max = 0, hits = 0, lvl0 = nil }
        T.runs[#T.runs + 1] = T.run
        note("crane in split " .. tostring(crane_split))
    end)
    for _, ph in ipairs({ { "up", 3.0 }, { "down", 3.0 }, { "back", 1.5 }, { "rest", 1.0 } }) do
        at(0.0, function() T.phase = ph[1] end)
        t = t + ph[2]
    end
end
at(0.0, function() T.phase = "between" end)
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
    CD.set("coop_crane_split", T.saved.crane_split)
    T.phase = "done"
end)
at(2.0, function() save_block(false); T.running = false; note("saves on again") end)
T.plan_len = t

local AX = { up = 1.0, down = -1.0, back = 1.0 }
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
        local mc = sdk.get_managed_singleton("app.CameraManager"):get_field("_MainCameraControllers"):get_element(0)
        local y = AX[T.phase]
        if y then
            for _, fname in ipairs({ "<UserInput>k__BackingField", "_TargetInput" }) do
                local ui = mc:get_field(fname)
                if ui then ui:set_field("<AxisR>k__BackingField", Vector2f.new(0.0, y)) end
            end
        end
        local r = T.run
        if not (r and (T.phase == "up" or T.phase == "down" or T.phase == "back" or T.phase == "rest")) then return end
        local f = mc:call("get_AxisZ")
        local el = f and math.deg(math.asin(math.max(-1, math.min(1, f.y)))) or 0
        local cd, hit, lost, off = CD.crane()
        r.n = r.n + 1
        r.lvl0 = r.lvl0 or el
        if T.phase == "up" and el > r.up_max then r.up_max = el end
        if T.phase == "up" then r.up_last = el end -- where the view settles while the stick is still held up
        if T.phase == "down" and el < r.down_min then r.down_min = el end
        if cd > r.crane_max then r.crane_max = cd end
        if hit then r.hits = r.hits + 1 end
        if T.frames % 4 == 0 and #T.rows < 2000 then
            T.rows[#T.rows + 1] = string.format("%.2f crane_split %s %s el %.1f crane %.1f hit %s lost %.2f off %s split %s",
                tn, tostring(r.crane_split), T.phase, el, cd, tostring(hit), lost, tostring(off), tostring(SS.active))
        end
    end)
    if not ok then T.err = tostring(err); note("frame error: " .. tostring(err)) end
end)

local last_dump = 0
re.on_frame(function()
    if not T.dumped_final and (os.clock() - last_dump > 1.0 or not T.running) then
        last_dump = os.clock()
        local out = { log = T.log, err = T.err, phase = T.phase, t = now(), plan_len = T.plan_len, runs = {}, rows = T.rows,
            cd_version = CD.version }
        for _, r in ipairs(T.runs) do
            out.runs[#out.runs + 1] = { crane_split = r.crane_split, frames = r.n, level_at_start = r.lvl0, highest_look_up = r.up_max, settled_look_up = r.up_last,
                lowest_look_down = r.down_min, crane_max_deg = r.crane_max, wall_frames = r.hits }
        end
        if #T.runs == 2 and T.runs[1].n > 0 and T.runs[2].n > 0 then
            -- 2026-12-01 first split run: the highest moment was the same (49 / 50 deg); the crane then pulled the held
            -- view down to 30 deg. Judge where it settles with the stick still held up.
            local gain = (T.runs[2].up_last or -90) - (T.runs[1].up_last or -90)
            out.verdict = string.format("settled look-up with the crane off in split: %+.1f deg vs on (%s)", gain,
                gain > 5 and "PASS: the crane was holding it down" or "the crane was not the limit")
        end
        pcall(json.dump_file, OUT, out)
        if not T.running then T.dumped_final = true end
    end
end)
note("started")
return "started; about " .. string.format("%.0f", T.plan_len) .. " s"
