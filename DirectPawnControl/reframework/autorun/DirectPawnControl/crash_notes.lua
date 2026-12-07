-- crash_notes.lua: crash notes for any REFramework mod. https://github.com/tnutz/reframework-crash-notes Version 0.1.0. Licence: MIT No Attribution (LICENSE): copy it into your mod, change anything, no credit needed.

--
-- What it does, only while the player has it turned on (off by default):
--   * keeps a small session file in reframework/data (<id>_crash_notes.json) so the next start can tell whether the
--     last session ended cleanly;
--   * writes a line into REFramework's own log whenever your mod's state changes (notes:set) or something happens
--     (notes:event). REFramework writes each log line to disk at once, so the lines survive a crash or a freeze.
--     The lines read on their own ("[trail] f=<frame> <id> state possessing=Rook"); a reader such as DD2 Mod Doctor
--     can also turn them into a plain-language account;
--   * after a session that probably crashed, shows one line on screen for 20 s and puts three buttons at the top of
--     your settings (notes:draw_settings): record more detail, "it wasn't a crash", stop asking.
-- It adds no hooks. To tell a quit from a crash it asks two questions once a second: is a menu open, is the game in
-- play. For Dragon's Dogma 2 it knows the answers (app.GuiManager, app.MainFlowManager); for another game pass your
-- own functions as opts.menu_open / opts.in_play, or nothing (then only your risky keys decide).
--
-- Telling a crash from a deliberate quit (Alt + F4 after saving, closing from the title screen): an unclean ending
-- counts as a crash only if one of your "risky" keys was set when the session ended (notes:set("possessing", ...)),
-- no menu was open and the game was in play. Anything else stays silent. Two "it wasn't a crash" answers turn the
-- notice off by themselves.
--
-- Use:
--   local CrashNotes = require("MyMod.crash_notes")
--   local notes = CrashNotes.new({ id = "mymod", name = "My Mod", version = VERSION,
--                                  enabled = function() return cfg.crash_notes end, risky = { "possessing" } })
--   notes:set("possessing", pawn_name)      -- when it starts; notes:set("possessing", nil) when it ends
--   notes:event("ferrystone: released")     -- one-off moments
--   notes:close("title")                    -- a clean end you know about (return to title); Reset Scripts is automatic
--   notes:draw_settings()                   -- at the top of your settings window
--   if notes.detail then ... end            -- the player asked for more detail: log more of your own

local M = { VERSION = "0.1.0", PREFIX = "[trail]" }
M.__index = M

local CLOCK = os.clock
local function now() return os.time() end

local function copy(t)
    local o = {}
    for k, v in pairs(t or {}) do o[k] = v end
    return o
end

local function str(v)
    if v == nil then return "nil" end
    if type(v) == "number" and v == math.floor(v) then return string.format("%d", v) end
    return tostring(v):gsub("[%c]", " "):sub(1, 80)
end

function M.new(o)
    assert(type(o) == "table" and type(o.id) == "string" and o.id:match("^[%w_]+$"), "crash_notes: id must be letters, digits or _")
    local self = setmetatable({}, M)
    self.id, self.name, self.version = o.id, o.name or o.id, o.version
    self.file = o.file or (o.id .. "_crash_notes.json")
    self.enabled_opt = o.enabled
    self.notice_on = o.notice ~= false
    self.risky = {}
    for _, k in ipairs(o.risky or {}) do self.risky[k] = true end
    self.detail_sessions = o.detail_sessions or 3
    self.menu_open = o.menu_open or M.dd2_menu_open
    self.in_play = o.in_play or M.dd2_in_play
    self.frame, self.started_run = 0, false
    self.detail = false
    self.recent = nil          -- the last probable crash, while the player has not answered
    self.notice_until = 0
    self.probe_off, self.probe_fail = {}, {}
    self.poll_t, self.beat_t, self.last_frame_t = 0, 0, nil
    re.on_frame(function() self:tick() end)
    re.on_script_reset(function() self:close("reset") end)
    -- experiment: does REFramework save its config (and call this) when the game quits? If so, a quit is recognised.
    if re.on_config_save then re.on_config_save(function() self:note_config_save() end) end
    return self
end

function M:enabled()
    local e = self.enabled_opt
    if type(e) == "function" then
        local ok, v = pcall(e)
        return ok and v == true
    end
    return e == true
end

function M:log(msg)
    pcall(log.info, string.format("%s f=%d %s %s", M.PREFIX, self.frame, self.id, msg))
end

function M:write()
    if not self.sess then return end
    pcall(json.dump_file, self.file, { prefs = self.prefs, session = self.sess })
end

-- what the last session's ending looks like: "clean", "quit" or "crash"
function M.classify(prev, risky)
    if type(prev) ~= "table" or prev.open ~= true then return "clean", "closed normally" end
    local keys, any = prev.keys or {}, nil
    for k, v in pairs(keys) do
        if v ~= nil and v ~= false and (next(risky) == nil or risky[k]) then any = k break end
    end
    if not any then return "quit", "nothing risky was going on" end
    if prev.menu then return "quit", "a menu was open" end
    if prev.in_game == false then return "quit", "the game was not in play (title or loading)" end
    if prev.config_save and prev.last_seen and prev.config_save > prev.last_seen then return "quit", "REFramework saved its settings at the end" end
    return "crash", any .. " was set"
end

function M:start()
    self.started_run = true
    local d = nil
    pcall(function() d = json.load_file(self.file) end)
    d = type(d) == "table" and d or {}
    self.prefs = type(d.prefs) == "table" and d.prefs or {}
    local P = self.prefs
    if P.ask == nil then P.ask = true end
    P.not_crash = tonumber(P.not_crash) or 0
    P.detail_left = tonumber(P.detail_left) or 0
    P.crashes = type(P.crashes) == "table" and P.crashes or {}
    local prev = d.session
    local verdict, why = M.classify(prev, self.risky)
    self.verdict, self.verdict_why = verdict, why
    if verdict == "crash" then
        local rec = { at = prev.last_seen or prev.started, version = prev.version, keys = copy(prev.keys), minutes = prev.started and prev.last_seen and math.floor((prev.last_seen - prev.started) / 60) or nil }
        table.insert(P.crashes, 1, rec)
        while #P.crashes > 5 do table.remove(P.crashes) end
        if P.ask then
            self.recent = rec
            if self.notice_on then self.notice_until = CLOCK() + 20 end
        end
    elseif P.detail_left > 0 then
        P.detail_left = P.detail_left - 1   -- more detail runs out after a few sessions without a crash
    end
    self.detail = P.detail_left > 0
    self.sess = { open = true, started = now(), last_seen = now(), version = self.version, keys = {}, menu = false, in_game = nil }
    self:write()
    local parts = {}
    if prev and prev.open == true then for k, v in pairs(prev.keys or {}) do parts[#parts + 1] = k .. "=" .. str(v) end end
    table.sort(parts)
    self:log(string.format("start v=%s previous=%s (%s)%s%s", str(self.version), verdict, why, #parts > 0 and " last state: " or "", table.concat(parts, " ")))
end

function M:set(key, value)
    if not self.sess then return end
    if self.sess.keys[key] == value then return end
    self.sess.keys[key] = value
    self.sess.last_seen = now()
    self:write()
    self:log("state " .. key .. "=" .. str(value))
end

function M:event(text)
    if not self.sess then return end
    self:log("event " .. str(text):sub(1, 160))
end

function M:close(why)
    if not self.sess or not self.sess.open then return end
    self.sess.open = false
    self.sess.closed = why or "closed"
    self.sess.last_seen = now()
    self:write()
    self:log("close " .. (why or "closed"))
end

function M:note_config_save()
    if not self.sess or not self.sess.open then return end
    self.sess.config_save = now() + 1   -- "after the last heartbeat" even within the same second
    self:write()
end

function M:probe(name, fn)
    if self.probe_off[name] then return nil end
    local ok, v = pcall(fn)
    if ok then return v end
    self.probe_fail[name] = (self.probe_fail[name] or 0) + 1
    if self.probe_fail[name] >= 5 then
        self.probe_off[name] = true
        self:log("probe " .. name .. " switched off: " .. str(v))
    end
    return nil
end

-- Dragon's Dogma 2 answers; nil = "can't tell right now"
function M.dd2_menu_open()
    local gm = sdk.get_managed_singleton("app.GuiManager")
    if gm then return gm:call("get_IsPausedGUINoLock") == true end
end
function M.dd2_in_play()
    local mf = sdk.get_managed_singleton("app.MainFlowManager")
    if mf then return mf:call("get_IsInGamePhase") == true end
end

function M:poll()
    local menu = self.menu_open and self:probe("menu", self.menu_open)
    local ing = self.in_play and self:probe("in_game", self.in_play)
    local changed = false
    if menu ~= nil and menu ~= self.sess.menu then
        self.sess.menu = menu; changed = true
        if self.detail then self:log("menu " .. (menu and "open" or "closed")) end
    end
    if ing ~= nil and ing ~= self.sess.in_game then
        self.sess.in_game = ing; changed = true
        self:log("in_game " .. tostring(ing))
    end
    if changed then self:write() end
end

function M:tick()
    self.frame = self.frame + 1
    local on = self:enabled()
    if not on then
        if self.sess and self.sess.open then self:close("turned off") end
        self.sess, self.started_run = nil, false
        return
    end
    if not self.started_run then self:start() end
    local t = CLOCK()
    if self.detail and self.last_frame_t then
        local ms = (t - self.last_frame_t) * 1000
        if ms >= 250 and ms < 60000 and self.frame > 600 then self:log(string.format("long frame %d ms", math.floor(ms))) end
    end
    self.last_frame_t = t
    if t >= self.poll_t then
        self.poll_t = t + 1
        self:poll()
    end
    if t >= self.beat_t then
        self.beat_t = t + 60
        self.sess.last_seen = now()
        self:write()
        if self.detail then self:log("alive") end
    end
    if self.recent and t < self.notice_until and imgui and imgui.begin_window then
        pcall(function()
            if imgui.begin_window(self.id .. "_crash_notice", nil, (1 << 0) | (1 << 1) | (1 << 3) | (1 << 6) | (1 << 9)) then
                imgui.text(self.name .. ": the game may have crashed last time. Options at the top of its settings (REFramework menu).")
                imgui.end_window()
            end
        end)
    end
end

function M:notice_text()
    if self.recent and CLOCK() < self.notice_until then
        return self.name .. ": the game may have crashed last time. Options at the top of its settings (REFramework menu)."
    end
end

-- answers, for hosts that draw their own buttons
function M:record_detail()
    self.prefs.detail_left = self.detail_sessions + 1   -- this session plus the next ones
    self.detail, self.recent = true, nil
    self:write()
    self:log("detail on for " .. self.detail_sessions .. " more sessions")
end

function M:not_a_crash()
    local P = self.prefs
    P.not_crash = P.not_crash + 1
    if P.crashes[1] then P.crashes[1].not_crash = true end
    if P.not_crash >= 2 then P.ask = false end
    self.recent = nil
    self:write()
end

function M:stop_asking()
    self.prefs.ask = false
    self.recent = nil
    self:write()
end

function M:draw_settings()
    if not self.sess or not imgui then return end
    local P = self.prefs
    if self.recent then
        local r = self.recent
        local when = r.at and os.date("%Y-%m-%d %H:%M", r.at) or "last time"
        local head = "The game may have crashed (" .. when .. ")."
        if imgui.text_colored then imgui.text_colored(head, 0xFF4080FF) else imgui.text(head) end
        imgui.text("If it happens again, a bug report with REFramework's log will say what was going on.")
        if imgui.button("Record more detail for the next " .. self.detail_sessions .. " sessions") then self:record_detail() end
        if imgui.button("It wasn't a crash (I closed the game)") then self:not_a_crash() end
        imgui.same_line()
        if imgui.button("Stop asking") then self:stop_asking() end
        imgui.separator()
    elseif self.detail then
        imgui.text("Recording more detail for bug reports (" .. P.detail_left .. " more sessions).")
        imgui.same_line()
        if imgui.button("Stop") then P.detail_left = 0; self.detail = false; self:write() end
    end
    local c, v = imgui.checkbox("Tell me after a possible crash", P.ask)
    if c then
        P.ask = v
        if v then P.not_crash = 0 end
        self:write()
    end
end

return M
