-- Direct Pawn Control: co-op: players 3 and up (R.np), player 2's Arisen, the co-op tick.
-- Part of DirectPawnControl.lua, which loads the files in this folder in order (this one is 20 of 26).
-- Never run on its own: REFramework only runs the files directly in reframework/autorun.
local S = require("DirectPawnControl/shared")
local dev_error, cfg, R, log_msg, same_obj, call = S.dev_error, S.cfg, S.R, S.log_msg, S.same_obj, S.call
local JOB_NAMES, get_job, get_skills, get_party, state = S.JOB_NAMES, S.get_job, S.get_skills, S.get_party, S.state
local brain, coop, brain_pos, brain_alive = S.brain, S.coop, S.brain_pos, S.brain_alive
local coop_pad_values, coop_write_status = S.coop_pad_values, S.coop_write_status

-- ------------------------------------------------------------------------------- players 3 and up (0.9.172)
-- Each extra player is a slot shaped like R.s2 (same start / stop / tick / drive code, the slot passed in) with its
-- own claimed controller. Design: claude/dpc-coop-n.md. Joins with L3 + R3 held 1.5 s on an unclaimed controller
-- while co-op runs on two controllers; the take-control combination goes to the next free pawn; L3 + R3 held 3 s
-- leaves. The Arisen's driver has one place beside player 1's (seat 2): a player 3+ who wants him trades seats with
-- whoever is there (R.np_take_arisen, 0.9.180-dev51).
R.np = { slots = {}, log = {}, pool = {} }
-- the characters players 3+ can take: the party (an extra-pawn mod that grows the party is included by the game's own
-- list) and characters other mods offer through DPC_API.add_character (index 100 and up)
R.party_all = function()
    local out = get_party()
    for i, h in ipairs(R.np.pool) do
        if not h.gone and h.chara then
            local ok, e = pcall(function()
                local ch = h.chara
                if not sdk.is_managed_object(ch) then return nil end
                local hu = call(ch, "get_Human")
                local job = get_job(hu, ch)
                return { idx = 100 + i, chara = ch, human = hu, pawn = nil, name = h.name or ("Character " .. i),
                    job = job, job_name = JOB_NAMES[job] or ("Job#" .. tostring(job)), skills = get_skills(hu, job), from_mod = h.mod }
            end)
            if ok and e then out[#out + 1] = e end
        end
    end
    return out
end
R.np_event = function(t)
    local L = R.np.log
    L[#L + 1] = string.format("%.2f %s", os.clock(), t)
    if #L > 30 then table.remove(L, 1) end
end
-- 0.9.180-dev21: a pawn that leaves the party renumbers the rest (test_gone.py: pawn 1 went; pawn 2 became 1 while
-- player 2 still held her as 2, and player 4 was given her as well). The holders' numbers are read again by character.
R.idx_sync = function()
    local now_idx = {}
    for _, e in ipairs(R.party_all()) do
        pcall(function() now_idx[e.chara:get_address()] = e.idx end)
    end
    local moved = {}
    local function upd(h, key, ch)
        local n = ch and now_idx[ch:get_address()]
        if n and h[key] ~= n then
            if h[key] ~= nil then moved[h[key]] = n end
            h[key] = n
        end
    end
    if state.active then upd(state, "pawn_idx", state.pawn_chara) end
    if R.s2.active then upd(R.s2, "idx", R.s2.chara) end
    for _, sl in pairs(R.np.slots) do if sl.active then upd(sl, "idx", sl.chara) end end
    if next(moved) then
        if coop.active and moved[coop.pawn_idx] then coop.pawn_idx = moved[coop.pawn_idx] end
        local c = R.cp and R.cp.char
        if c then for i = 1, 2 do if moved[c[i]] then c[i] = moved[c[i]] end end end
        R.np_event("party renumbered")
    end
end
-- who plays pawn idx (any player but the slot given): a player number, or nil
R.held_by = function(idx, except)
    if idx == nil then return nil end
    pcall(R.idx_sync)
    if state.active and state.pawn_idx == idx then
        return (coop.active and not (R.cp and R.cp.on and R.cp.arisen_side == 2)) and 2 or 1
    end
    if R.s2.active and R.s2.idx == idx and except ~= R.s2 then return 2 end
    for n, sl in pairs(R.np.slots) do
        if sl.active and sl.idx == idx and sl ~= except then return n end
    end
    return nil
end
R.np_sel = function(a) -- the action selector address belongs to an extra player's pawn?
    for _, sl in pairs(R.np.slots) do if sl.active and a == (sl.sel_addr or -1) then return true end end
    return false
end
R.np_claimed = function(a)
    for n, sl in pairs(R.np.slots) do if sl.dev == a then return n end end
    return nil
end
R.np_count = function() local n = 0; for _ in pairs(R.np.slots) do n = n + 1 end; return n end
-- the first free pawn after "from" in party order (wrapping), nil if none
R.np_free_pawn = function(from, self)
    local round = {}
    for _, e in ipairs(R.party_all()) do
        if not R.held_by(e.idx, self) and R.cr_ok(e.chara) then round[#round + 1] = e.idx end
    end
    table.sort(round)
    if #round == 0 then return nil end
    if from == nil then return round[1] end
    for _, v in ipairs(round) do if v > from then return v end end
    return round[1]
end
R.np_join = function(d)
    local c = R.cp
    local n = 3
    while R.np.slots[n] do n = n + 1 end
    if n > (cfg.coop_max_players or 8) then
        R.note = { text = "Co-op: " .. (n - 1) .. " players already", t_end = os.clock() + 3.0 }
        return false
    end
    local idx = R.np_free_pawn(nil, nil)
    if not idx and R.np_arisen_free() then -- dev51: every pawn is played, the Arisen is not
        local sn = { player = n, dev = d:get_address(), active = false, hooked = true, latch = {}, errors = 0, frames = 0 }
        R.np.slots[n] = sn
        local who = R.person(n)
        if R.np_take_arisen(n) then
            log_msg("Co-op: player " .. who .. " joined on the Arisen")
            if R.api_fire then pcall(R.api_fire, "player_join", { player = R.seat_of(who), name = "the Arisen" }) end
            return true
        end
        R.np.slots[n] = nil
    end
    if not idx then
        R.note = { text = "Co-op: no free character for player " .. R.person(n), t_end = os.clock() + 3.0 }
        return false
    end
    local sl = { player = n, dev = d:get_address(), active = false, hooked = true, latch = {}, errors = 0, frames = 0 }
    R.np.slots[n] = sl
    if not R.s2_start(idx, sl) then
        R.np.slots[n] = nil
        R.note = { text = "Co-op: player " .. R.person(n) .. " could not take a character", t_end = os.clock() + 3.0 }
        return false
    end
    sl.wait_release = true
    R.np_event(string.format("player %d joined (%X) on %s", R.person(n), sl.dev & 0xFFFFFF, tostring(sl.name)))
    R.note = { text = "Co-op: player " .. R.person(n) .. " joined, plays " .. tostring(sl.name), t_end = os.clock() + 4.0 }
    log_msg("Co-op: player " .. R.person(n) .. " joined on " .. tostring(sl.name))
    if R.api_fire then pcall(R.api_fire, "player_join", { player = n, name = sl.name }) end
    pcall(coop_write_status)
    return true
end
R.np_leave = function(n, why)
    local sl = R.np.slots[n]
    if not sl then return end
    if sl.active and why ~= "script reset" then
        local g = R.pglow[n]
        if g and g.kept then pcall(R.cine_glow, g.chara, g.name, false) end
        R.pglow[n] = nil
        R.leave_glow(sl.chara) -- dev38: show who left
    end
    if sl.active then pcall(R.s2_stop, why or "left", sl) end
    if why == "held L3 + R3" then R.tp.left_dev = sl.dev end
    R.np.slots[n] = nil
    R.np_event("player " .. R.person(n) .. " left (" .. tostring(why) .. ")")
    log_msg("Co-op: player " .. R.person(n) .. " left (" .. tostring(why) .. ")")
    if R.api_fire then pcall(R.api_fire, "player_leave", { player = n, reason = tostring(why or "") }) end
    pcall(coop_write_status)
end
R.np_end = function(why)
    for n in pairs(R.np.slots) do R.np_leave(n, why) end
end
-- 0.9.180-dev51: the Arisen is nobody's: players 1 and 2 are both on pawns
R.np_arisen_free = function()
    local c = R.cp
    return c.on and not c.busy and cfg.coop_any and c.mode == "pawns" and not c.ar2 and state.active and R.s2.active
        and type(c.char[1]) == "number" and type(c.char[2]) == "number"
        and state.arisen_chara ~= nil and R.cr_ok(state.arisen_chara) and true or false
end
-- seat 2's controller, whichever side of R.tp it is on (as R.cp_dev answers it)
R.seat2_dev_set = function(dev)
    local t, c = R.tp, R.cp
    if c.mode ~= "pawns" and c.arisen_side == 2 then t.p1 = dev else t.p2 = dev end
    t.p1v, t.p2v, t.p1_prevb = nil, nil, nil
    pcall(json.dump_file, "DPC_two_pads.json", { p1 = t.p1, p2 = t.p2 })
end
-- the person in seat n (3+) takes the Arisen: they trade seats with the person in seat 2, who keeps their own pawn
R.np_take_arisen = function(n)
    local sl, c = R.np.slots[n], R.cp
    if not (sl and sl.dev and R.np_arisen_free()) then return false end
    local dev2 = R.cp_dev(2)
    if type(dev2) ~= "number" then return false end -- one controller: there is nobody to trade with
    -- anyone leaning or sitting stands up first, before anything moves
    if R.unlean_defer({ { chara = state.arisen_chara, name = "the Arisen" }, { chara = state.pawn_chara, name = state.pawn_name },
        { chara = R.s2.chara, name = R.s2.name }, { chara = sl.chara, name = sl.name } },
        function() R.np_take_arisen(n) end, "Player " .. R.person(n) .. " take-over") then return true end
    local a, y, x = c.char[1], R.s2.idx, sl.active and sl.idx or nil
    if sl.active then R.s2_stop("next character", sl) end
    R.s2_stop("seat change")
    local dev3 = sl.dev
    R.seat2_dev_set(dev3)
    sl.dev = dev2
    R.seats_swap(2, n)
    sl.pad, sl.pad_cam, sl.pad_lost, sl.await, sl.lost = nil, nil, nil, nil, nil
    sl.latch, sl.fa, sl.pin, sl.part_sd = {}, nil, nil, nil
    R.down_trade = true -- dev60: whoever is down stays with their player through the trade (cleared below and each frame)
    local ok = R.cp_apply({ [1] = a, [2] = "arisen" }, R.cp_label(2) .. " takes the Arisen") and c.on and c.char[2] == "arisen"
    if not c.on then return false end -- the session ended (nothing could be set up)
    if not ok then
        R.seat2_dev_set(dev2)
        sl.dev = dev3
        R.seats_swap(2, n)
        if not R.s2.active and c.char[2] ~= "arisen" then pcall(R.s2_start, y) end
        if x then pcall(R.s2_start, x, sl) end
        sl.wait_release = true
        R.np_event(R.cp_label(n) .. " could not take the Arisen")
        pcall(coop_write_status)
        return false
    end
    if not R.s2_start(y, sl) then
        local f = R.np_free_pawn(nil, sl)
        if f then R.s2_start(f, sl) end
    end
    sl.wait_release = true
    R.note = { text = R.cp_label(2) .. ": the Arisen", t_end = os.clock() + 3.0 }
    R.np_event(string.format("%s takes the Arisen (trades seats with %s, on %s)", R.cp_label(2), R.cp_label(n), tostring(sl.name)))
    log_msg(string.format("Co-op: player %d plays the Arisen, player %d stays on %s", R.person(2), R.person(n), tostring(sl.name)))
    pcall(coop_write_status)
    return true
end
-- the person in seat 2 is not player 2 and leaves: someone of seats 3+ moves up, co-op goes on. false = nobody to move up, or
-- it is player 2 (who ends co-op, as always)
R.seat2_leave = function(why)
    local c = R.cp
    if not c.on or c.busy or R.person(2) == 2 then return false end
    local n
    for k, sl in pairs(R.np.slots) do if sl.dev and (not n or R.person(k) < R.person(n)) then n = k end end
    if not n then return false end
    local sl, who = R.np.slots[n], R.person(2)
    R.tp.left_dev = R.cp_dev(2)
    local y = sl.active and sl.idx or R.np_free_pawn(nil, sl)
    if not y then return false end
    if sl.active then R.s2_stop("seat change", sl) end
    R.np.slots[n] = nil
    R.seat2_dev_set(sl.dev)
    R.seats_swap(2, n)
    R.np_event("player " .. who .. " left (" .. tostring(why) .. "), " .. R.cp_label(2) .. " moves up")
    log_msg("Co-op: player " .. who .. " left (" .. tostring(why) .. ")")
    R.cp_apply({ [1] = c.char[1], [2] = y }, "player " .. who .. " left")
    R.note = { text = "Co-op: player " .. who .. " left", t_end = os.clock() + 3.0 }
    if R.api_fire then pcall(R.api_fire, "player_leave", { player = R.seat_of(who), reason = tostring(why or "") }) end
    pcall(coop_write_status)
    return true
end
R.np_next = function(n)
    local sl = R.np.slots[n]
    if not sl then return false end
    local nxt = R.np_free_pawn(sl.idx, sl)
    -- dev51: the Arisen comes after the last pawn, as for players 1 and 2
    if (nxt == nil or sl.idx == nil or nxt <= sl.idx) and R.np_arisen_free() and R.np_take_arisen(n) then return true end
    if not R.cp.on or R.np.slots[n] ~= sl then return false end
    if nxt == nil or nxt == sl.idx then
        R.note = { text = R.cp_label(n) .. ": nobody else to take", t_end = os.clock() + 2.0 }
        return false
    end
    local was = sl.idx
    pcall(R.s2_stop, "next character", sl)
    if not R.s2_start(nxt, sl) then
        pcall(R.s2_start, was, sl) -- back to the one before
        return false
    end
    sl.wait_release = true
    R.note = { text = R.cp_label(n) .. ": " .. tostring(sl.name), t_end = os.clock() + 3.0 }
    R.np_event("player " .. R.person(n) .. " -> " .. tostring(sl.name))
    pcall(coop_write_status)
    return true
end
-- 0.9.180-dev21: a jump far away (bal9.py: 180 m; a ferrystone is the same kind of move) makes the game build the pawns
-- again: the old character is gone, the pawn is back a moment later. Player 2 is picked up again by DPC's restart;
-- players 3+ were left with nobody. Their own pawn is looked for, by name, and after 6 s any free one.
R.np_await = function(sl, now)
    local w = sl.await
    if not w or now < w.next then return end
    w.next = now + 0.5
    if now > w.t0 + 60.0 then sl.await = nil; return end
    local pick
    for _, e in ipairs(R.party_all()) do
        if e.name == w.name and not R.held_by(e.idx, sl) and R.cr_ok(e.chara) and not R.chara_gone(e.chara) then pick = e.idx end
    end
    if not pick and now > w.t0 + 6.0 then pick = R.np_free_pawn(nil, sl) end
    if not pick and now > w.t0 + 6.0 and R.np_take_arisen(sl.player) then sl.await = nil; return end -- dev60: only the Arisen is free
    if pick and R.s2_start(pick, sl) then
        sl.await, sl.wait_release = nil, true
        R.np_event("player " .. R.person(sl.player) .. " has a character again: " .. tostring(sl.name))
        log_msg("Co-op: player " .. R.person(sl.player) .. " plays " .. tostring(sl.name) .. " again (the game had rebuilt the pawn)")
        pcall(coop_write_status)
    end
end
-- once a frame from R.cp_tick (co-op on): controllers, joins of a lost controller, each slot's tick
R.np_tick = function()
    R.down_trade = nil
    if not next(R.np.slots) then return end
    local devs = R.tp_devs()
    local by = {}
    for _, d in ipairs(devs) do by[d:get_address()] = d end
    local now = os.clock()
    local lost = {}
    for n, sl in pairs(R.np.slots) do
        local d = sl.dev and by[sl.dev]
        if d then
            local okr, v = pcall(R.tp_read, d)
            v = okr and v or { b = 0, lx = 0.0, ly = 0.0, rx = 0.0, ry = 0.0 }
            if sl.wait_release then
                if v.b == 0 then sl.wait_release = nil end
                v = { b = 0, lx = v.lx, ly = v.ly, rx = v.rx, ry = v.ry }
            end
            sl.pad, sl.pad_lost = v, nil
            -- dev41: R.s2_tick consumes sl.pad (sets it nil), so the camera, which runs later in the frame, never saw
            -- players 3+'s sticks (reported: the cameras of players 3 and 4 did nothing; bridge: sl.pad nil on both). Kept here.
            sl.pad_cam = { b = v.b or 0, lx = v.lx or 0.0, ly = v.ly or 0.0, rx = v.rx or 0.0, ry = v.ry or 0.0 } -- raw (np_aim takes R3 out of v)
            if sl.active then pcall(R.np_aim, sl, now) end
            -- dev101: while this player picks parts (R3 held, or his stick not yet back at centre), his stick is not the camera
            if R.part_blocked and R.part_blocked(sl.part_sd) then sl.pad_cam.rx, sl.pad_cam.ry = 0.0, 0.0 end
        else
            sl.pad, sl.pad_cam = { b = 0, lx = 0.0, ly = 0.0 }, nil
            if not sl.pad_lost then
                sl.pad_lost = now
                R.np_event("player " .. R.person(n) .. "'s controller went away")
                R.note = { text = "Co-op: player " .. R.person(n) .. "'s controller went away - press a button on it when it is back", t_end = now + 4.0 }
            end
            lost[#lost + 1] = sl
        end
        if sl.active then
            R.s2_tick(sl)
            if not sl.active and R.np.slots[n] then
                -- the pawn went down: the next free one, or the player waits without a character
                local why = sl.lost or "lost"
                sl.lost = nil
                local nxt = (why ~= "cutscene" and why ~= "pawn gone") and R.np_free_pawn(sl.idx, sl) or nil
                if why == "pawn gone" then
                    sl.await = { name = sl.name, t0 = now, next = now + 0.5 }
                    R.np_event("player " .. n .. ": pawn gone, waiting for " .. tostring(sl.name))
                elseif not (nxt and R.s2_start(nxt, sl)) then
                    R.np_event("player " .. n .. ": no character (" .. why .. ")")
                    R.note = { text = "Co-op: player " .. R.person(n) .. " has no character - press the take-control combination", t_end = now + 3.0 }
                end
            end
        else
            -- no character: the take-control combination looks for a free one
            local raw = sl.pad and sl.pad.b or 0
            local tm = R.take_mask and R.take_mask() or 0
            if tm ~= 0 and (raw & tm) == tm and ((sl.take_prev or 0) & tm) ~= tm then
                local nxt = R.np_free_pawn(nil, sl)
                if nxt and R.s2_start(nxt, sl) then sl.wait_release = true
                elseif not nxt then R.np_take_arisen(n) end -- dev51
            end
            sl.take_prev = raw
            if sl.active then sl.await = nil else R.np_await(sl, now) end
        end
    end
    -- a controller that is back under a new address: the oldest lost slot takes the first unclaimed controller used
    -- (after players 1 and 2's own recovery in R.tp_tick)
    if #lost > 0 and not R.tp.keep then
        table.sort(lost, function(a, b) return (a.pad_lost or 0) < (b.pad_lost or 0) end)
        for _, d in ipairs(devs) do
            local a = d:get_address()
            if a ~= R.tp.p1 and a ~= R.tp.p2 and not R.np_claimed(a) then
                local okr, v = pcall(R.tp_read, d)
                if okr and v and R.tp_used(v) then
                    local sl = table.remove(lost, 1)
                    sl.dev, sl.pad_lost, sl.wait_release = a, nil, true
                    R.np_event(string.format("player %d's controller is back (%X)", sl.player, a & 0xFFFFFF))
                    R.note = { text = "Co-op: player " .. R.person(sl.player) .. "'s controller is back", t_end = now + 3.0 }
                    if #lost == 0 then break end
                end
            end
        end
    end
end
-- 0.9.172-dev36: players 3+ aim like player 2: a quick right-stick flick keeps the next enemy on that side, R3 lets
-- go (back to the automatic target). R3 is taken out of their buttons, as for player 2.
R.np_side = function(sl, dir)
    local px, _, pz = brain_pos(sl.chara)
    if not px then return nil end
    local vc = R.view_cam(sl.chara) -- dev115: camera-based side order (draw.world_to_screen can answer nothing here)
    local cx = 0.0
    -- dev118 (flick lab: two fast flicks went from the old target, or the wrong way): the current target is the one a
    -- flick just kept (sl.pin); sl.tgt only catches up on the slot's next target tick (0.1 s)
    local cur = sl.pin or sl.tgt
    if cur and not brain_alive(cur) then cur = sl.tgt end
    if cur then
        local x, y, z = brain_pos(cur)
        cx = R.view_x(vc, x, y, z) or 0.0
    end
    local items = {}
    local em = sdk.get_managed_singleton("app.EnemyManager")
    local arr = em and call(em, "getAllEnemies")
    local n = arr and call(arr, "get_Count") or 0
    for i = 0, n - 1 do
        local ok, e = pcall(function() return arr[i]:get_field("_Chara") end)
        if ok and e and brain_alive(e) and not (cur and same_obj(e, cur)) then
            local ex, ey, ez = brain_pos(e)
            if ex and (ex - px) ^ 2 + (ez - pz) ^ 2 <= 45.0 ^ 2 then
                local sx = R.view_x(vc, ex, ey, ez)
                if sx then items[#items + 1] = { e = e, sx = sx } end
            end
        end
    end
    return R.side_pick(items, cx, dir, "P" .. tostring(sl.player))
end
R.np_aim = function(sl, now)
    local p = sl.pad
    if not (p and cfg.coop_aim) then return end
    if R.own_view_aim() then sl.pin, sl.r3_prev, sl.r3_t = nil, false, nil; if sl.part_sd then sl.part_sd.hold = nil end; return end -- dev54
    local pv = coop_pad_values()
    local r3, l3 = pv.RStickPush or 0x2000, pv.LStickPush or 0x1000
    local b = p.b or 0
    if (b & l3) ~= 0 then sl.r3_prev, sl.r3_t = false, nil; return end -- L3 + R3: join / leave / take, left alone
    local down = (b & r3) ~= 0
    -- dev101, every player can pick parts: R3 held + right stick picks the target's parts, as
    -- for player 1 and the classic pawn (R.part_input, a part state per player); a short R3 tap with no pick toggles
    -- keep (keep the current target / back to automatic). Player 2's pawn in both-pawns co-op comes here too.
    local sd = R.part_sd_of(sl)
    local cur = sl.pin or sl.tgt
    if cur and not brain_alive(cur) then cur = nil end
    local used = cfg.coop_aim_parts ~= false and R.part_input(sd, down, p.rx or 0.0, p.ry or 0.0, cur) or false
    if down and not sl.r3_prev then sl.r3_t = now end
    if not down and sl.r3_prev and sl.r3_t and now - sl.r3_t < 0.4 and not used then
        if sl.pin then
            sl.pin, sl.tgt_next = nil, 0
            R.ta_note("Player " .. R.person(sl.player or 0) .. ": automatic target")
        elseif sl.tgt and brain_alive(sl.tgt) then
            sl.pin, sl.tgt_next = sl.tgt, 0
            R.ta_note("Player " .. R.person(sl.player or 0) .. ": target kept")
        end
    end
    sl.r3_prev = down
    p.b = b & ~r3
    sl.fa = sl.fa or {}
    sl.fa.who = "P" .. tostring(sl.player) -- dev111: R.flick_log
    if down or R.part_blocked(sd) then return end -- picking parts: no flicks, the target stays
    local d = R.flick_step(sl.fa, p.rx or 0.0, p.ry or 0.0, now)
    -- dev118: a flick that found nothing it could place is tried again for up to 0.3 s
    if not d and sl.fl_retry and now < (sl.fl_retry_until or 0) then d = sl.fl_retry end
    sl.fl_retry = nil
    if d then
        local e = R.np_side(sl, d)
        if e then sl.pin, sl.tgt_next = e, 0; R.ta_note("Player " .. R.person(sl.player) .. ": target kept (R3 lets go)")
        elseif (R.side_last_n or 0) == 0 then
            sl.fl_retry, sl.fl_retry_until = d, sl.fl_retry_until and sl.fl_retry_until > now and sl.fl_retry_until or now + 0.3
        end
    end
end
-- the played characters of players 3+, in player order (for R.players, sound, the camera)
R.np_charas = function()
    local out = {}
    local ns = {}
    for n in pairs(R.np.slots) do ns[#ns + 1] = n end
    table.sort(ns)
    for _, n in ipairs(ns) do
        local sl = R.np.slots[n]
        if sl.active and sl.chara then out[#out + 1] = { player = n, chara = sl.chara, idx = sl.idx, name = sl.name } end
    end
    return out
end

-- once a frame from the main tick, before it returns for "nobody possessed"
-- 0.9.171: player 2 on the Arisen (both-pawns arrangement, c.ar2): player 2's controller (R.s2.pad, filled by
-- R.cp_pad_route) through the co-op pad map with the Arisen's vocation and skills, handed to the brain as its
-- scripted input. The camera's right stick stays player 1's.
R.ar2_tick = function()
    local c = R.cp
    local now = os.clock()
    local p = R.s2.pad or { b = 0, lx = 0.0, ly = 0.0 }
    R.s2.pad = nil
    local raw = p.b or 0
    local tm = R.take_mask and R.take_mask() or 0
    if c.ar2_take_prev == nil then c.ar2_take_prev = raw end
    if tm ~= 0 and (raw & tm) == tm and (c.ar2_take_prev & tm) ~= tm and not R.cap and R.cp_quiet_ok() then
        c.ar2_take_prev = raw
        R.ar2_src = nil
        R.cp_next(2)
        return
    end
    c.ar2_take_prev = raw
    local pv = coop_pad_values()
    local leave = (pv.LStickPush or 0x1000) | (pv.RStickPush or 0x2000)
    -- 0.9.182-dev1: R3 alone is the target's on one screen (R.ta_p1_tick), as for every pawn (R.np_aim)
    if cfg.coop_aim and not R.own_view_aim() and (raw & (pv.LStickPush or 0x1000)) == 0 then p.b = raw & ~(pv.RStickPush or 0x2000) end
    if (raw & leave) == leave then
        c.ar2_leave_t = c.ar2_leave_t or now
        if now - c.ar2_leave_t >= 3.0 then
            c.ar2_leave_t = nil
            R.ar2_src = nil
            if R.seat2_leave("held L3 + R3") then return end
            R.note = { text = "Co-op: player 2 left", t_end = now + 3.0 }
            R.cp_end("player 2 held L3 + R3")
            return
        end
    else
        c.ar2_leave_t = nil
    end
    local job, sk = brain.job, brain.skills
    if not job then
        pcall(function()
            local cm = sdk.get_managed_singleton("app.CharacterManager")
            if not cm then return end
            local ar = cm:call("get_ManualPlayer")
            local hu = ar and ar:call("get_Human")
            job = get_job(hu, ar)
            sk = get_skills(hu, job)
        end)
    end
    c.ar2_latch = c.ar2_latch or {}
    local okp, on, ax, ay, mag = pcall(R.s2_pad_input, p, job, sk, c.ar2_latch)
    if not okp then
        c.ar2_err = tostring(on)
        dev_error("co-op P2 Arisen input", on)
        on, ax, ay, mag = 0, 0.0, 0.0, 0.0
    end
    mag = mag or 0.0
    if R.view_turn then ax, ay = R.view_rot(state.arisen_chara, ax or 0.0, ay or 0.0, true) end -- 1.3: into his processor
    local sx, sy = 0.0, 0.0
    if mag > 0.001 then sx, sy = (ax or 0.0) / mag, (ay or 0.0) / mag end
    R.ar2_src = { want = on or 0, sx = sx, sy = sy, mag = mag, until_t = now + 0.25, label = "player 2" }
    if state.arisen_chara then
        pcall(R.qi_pad, c, raw, state.arisen_chara, "player 2, the Arisen")
        -- dev55 (reported: player 3 on the Arisen could not start a high five): the pad map has no orders in it and the game reads only player 1's side, so
        -- the D-pad of whoever plays the Arisen here gave none at all. The same as on a pawn, in the Arisen's name.
        c.ar2_do = c.ar2_do or {}
        pcall(R.dord, c.ar2_do, raw, state.arisen_chara, "player " .. tostring(R.person(2)) .. ", the Arisen")
        if R.ar2_view then pcall(R.card_refresh, R.ar2_view, state.arisen_chara, raw) end
    end
    c.ar2_frames = (c.ar2_frames or 0) + 1
    -- 0.9.172: what player 2's bars and skill list show (the Arisen's), refreshed 5 times a second
    local v = R.ar2_view or {}
    R.ar2_view = v
    v.active = true
    if now - (v.bars_t or 0) > 0.2 then
        pcall(function()
            local cm = sdk.get_managed_singleton("app.CharacterManager")
            local ar = cm and cm:call("get_ManualPlayer")
            if not ar then return end
            local hu = ar:call("get_Human")
            v.job = job or get_job(hu, ar)
            v.skills = sk or get_skills(hu, v.job)
            if not v.name then v.name = R.cp_char_name and R.cp_char_name("arisen") or "the Arisen" end
            local sm = ar:call("get_StaminaManager")
            local mx = sm and sm:call("get_MaxValue") or 0
            if mx > 0 then v.st = math.max(0.0, math.min(1.0, (sm:call("get_RemainingAmount") or 0) / mx)) end
            local hit = ar:call("get_Hit")
            local omx = hit and hit:call("get_OriginalMaxHp") or 0
            if omx > 0 then v.hp = math.max(0.0, math.min(1.0, (hit:call("get_Hp") or 0) / omx)) end
            R.states_read(v, ar) -- dev65
            v.bars_t = now
        end)
    end
end

R.cp_tick = function()
    local c = R.cp
    if not c.on then
        if R.s2.active then R.s2_stop("no co-op") end
        if next(R.np.slots) then R.np_end("no co-op") end
        return
    end
    if c.busy then return end
    local oknp, enp = pcall(R.np_tick)
    if not oknp then R.np.err = tostring(enp); dev_error("co-op extra players", enp) end
    pcall(R.cp_release_check)
    if c.mode == "classic" then
        if not coop.active then R.cp_end("co-op ended") return end
        if not R.cp_two() then c.kb = true elseif c.kb then c.kb = false end
        if state.active and c.char[c.arisen_side == 1 and 2 or 1] ~= state.pawn_idx then
            c.char[c.arisen_side == 1 and 2 or 1] = state.pawn_idx
            pcall(R.cp_names)
            pcall(coop_write_status)
        end
        -- the Arisen side's own take-control combination (two controllers: his controller; one: F6, below)
        if not c.kb then
            local v = R.tp.p1v
            local b = v and v.b or 0
            local tm = R.take_mask and R.take_mask() or 0
            local prev = c.ar_prevb or 0
            c.ar_prevb = b
            if cfg.coop_any and tm ~= 0 and (b & tm) == tm and (prev & tm) ~= tm and not R.cap and R.cp_quiet_ok() then R.cp_next(c.arisen_side) end
        end
        return
    end
    -- both on pawns. 0.9.179-dev6: "one controller or two" follows the controllers here too (it was fixed at the
    -- session start: a Ctrl + F6 start stayed "one controller" after player 2 claimed his)
    c.kb = not R.cp_two()
    if not state.active then
        local why = tostring(R.cp_last_rel or "")
        if why:find("loading") or why:find("cutscene") or why:find("teardown") or why:find("script") or why:find("arisen died") then
            R.cp_end(why)
        elseif R.s2.active then
            R.cp_apply({ [1] = "arisen", [2] = R.s2.idx }, "P1 back to the Arisen (" .. why .. ")")
        else
            R.cp_end(why)
        end
        return
    end
    c.char[1] = state.pawn_idx
    if c.ar2 then R.ar2_tick() return end
    if not R.s2.active then
        -- player 2's pawn went down / into a cutscene: the next free character for player 2, else end
        local why = R.s2.lost or "lost"
        R.s2.lost = nil
        if why == "cutscene" then R.cp_end("cutscene") return end
        R.note = { text = R.cp_label(2) .. "'s pawn is down", t_end = os.clock() + 3.0 }
        local nxt
        for _, e in ipairs(get_party()) do
            if e.idx ~= state.pawn_idx and R.cr_ok(e.chara) and (not nxt or e.idx < nxt) then nxt = e.idx end
        end
        if nxt then
            R.cp_apply({ [1] = state.pawn_idx, [2] = nxt }, "P2's pawn " .. why)
        elseif cfg.coop_any then -- 0.9.179-dev6: one controller too
            R.cp_apply({ [1] = state.pawn_idx, [2] = "arisen" }, "P2's pawn " .. why)
        else
            R.cp_end("P2's pawn " .. why)
        end
        return
    end
    R.s2_tick()
end

-- the world went away (loading): nothing of the session survives it
R.cp_world_lost = function()
    if R.s2.active then pcall(R.s2_stop, "loading") end
    pcall(R.np_end, "loading")
    if R.cp.on then R.cp.busy = false; R.cp_end("loading") end
end

-- 0.9.172: players 3+'s bars, stacked above player 2's place, one row per player
re.on_frame(function()
    if not (R.np and next(R.np.slots) and cfg.coop_stamina_bar) then return end
    if R.hud_hidden and R.hud_hidden() then return end
    pcall(function()
        local hx, hy, hw, hh = R.hud_rect()
        local w = hw * 0.12 * (cfg.coop_stamina_width or 1.0)
        local h = math.max(2.0, (cfg.coop_bars_thick or 4.0) * hh / 2160.0)
        local al = math.floor(255 * math.max(0.15, math.min(1.0, cfg.coop_bars_alpha or 0.65)))
        local function col(rgb, f) return (math.floor(al * (f or 1.0)) << 24) | rgb end
        local row = 0
        local ns = {}
        for n in pairs(R.np.slots) do ns[#ns + 1] = n end
        table.sort(ns)
        for _, n in ipairs(ns) do
            local sl = R.np.slots[n]
            -- players 3, 5, 7 ... on the left, 4, 6, 8 ... on the right of player 2's bars
            local side = (n % 2 == 1) and -1 or 1
            local x = hx + hw * (cfg.coop_stamina_hud_x or 0.5) - w * 0.5 + side * (w + hw * 0.1)
            local y = hy + hh * (cfg.coop_stamina_hud_y or 0.9) - math.floor((n - 3) / 2) * hh * 0.05
            local ty = y - math.max(16.0, hh * 0.02)
            local label = R.cp_label(n) .. "  " .. (sl.active and tostring(sl.name or "") or "(no character)") .. (sl.pad_lost and "  - controller lost" or "")
            local cards = cfg.coop_player_card ~= false and cfg.coop_skill_palette -- dev22: the card has the name and the bars
            if not cards or not sl.active or sl.pad_lost then draw.text(label, x, ty, col(sl.pad_lost and 0x5555FF or 0xD8D8D8)) end
            if sl.active and cfg.coop_skill_palette and cfg.coop_np_palette ~= false and R.palette_draw then
                -- left-side players' lists grow to the left of their bars, right-side ones to the right
                local px = (side < 0) and (x + w) or x
                pcall(R.palette_draw, sl, n, "DirectPawnControl_SkillHUD_P" .. n, px, ty - hh * 0.005, (side < 0) and 1.0 or 0.0)
            end
            if sl.active and sl.st and not cards then
                local gap = h + math.max(2.0, hh * 0.003)
                if sl.hp then
                    draw.filled_rect(x, y, w, h, col(0x000000, 0.55))
                    draw.filled_rect(x, y, w * sl.hp, h, col(0x60A878))
                    y = y + gap
                end
                draw.filled_rect(x, y, w, h, col(0x000000, 0.55))
                draw.filled_rect(x, y, w * sl.st, h, col(0x50B4D2))
            end
            row = row + 1
        end
    end)
end)

-- P2's bars in the both-pawns arrangement (classic co-op draws its own); 0.9.172: also with player 2 on the Arisen
re.on_frame(function()
    local s = R.s2
    if R.cp.on and R.cp.ar2 and R.ar2_view then s = R.ar2_view end
    if not (s.active and R.cp_pawns() and cfg.coop_stamina_bar) then return end
    if R.hud_hidden and R.hud_hidden() then return end
    if not s.st or os.clock() - (s.bars_t or 0) > 0.6 then return end
    local card = cfg.coop_player_card ~= false and cfg.coop_skill_palette
    if not card then pcall(function()
        local hx, hy, hw, hh = R.hud_rect()
        local w = hw * 0.16 * (cfg.coop_stamina_width or 1.0)
        local h = math.max(2.0, (cfg.coop_bars_thick or 4.0) * hh / 2160.0)
        local x = hx + hw * (cfg.coop_stamina_hud_x or 0.5) - w * 0.5
        local y = hy + hh * (cfg.coop_stamina_hud_y or 0.9)
        local al = math.floor(255 * math.max(0.15, math.min(1.0, cfg.coop_bars_alpha or 0.65)))
        local function col(rgb, f) return (math.floor(al * (f or 1.0)) << 24) | rgb end
        local gap = h + math.max(2.0, hh * 0.003)
        local ty = y - math.max(16.0, hh * 0.02)
        if s.hp then
            draw.filled_rect(x, y, w, h, col(0x000000, 0.55))
            draw.filled_rect(x, y, w * s.hp, h, col(0x60A878))
            y = y + gap
        end
        draw.filled_rect(x, y, w, h, col(0x000000, 0.55))
        draw.filled_rect(x, y, w * s.st, h, col(0x50B4D2))
        draw.text(R.cp_label(2) .. "  " .. tostring(s.name or ""), x, ty, col(0xD8D8D8))
    end) end
    -- player 2's skill list, the classic co-op palette's look and place (controller buttons only)
    if cfg.coop_skill_palette then
        pcall(function()
            local hx, hy, hw, hh = R.hud_rect()
            local wx, wy = hx + hw * (cfg.coop_palette_left or 0.60), hy + hh * (cfg.coop_palette_bottom or 0.93)
            R.palette_draw(s, 2, "DirectPawnControl_SkillHUD_P2", wx, wy, 0.0)
        end)
    end
end)

-- 0.9.179-dev24/25's chant hook (R.ar2_aim) is gone in dev27: DPC Split Screen now turns the camera angle every
-- processor reads (stick, chant, aim) for the character's own player (processor_angles).
