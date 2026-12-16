-- Direct Pawn Control: pawn orders belong to the player who gives them (Come, Go, Help, Wait, high five, explore).
-- Part of DirectPawnControl.lua, which loads the files in its MODULES list in order.
-- Never run on its own: REFramework only runs the files directly in reframework/autorun.
local S = require("DirectPawnControl/shared")
local cfg, R, log_msg, call, state, coop = S.cfg, S.R, S.log_msg, S.call, S.state, S.coop
local same_obj, get_job, get_party = S.same_obj, S.get_job, S.get_party
local brain_pos, brain_facing, coop_pad_values = S.brain_pos, S.brain_facing, S.coop_pad_values

-- ----------------------------------------------------------------------------
-- 0.9.180-dev30 (reported: "To me" from a played pawn sent the pawns to the Arisen).
-- The game has one order controller and one player (CharacterManager.ManualPlayer, the Arisen). From the decompile:
--   * Come / Go / following: each pawn's own spot is worked out around the Arisen in app.Pawn.updateMoveTarget, which
--     hands it to app.Pawn.setFormationPosition(vec3). For the pawns nobody plays, that argument is moved to the same
--     place around the LEADER: the played character who gave the last Come / Go / Explore. An order from the Arisen
--     makes him the leader again (no leader = the game untouched). setFormationPosition's other callers (warps, dodging
--     an attack) are left alone, and so are the spots while Wait or Explore is on.
--   * Help: app.PawnHelpController.checkHelpPlayer(Pawn, Character, Human) is asked about the Arisen: the player who
--     called for help goes in as the argument, and a played pawn is never the one who helps.
--   * High five / Explore: PawnHighFiveController.orderHighFive (later, on a job thread) and PawnOrderController.
--     onEnterExplore (inside tryUpdatePawnOrder) read ManualPlayer once: he is the giver for the length of that one call,
--     always made on the main thread (the high five's is dropped where the game makes it and made again in R.ord_tick).
--     A played pawn the game picks for the high five is replaced by the nearest pawn nobody plays.
--   * Gestures: PlayerInputProcessor.processCommonCommand requests CommonCommandGo / Come / Wait / Help (+ _DrawWeapon)
--     on layer 1, from the character's own input. A co-op player's pawn never gets those inputs: requested here.
--   * The spoken reply: app.PLPartyTalkController.requestPawnTalk(lines, Character, ...) runs once a pawn for each order;
--     a played pawn's is dropped, and she counts as too far away to speak, for a few seconds after an order.
-- The hooks may run on the game's worker threads: they only look up addresses worked out in R.ord_tick.
-- ----------------------------------------------------------------------------

R.ORDER = { Come = 1, Go = 2, Help = 3, Wait = 4, HighFive = 5, Explore = 6 }
R.DORD = {
    { mask = "LUp", def = 0x1, order = 2, name = "Go", item = "RecoverHpItem", hold = 6, hold_name = "Explore" },
    { mask = "LDown", def = 0x2, order = 1, name = "Come", item = "RecoverStaminaItem", hold = 5, hold_name = "High five" },
    { mask = "LLeft", def = 0x4, order = 3, name = "Help" }, -- dev41: these two were swapped (the game: Help 0x4, Wait 0x8, read live)
    { mask = "LRight", def = 0x8, order = 4, name = "Wait", item = "Lantern" },
}
-- the gestures' node names and the game's hashes of them (murmur3 of the name; all eight found in DD2.exe 4.1)
R.ORD_GES = {
    [1] = { "CommonCommandCome", 0x792cf8be, 0x3bb3012e }, [2] = { "CommonCommandGo", 0x1b0f4829, 0x527f52fd },
    [3] = { "CommonCommandHelp", 0x632ea187, 0x951c53b5 }, [4] = { "CommonCommandWait", 0x1ed1a33e, 0x18c90c94 },
}
-- n: what worked, e: what failed (shown in the test log); move: pawn address -> its moved spot
R.ord = { n = {}, e = {}, inside = {}, ai = {}, played = {}, played_pawn = {}, played_ctrl = {}, buf = {}, last = {} }
local O = R.ord
local function bump(k) O.n[k] = (O.n[k] or 0) + 1 end
local function fail(k, e)
    O.e[k] = (O.e[k] or 0) + 1
    if O.e[k] == 1 then log_msg("Orders: " .. k .. " failed: " .. tostring(e)) end
end
local function num(p) return sdk.to_int64(p) end

R.dord_pc = function()
    local pc = R.dord_pc_obj
    if pc and sdk.is_managed_object(pc) then return pc end
    R.dord_pc_obj = nil
    local sm = sdk.get_native_singleton("via.SceneManager")
    local scene = sm and sdk.call_native_func(sm, sdk.find_type_definition("via.SceneManager"), "get_CurrentScene")
    local arr = scene and scene:call("findComponents(System.Type)", sdk.typeof("app.PawnOrderController"))
    local els = arr and arr.get_elements and arr:get_elements() or {}
    pc = els[1]
    if pc then pc:add_ref(); R.dord_pc_obj = pc end
    return pc
end

-- who is played, and which party pawns nobody plays (main thread)
R.ord_people = function()
    local played, pawns, ctrls, ai, others = {}, {}, {}, {}, false
    for _, ch in pairs(R.players()) do
        if ch then
            played[ch:get_address()] = true
            if not same_obj(ch, state.arisen_chara) then others = true end
        end
    end
    if others then
        for _, e in ipairs(get_party()) do
            if e.chara and e.pawn then
                if played[e.chara:get_address()] then
                    pawns[e.pawn:get_address()] = true
                    local c = call(e.pawn, "get_HighFiveController")
                    if c then ctrls[c:get_address()] = true end
                else ai[#ai + 1] = e end
            end
        end
    end
    O.played, O.played_pawn, O.played_ctrl, O.ai, O.others = played, pawns, ctrls, ai, others
    return others
end

-- the game's "who is the player" is this character for one call, on the main thread
R.ord_as = function(chara, fn)
    local cm = sdk.get_managed_singleton("app.CharacterManager")
    local old = cm and not R.mp_swapped and cm:get_field(R.MP_FIELD)
    if not old or same_obj(old, chara) then return pcall(fn) end
    cm:set_field(R.MP_FIELD, chara)
    R.mp_swapped = { cm = cm, old = old, key = "order" }
    local ok, res = pcall(fn)
    R.mp_swapped = nil
    cm:set_field(R.MP_FIELD, old)
    bump("as player")
    return ok, res
end

R.ord_gesture = function(chara, order)
    local g = R.ORD_GES[order]
    if not g or cfg.order_gesture == false then return "none" end
    local hu = call(chara, "get_Human")
    local sel = call(chara, "get_HumanActionSelector")
    if not (hu and sel) then return "no selector" end
    local drawn = call(chara, "get_IsDrawedWeapon") == true and get_job(hu, chara) ~= 4 -- the game's own exception: Thief
    local hash = drawn and g[3] or g[2]
    local am = call(chara, "get_ActionManager")
    local cur = am and (tonumber(am:call("getCurrentActionHash(System.UInt32)", 1)) or 0) & 0xFFFFFFFF or 0
    if cur == hash then return "already playing" end
    local busy = true
    for _, x in pairs(R.ORD_GES) do if cur == x[2] or cur == x[3] then busy = false end end
    if busy then
        local m = sdk.find_type_definition("app.HumanActionSelector"):get_method(
            "isEnableLivOrRolUpperBodyActionWithoutDrawWeapon(app.Character, app.Human, System.Boolean)")
        if m and m:call(nil, chara, hu, true) == false then return "busy" end
    end
    local name = g[1] .. (drawn and "_DrawWeapon" or "")
    sel:call("requestAction(System.String, System.UInt32)", name, 1)
    R.dord_watch = { am = am, hash = hash, t = os.clock() }
    return name
end
-- did the gesture really play? (counted for the tests; dropped after a second)
R.dord_watch_tick = function()
    local w = R.dord_watch
    if not w then return end
    if os.clock() - w.t > 1.0 then R.dord_watch = nil; bump("gesture not seen"); return end
    pcall(function()
        if ((tonumber(w.am:call("getCurrentActionHash(System.UInt32)", 1)) or 0) & 0xFFFFFFFF) == w.hash then
            R.dord_played = (R.dord_played or 0) + 1
            R.dord_watch = nil
        end
    end)
end

-- whose order the pawns are on. nil = the Arisen's (the game as it is)
R.ord_lead = function(chara, order)
    local giver = chara and not same_obj(chara, state.arisen_chara) and { chara = chara, human = call(chara, "get_Human") } or nil
    if order == 1 or order == 2 or order == 6 then
        O.lead = giver
        if giver then giver.order = order end
    elseif order == 3 then O.help = giver end
    O.quiet_until = os.clock() + 6.0
end

-- dev42, any player can start a high five and another player answers. The game only ever pairs a pawn with "the player": the pawn's own PawnHighFiveActionController
-- waits until he is within reach, then plays the move on both (update: requestAction on its Human and on its Target). When
-- the Arisen calls, a played pawn can be that pawn. So when a player's pawn calls with another player close by, it is the
-- same pairing: the caller is the pawn, the other one is "the player" for that call, and answers. A player has to be
-- within 5 m (nobody walks them over).
-- dev43 (reported: player 2's pawn could not high five pawns nobody plays): with the party close together the other player won
-- nearly every time. Pawns and players count alike now, and the one the caller faces comes first (behind = three times as far).

R.ord_reach = function(chara, dx, dz, d)
    local a = brain_facing(chara) - math.atan(dx, dz)
    return (d + 0.5) * (1 + 2 * math.abs((a + math.pi) % (2 * math.pi) - math.pi) / math.pi)
end
R.ord_mate = function(chara, x, y, z, ai_d)
    if not x or same_obj(chara, state.arisen_chara) then return nil end -- the Arisen's call is the game's own
    local giver
    for _, e in ipairs(get_party()) do
        if e.pawn and same_obj(e.chara, chara) then giver = { chara = chara, human = call(chara, "get_Human"), ctrl = call(e.pawn, "get_HighFiveController"), pawn = e.pawn } end
    end
    if not (giver and giver.human and giver.ctrl) then return nil end
    -- dev78 (reported: player 1's D-pad hold seemed to do nothing; tested live): the game starts the move at StartLength, 1.5 m. A pawn walks there, a
    -- player does not: from 1.8 m nothing came of it. With a pawn around who can come, only a player within reach is the partner.
    local reach = ai_d and 1.5 or 5.0
    local best, bd
    local around = R.players()
    around.arisen = state.arisen_chara -- dev44: also while nobody plays him: the game's own partner for a pawn
    for _, ch in pairs(around) do
        if ch and not same_obj(ch, chara) and call(ch, "get_IsDead") ~= true then
            local ex, ey, ez = brain_pos(ch)
            local d = ex and math.sqrt((ex - x) ^ 2 + (ez - z) ^ 2)
            if d and d <= reach and math.abs(ey - y) < 2.0 then
                d = R.ord_reach(chara, ex - x, ez - z, d)
                if not bd or d < bd then best, bd = ch, d end
            end
        end
    end
    if not best or (ai_d and bd > ai_d) then return nil end
    return { giver = giver, chara = best }
end

-- one order from one player's character. opt.native_gesture: the game plays the gesture itself
R.ord_give = function(chara, order, who, opt)
    local now = os.clock()
    if not chara then return "no character" end
    if order == 5 and R.regroup then -- dev39: far from the others a hold down takes them back (nobody to high five out there)
        local okr, took = pcall(R.regroup, chara, false)
        if okr and took then return "regroup" end
    end
    local l = O.last
    if l.order == order and l.addr == chara:get_address() and now - l.t < 0.3 then return "repeat" end
    O.last = { order = order, addr = chara:get_address(), t = now }
    local okp, pc = pcall(R.dord_pc)
    if not okp then return "lookup error " .. tostring(pc) end
    if not pc then return "no order controller" end
    R.order_hook()
    R.ord_hooks()
    pcall(R.ord_people)
    if order == 5 then
        local x, y, z = brain_pos(chara)
        local best, bd
        for _, e in ipairs(O.ai) do
            local ex, _, ez = brain_pos(e.chara)
            local d = x and ex and math.sqrt((ex - x) ^ 2 + (ez - z) ^ 2)
            if d and d < 30.0 then
                d = R.ord_reach(chara, ex - x, ez - z, d)
                if not bd or d < bd then best, bd = e, d end
            end
        end
        local mate = R.ord_mate(chara, x, y, z, bd)
        O.hf_next = not same_obj(chara, state.arisen_chara) and cfg.order_around ~= false and { t = now, chara = chara, used = {}, sub = best and { chara = best.chara, human = best.human, ctrl = call(best.pawn, "get_HighFiveController") } or nil }
        if O.hf_next and mate then O.hf_next.sub, O.hf_next.mate = mate.giver, mate.chara end
        -- dev55: the Arisen's own call from another player's D-pad: the game pairs him up itself (played pawns too). Only a second call
        -- while the first still stands, which the game ignores, is made here (R.ord_tick)
        if same_obj(chara, state.arisen_chara) and cfg.order_around ~= false then O.hf_next = { t = now, chara = chara, used = {}, own = true } end
    end
    R.ord_bypass = true
    local function go() return pc:call("tryUpdatePawnOrder(app.PawnOrderController.PawnOrder)", order) end
    local ok, res
    if order == 6 and cfg.order_around ~= false then ok, res = R.ord_as(chara, go) else ok, res = pcall(go) end
    R.ord_bypass = false
    if not ok then fail("order " .. order, res); return "error " .. tostring(res) end
    bump("order " .. order)
    R.ord_lead(chara, order)
    local oka, ea = pcall(R.ar_order, chara, order)
    if not oka then fail("the Arisen", ea) end
    O.by = opt and opt.card and { addr = chara:get_address(), order = order, t = now } or nil -- dev41: whose D-pad words light up
    if not (opt and opt.native_gesture) then
        local okg, g = pcall(R.ord_gesture, chara, order)
        O.ges = g
        if not okg then fail("gesture", g) end
    end
    return tostring(res)
end

-- dev44 (the tester, player 1 on a pawn with keyboard and mouse: no high five): the holds were only read from a
-- controller's D-pad. On the keys the press gave its order at once and a hold was nothing more. Now as on the D-pad, and as the
-- game does it for the Arisen: To me / Go count on release, held they are the high five / Explore. trg: this frame's presses.
R.ord_keys = function(c, trg, on)
    if cfg.order_holds == false then R.ord_kh = nil; return trg end
    local now, h = os.clock(), R.ord_kh
    if h and now - h.seen > 0.3 then h = nil; R.ord_kh = nil end -- left over from before (a menu, another character)
    for k, hold in pairs({ come = 5, go = 6 }) do
        local f = c[k]
        if f and (trg & f) ~= 0 then
            if (on & f) == 0 then return trg end -- down and up within one frame: a tap
            trg = trg & ~f
            if h and h.f ~= f and not h.fired then trg = trg | h.f end -- the other one was still down: it was a tap
            h = { f = f, hold = hold, t = now, seen = now }
            R.ord_kh = h
        end
    end
    if not h then return trg end
    h.seen = now
    if (on & h.f) == 0 then
        R.ord_kh = nil
        return h.fired and trg or trg | h.f
    end
    if not h.fired and now - h.t >= (cfg.pad_hold_s or 0.5) then
        h.fired = true
        R.ord_give(state.pawn_chara, h.hold, "player 1")
    end
    return trg
end

-- dev45, an Arisen nobody plays answers "To me" like a pawn: the game's order goes
-- to the pawns only, and the mod's Arisen always followed player 1's pawn. While nobody plays him, To me from any player on a
-- pawn makes him come: he leaves the fight he is in, runs up to the caller and follows that one from then on (brain.lua,
-- follow.lua). Wait from any player holds him where he is, as it did for player 1.
R.ar_idle = function()
    local a = state.arisen_chara
    return state.active and a and not coop.active and not (R.cp and R.cp.on and (R.cp.ar2 or (R.cp.char and R.cp.char[2] == "arisen")))
        and not O.played[a:get_address()] or false
end
R.ar_order = function(chara, order)
    if not R.ar_idle() or same_obj(chara, state.arisen_chara) then return end
    if order == 1 then
        O.ar = { chara = chara, addr = chara:get_address(), called = os.clock() }
        state.arisen_stay = false
        bump("the Arisen called")
    elseif order == 4 then
        if O.ar then O.ar.called = nil end
        state.arisen_stay = true
    end
end
-- who he follows, and (second) is he still on his way to a call
R.ar_lead = function()
    local l = O.ar
    if l and not (R.ar_idle() and O.played[l.addr] and sdk.is_managed_object(l.chara)) then l = nil; O.ar = nil end
    if not l then return state.pawn_chara, false end
    if l.called then
        local x, _, z = brain_pos(state.arisen_chara)
        local lx, _, lz = brain_pos(l.chara)
        if os.clock() - l.called > 12.0 or (x and lx and (lx - x) ^ 2 + (lz - z) ^ 2 <= 9.0) then l.called = nil end
    end
    return l.chara, l.called ~= nil
end

-- he is about to be taken to the player he follows: does another player stand near enough to see him go
R.ar_seen = function(lead)
    local x, _, z = brain_pos(state.arisen_chara)
    for _, ch in pairs(R.players()) do
        if x and ch and not same_obj(ch, lead) then
            local ex, _, ez = brain_pos(ch)
            if ex and (ex - x) ^ 2 + (ez - z) ^ 2 < 900.0 then return true end
        end
    end
    return false
end

-- dev77 (the tester, player 1 on a pawn, player 2 on the Arisen: player 1's D-pad words lit up for player 2's orders): the game
-- reads whoever plays the Arisen itself, and its orders were taken for player 1's. true = what the game reads is not player 1
-- (with cp.ar2 it reads player 1's keys, and the Arisen's player comes through R.dord)
R.ord_not_p1 = function()
    local a = state.arisen_chara and state.arisen_chara:get_address()
    return a ~= nil and O.pn ~= nil and O.pn[1] ~= nil and O.pn[1] ~= a and O.played[a] == true and not (R.cp and R.cp.on and R.cp.ar2)
end
-- an order the game itself is giving (the Arisen's own buttons). true = drop it
R.ord_native = function(order)
    local l = O.last
    if l.t and l.order == order and os.clock() - l.t < 0.3 then bump("native repeat dropped"); return true end
    local on_pawn = state.active and not coop.active and not (R.cp and R.cp.on and R.cp.ar2)
    R.ord_lead(on_pawn and state.pawn_chara or state.arisen_chara, order)
    -- player 1's own buttons: the game's cross shows it. dev77: the Arisen's, played by another: that player's words, not player 1's
    O.by = R.ord_not_p1() and { addr = state.arisen_chara:get_address(), order = order, t = os.clock() } or nil
    bump("native " .. order)
    return false
end

-- where the leader's pawns should stand: the game's spot around the Arisen, moved to the leader. Only numbers here.
R.ord_spot = function(x, y, z)
    local f = O.frame
    local dx, dz = x - f.ax, z - f.az
    if f.turn then
        local c, s = math.cos(f.turn), math.sin(f.turn)
        dx, dz = dx * c + dz * s, dz * c - dx * s
    end
    local d = math.sqrt(dx * dx + dz * dz)
    local want = math.max(1.6, math.min(f.far, d))
    if d < 0.01 then dx, dz, d = 0.0, 1.0, 1.0 end
    return f.lx + dx / d * want, f.ly + math.max(-1.0, math.min(1.0, y - f.ay)), f.lz + dz / d * want
end

R.ord_hooks = function()
    if O.hooked then return end
    O.hooked = true
    local function hook(ty, sig, pre, post)
        local td = sdk.find_type_definition(ty)
        local m = td and td:get_method(sig)
        if not m then log_msg("Orders: " .. ty .. "." .. sig .. " not found"); return end
        sdk.hook(m, pre, post or function(r) return r end)
    end
    local function ret_false(r)
        local st = thread.get_hook_storage()
        if st and st.ord_no then st.ord_no = nil; return sdk.to_ptr(0) end
        return r
    end
    hook("app.Pawn", "updateMoveTarget()", function(args)
        if not O.frame then return end
        local a = num(args[2])
        if O.played_pawn[a] then return end
        O.inside[a] = true
        thread.get_hook_storage().ord_a = a
    end, function(r)
        local st = thread.get_hook_storage()
        if st and st.ord_a then O.inside[st.ord_a] = nil; st.ord_a = nil end
        return r
    end)
    hook("app.Pawn", "setFormationPosition(via.vec3)", function(args)
        if not O.frame then return end
        local a = num(args[2])
        if not O.inside[a] then return end
        local b = O.buf[a]
        if not b then return end
        local ok, e = pcall(function()
            local v = sdk.to_valuetype(args[3], "via.vec3")
            local x, y, z = R.ord_spot(v:read_float(0), v:read_float(4), v:read_float(8))
            b.v:write_float(0, x); b.v:write_float(4, y); b.v:write_float(8, z)
            args[3] = sdk.to_ptr(b.p)
        end)
        if ok then bump("spot") else fail("spot", e) end
    end)
    hook("app.PawnHelpController", "checkHelpPlayer(app.Pawn, app.Character, app.Human)", function(args)
        if cfg.order_around == false or not O.others then return end
        if O.played_pawn[num(args[3])] then
            thread.get_hook_storage().ord_no = true
            return sdk.PreHookResult.SKIP_ORIGINAL
        end
        local h = O.help_ptr
        if h then args[4], args[5] = sdk.to_ptr(h[1]), sdk.to_ptr(h[2]); bump("help") end
    end, ret_false)
    -- the game pairs people up later, in the order controller's lateUpdate on any job thread (seen live 2026-12-13), where
    -- ManualPlayer must not be swapped: that call is dropped and made again by R.ord_tick, on the main thread, as the giver
    hook("app.PawnHighFiveController", "orderHighFive()", function(args)
        local w = O.hf_next
        if not w or O.hf then return end
        if w.own then O.hf_next = nil; bump("high five"); return end
        w.ctrl = w.ctrl or sdk.to_managed_object(args[2])
        return sdk.PreHookResult.SKIP_ORIGINAL
    end)
    hook("app.PawnHighFiveController", "requestHighFive(app.Character, app.Character, app.AISituationTaskEntity)", function(args)
        local hf = O.hf
        if not hf or hf.own then return end
        local a = num(args[3])
        if O.played[a] or hf.mate then
            local s = hf.sub
            a = s and s.chara:get_address()
            if not a or hf.used[a] then return sdk.PreHookResult.SKIP_ORIGINAL end
            args[3] = sdk.to_ptr(a)
            if s.ctrl then pcall(s.ctrl.call, s.ctrl, "cancelFlow()") end
            bump("high five partner replaced")
        elseif hf.used[a] then return sdk.PreHookResult.SKIP_ORIGINAL end
        hf.used[a] = true
        bump("high five")
    end)
    hook("app.PawnHighFiveActionController", "checkStart(System.Collections.Generic.List`1<app.Human>, System.Boolean)", function(args)
        local hf = O.hf
        if not hf or hf.own or not (hf.mate or O.played_ctrl[num(args[2])]) then return end
        local s = hf.sub
        if not (s and s.ctrl and s.human) or hf.started then return sdk.PreHookResult.SKIP_ORIGINAL end
        hf.started = true
        local ok, e = pcall(function()
            sdk.to_managed_object(args[3]):call("set_Item", 0, s.human) -- the pawn is first, the player second
            args[2] = sdk.to_ptr(s.ctrl:get_address())
        end)
        if not ok then fail("high five start", e); return sdk.PreHookResult.SKIP_ORIGINAL end
    end)
    -- each pawn's reply is its own request(list of lines, Character, ...); which pawns may speak at all is asked every
    -- frame by preCheckCanPawnSpeak(Character) (seen live 2026-12-13; canPawnSpeak / evaluateSpeaker never ran for orders)
    local function quiet(at)
        return function(args)
            if cfg.order_quiet == false or not O.others or os.clock() > (O.quiet_until or 0) then return end
            if O.played[num(args[at])] then
                thread.get_hook_storage().ord_no = true
                if at == 4 then bump("reply held"); return sdk.PreHookResult.SKIP_ORIGINAL end
            end
        end
    end
    hook("app.PLPartyTalkController", "requestPawnTalk(System.Collections.Generic.List`1<app.PawnTalkMonologueCategoryData>, app.Character, app.AITarget, app.TalkDefine.TalkTiming, System.Boolean)", quiet(4), ret_false)
    hook("app.PLPartyTalkController", "preCheckCanPawnSpeak(app.Character)", quiet(3), function(r)
        local st = thread.get_hook_storage()
        if st and st.ord_no then st.ord_no = nil; return sdk.to_ptr(32) end -- PawnSpeakErrorType.Distance
        return r
    end)
end

-- The memory a moved spot is handed over in: a REFramework ValueType (Lua owns it, the game's garbage collector never
-- sees it). NOT a managed array: the first build wrote into a System.Single[] made here; the engine had taken its memory
-- back, and the numbers landed in another object (2026-12-13 crash: the collector read player 2's x, y as a pointer).
R.ord_buf = function(a)
    local ok, e = pcall(function()
        local v = ValueType.new(sdk.find_type_definition("via.vec3"))
        local okp, p = pcall(function() return v:address() end)
        if not okp or not p then p = v:get_address() end
        p = tonumber(p)
        v:write_float(0, 7.5); v:write_float(8, -3.25)
        local r = sdk.to_valuetype(p, "via.vec3") -- the address really is where the numbers are
        if r:read_float(0) ~= 7.5 or r:read_float(8) ~= -3.25 then error("address does not hold the numbers") end
        O.buf[a] = { v = v, p = p }
    end)
    if not ok then O.no_buf = true; fail("spot memory", e) end
end

-- 0.9.180-dev40 (reported: after "To me" from player 2's pawn, another pawn kept teleporting back to the Arisen).
-- A party pawn's first decision is Common/Warp (read live 2026-12-13): more than 60 m from ManualPlayer while on Come, 120 m
-- otherwise, or no way to walk to him, out of the main camera, not on Wait: she is put back near him. The recording: back 4 times
-- in 7 s, each time she passed 60 m on her way to player 2. A pawn who follows another player has that one decision switched off
-- (a bit of its own in AIDecision.DisableFlag, where the game sets and clears bits 1 and 2 one by one; any bit = off), and the
-- same rule is applied here around her leader. Once the Arisen leads again, the bit is gone and the game is untouched.
local LB = 0x40
O.leash = { held = {}, trail = {}, far = {}, last = {}, warps = 0 }
local W = O.leash
local function flag(d, on)
    local f = tonumber(d:call("get_DisableFlag")) or 0
    if ((f & LB) ~= 0) ~= on then d:call("set_DisableFlag(app.AIDecision.DisableFlags)", on and (f | LB) or (f & ~LB)) end
end
local function warp_decision(e, h)
    local l = e.chara:call("get_AIDecisionMaker"):call("get_DecisionModule"):call("get_MainDecisions")
    if not l then return end -- she is still being set up
    local n = l:call("get_Count")
    if h and h.i < n then -- still the one found before
        local d = l:call("get_Item", h.i)
        if d and d:get_address() == h.a then return h end
    end
    for i = 0, n - 1 do
        local d = l:call("get_Item", i)
        local p = d and d:call("get_ActionPack")
        if p and tostring(p:call("get_Path")):find("Common/Warp.user", 1, true) then return { d = d, a = d:get_address(), i = i } end
    end
end
R.ord_free = function(keep) -- give the game its own rule back (keep: pawn addresses that stay held)
    for a, h in pairs(W.held) do
        if not (keep and keep[a]) then
            W.held[a], W.far[a] = nil, nil
            if h.d and sdk.is_managed_object(h.d) then
                local ok, e = pcall(flag, h.d, false)
                if not ok then fail("leash off", e) end
            end
        end
    end
end
-- where the players walked: a spot a little behind a leader that somebody really stood on
local function trail(ch)
    local a = ch:get_address()
    local u, t = ch:call("get_Transform"):call("get_UniversalPosition"), W.trail[a] or {}
    W.trail[a] = t
    local z = t[#t]
    local d = z and math.sqrt((u.x - z.x) ^ 2 + (u.z - z.z) ^ 2) or 99
    if d > 40 then t = {}; W.trail[a] = t end -- taken somewhere else
    if d > 3 and ch:call("get_IsGround") == true then t[#t + 1] = u; if #t > 12 then table.remove(t, 1) end end
    return u, t
end
local function gap(p, q) return math.sqrt((p.x - q.x) ^ 2 + (p.y - q.y) ^ 2 + (p.z - q.z) ^ 2) end
R.ord_leash = function(now) -- twice a second, main thread
    local keep, all = {}, {}
    W.u, W.t = nil, {}
    for _, ch in pairs(R.players()) do
        if ch then
            local ok, u, t = pcall(trail, ch)
            if ok then all[#all + 1] = u; if O.lead and same_obj(ch, O.lead.chara) then W.u, W.t = u, t end end
        end
    end
    if O.lead and cfg.order_around ~= false then
        for _, e in ipairs(O.ai) do
            local a = e.pawn:get_address()
            local ok, er = pcall(function()
                local h = warp_decision(e, W.held[a])
                local old = W.held[a]
                if old and h ~= old then W.held[a] = nil; if sdk.is_managed_object(old.d) then flag(old.d, false) end end
                if not h then return end
                flag(h.d, true)
                W.held[a], keep[a] = h, true
                if not (O.frame and W.u) then W.far[a] = nil; return end -- Wait and Explore: no warp, as in the game
                local p = e.chara:call("get_Transform"):call("get_UniversalPosition")
                local order = O.frame.order
                if gap(p, W.u) <= (order == 1 and 60.0 or 120.0) then W.far[a] = nil; return end
                W.far[a] = W.far[a] or now
                for _, q in ipairs(all) do if gap(p, q) < 30.0 then return end end -- somebody would see her vanish
                if now - W.far[a] < 1.0 or now - (W.last[a] or -99) < 5.0 or now - (W.any or -99) < 0.9 then return end
                if e.chara:call("get_IsDead") == true or e.chara:call("get_IsClimbOnCharacter") == true then return end
                local to, best = W.u, nil
                for _, q in ipairs(W.t) do
                    local d = gap(q, W.u)
                    if d >= 8.0 and d <= 35.0 and q ~= W.used and (not best or math.abs(d - 12.0) < best) then to, best = q, math.abs(d - 12.0) end
                end
                W.used, W.any, W.last[a], W.far[a] = to, now, now, nil
                local from = gap(p, W.u)
                sdk.get_managed_singleton("app.PawnManager"):call("safeWarp(app.Character, via.Position)", e.chara, to)
                W.warps = W.warps + 1
                log_msg(string.format("%s was %.0f m from the player she follows: brought along", tostring(e.name), from))
            end)
            if not ok then fail("leash", er) end
        end
    end
    R.ord_free(keep)
end

-- dev41 (reported: player 2's order lit the word on player 1's cross, and a high five did not change the word): the game's cross (app.ui020401, player 1's) lights the key whose Order is
-- PawnOrderController's ActiveOrder and shows its second word while ActiveOrder is its ExpandOrder, whoever gave it. While
-- another player's order stands, that key's number is moved out of reach (+100) so player 1's cross stays quiet, and the
-- giver's own words light instead (R.ord_word, drawn by R.pal_draw). Back on player 1's next order or hold, when the order
-- ends, when co-op ends and on a script reset.

R.ord_cross = function(order, hold) -- hold: the one somebody else is holding for; nil = the game's own numbers
    local gm = sdk.get_managed_singleton("app.GuiManager")
    local ui = gm and (gm:get_field("CrossGuide") or gm:get_field("<CrossGuide>k__BackingField"))
    local list = ui and ui:get_field("KeyList")
    for i = 0, (list and list:call("get_Count") or 0) - 1 do
        local k = list:call("get_Item", i)
        for _, f in ipairs({ "Order", "ExpandOrder" }) do
            local v = k and tonumber(k:get_field(f)) or 0
            local own = v >= 100 and v - 100 or v
            local want = own ~= 0 and (own == order or own == hold) and own + 100 or own
            if want ~= v then k:set_field(f, want) end
        end
    end
    O.cross, O.cross_hold = order, hold
end
R.ord_by_tick = function(now)
    local by = O.by
    local other, hold = R.ord_not_p1(), nil
    if other then
        local pc = R.dord_pc()
        hold = ({ 6, 5 })[pc and tonumber(pc:call("get_ActiveOrderTransition")) or 0] -- ToExplore, ToHighFive
        if hold then O.holding = { addr = state.arisen_chara:get_address(), order = hold, t = now } end
    end
    if by then
        local pc = R.dord_pc()
        local active = pc and tonumber(pc:call("get_ActiveOrder")) or 0
        O.active = active
        -- the game takes an order over up to half a second after the press
        if now - by.t > 1.5 and active ~= by.order then by = nil
        elseif not O.played[by.addr] then by = nil end
        O.by = by
        if by and not other and (tonumber(pc and pc:call("get_ActiveOrderTransition")) or 0) ~= 0 then by = nil end -- player 1 is holding: his word
        -- dev76 (the tester, player 1 on a pawn with the controller: the D-pad words did not light up): his orders come through R.dord too while
        -- somebody else plays the Arisen, and they put out his own words. The game's cross is in player 1's view: his order lights it.
        if by and by.addr == (O.pn and O.pn[1]) then by = nil end
    end
    local want = by and by.order or nil
    if O.cross ~= want or O.cross_hold ~= hold or O.cross_new == nil then O.cross_new = true; R.ord_cross(want, hold) end
end
re.on_script_reset(function() if O.cross or O.cross_hold then pcall(R.ord_cross, nil) end end)

-- what a player's D-pad words show (any thread, numbers only): the order that stands for him, the word he holds for, far, just
-- called from too far. The order is still given from afar: an out-of-sight pawn is brought along (R.ord_leash)
R.ord_word = function(pn)
    local a = O.pn and O.pn[pn]
    if not a then return nil end
    local now, by, h = os.clock(), O.by, O.holding
    local far = O.far and O.far[a] or false
    local mine = by and by.addr == a and by or nil
    return mine and not far and mine.order or nil, h and h.addr == a and now - h.t < 0.15 and h.order or nil, far,
        far and mine and now - mine.t < 2.0 and mine.order or nil
end
-- twice a second: is the nearest pawn nobody plays out of earshot of this player
R.ord_far = function()
    local lim = tonumber(cfg.order_far) or 80
    local far, pn = {}, {}
    for n, ch in pairs(R.players()) do
        if ch then
            local a = ch:get_address()
            pn[n] = a
            local x, _, z = brain_pos(ch)
            local near
            local who = { table.unpack(O.ai) }
            if R.ar_idle() then who[#who + 1] = { chara = state.arisen_chara } end -- dev45: he listens too
            for _, e in ipairs(who) do
                local ex, _, ez = brain_pos(e.chara)
                local d = x and ex and math.sqrt((ex - x) ^ 2 + (ez - z) ^ 2)
                if d and (not near or d < near) then near = d end
            end
            far[a] = near ~= nil and near > ((O.far or {})[a] and lim - 5 or lim) or nil
        end
    end
    O.far, O.pn = far, pn
    -- dev65: the game's cross goes while no order is taken, and its items are gray while none can be used (ui020401.flow, isItemDisable)
    local ok, v = pcall(function() return sdk.find_type_definition("app.PawnUtil"):get_method("isEnablePawnOrder"):call(nil) end)
    R.ord_open = not (ok and v == false)
    local oki, d = pcall(function() return sdk.get_managed_singleton("app.GuiManager"):get_field("CrossGuide"):call("isItemDisable") end)
    R.qi_open = not (oki and d == true)
end

-- every frame on the main thread: who leads, and the numbers the hooks use
R.ord_tick = function()
    local okb, eb = pcall(R.ord_by_tick, os.clock())
    if not okb then O.by = nil; fail("words", eb) end
    local w = O.hf_next
    -- dev43: the game only makes the pairing when the order CHANGES to high five. Called again while the last one still stands
    -- (up to 30 s: nobody came, or the other partner was meant), nothing happened. Then it is made here, with the old one let go.
    if w and not w.ctrl and os.clock() - w.t > 0.2 then
        local ok, e = pcall(function()
            local pc = R.dord_pc()
            if pc and tonumber(pc:call("get_ActiveOrder")) == 5 then
                w.ctrl = pc:call("get_GameObject"):call("getComponent(System.Type)", sdk.typeof("app.PawnHighFiveController"))
                if w.ctrl then bump("high five again") end
            end
        end)
        if not ok then fail("high five again", e); O.hf_next = nil; w = nil end
    end
    if w and w.ctrl then
        O.hf_next, O.hf = nil, w
        pcall(R.ord_people)
        for _, p in ipairs(get_party()) do -- one still waiting with a raised hand for the last call
            local c = p.pawn and call(p.pawn, "get_HighFiveController")
            if c and tonumber(c:get_field("State")) == 1 then pcall(c.call, c, "cancelFlow()") end
        end
        -- the game clears the half second an order takes to reach a pawn for the one it picked
        if w.mate and w.sub then pcall(w.sub.pawn.set_field, w.sub.pawn, "ChangeOrderDelay", 0.0); bump("high five with a player") end
        local ok, e = R.ord_as(w.mate or w.chara, function() w.ctrl:call("orderHighFive()") end)
        O.hf = nil
        if not ok then fail("high five", e) end
    elseif w and os.clock() - w.t > 1.0 then O.hf_next = nil; bump("high five not taken") end
    if not (O.lead or O.help or state.active) then
        O.frame, O.help_ptr, O.pn = nil, nil, nil
        if O.by then O.by = nil; pcall(R.ord_cross, nil) end
        if next(W.held) then R.ord_free() end
        W.trail = {}
        return
    end
    local now, again = os.clock(), false
    if now >= (O.next or 0) then O.next = now + 0.5; R.ord_people(); again = true; local okf, ef = pcall(R.ord_far); if not okf then O.pn = nil; fail("earshot", ef) end end
    if O.others then R.order_hook(); R.ord_hooks() end
    local function live(g)
        return g and sdk.is_managed_object(g.chara) and O.played[g.chara:get_address()] and not same_obj(g.chara, state.arisen_chara)
    end
    if not live(O.lead) then O.lead = nil end
    if not live(O.help) then O.help = nil end
    O.help_ptr = O.help and O.help.human and { O.help.chara:get_address(), O.help.human:get_address() } or nil
    local f
    if O.lead and cfg.order_around ~= false and state.arisen_chara then
        local pc = R.dord_pc()
        local active = pc and tonumber(pc:call("get_ActiveOrder")) or 0
        if active ~= 4 and active ~= 6 then -- waiting and exploring pawns have places of their own
            local ax, ay, az = brain_pos(state.arisen_chara)
            local lx, ly, lz = brain_pos(O.lead.chara)
            if ax and lx then
                f = { ax = ax, ay = ay, az = az, lx = lx, ly = ly, lz = lz, far = 4.5, order = active }
                if active == 2 then -- Go: out in front, the way the leader faces
                    f.far = 12.0
                    local a, l = brain_facing(state.arisen_chara), brain_facing(O.lead.chara)
                    if a and l then f.turn = l - a end
                end
                for _, e in ipairs(O.ai) do
                    local a = e.pawn:get_address()
                    if not O.buf[a] and not O.no_buf then R.ord_buf(a) end
                end
            end
        end
    end
    O.frame = f
    if again or (next(W.held) and not O.lead) then R.ord_leash(now) end
end

-- A co-op player's D-pad with no shoulder button or trigger held: the game's layout (up Go, down Come, left Help,
-- right Wait; hold up Explore, hold down high five, as the game does it: the tap then counts on release). A direction
-- the item shortcut takes as a plain press (the game binds no held button for it) stays the item's.
R.dord = function(st, raw, chara, who)
    if (cfg.coop_dpad_orders or 2) ~= 2 or not chara then return end
    local prev = st.do_prev
    st.do_prev = raw
    if prev == nil then return end
    local pv = coop_pad_values()
    local mods = (pv.LTrigTop or 0x100) | (pv.LTrigBottom or 0x200) | (pv.RTrigTop or 0x400) | (pv.RTrigBottom or 0x800)
    if (raw & mods) ~= 0 then st.do_held = nil; return end
    local now = os.clock()
    local function give(order, name)
        if now < (st.do_next or 0) then return end
        st.do_next = now + 0.5
        local r = { who = who, name = name, t = now }
        r.order = R.ord_give(chara, order, who, { card = true })
        r.ges = O.ges
        R.dord_last = r
        R.dord_n = (R.dord_n or 0) + 1
        log_msg(string.format("Co-op D-pad: %s -> %s (order %s, gesture %s)", tostring(who), name, tostring(r.order), tostring(r.ges)))
    end
    local h = st.do_held
    if h then
        if (raw & h.bit) == 0 then
            st.do_held = nil
            if not h.fired then give(h.e.order, h.e.name) end
        elseif not h.fired and now - h.t >= (cfg.pad_hold_s or 0.5) then
            h.fired = true
            give(h.e.hold, h.e.hold_name)
        end
        if st.do_held and now - h.t >= 0.3 then O.holding = { addr = chara:get_address(), order = h.e.hold, t = now } end -- the game's own 0.3 s
        return
    end
    local trg = raw & ~prev
    local e, bit
    for _, d in ipairs(R.DORD) do
        local b = pv[d.mask] or d.def
        if (trg & b) ~= 0 then e, bit = d, b end
    end
    if not e then return end
    if e.item and cfg.pawn_quick_item and R.qi_pre_mask and R.qi_pre_mask(e.item) == 0 then
        if e.item ~= "Lantern" or cfg.pawn_quick_lantern then return end
    end
    if e.hold and cfg.order_holds ~= false then st.do_held = { e = e, bit = bit, t = now } else give(e.order, e.name) end
end
