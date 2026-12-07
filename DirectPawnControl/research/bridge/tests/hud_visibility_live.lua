-- hud_visibility_live.lua (Claude, 2026-12-02): what shows / hides the game's skill palette (app.ui010201) in player 1's
-- pane while player 2 plays the Arisen? Reported: player 1's HUD hides by the Arisen's movement, not by player 1's.
-- Decompile: ui010201.updateDisp (0x4f5cd40), option "auto": the panel fades in while IsForceDisp (+0x267, set by its
-- setText) or PlChara's current action hash is 0xf4b41d03 / 0xd8446ac8, else toward a dim alpha; GuiManager
-- isHideHudBit / isHideHudBitOther hide it outright.
-- Hands-off, through the agent bridge, game in play, outdoors, two controllers connected, co-op off. Split screen,
-- classic, player 1 on pawn 1, player 2 on the Arisen. Phases: idle 3 s, the Arisen walks 3 s (stick written into his
-- input in his processor's pre-hook), idle 3 s, player 1's pawn walks 3 s (the same for the pawn), idle 2 s.
-- Each frame: the palette's top panel alpha, its PlChara (pawn / Arisen), IsForceDisp, PlChara's action hash,
-- GuiManager.get_IsHideHud. Saves blocked; co-op ended and the Arisen warped back. Results:
-- agent_bridge/hud_visibility_live.json (_G.HVL).
local S = require("DirectPawnControl/shared")
local R, cfg, st = S.R, S.cfg, S.state
local SS = _G.DPC_SplitScreen
if _G.HVL and _G.HVL.running then return "already running" end
local OUT = "agent_bridge/hud_visibility_live.json"
local T = { running = true, t0 = os.clock(), log = {}, rows = {}, phases = {}, frames = 0 }
_G.HVL = T
local function now() return os.clock() - T.t0 end
local function note(s) T.log[#T.log + 1] = string.format("%.1f %s", now(), s) end
local function save_block(on) pcall(function() sdk.get_managed_singleton("app.MainFlowManager"):call("setSaveDisableByPlayer", on) end) end
save_block(true)
local cmd_n = 0
local function cmd(t)
    cmd_n = cmd_n + 1
    t.id = string.format("hvl%d_%d", math.floor(T.t0 * 10), cmd_n)
    pcall(json.dump_file, "DPC_cmd.json", t)
    note("cmd " .. tostring(t.cmd))
end
local function arisen() return sdk.get_managed_singleton("app.CharacterManager"):call("get_ManualPlayer") end
local function addr(o) local ok, a = pcall(o.get_address, o); return ok and a or 0 end
do local p = arisen():call("get_Transform"):call("get_Position"); T.home = { p.x, p.y, p.z } end
T.saved_split = SS and SS.cfg.enabled
local function claim_pads()
    if R.tp_on() then return end
    local devs = R.tp_devs()
    if #devs < 2 then note("only " .. #devs .. " controller(s)"); return end
    R.tp.p1, R.tp.p2, R.tp.restored, R.tp.wait_release = devs[1]:get_address(), devs[2]:get_address(), true, nil
    note("claimed two controllers")
end
local plan, t = {}, 0.5
local function at(dt, fn) t = t + dt; plan[#plan + 1] = { t = t, fn = fn } end
at(0.0, function() if SS then SS.cfg.enabled = true end; cmd({ cmd = "coop", on = true, idx = 0 }) end)
at(2.5, claim_pads)
at(1.0, function() cmd({ cmd = "cp", p1 = 1, p2 = "arisen" }) end)
at(4.0, function() local c = R.cp or {}; note(string.format("setup side %s split %s", tostring(c.arisen_side), tostring(SS and SS.active))) end)
for _, ph in ipairs({ { "idle", 3 }, { "arisen_walks", 3 }, { "idle2", 3 }, { "p1_walks", 3 }, { "idle3", 2 } }) do
    at(0.0, function() T.phase = ph[1] end)
    t = t + ph[2]
end
at(0.0, function() T.phase = nil end)
at(0.5, function() cmd({ cmd = "coop", on = false }) end)
at(1.5, function()
    if SS then SS.cfg.enabled = T.saved_split end
    pcall(function()
        local ar = arisen(); local p = ar:call("get_Transform"):call("get_Position")
        if (p.x - T.home[1]) ^ 2 + (p.z - T.home[3]) ^ 2 > 4 then ar:call("warp(via.vec3, app.CharacterWarpOption)", Vector3f.new(T.home[1], T.home[2] + 0.3, T.home[3]), nil); note("warped home") end
    end)
end)
at(1.0, function() save_block(false); T.running = false; note("done, saves on again") end)
T.plan_len = t

-- walking: the stick written into the walking character's input in his processor's pre-hook
sdk.hook(sdk.find_type_definition("app.PlayerInputProcessor"):get_method("update"), function(args)
    if not (T.running and (T.phase == "arisen_walks" or T.phase == "p1_walks")) then return end
    pcall(function()
        local pip = sdk.to_managed_object(args[2])
        local ch = pip and (pip:get_field("<Chara>k__BackingField") or pip:call("get_Chara"))
        if not ch then return end
        local want = T.phase == "arisen_walks" and arisen() or st.pawn_chara
        if not want or addr(ch) ~= addr(want) then return end
        local inp = ch:call("get_Input")
        inp:set_field("_AxisL", Vector2f.new(0.0, 1.0))
        inp:call("set_AxisMagnitudeL(System.Single)", 1.0)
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
        if not T.phase then return end
        local gm = sdk.get_managed_singleton("app.GuiManager")
        local kg = gm and gm:get_field("KeyGuide")
        if not kg then return end
        local pc = kg:get_field("PlChara")
        local who = (st.pawn_chara and addr(pc) == addr(st.pawn_chara)) and "pawn" or (addr(pc) == addr(arisen()) and "Arisen" or "?")
        local alpha = -1
        pcall(function() local c = kg:get_field("PnlTop"):call("get_ColorScale"); alpha = c.w end)
        local force = kg:get_field("IsForceDisp")
        local hash = -1
        pcall(function() hash = pc:call("get_ActionManager"):call("getCurrentActionHash", 0) end)
        local hide = false
        pcall(function() hide = gm:call("get_IsHideHud") end)
        local P = T.phases[T.phase] or { n = 0, alpha_sum = 0.0, alpha_min = 9, alpha_max = -9, who = {}, force = 0, hide = 0, hashes = {} }
        T.phases[T.phase] = P
        P.n = P.n + 1
        P.alpha_sum = P.alpha_sum + alpha
        if alpha < P.alpha_min then P.alpha_min = alpha end
        if alpha > P.alpha_max then P.alpha_max = alpha end
        P.who[who] = (P.who[who] or 0) + 1
        if force then P.force = P.force + 1 end
        if hide then P.hide = P.hide + 1 end
        local hk = string.format("0x%x", (hash or 0) & 0xffffffff)
        P.hashes[hk] = (P.hashes[hk] or 0) + 1
        if T.frames % 6 == 0 and #T.rows < 800 then
            T.rows[#T.rows + 1] = string.format("%.2f %s alpha %.2f on %s force %s hash %s hide %s", now(), T.phase, alpha, who, tostring(force), hk, tostring(hide))
        end
    end)
    if not ok then T.err = tostring(err); note("frame error: " .. tostring(err)) end
end)
local last = 0
re.on_frame(function()
    if not T.dumped and (os.clock() - last > 1.0 or not T.running) then
        last = os.clock()
        local ph = {}
        for k, P in pairs(T.phases) do
            ph[k] = { frames = P.n, alpha_mean = P.n > 0 and P.alpha_sum / P.n or nil, alpha_min = P.alpha_min, alpha_max = P.alpha_max,
                palette_on = P.who, force_frames = P.force, hide_hud_frames = P.hide, action_hashes = P.hashes }
        end
        pcall(json.dump_file, OUT, { phases = ph, log = T.log, rows = T.rows, err = T.err, t = now(), plan_len = T.plan_len, version = S.VERSION, running = T.running })
        if not T.running then T.dumped = true end
    end
end)
note("started")
return "started; about " .. string.format("%.0f", T.plan_len) .. " s"
