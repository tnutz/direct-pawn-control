-- kb_owner_live.lua (Claude, 2026-12-01): hands-off live check of DPC 0.9.179-dev34: keyboard and mouse are player 1's while player 2 plays the Arisen (coop.lua R.kbp1, hooks.lua 1a-kbm). Run through the agent bridge (eval of this
-- file's text) while the game is in play, outdoors, with two controllers connected and co-op off.
-- Steps (arrangement B: player 1 on pawn 0, player 2 on the Arisen, classic):
--   1. the switch engages (R.kbp1.on) and the hook keeps keys off the Arisen's input (its count grows every frame);
--   2. Space (the game's Jump key) "held" for 0.4 s: player 1's pawn's input gets Jump. The press is faked inside DPC
--      (S.is_key_down_safe), so this checks DPC's half; the game's half is step 1's hook count.
--   3. W "held" 1.2 s: player 1's pawn walks (> 1 m), the Arisen stays put (< 0.3 m);
--   4. switch off for 1 s: R.kbp1.on goes false and the hook stops cutting.
-- Safety: saves blocked; co-op ended and the Arisen warped back if he moved > 2 m; the switch and the key reader put
-- back. Results: reframework/data/agent_bridge/kb_owner_live.json (_G.KBOL).

local S = require("DirectPawnControl/shared")
local R, cfg, st = S.R, S.cfg, S.state
if _G.KBOL and _G.KBOL.running then return "already running" end
if not (R.kbp1 and R.kbp1_flags) then return "needs DPC 0.9.179-dev34+" end
local OUT = "agent_bridge/kb_owner_live.json"
local T = { running = true, t0 = os.clock(), log = {}, rows = {}, checks = {}, frames = 0 }
_G.KBOL = T
local function now() return os.clock() - T.t0 end
local function note(s) T.log[#T.log + 1] = string.format("%.1f %s", now(), s) end
local function check(name, ok, extra) T.checks[#T.checks + 1] = (ok and "PASS " or "FAIL ") .. name .. (ok and "" or ("  " .. tostring(extra))) end
local function save_block(on) pcall(function() sdk.get_managed_singleton("app.MainFlowManager"):call("setSaveDisableByPlayer", on) end) end
save_block(true)
local cmd_n = 0
local function cmd(t)
    cmd_n = cmd_n + 1
    t.id = string.format("kbol%d_%d", math.floor(T.t0 * 10), cmd_n)
    pcall(json.dump_file, "DPC_cmd.json", t)
    note("cmd " .. tostring(t.cmd))
end
local function arisen() return sdk.get_managed_singleton("app.CharacterManager"):call("get_ManualPlayer") end
local function pos_of(c) local p = c:call("get_Transform"):call("get_Position"); return { p.x, p.y, p.z } end
local function dist(a, b) return math.sqrt((a[1] - b[1]) ^ 2 + (a[3] - b[3]) ^ 2) end
T.home = pos_of(arisen())
T.saved_switch = cfg.coop_kbm_p1
local real_key = S.is_key_down_safe
local fake = {}
S.is_key_down_safe = function(vk) if fake[vk] then return true end return real_key(vk) end
local function key_of(action, dflt)
    local a = S.ACTION_ENUM and S.ACTION_ENUM[action]
    local ks = a and R.kbind and R.kbind[a]
    return ks and ks[1] or dflt
end
local JUMP = S.ACTION_FLAGS.Jump or 8
-- two controllers without the L3 + R3 claim (as the fake game does): the first connected device is player 1's
local function claim_pads()
    if R.tp_on() then note("two controllers already on"); return end
    local devs = R.tp_devs()
    if #devs < 2 then note("only " .. #devs .. " controller(s) connected"); return end
    R.tp.p1, R.tp.p2, R.tp.restored, R.tp.wait_release = devs[1]:get_address(), devs[2]:get_address(), true, nil
    note("claimed two controllers; tp_on " .. tostring(R.tp_on()))
end
local plan, t = {}, 0.5
local function at(dt, fn) t = t + dt; plan[#plan + 1] = { t = t, fn = fn } end
at(0.0, function() cmd({ cmd = "coop", on = true, idx = 0 }) end)
at(2.5, claim_pads)
at(1.0, function() cmd({ cmd = "cp", p1 = 1, p2 = "arisen" }) end)
at(4.0, function()
    local c = R.cp or {}
    T.setup = string.format("mode %s side %s ar2 %s tp_on %s tp_kb %s kbind %s", tostring(c.mode), tostring(c.arisen_side),
        tostring(c.ar2), tostring(R.tp_on and R.tp_on()), tostring(R.tp_kb and R.tp_kb()), tostring(R.kbind ~= nil))
    T.cut0 = R.kbp1.cut
    note("setup " .. T.setup)
end)
at(1.0, function()
    check("1a the switch is on in classic B with two controllers", R.kbp1.on, T.setup)
    local d = R.kbp1.cut - (T.cut0 or 0)
    check("1b the hook keeps keys off the Arisen's input (calls cut in 1 s)", d > 30, d)
    T.cut_rate = d
end)
at(0.3, function() T.phase = "jump"; T.jump_on = 0; fake[key_of("Jump", 0x20)] = true end)
at(0.4, function() fake[key_of("Jump", 0x20)] = nil; T.phase = nil
    check("2 a held Space reaches player 1's pawn as Jump", (T.jump_on or 0) > 0, T.jump_on) end)
at(1.0, function()
    T.phase = "walk"; T.p0 = st.pawn_chara and pos_of(st.pawn_chara); T.a0 = pos_of(arisen())
    fake[key_of("MoveForward", 0x57)] = true
end)
at(1.2, function()
    fake[key_of("MoveForward", 0x57)] = nil; T.phase = nil
    local pm = (T.p0 and st.pawn_chara) and dist(T.p0, pos_of(st.pawn_chara)) or -1
    local am = dist(T.a0, pos_of(arisen()))
    check("3a W walks player 1's pawn", pm > 1.0, string.format("%.2f m", pm))
    check("3b ... and not the Arisen", am < 0.3, string.format("%.2f m", am))
end)
at(0.5, function() cfg.coop_kbm_p1 = false; note("switch off") end)
at(0.3, function() T.cut_off0 = R.kbp1.cut end)
at(1.0, function()
    check("4a switch off: not in use", not R.kbp1.on, R.kbp1.on)
    check("4b switch off: the hook stops cutting", R.kbp1.cut == T.cut_off0, R.kbp1.cut - (T.cut_off0 or 0))
    cfg.coop_kbm_p1 = T.saved_switch
end)
at(0.5, function() cmd({ cmd = "coop", on = false }) end)
at(1.5, function()
    pcall(function()
        local ar = arisen(); local p = pos_of(ar)
        if dist(p, T.home) > 2 then ar:call("warp(via.vec3, app.CharacterWarpOption)", Vector3f.new(T.home[1], T.home[2] + 0.3, T.home[3]), nil); note("warped home") end
    end)
end)
at(1.0, function() S.is_key_down_safe = real_key; save_block(false); T.running = false; note("done, saves on again") end)
T.plan_len = t

local next_i = 1
re.on_pre_application_entry("UpdateBehavior", function()
    if not T.running then return end
    local ok, err = pcall(function()
        T.frames = T.frames + 1
        while plan[next_i] and now() >= plan[next_i].t do
            local f = plan[next_i].fn; next_i = next_i + 1
            local okf, ef = pcall(f); if not okf then note("step error: " .. tostring(ef)) end
        end
        if T.phase == "jump" and st.pawn_input then
            local on = (st.pawn_input:get_field("ButtonOnFlags") or 0) | (st.pawn_input:get_field("ButtonTriggerFlags") or 0)
            if (on & JUMP) ~= 0 then T.jump_on = (T.jump_on or 0) + 1 end
        end
        if T.frames % 6 == 0 and #T.rows < 600 then
            T.rows[#T.rows + 1] = string.format("%.2f %s on %s cut %d n %d", now(), tostring(T.phase), tostring(R.kbp1.on), R.kbp1.cut, R.kbp1.n)
        end
    end)
    if not ok then T.err = tostring(err); note("frame error: " .. tostring(err)) end
end)
local last = 0
re.on_frame(function()
    if not T.dumped and (os.clock() - last > 1.0 or not T.running) then
        last = os.clock()
        pcall(json.dump_file, OUT, { checks = T.checks, log = T.log, rows = T.rows, err = T.err, t = now(), plan_len = T.plan_len,
            setup = T.setup, cut_rate = T.cut_rate, version = S.VERSION, running = T.running })
        if not T.running then T.dumped = true end
    end
end)
note("started")
return "started; about " .. string.format("%.0f", T.plan_len) .. " s"
