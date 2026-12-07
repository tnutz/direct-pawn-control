-- hud_palette_live.lua (Claude, 2026-12-01): whose skills the game's skill palette (app.ui010201) shows in classic
-- co-op with player 2 on the Arisen, and whether it flickers. Reported, dev34: player 2's controller lit up player 1's palette (the palette in player 1's pane showed the Arisen's skills). Before dev33 its square slot flickered while L1 was held.
-- Hands-off, through the agent bridge, game in play, two controllers connected. For each mode:
--   rest 1.5 s; player 2 holds L1 (Shift1) on the Arisen 2 s; rest 1 s; player 1 holds L1 on his pawn 2 s; rest 1 s.
-- Modes: the current build as it is, then each mode in MODES (DPC cfg keys set for the run, put back after).
-- Sampled every frame: the palette's PlChara (pawn / Arisen / other), its CustomSkillId[0..3], and changes of either.
-- Saves blocked; co-op ended and the Arisen warped back at the end. Results: agent_bridge/hud_palette_live.json.


local S = require("DirectPawnControl/shared")
local R, cfg, st = S.R, S.cfg, S.state
if _G.HPL and _G.HPL.running then return "already running" end
local MODES = _G.HPL_MODES or {
    { name = "as built", set = {} },
    { name = "switch off (coop_palette_p1 false)", set = { coop_palette_p1 = false } },
}
local OUT = "agent_bridge/hud_palette_live.json"
local T = { running = true, t0 = os.clock(), log = {}, rows = {}, runs = {}, frames = 0 }
_G.HPL = T
local function now() return os.clock() - T.t0 end
local function note(s) T.log[#T.log + 1] = string.format("%.1f %s", now(), s) end
local function save_block(on) pcall(function() sdk.get_managed_singleton("app.MainFlowManager"):call("setSaveDisableByPlayer", on) end) end
save_block(true)
local cmd_n = 0
local function cmd(t)
    cmd_n = cmd_n + 1
    t.id = string.format("hpl%d_%d", math.floor(T.t0 * 10), cmd_n)
    pcall(json.dump_file, "DPC_cmd.json", t)
    note("cmd " .. tostring(t.cmd))
end
local function arisen() return sdk.get_managed_singleton("app.CharacterManager"):call("get_ManualPlayer") end
local function addr(o) local ok, a = pcall(o.get_address, o); return ok and a or 0 end
local home = arisen():call("get_Transform"):call("get_Position")
T.home = { home.x, home.y, home.z }
local function claim_pads()
    if R.tp_on() then note("two controllers already on"); return end
    local devs = R.tp_devs()
    if #devs < 2 then note("only " .. #devs .. " controller(s) connected"); return end
    R.tp.p1, R.tp.p2, R.tp.restored, R.tp.wait_release = devs[1]:get_address(), devs[2]:get_address(), true, nil
    note("claimed two controllers; tp_on " .. tostring(R.tp_on()))
end
local pal_cache
local function palette()
    if pal_cache and sdk.is_managed_object(pal_cache) then return pal_cache end
    pal_cache = nil
    pcall(function()
        local scene = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"), sdk.find_type_definition("via.SceneManager"), "get_CurrentScene()")
        local arr = scene:call("findComponents(System.Type)", sdk.typeof("app.ui010201"))
        if arr and arr:get_size() > 0 then pal_cache = arr:get_element(0) end
    end)
    return pal_cache
end
local SH1 = S.ACTION_FLAGS.Shift1 or (1 << 14)
local saved = {}
for _, m in ipairs(MODES) do for k in pairs(m.set) do saved[k] = cfg[k] end end

local plan, t = {}, 0.5
local function at(dt, fn) t = t + dt; plan[#plan + 1] = { t = t, fn = fn } end
at(0.0, function() cmd({ cmd = "coop", on = true, idx = 0 }) end)
at(2.5, claim_pads)
at(1.0, function() cmd({ cmd = "cp", p1 = 1, p2 = "arisen" }) end)
at(4.0, function()
    local c = R.cp or {}
    T.setup = string.format("mode %s side %s ar2 %s tp_on %s pawn %s", tostring(c.mode), tostring(c.arisen_side), tostring(c.ar2),
        tostring(R.tp_on()), tostring(st.pawn_idx))
    note("setup " .. T.setup)
end)
for _, m in ipairs(MODES) do
    at(0.2, function()
        for k, v in pairs(saved) do cfg[k] = v end
        for k, v in pairs(m.set) do cfg[k] = v end
        st.next_hud_check_t = 0
        T.run = { mode = m.name, phases = {} }
        T.runs[#T.runs + 1] = T.run
        note("mode " .. m.name)
    end)
    for _, ph in ipairs({ { "rest", 1.5 }, { "p2_L1", 2.0 }, { "rest2", 1.0 }, { "p1_L1", 2.0 }, { "rest3", 1.0 } }) do
        at(0.0, function()
            T.phase = ph[1]
            if ph[1] == "p1_L1" then R.rbf = { f = SH1, until_t = os.clock() + ph[2] } end
        end)
        t = t + ph[2]
    end
end
at(0.0, function() T.phase = nil; for k, v in pairs(saved) do cfg[k] = v end; note("settings back") end)
at(0.5, function() cmd({ cmd = "coop", on = false }) end)
at(1.5, function()
    pcall(function()
        local ar = arisen(); local p = ar:call("get_Transform"):call("get_Position")
        if (p.x - T.home[1]) ^ 2 + (p.z - T.home[3]) ^ 2 > 4 then ar:call("warp(via.vec3, app.CharacterWarpOption)", Vector3f.new(T.home[1], T.home[2] + 0.3, T.home[3]), nil); note("warped home") end
    end)
end)
at(1.0, function() save_block(false); T.running = false; note("done, saves on again") end)
T.plan_len = t

-- player 2's L1 on the Arisen, in his processor's pre-hook (after DPC's)
sdk.hook(sdk.find_type_definition("app.PlayerInputProcessor"):get_method("update"), function(args)
    if not (T.running and T.phase == "p2_L1") then return end
    pcall(function()
        local pip = sdk.to_managed_object(args[2])
        local ch = pip and (pip:get_field("<Chara>k__BackingField") or pip:call("get_Chara"))
        if not (ch and addr(ch) == addr(arisen())) then return end
        local inp = ch:call("get_Input")
        inp:set_field("ButtonOnFlags", (inp:get_field("ButtonOnFlags") or 0) | SH1)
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
        local r, ph = T.run, T.phase
        if not (r and ph) then return end
        local pal = palette()
        if not pal then return end
        local pc = addr(pal:get_field("PlChara"))
        local who = pc == addr(arisen()) and "Arisen" or (st.pawn_chara and pc == addr(st.pawn_chara) and "P1pawn" or string.format("0x%x", pc))
        local ids = pal:get_field("CustomSkillId")
        local s = {}
        for i = 0, 3 do local v = ids and ids:get_element(i); s[#s + 1] = tostring(v and (type(v) == "number" and v or v:get_field("value__")) or "-") end
        local key = who .. " " .. table.concat(s, ",")
        local P = r.phases[ph] or { n = 0, seen = {}, changes = 0, last = nil }
        r.phases[ph] = P
        P.n = P.n + 1
        P.seen[key] = (P.seen[key] or 0) + 1
        if P.last and P.last ~= key then P.changes = P.changes + 1 end
        P.last = key
        if T.frames % 6 == 0 and #T.rows < 800 then T.rows[#T.rows + 1] = string.format("%.2f %s %s %s", now(), r.mode, ph, key) end
    end)
    if not ok then T.err = tostring(err); note("frame error: " .. tostring(err)) end
end)
local last = 0
re.on_frame(function()
    if not T.dumped and (os.clock() - last > 1.0 or not T.running) then
        last = os.clock()
        pcall(json.dump_file, OUT, { runs = T.runs, log = T.log, rows = T.rows, err = T.err, t = now(), plan_len = T.plan_len,
            setup = T.setup, version = S.VERSION, running = T.running, pawn_skills = st.pawn_skills })
        if not T.running then T.dumped = true end
    end
end)
note("started")
return "started; about " .. string.format("%.0f", T.plan_len) .. " s"
