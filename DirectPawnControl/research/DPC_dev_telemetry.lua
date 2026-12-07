-- DPC dev telemetry (developer install only, never shipped; used in pre-release sessions). Read-only: every 0.25 s it samples DPC / Split Screen / HUD state and keeps
-- the lines that changed; every 5 s it writes the session to reframework/data/dpc_telemetry_<start>.json
-- (last 4000 lines). Survives nothing it touches: it only reads. Put it in reframework/autorun next to DPC.

local T = { start = os.time(), lines = {}, last = {}, t_sample = 0, t_save = 0, n = 0 }
_G.DPC_TELEMETRY = T
local OUT = "dpc_telemetry_" .. T.start .. ".json"

local function safe(f) local ok, v = pcall(f); if ok then return v end; return "?" end

local function sample()
    local D = _G.DPC_dbg
    local R = D and D.R
    local S = _G.DPC_SplitScreen
    local A = _G.DPC_API
    local B = safe(function() return require("DirectPawnControl/shared").brain end)
    local s = {}
    s.ver = safe(function() return (A and A.dpc_version or "-") .. " / split " .. tostring(S and S.version) end)
    s.split = safe(function() return S and (S.active and "SPLIT" or "one view") or "-" end)
    s.who = safe(function()
        local c = R and R.cp
        if not (c and c.on) then return "co-op off, played " .. tostring(D.state and D.state.active and "pawn" or "-") end
        local function n(x) return x == "arisen" and "Arisen" or ("pawn " .. tostring(x)) end
        local t = {}
        for i = 1, 4 do if c.char[i] ~= nil then t[#t + 1] = "P" .. i .. " " .. n(c.char[i]) end end
        return table.concat(t, ", ") .. " (" .. tostring(c.mode) .. ")"
    end)
    s.kb = safe(function() local k = R.kbp1; return k and ("kb->P1 " .. tostring(k.on)) or "-" end)
    s.hud = safe(function()
        local gm = sdk.get_managed_singleton("app.GuiManager")
        local t = gm:get_field("HudHideTimer")
        return string.format("hidden %s timer %s wake %s", tostring(gm:call("get_IsHideHud")),
            tostring(t:get_field("_IsFinish")), tostring(R.hud_wake_n or 0))
    end)
    s.brain = safe(function()
        if type(B) ~= "table" or not B.on then return "off" end
        return string.format("%s %s %s", tostring(B.mode), tostring(B.aim_joint or "-"), tostring(B.skill_uses or 0))
    end)
    s.err = safe(function()
        local e = R and (R.last_error or R.err)
        return e and tostring(e):sub(1, 120) or "-"
    end)
    return s
end

-- Every frame while a played character of player 2+ chants or casts (and 1 s after): its view yaw (Split Screen's
-- camera), that player's right stick (DPC_API.view_axes), the character's facing, its action node. For a report that the camera keeps moving after the right stick is let go (player 2 on the Arisen, Flagration, 2026-12-02).

local chant_tail = {}
local function chant_trace(now)
    local D, S, A = _G.DPC_dbg, _G.DPC_SplitScreen, _G.DPC_API
    if not (D and S and S.active and A and A.player_of) then return end
    local R = D.R
    for p, ch in pairs(R.players()) do
        if p >= 2 then
            local okc, line = pcall(function()
                local ts = ch:get_field("<EachTempStatus>k__BackingField")
                local chant = ((ts:get_field("PrevData") or 0) >> 37) & 1
                local n1 = tostring(ch:call("get_ActionManager"):get_field("Fsm"):call("getCurrentNodeName(System.UInt32)", 1))
                local busy = chant == 1 or n1:find("Prepare", 1, true) or n1:find("Firestorm", 1, true) or n1:find("_CS", 1, true)
                if busy then chant_tail[p] = 60 elseif (chant_tail[p] or 0) > 0 then chant_tail[p] = chant_tail[p] - 1 else return nil end
                local tu = S.fn and S.fn.turn_for and S.fn.turn_for(ch)
                local va = S.main_angle and math.deg(S.main_angle + (tu or 0))
                local v = A.view_axes and A.view_axes(p) or {}
                return string.format("%.3f CHANT P%d c%d %s front %.1f view %s rx %.2f", now, p, chant,
                    n1:match("[^.]+$") or n1, ch:call("get_TargetFrontAngleDeg"), va and string.format("%.1f", va) or "-", v.rx or 0)
            end)
            if okc and line then
                T.lines[#T.lines + 1] = line
                if #T.lines > 4000 then table.remove(T.lines, 1) end
            end
        end
    end
end

re.on_frame(function()
    local now = os.clock()
    pcall(chant_trace, now)
    if now - T.t_sample >= 0.25 then
        T.t_sample = now
        local ok, s = pcall(sample)
        if ok then
            local changed = {}
            for k, v in pairs(s) do
                if T.last[k] ~= v then changed[#changed + 1] = k .. "=" .. tostring(v); T.last[k] = v end
            end
            if #changed > 0 then
                table.sort(changed)
                T.n = T.n + 1
                T.lines[#T.lines + 1] = string.format("%.2f %s", now, table.concat(changed, " | "))
                if #T.lines > 4000 then table.remove(T.lines, 1) end
            end
        end
    end
    if now - T.t_save >= 5 then
        T.t_save = now
        pcall(json.dump_file, OUT, { start = T.start, n = T.n, lines = T.lines })
    end
end)
