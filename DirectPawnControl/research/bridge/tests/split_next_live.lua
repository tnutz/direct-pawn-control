-- split_next_live.lua (Claude, 2026-12-09): hands-off live check of split-next (Split Screen 0.2.2-dev6, DPC
-- 0.9.180-dev1, DPCSplitNative.dll). Run through the agent bridge (eval of this file's text) while the game is in the
-- world, under a bench job that blocks saves. Read-only except: co-op on/off, two test goblins (tough, fighting), and the
-- four MPMR experiments (each value put back after 8 s and at the end).
-- Phases (T.phase, for screenshots taken from outside):
--   base     single view: plugin table, vram(), gpu_ms(), guard memory read, MPMR values, frame generation state
--   coop     co-op on pawn 0 (player 1 Arisen, player 2 pawn), split expected
--   enemies  two goblins spawned 9 m ahead, fighting; party pawns hit them -> the game's bars show (FlowNow 1)
--   e0..e3   MPMR experiments, 8 s each, GPU ms / VRAM recorded: e0 none, e1 RenderOutputID | player 2's view bit,
--            e2 OutOfViewStreaming on (radius 100), e3 ShadowLodUsingMainCamera off
--   end      goblins gone, co-op off, every value put back
-- Results: reframework/data/agent_bridge/split_next_live.json (_G.SNL).

local S = require("DirectPawnControl/shared")
local R = S.R
local SS = _G.DPC_SplitScreen
if not SS then return "needs DPC Split Screen" end
if _G.SNL and _G.SNL.running then return "already running" end
local OUT = "agent_bridge/split_next_live.json"
local T = { running = true, t0 = os.clock(), log = {}, phase = "base", frames = 0, reads = {}, exp = {}, samples = {} }
_G.SNL = T
local function now() return os.clock() - T.t0 end
local function note(s) T.log[#T.log + 1] = string.format("%.1f %s", now(), s) end
local cmd_n = 0
local function cmd(t)
    cmd_n = cmd_n + 1
    t.id = string.format("snl%d_%d", math.floor(T.t0 * 10), cmd_n)
    pcall(json.dump_file, "DPC_cmd.json", t)
    note("cmd " .. tostring(t.cmd))
end

local MP = sdk.find_type_definition("via.render.MPMR")
local function mp_get(n) local ok, v = pcall(function() return MP:get_method("get_" .. n):call(nil) end); if ok then return v end; return nil end
local function mp_set(n, v) local ok, e = pcall(function() MP:get_method("set_" .. n):call(nil, v) end); if not ok then note("set " .. n .. " failed: " .. tostring(e)) end; return ok end
local MP_NAMES = { "RenderOutputID", "ShadowLodUsingMainCamera", "OutOfViewStreaming", "OutOfViewStreamingBoundingRadius",
    "OutOfViewTextureStreaming", "CameraStreamerRunning", "CameraStreamerBoundingRadius", "LODBias", "LODScale", "LODResolution" }
local function mp_all() local t = {}; for _, n in ipairs(MP_NAMES) do t[n] = tostring(mp_get(n)) end; return t end
T.mp_orig = {
    RenderOutputID = mp_get("RenderOutputID"), OutOfViewStreaming = mp_get("OutOfViewStreaming"),
    OutOfViewStreamingBoundingRadius = mp_get("OutOfViewStreamingBoundingRadius"),
    ShadowLodUsingMainCamera = mp_get("ShadowLodUsingMainCamera"),
}
local function mp_restore()
    for n, v in pairs(T.mp_orig) do if v ~= nil then mp_set(n, v) end end
end

local function nat()
    local n = rawget(_G, "DPC_SPLIT_NATIVE")
    local r = { present = type(n) == "table", version = type(n) == "table" and n.version or nil }
    if r.present then
        local ok, b, u = pcall(n.vram); r.vram_ok, r.budget_gb, r.usage_gb = ok, b and b / 2 ^ 30, u and u / 2 ^ 30
        local ok2, l, a, w = pcall(n.gpu_ms); r.gpu_ok, r.gpu_last, r.gpu_avg, r.gpu_worst = ok2, l, a, w
    end
    return r
end
local function guard()
    local g = SS.guard or {}
    local v = (SS.fn and SS.fn.vram_read and SS.fn.vram_read()) or {}
    return { level = g.level, cap = g.cap, planned = g.planned, steps = g.steps, why = g.why, stopped = g.stopped,
        total_gb = v.total and v.total / 2 ^ 30, used_gb = v.used and v.used / 2 ^ 30, stream_gb = v.stream and v.stream / 2 ^ 30,
        menu_used = v.menu_used, menu_usable = v.menu_usable, menu_level = v.menu_level,
        os_budget_gb = v.os_budget and v.os_budget / 2 ^ 30, os_usage_gb = v.os_usage and v.os_usage / 2 ^ 30,
        room_gb = (SS.fn.vram_headroom and SS.fn.vram_headroom(v) or 0) / 2 ^ 30, gpu_avg = g.gpu_avg, gpu_trips = g.gpu_trips }
end
local function counters()
    local sp = SS.spfix or {}
    local eb = R.eb or {}
    local flow1 = 0
    for _, g in ipairs(eb.gauges or {}) do pcall(function() if g:get_field("FlowNow") == 1 then flow1 = flow1 + 1 end end) end
    local nv = 0
    for _ in pairs(SS.views.ex or {}) do nv = nv + 1 end
    return { split = SS.active, views = nv + (SS.active and 1 or 0), kind = SS.kind, suspended = SS.st and SS.st.suspended_by,
        spfix_n = sp.n, spfix_skip = sp.skip, spfix_bad = sp.bad, spfix_slot = sp.slot,
        eb_gauges = #(eb.gauges or {}), eb_flow1 = flow1, eb_list = #(eb.list or {}), eb_drawn = eb.n, eb_err = eb.err, eb_scans = eb.scans,
        fg_on = SS.fg and SS.fg.on, fg_held = SS.fg and SS.fg.held ~= nil, fg_n_obj = SS.fg and SS.fg.n_obj,
        halted = SS.halted, errors = SS.st and SS.st.errors }
end
local function read(tag)
    local r = { tag = tag, t = now(), native = nat(), guard = guard(), c = counters(), mp = mp_all() }
    T.reads[#T.reads + 1] = r
    note("read " .. tag)
end

T.saved = { split = SS.cfg.enabled }
SS.cfg.enabled = true
do
    local ar = sdk.get_managed_singleton("app.CharacterManager"):call("get_ManualPlayer")
    local p = ar:call("get_Transform"):call("get_Position")
    T.home = { p.x, p.y, p.z }
end

local plan, t = {}, 0.5
local function at(dt, fn) t = t + dt; plan[#plan + 1] = { t = t, fn = fn } end
at(0.0, function() read("base") end)
at(3.0, function() read("base+3") end)
at(0.5, function() T.phase = "coop"; cmd({ cmd = "coop", on = true, idx = 0 }) end)
at(6.0, function() read("coop+6") end)
at(0.5, function() T.phase = "enemies"; cmd({ cmd = "spawn", enemy = 1, count = 2, dist = 9.0, angle = 0, still = false, tough = true }) end)
for i = 1, 4 do at(5.0, function() read("enemies+" .. (5 * i)) end) end
local EXP = {
    { "e0", "none", function() end },
    { "e1", "RenderOutputID | player 2's view bit", function()
        local v2 = SS.views.ex and SS.views.ex[2]
        local bit = v2 and v2.out_id or 4
        local o = T.mp_orig.RenderOutputID or 1
        T.e1_value = (o | bit)
        mp_set("RenderOutputID", T.e1_value)
    end },
    { "e2", "OutOfViewStreaming on, radius 100", function() mp_set("OutOfViewStreaming", true); mp_set("OutOfViewStreamingBoundingRadius", 100.0) end },
    { "e3", "ShadowLodUsingMainCamera off", function() mp_set("ShadowLodUsingMainCamera", false) end },
}
for _, e in ipairs(EXP) do
    at(0.5, function()
        mp_restore()
        T.phase = e[1]
        T.cur = { id = e[1], what = e[2], n = 0, gpu_sum = 0, gpu_worst = 0, dt_sum = 0 }
        T.exp[#T.exp + 1] = T.cur
        local ok, err = pcall(e[3])
        T.cur.applied = ok and mp_all() or ("error: " .. tostring(err))
    end)
    at(8.0, function()
        local c = T.cur
        c.gpu_avg = c.n > 0 and c.gpu_sum / c.n or nil
        c.frame_ms = c.n > 0 and c.dt_sum / c.n * 1000 or nil
        c.native_end = nat()
        c.counters = counters()
        T.cur = nil
        mp_restore()
        note("experiment " .. e[1] .. " done")
    end)
end
at(0.5, function() T.phase = "end"; read("before end"); cmd({ cmd = "despawn" }) end)
at(2.0, function() cmd({ cmd = "coop", on = false }) end)
at(3.0, function()
    pcall(function()
        local ar = sdk.get_managed_singleton("app.CharacterManager"):call("get_ManualPlayer")
        local p = ar:call("get_Transform"):call("get_Position")
        local dx, dz = p.x - T.home[1], p.z - T.home[3]
        if dx * dx + dz * dz > 4 then ar:call("warp(via.vec3, app.CharacterWarpOption)", Vector3f.new(T.home[1], T.home[2] + 0.3, T.home[3]), nil); note("warped home") end
    end)
    mp_restore()
    SS.cfg.enabled = T.saved.split
    read("after")
    T.phase = "done"
    T.running = false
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
            local n = rawget(_G, "DPC_SPLIT_NATIVE")
            if n then
                local okg, l = pcall(n.gpu_ms)
                if okg and l then c.n = c.n + 1; c.gpu_sum = c.gpu_sum + l; if l > c.gpu_worst then c.gpu_worst = l end; c.dt_sum = c.dt_sum + dt end
            end
        end
    end)
    if not ok then T.err = tostring(err); note("frame error: " .. tostring(err)) end
end)

local last_dump = 0
re.on_frame(function()
    if T.dumped_final then return end
    if os.clock() - last_dump > 1.0 or not T.running then
        last_dump = os.clock()
        pcall(json.dump_file, OUT, { log = T.log, err = T.err, phase = T.phase, t = now(), plan_len = T.plan_len, reads = T.reads,
            exp = T.exp, e1_value = T.e1_value, mp_orig = { RenderOutputID = tostring(T.mp_orig.RenderOutputID),
            OutOfViewStreaming = tostring(T.mp_orig.OutOfViewStreaming), OutOfViewStreamingBoundingRadius = tostring(T.mp_orig.OutOfViewStreamingBoundingRadius),
            ShadowLodUsingMainCamera = tostring(T.mp_orig.ShadowLodUsingMainCamera) }, running = T.running })
        if not T.running then T.dumped_final = true end
    end
end)
return "started: " .. string.format("%.0f s", T.plan_len)
