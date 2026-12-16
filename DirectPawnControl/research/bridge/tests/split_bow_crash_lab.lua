-- split_bow_crash_lab.lua (Claude, 2026-12-10): reproduce the second test PC's third DEVICE_HUNG (player 2 on an Archer pawn
-- in split screen, aiming / strafing, first arrow) and bisect which piece hangs. Run through the agent bridge (eval of
-- this file's text) in the world, under a bench job that blocks saves. Hands-off.
--
-- Setup: split on, co-op on with the party's Archer as player 2's character (player 1 the Arisen), two tough goblins
-- 12 m ahead. Then a list of configurations, each LAB_SECS (default 60 s) of player 2 aiming (R1 held ~1 s), strafing
-- with the left stick, releasing (an arrow), over and over, injected into his own pad path (as tools/ingame/bow_aim_lab).
-- Configurations (cumulative, the order the pieces arrived in):
--   c0  everything new off: split_bow_face, split_bow_point, aim_frame_on, split_enemy_bars_p1
--   c1  + split_bow_face (dev6, on by default)
--   c2  + split_enemy_bars_p1 (dev5, on by default)  = the dev6 / dev10 defaults
--   c3  + split_bow_point with the game's resolver (dev7 split_bow_native)
--   c4  + split_bow_point with dev3's ray instead (native off)
--   c5  + aim_frame_on (Split dev8)                  = what crash 3 ran (dev5 / Split dev9)
-- The phase is written to the result file BEFORE each configuration starts and every 0.5 s, so after a hang the file
-- says which configuration was running. Settings are changed in memory only (never saved) and put back at the end.
-- Optional soak (crash 2): LAB_SOAK seconds of the dev6 defaults with the goblins respawned every 60 s.
-- Results: reframework/data/agent_bridge/split_bow_crash_lab.json (_G.SBC). Per configuration: frames, frame ms
-- average / worst, plugin GPU ms average / worst, arrows (Job02 shot nodes seen), counters R.sbf / R.sb / R.sbn, errors.

local S = require("DirectPawnControl/shared")
local R, coop, state = S.R, S.coop, S.state
local SS = _G.DPC_SplitScreen
if not SS then return "needs DPC Split Screen" end
local D = _G.DPC_dbg
local cfg = (D and D.cfg) or S.cfg
if not cfg then return "no DPC cfg" end
if _G.SBC and _G.SBC.running then return "already running" end
local SECS = tonumber(rawget(_G, "LAB_SECS")) or 60
local SOAK = tonumber(rawget(_G, "LAB_SOAK")) or 0
local ONLY = rawget(_G, "LAB_ONLY") -- e.g. "c5" to run one configuration
local OUT = "agent_bridge/split_bow_crash_lab.json"
local T = { running = true, t0 = os.clock(), log = {}, phase = "setup", frames = 0, cfgs = {}, ver = S.VERSION }
_G.SBC = T
local function now() return os.clock() - T.t0 end
local function note(s) T.log[#T.log + 1] = string.format("%.1f %s", now(), s) end
local function dump() pcall(json.dump_file, OUT, { ver = T.ver, phase = T.phase, t = now(), log = T.log, cfgs = T.cfgs, err = T.err, running = T.running, who = T.who }) end
local cmd_n = 0
local function cmd(t)
    cmd_n = cmd_n + 1
    t.id = string.format("sbc%d_%d", math.floor(T.t0 * 10), cmd_n)
    pcall(json.dump_file, "DPC_cmd.json", t)
    note("cmd " .. tostring(t.cmd))
end

-- the party's Archer
local bow
for _, e in ipairs(S.get_party() or {}) do if e.job == 2 and not bow then bow = e.idx end end
if not bow then return "not started: no Archer in the party" end

-- settings touched (put back at the end)
local KEYS = { "split_bow_face", "split_bow_point", "split_bow_native", "split_enemy_bars_p1" }
T.orig = { split = SS.cfg.enabled, aim_frame_on = SS.cfg.aim_frame_on }
for _, k in ipairs(KEYS) do T.orig[k] = cfg[k] end
local function restore()
    for _, k in ipairs(KEYS) do cfg[k] = T.orig[k] end
    SS.cfg.aim_frame_on = T.orig.aim_frame_on
    SS.cfg.enabled = T.orig.split
end
local CFGS = {
    { "c0", { split_bow_face = false, split_bow_point = false, split_enemy_bars_p1 = false }, false },
    { "c1", { split_bow_face = true, split_bow_point = false, split_enemy_bars_p1 = false }, false },
    { "c2", { split_bow_face = true, split_bow_point = false, split_enemy_bars_p1 = true }, false },
    { "c3", { split_bow_face = true, split_bow_point = true, split_bow_native = true, split_enemy_bars_p1 = true }, false },
    { "c4", { split_bow_face = true, split_bow_point = true, split_bow_native = false, split_enemy_bars_p1 = true }, false },
    { "c5", { split_bow_face = true, split_bow_point = true, split_bow_native = false, split_enemy_bars_p1 = true }, true },
}

-- injection into the played pawn's pad path (player 2's character is the main played pawn in classic co-op)
local inj
local pad_orig = coop.pad_input
coop.pad_input = function(...)
    local j = inj
    if j and T.running then
        local sb, sx, sy = S.pad_buttons, S.pad_stick_x, S.pad_stick_y
        S.pad_buttons = j.b or 0
        S.pad_stick_x, S.pad_stick_y = j.lx or 0.0, j.ly or 0.0
        local r = { pcall(pad_orig, ...) }
        S.pad_buttons, S.pad_stick_x, S.pad_stick_y = sb, sx, sy
        if not r[1] then error(r[2]) end
        return table.unpack(r, 2)
    end
    return pad_orig(...)
end
local function uninstall() coop.pad_input = pad_orig; inj = nil end
local function mask(names)
    local pv = R.pad_values and R.pad_values() or {}
    local m = 0
    for _, n in ipairs(names or {}) do m = m | (pv[n] or 0) end
    return m
end
-- one 2.4 s cycle: aim 0.2-1.4 s, strafe right then left while aiming, release (arrow), rest
local function cycle_input(tc)
    local t = tc % 2.4
    if t < 0.2 then return { b = 0 } end
    if t < 0.7 then return { b = mask({ "RTrigTop" }), lx = 1.0, ly = 0.0 } end
    if t < 1.2 then return { b = mask({ "RTrigTop" }), lx = -1.0, ly = 0.0 } end
    if t < 1.4 then return { b = mask({ "RTrigTop" }) } end
    return { b = 0 }
end

local function counters()
    local function cp(t) local o = {}; for k, v in pairs(t or {}) do if type(v) ~= "table" then o[k] = v end end; return o end
    return { sbf = cp(R.sbf), sb = cp(R.sb), sbn = cp(R.sbn), eb_err = R.eb and R.eb.err, eb_n = R.eb and R.eb.n,
        split = SS.active, guard_level = SS.guard and SS.guard.level, guard_steps = SS.guard and SS.guard.steps,
        ss_errors = SS.st and SS.st.errors, halted = SS.halted }
end

local plan, t = {}, 0.5
local function at(dt, fn) t = t + dt; plan[#plan + 1] = { t = t, fn = fn } end
at(0.0, function() SS.cfg.enabled = true; for _, k in ipairs(KEYS) do cfg[k] = false end; SS.cfg.aim_frame_on = false end)
at(0.5, function() T.phase = "coop"; cmd({ cmd = "coop", on = true, idx = bow }) end)
at(8.0, function()
    T.who = { split = SS.active, played = state.active, job = state.pawn_job }
    note("split " .. tostring(SS.active) .. ", played job " .. tostring(state.pawn_job))
end)
at(0.5, function() T.phase = "enemies"; cmd({ cmd = "spawn", enemy = 1, count = 2, dist = 12.0, angle = 0, still = false, tough = true }) end)
at(3.0, function() end)
for _, c in ipairs(CFGS) do
    if not ONLY or ONLY == c[1] then
        at(0.5, function()
            for k, v in pairs(c[2]) do cfg[k] = v end
            SS.cfg.aim_frame_on = c[3]
            T.phase = c[1]
            T.cur = { id = c[1], set = c[2], aim_frame = c[3], n = 0, dt_sum = 0, dt_worst = 0, gpu_n = 0, gpu_sum = 0, gpu_worst = 0,
                shots = 0, t_start = now() }
            T.cfgs[#T.cfgs + 1] = T.cur
            T.cyc0 = now()
            dump() -- the phase is on disk before anything of it runs
        end)
        at(SECS, function()
            inj = nil
            local c2 = T.cur
            c2.frame_ms = c2.n > 0 and c2.dt_sum / c2.n * 1000 or nil
            c2.gpu_avg = c2.gpu_n > 0 and c2.gpu_sum / c2.gpu_n or nil
            c2.counters = counters()
            c2.done = true
            T.cur = nil
            note(c[1] .. " done")
            dump()
        end)
        at(1.5, function() end) -- let the last arrow land
    end
end
if SOAK > 0 then
    at(0.5, function()
        for k, v in pairs(CFGS[3][2]) do cfg[k] = v end
        SS.cfg.aim_frame_on = false
        T.phase = "soak"
        T.cur = { id = "soak", n = 0, dt_sum = 0, dt_worst = 0, gpu_n = 0, gpu_sum = 0, gpu_worst = 0, shots = 0, t_start = now() }
        T.cfgs[#T.cfgs + 1] = T.cur
        T.cyc0 = now()
        dump()
    end)
    for i = 1, math.floor(SOAK / 60) do
        at(60, function() cmd({ cmd = "spawn", enemy = 1, count = 2, dist = 12.0, angle = 0, still = false, tough = true }); T.cur.counters = counters() end)
    end
    at(1.0, function() inj = nil; T.cur.done = true; T.cur = nil end)
end
at(0.5, function() T.phase = "end"; inj = nil; cmd({ cmd = "despawn" }) end)
at(2.0, function() cmd({ cmd = "coop", on = false }) end)
at(3.0, function()
    uninstall()
    restore()
    T.phase = "done"
    T.running = false
    note("settings put back")
    dump()
end)
T.plan_len = t

local next_i, last_clock = 1, os.clock()
re.on_pre_application_entry("LateUpdateBehavior", function()
    if not T.running then return end
    local ok, err = pcall(function()
        T.frames = T.frames + 1
        local clk = os.clock()
        local dt = clk - last_clock
        last_clock = clk
        local tn = now()
        while plan[next_i] and tn >= plan[next_i].t do
            local f = plan[next_i].fn
            next_i = next_i + 1
            local okf, ef = pcall(f)
            if not okf then note("step error: " .. tostring(ef)) end
        end
        local c = T.cur
        if c then
            inj = cycle_input(tn - (T.cyc0 or tn))
            c.n = c.n + 1; c.dt_sum = c.dt_sum + dt; if dt > c.dt_worst then c.dt_worst = dt end
            local n = rawget(_G, "DPC_SPLIT_NATIVE")
            if n then
                local okg, l = pcall(n.gpu_ms)
                if okg and l then c.gpu_n = c.gpu_n + 1; c.gpu_sum = c.gpu_sum + l; if l > c.gpu_worst then c.gpu_worst = l end end
            end
            local up = ""
            pcall(function() local _, x = R.node_names(state.pawn_chara); up = tostring(x or "") end)
            local shooting = up:find("Shoot", 1, true) ~= nil
            if shooting and not T.was_shoot then c.shots = c.shots + 1 end
            T.was_shoot = shooting
        end
    end)
    if not ok then T.err = tostring(err); note("frame error: " .. tostring(err)) end
end)

local last_dump = 0
re.on_frame(function()
    if T.dumped_final then return end
    if os.clock() - last_dump > 0.5 or not T.running then
        last_dump = os.clock()
        dump()
        if not T.running then T.dumped_final = true end
    end
end)
return string.format("started: %.0f s, Archer party idx %s", T.plan_len, tostring(bow))
