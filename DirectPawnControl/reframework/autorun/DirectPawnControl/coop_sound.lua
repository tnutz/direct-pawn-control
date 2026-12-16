-- Direct Pawn Control: co-op sound listener.
-- Part of DirectPawnControl.lua, which loads the files in this folder in order (this one is 24 of 26).
-- Never run on its own: REFramework only runs the files directly in reframework/autorun.
local S = require("DirectPawnControl/shared")
local cfg, R, log_msg, call, field, state, addr_of = S.cfg, S.R, S.log_msg, S.call, S.field, S.state, S.addr_of
local coop, native, coop_target_tick, start_possession = S.coop, S.native, S.coop_target_tick, S.start_possession
local coop_start = S.coop_start

-- ----------------------------------------------------------------------------
-- 0.9.172 co-op sound listener. With the camera pulled back to keep the players in view, sounds cut off hard (the tester,
-- 2026-11-20): also in classic co-op, where loudness is already worked out at the Arisen, so it is the distance from
-- the LISTENER (soundlib.SoundListener on MainCamera; Driver.getListenerPosition(0) = the camera's position) that
-- drops them. The listener is moved toward the players along the camera's line of sight, to pf_sound_ear_dist from the
-- middle of all players; its orientation (left / right) stays the camera's.
-- How the game reads SoundListener._Offset (world or camera space; or whether it reads it at all) is not known, so
-- the way is found in play: each candidate is tried for 20 frames while Driver.getListenerPosition is compared with
-- the target point; the first that lands within 1 m is kept. Candidates: _Offset in world space, _Offset in the
-- camera's space, then the component's own setListenerPosition(Transform, vec3) after its lateUpdate (world, camera
-- space). If none lands, nothing more is written ("no way found") and the offset is put back.
-- 0.9.172-dev6, from coop-sound-1 (2026-11-20): setListenerPosition(Transform, vec3) puts the listener AT the vec3
-- (an absolute position: an offset there sent it ~170 m off), and _Offset in camera space moved it the right
-- distance the opposite way (6.0 m off on a 3.1 m move). Candidates now: the setter with the target point, the
-- camera-space offset reversed, then the two that did not land, in case a camera angle tells them apart.
R.lis = { ways = { "set_abs", "off_local_neg", "off_world", "off_local" }, way_i = 1, found = nil, failed = false,
    n = 0, err_sum = 0.0, active = false, want = nil, errs = 0 }
R.lis_comp = function()
    local L = R.lis
    if L.comp and (os.clock() - (L.comp_t or 0)) < 5.0 then return L.comp end
    L.comp_t = os.clock()
    L.comp = nil
    pcall(function()
        local sm = sdk.get_native_singleton("via.SceneManager")
        local scene = sdk.call_native_func(sm, sdk.find_type_definition("via.SceneManager"), "get_CurrentScene")
        local arr = scene:call("findComponents(System.Type)", sdk.typeof("soundlib.SoundListener"))
        local n = arr and (arr:call("get_Count") or arr:call("get_Length")) or 0
        for i = 0, n - 1 do
            local c = arr:call("get_Item", i)
            if c and (c:get_field("_ListenerIdx") or 0) == 0 then L.comp = c break end
        end
    end)
    return L.comp
end
R.lis_dot = function(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
-- every frame, before the game's update: where the listener should be (nil = leave it at the camera)
-- dev50: while the Split
-- Screen add-on shows several views and its "Sound heard from" is "the middle of the players" (its cfg.sound_from 2,
-- the default), the listener sits right at the players' middle (no 5 m ear distance), facing as player 1's camera.
R.lis_split_mid = function()
    local SS = rawget(_G, "DPC_SplitScreen")
    return SS and SS.active and SS.cfg and (SS.cfg.sound_from or 2) == 2 or false
end
-- dev20: far apart, the middle is out of earshot of both (tools/capture/test_split_sound.py, PC output recorded: player
-- 2's Flagration 76 m from player 1 came out 35 times quieter than beside him, no louder than the wind). So past
-- LIS_FAR the listener sits at one player: the one in action (attacking, casting, hurt), who keeps it until idle for
-- LIS_HOLD seconds and the other is not; with nobody in action it stays where it was, player 1 first. It slides over
-- in about 0.3 s. Split Screen's cfg.sound_follow (on).
R.LIS_FAR, R.LIS_HOLD = 30.0, 1.5
R.lis_busy = function(ch)
    local a, b = R.node_names(ch)
    a, b = tostring(a), tostring(b)
    return not (a:find("Locomotion", 1, true) and b:find("Locomotion", 1, true)) -- his body or arms do something else
end
R.lis_follow = function(ps) -- ps: pn -> { x, y, z, ch }; nil while everyone is near everyone
    local F = R.lis.follow or {}
    R.lis.follow = F
    local far = false
    for i, a in pairs(ps) do
        for j, b in pairs(ps) do
            local dx, dz = a.x - b.x, a.z - b.z
            if i < j and dx * dx + dz * dz > R.LIS_FAR * R.LIS_FAR then far = true end
        end
    end
    local now = os.clock()
    local dt = math.min(0.1, now - (F.t or now)); F.t = now
    if not far then F.pn = nil; F.off = nil; return nil end
    if not (F.pn and ps[F.pn]) then F.pn, F.busy_t = ps[1] and 1 or next(ps), 0 end
    local pick
    for pn, p in pairs(ps) do
        local ok, busy = pcall(R.lis_busy, p.ch)
        if ok and busy then
            if pn == F.pn then F.busy_t = now end
            if pn ~= F.pn and (not pick or pn < pick) then pick = pn end
        end
    end
    local c = F.at
    if pick and now - (F.busy_t or 0) > R.LIS_HOLD then F.pn, F.busy_t = pick, now; F.n = (F.n or 0) + 1; F.off = c end
    local p = ps[F.pn]
    local x, y, z = p.x, p.y + 1.5, p.z
    if F.off then -- slide from where it was
        F.k = (F.k or 0) + dt / 0.3
        if F.k >= 1 then F.off, F.k = nil, nil
        else local k = F.k; x, y, z = F.off[1] + (x - F.off[1]) * k, F.off[2] + (y - F.off[2]) * k, F.off[3] + (z - F.off[3]) * k end
    end
    F.at = { x, y, z }
    return x, y, z
end
-- dev23 (the tester, split screen, both players swinging 48 m apart: many swing sounds were missing).
-- One listener can only stand by one player, so the other's swings were heard from 48 m. The engine has a setting per
-- sound source for how far it carries (SendRequest.setSetAttenuationScalingFactor(id, k)). In split, every source gets
-- k = its distance to the listener / its distance to the nearest player, so it is as loud as it is for that player.
-- A new source is set just before it plays (SoundManager.addGameObjectInfo), live ones are refreshed every 3 frames.
R.snd = { touched = {}, n = 0, new_n = 0, reset_n = 0, err = 0, max = 60.0, floor = 2.0, frame = 0 }
R.snd_k = function(x, y, z) -- nil: nothing to do (not split)
    local q = R.snd
    local ear, ps = q.ear, q.ps
    if not (ear and ps) then return nil end
    if x == 0 and y == 0 and z == 0 then return 1.0 end -- no place in the world (music, menus)
    local near
    for _, p in pairs(ps) do
        local d = (x - p.x) ^ 2 + (y - p.y - 1.5) ^ 2 + (z - p.z) ^ 2
        if not near or d < near then near = d end
    end
    if not near then return 1.0 end
    local dl = math.sqrt((x - ear.x) ^ 2 + (y - ear.y) ^ 2 + (z - ear.z) ^ 2)
    return math.max(1.0, math.min(q.max, dl / math.max(q.floor, math.sqrt(near))))
end
R.snd_send = function(id, k)
    local q = R.snd
    q.m = q.m or sdk.find_type_definition("via.simplewwise.SendRequest"):get_method("setSetAttenuationScalingFactor(System.UInt64, System.Single)")
    q.m:call(nil, id, k)
end
R.snd_set = function(id, k, own) -- own: the game's own factor for this sound
    local q = R.snd
    local t = q.touched[id]
    local old = t and t.k
    own = own or t and t.own or 1.0
    k = k or 1.0
    if k < 1.05 then
        if old then R.snd_send(id, own); q.touched[id] = nil; q.reset_n = q.reset_n + 1 end
        return
    end
    if old and math.abs(old - k) < old * 0.1 then return end
    R.snd_send(id, k * own); q.touched[id] = { k = k, own = own }; q.n = q.n + 1
end
R.snd_new = function(args) -- before SoundManager.addGameObjectInfo(RequestInfo): the sound has not been sent yet
    local q = R.snd
    if not q.ear and next(q.touched) == nil then return end
    local r = sdk.to_managed_object(args[2])
    if not r then return end
    local p, id = r:call("get_Position"), r:call("get_GameObjId")
    if not (p and id) then return end
    local own = r:call("get_AttenuationScalingFactor")
    if not own or own <= 0 then own = 1.0 end
    local k = R.snd_k(p.x, p.y, p.z)
    if k and k >= 1.05 then q.touched[id] = nil; q.new_n = q.new_n + 1 end -- always sent again: the engine may have made the source anew
    R.snd_set(id, k, own)
end
R.snd_live = function() -- the sources that exist now; returns how many
    local q = R.snd
    q.dict_f = q.dict_f or sdk.find_type_definition("soundlib.SoundManager"):get_field("_GameObjectInfoDict")
    local d = q.dict_f:get_data(nil)
    if not d then return 0 end
    local en, n = d:call("GetEnumerator"), 0
    while n < 1000 and en:call("MoveNext") do
        n = n + 1
        local kv = en:call("get_Current")
        local i = kv:get_field("value") or kv:call("get_Value")
        if i then
            local id, p = i:call("get_GameObjId"), i:call("get_Position")
            if id and p then R.snd_set(id, R.snd_k(p.x, p.y, p.z)) end
        end
    end
    q.live = n
    return n
end
R.snd_tick = function(want, ps) -- every frame, before UpdateBehavior
    local q = R.snd
    local SS = rawget(_G, "DPC_SplitScreen")
    local on = want ~= nil and ps ~= nil and R.lis_split_mid() and R.lis.found ~= nil and cfg.split_sound_each ~= false
        and SS ~= nil and SS.cfg.sound_follow ~= false
    local was = q.ear ~= nil
    q.ear, q.ps = on and want.ear or nil, on and ps or nil
    if not on and not was then return end
    if on and not q.hooked then
        q.hooked = true
        local m = sdk.find_type_definition("soundlib.SoundManager"):get_method("addGameObjectInfo")
        if m then
            sdk.hook(m, function(args)
                local ok, e = pcall(R.snd_new, args)
                if not ok then q.err = q.err + 1; q.err_msg = tostring(e) end
            end, function(retval) return retval end)
        else q.err_msg = "SoundManager.addGameObjectInfo not found" end
    end
    q.frame = q.frame + 1
    if on and q.frame % 3 ~= 0 then return end
    local ok, e = pcall(R.snd_live) -- when it has just ended: every live source back to 1; the rest when they next play
    if not ok then q.err = q.err + 1; q.err_msg = tostring(e) end
end
R.lis_target = function()
    local mid = R.lis_split_mid()
    if not ((cfg.coop_listener_move or mid) and R.world_now ~= false) then return nil end
    if not ((coop.active and state.active) or (R.cp and R.cp.on)) then return nil end
    local pl = R.players()
    local n, sx, sy, sz = 0, 0.0, 0.0, 0.0
    local ps = {}
    for pn, ch in pairs(pl) do
        local okp, p = pcall(function() return ch:call("get_GameObject"):call("get_Transform"):call("get_Position") end)
        if okp and p then n = n + 1; sx, sy, sz = sx + p.x, sy + p.y, sz + p.z; ps[pn] = { x = p.x, y = p.y, z = p.z, ch = ch } end
    end
    -- (players 3+ are in R.players)
    if n < 2 then return nil end
    local mx, my, mz = sx / n, sy / n + 1.5, sz / n
    local following
    if mid and (rawget(_G, "DPC_SplitScreen").cfg.sound_follow ~= false) then
        local fx, fy, fz = R.lis_follow(ps)
        if fx then mx, my, mz, following = fx, fy, fz, true end
    end
    local tr = R.primary_cam():call("get_GameObject"):call("get_Transform")
    local cp = tr:call("get_Position")
    local dx, dy, dz = mx - cp.x, my - cp.y, mz - cp.z
    local d = math.sqrt(dx * dx + dy * dy + dz * dz)
    local base = mid and 0.0 or math.max(1.0, cfg.pf_sound_ear_dist or 5.0)
    if following and ps[1] then -- (a menu's camera is far from player 1 too; player 2 may be any distance away)
        if (ps[1].x - cp.x) ^ 2 + (ps[1].z - cp.z) ^ 2 > 120.0 ^ 2 then return nil end
    elseif d > 120.0 then return nil end -- the camera is somewhere else (a menu)
    if d <= base + 0.5 then return nil end -- close enough already
    local k = (d - base) / d
    local w = { x = dx * k, y = dy * k, z = dz * k } -- world offset from the camera
    return { ps = ps, w = w, wlen = d - base, cam = cp, tr = tr, ear = { x = cp.x + w.x, y = cp.y + w.y, z = cp.z + w.z }, d = d }
end
R.lis_local = function(tr, w)
    local ax, ay, az = tr:call("get_AxisX"), tr:call("get_AxisY"), tr:call("get_AxisZ")
    return Vector3f.new(R.lis_dot(w, ax), R.lis_dot(w, ay), R.lis_dot(w, az))
end
R.lis_way = function() local L = R.lis; return L.found or (not L.failed and L.ways[L.way_i]) or nil end
R.lis_pre = function(args) -- before SoundListener.lateUpdate
    local L = R.lis
    -- the component the game is updating right now (never a cached one that a load may have destroyed)
    local c = args and args[2] and sdk.to_managed_object(args[2]) or nil
    if not c then return end
    if (c:get_field("_ListenerIdx") or 0) ~= 0 then return end
    if L.comp_addr ~= c:get_address() then L.comp_addr, L.off0, L.wrote = c:get_address(), nil, false end
    L.comp = c
    local t, way = L.want, R.lis_way()
    if L.off0 == nil then local o = c:get_field("_Offset"); L.off0 = o and Vector3f.new(o.x, o.y, o.z) or Vector3f.new(0.0, 0.0, 0.0) end
    if not (t and way) then
        if L.wrote then c:set_field("_Offset", L.off0); L.wrote = false end
        return
    end
    if way == "off_world" then c:set_field("_Offset", Vector3f.new(t.w.x, t.w.y, t.w.z)); L.wrote = true
    elseif way == "off_local" then c:set_field("_Offset", R.lis_local(t.tr, t.w)); L.wrote = true
    elseif way == "off_local_neg" then
        local o = R.lis_local(t.tr, t.w)
        c:set_field("_Offset", Vector3f.new(-o.x, -o.y, -o.z)); L.wrote = true
    elseif L.wrote then c:set_field("_Offset", L.off0); L.wrote = false end
end
R.lis_post = function() -- after SoundListener.lateUpdate (the component its pre-hook saw this frame)
    local L = R.lis
    local c = L.comp
    local t, way = L.want, R.lis_way()
    if c and not t and L.abs_set then
        -- 0.9.180-dev17 (read live: after the move stopped, the listener stayed at the last point set while the camera
        -- stood still): put it back on its camera once
        L.abs_set = nil
        pcall(function()
            local tr = c:call("get_GameObject"):call("get_Transform")
            c:call("setListenerPosition(via.Transform, via.vec3)", tr, tr:call("get_Position"))
        end)
    end
    if not (c and t and way) then return end
    if way == "set_abs" then
        c:call("setListenerPosition(via.Transform, via.vec3)", t.tr, Vector3f.new(t.ear.x, t.ear.y, t.ear.z))
        L.abs_set = true
    end
end
-- measured once a frame (the engine's listener may lag a frame: compared with last frame's target)
R.lis_measure = function()
    local L = R.lis
    local t = L.want_prev
    L.want_prev = L.want
    -- 0.9.172-dev6: loudness from the same point (the game works it out from the Arisen in classic co-op, so a far
    -- player's swings stayed quiet). Late in the frame, after the game wrote its own player position.
    if L.want and cfg.coop_listener_loudness then
        pcall(function()
            local d = R.pf_drv()
            d:get_method("set_CalcDistanceDecayAtPlayerPos(System.Boolean)"):call(nil, true)
            d:get_method("set_PlayerPositionForDistanceDecay(via.vec3)"):call(nil, Vector3f.new(L.want.ear.x, L.want.ear.y, L.want.ear.z))
            L.loud = true
            -- 0.9.180-dev17 (reported: audio crackles when the players are too far from each other). Read live with
            -- the players 126 m apart: loudness was worked out at the players' middle, but the sound engine still
            -- ranked which sounds may play by distance from the Arisen (CalcPriorityAtPlayerPos on, PlayerPosition =
            -- him), so sounds by the far player likely ranked low and were cut in and out as voices ran short (not
            -- proven; to be judged by ear). While the listener is moved, the ranking is worked out from the
            -- listener, which sits at that same middle. (dev17 first tried each player's own listener instead:
            -- player 2's listener reaches no speaker without native Wwise routing, so player 2 heard nothing.)
            if L.prio_old == nil then L.prio_old = d:get_method("get_CalcPriorityAtPlayerPos"):call(nil) == true end
            d:get_method("set_CalcPriorityAtPlayerPos(System.Boolean)"):call(nil, false)
        end)
    elseif L.loud then
        L.loud = false -- the game (or the played-pawn setting) writes its own point again from the next frame
    end
    if not L.want and L.prio_old ~= nil then
        pcall(function() R.pf_drv():get_method("set_CalcPriorityAtPlayerPos(System.Boolean)"):call(nil, L.prio_old) end)
        L.prio_old = nil
    end
    if not t then return end
    local drv = R.pf_drv()
    local lp = drv and drv:get_method("getListenerPosition"):call(nil, 0)
    if not lp then return end
    local ex, ey, ez = lp.x - t.ear.x, lp.y - t.ear.y, lp.z - t.ear.z
    local err = math.sqrt(ex * ex + ey * ey + ez * ez)
    local cx, cy, cz = lp.x - t.cam.x, lp.y - t.cam.y, lp.z - t.cam.z
    L.err, L.from_cam = err, math.sqrt(cx * cx + cy * cy + cz * cz)
    if L.found or L.failed then
        if L.found and (t.wlen or 0) >= 3.0 then
            -- the way found keeps landing? (a camera lined up with the world's axes cannot tell world from camera
            -- space apart; it shows once the camera turns): 30 frames in a row off target -> find the way again
            if err > math.max(1.5, 0.15 * t.wlen) then L.bad_run = (L.bad_run or 0) + 1 else L.bad_run = 0 end
            if L.bad_run >= 30 then
                log_msg(string.format("Co-op sound: %s stopped landing (%.1f m off), finding the way again", L.found, err))
                L.drifts = (L.drifts or 0) + 1
                local was = L.found
                L.found, L.bad_run, L.n, L.err_sum, L.wsum = nil, 0, 0, 0.0, 0.0
                L.way_i = 1
                for i, w in ipairs(L.ways) do if w == was then L.way_i = (i % #L.ways) + 1 end end
                L.tried = { "(again after " .. was .. ")" }
                L.left = #L.ways -- tries before giving up
            end
        end
        return
    end
    -- a candidate that throws the listener far away is dropped at once (do not leave it there 20 frames)
    if err > 30.0 then L.n, L.err_sum = 19, err * 19 end
    -- only frames where the listener has to move a fair way tell the candidates apart
    if (t.wlen or 0) < 3.0 and err <= 30.0 then return end
    L.n, L.err_sum = L.n + 1, L.err_sum + err
    L.wsum = (L.wsum or 0.0) + t.wlen
    if L.n >= 20 then
        local avg = L.err_sum / L.n
        local wavg = L.wsum / L.n
        L.wsum = 0.0
        L.tried = L.tried or {}
        L.tried[#L.tried + 1] = string.format("%s %.1f of %.1f m", L.ways[L.way_i], avg, wavg)
        if avg < math.max(1.0, 0.15 * wavg) then
            L.found, L.left = L.ways[L.way_i], nil
            log_msg(string.format("Co-op sound: listener moved by %s (off by %.2f m on average)", L.found, avg))
        else
            L.way_i = L.way_i + 1
            if L.left then -- a second round after a drift: wraps round the list, each way once
                L.left = L.left - 1
                if L.way_i > #L.ways then L.way_i = 1 end
            end
            if (L.left and L.left <= 0) or (not L.left and L.way_i > #L.ways) then
                L.failed = true
                log_msg("Co-op sound: no way found to move the listener (" .. table.concat(L.tried, ", ") .. ")")
            end
        end
        L.n, L.err_sum = 0, 0.0
    end
end
R.lis_hook = function()
    local L = R.lis
    if L.hooked then return end
    L.hooked = true
    local td = sdk.find_type_definition("soundlib.SoundListener")
    local m = td and td:get_method("lateUpdate")
    if not m then L.hook_err = "SoundListener.lateUpdate not found"; return end
    sdk.hook(m, function(args)
        local ok, e = pcall(R.lis_pre, args)
        if not ok then L.errs = L.errs + 1; L.err_msg = tostring(e) end
    end, function(retval)
        local ok, e = pcall(R.lis_post)
        if not ok then L.errs = L.errs + 1; L.err_msg = tostring(e) end
        return retval
    end)
end
R.lis_tick = function() -- before UpdateBehavior, every frame
    local L = R.lis
    local okt, t = pcall(R.lis_target)
    L.want = okt and t or nil
    if not okt then L.target_err = tostring(t) end
    L.active = L.want ~= nil
    L.d = L.want and L.want.d or nil
    pcall(R.snd_tick, L.want, L.want and L.want.ps)
    if (L.want or L.wrote) and (cfg.coop_listener_move or R.lis_split_mid()) then pcall(R.lis_hook) end
end
re.on_application_entry("LateUpdateBehavior", function() if R.lis.want or R.lis.want_prev then pcall(R.lis_measure) end end)
re.on_pre_application_entry("UpdateBehavior", function() pcall(R.lis_tick) end)
R.start_possession = start_possession
R.coop_start = coop_start
re.on_pre_application_entry("UpdateBehavior", function() pcall(R.possess_wait_tick) end)
re.on_pre_application_entry("UpdateBehavior", function() pcall(R.unlean_tick) end)
re.on_pre_application_entry("UpdateBehavior", function() if R.cancel_check then pcall(R.cancel_check_tick) end end)
re.on_pre_application_entry("UpdateBehavior", function() if R.cancel_pending then pcall(R.cancel_pending_tick) end end)
re.on_pre_application_entry("UpdateBehavior", function() if R.chant_t then local ok, e = pcall(R.chant_test_tick); if not ok then log_msg("chant_test error: " .. tostring(e)); R.chant_t = nil end end end)
re.on_pre_application_entry("UpdateBehavior", function() pcall(R.galv_tick) end) -- 0.9.178-dev2, actions.lua
re.on_pre_application_entry("UpdateBehavior", function() pcall(R.stale_dash_tick) end) -- 0.9.178-dev2, actions.lua

-- 0.9.177 the root of a played pawn's controls feeling slightly off (chant cancel, combos, follow-ups, any vocation).
-- Measured on the test bench (order probe, 2026-11-24): every frame the ARISEN's PlayerInputProcessor.update runs
-- BEFORE his Human.update, so the processor sees last frame's AttackState / CustomSkillState / MoveState. For a played
-- pawn it runs AFTER the pawn's Human.update, which (DD2.exe 4.1, Human.update) copies those three into their Prev*
-- fields and resets them to 0 until the action graph sets them again later in the frame. So every input rule that asks whether this character is attacking or in a skill got "no" on a played pawn: the game's own chant cancel
-- (isSkillCancelable needs AttackState == 3) never passed. Here: while a played pawn's processor runs, those three
-- fields hold last frame's values (the Prev* copies), exactly the Arisen's view; afterwards the reset value goes
-- back unless the processor changed the field itself.

R.pipfix_map = {}
R.pipfix_n = 0
R.PIPFIX_FIELDS = {
    { "<AttackState>k__BackingField", "<PrevAttackState>k__BackingField" },
    { "<CustomSkillState>k__BackingField", "<PrevCustomSkillState>k__BackingField" },
    { "MoveStateInternal", "<PrevMoveState>k__BackingField" },
}
function R.pipfix_tick()
    local m = {}
    if cfg.pawn_prev_state ~= false and not cfg.pawn_input_order then
        if state.active and native.pip and not native.failed and state.pawn_human then
            local a = addr_of(native.pip)
            if a and a ~= 0 then m[a] = state.pawn_human end
        end
        local function add(sl)
            if sl and sl.active and sl.pip and not sl.failed and sl.human then
                local a = addr_of(sl.pip)
                if a and a ~= 0 then m[a] = sl.human end
            end
        end
        add(R.s2)
        if R.np and R.np.slots then for _, sl in pairs(R.np.slots) do add(sl) end end
    end
    R.pipfix_map = m
end
function R.pipfix_install()
    local td = sdk.find_type_definition("app.PlayerInputProcessor")
    local m = td and td:get_method("update")
    if not m then log_msg("pawn input state fix: PlayerInputProcessor.update not found (game update?)"); return end
    sdk.hook(m, function(args)
        local hu = R.pipfix_map[sdk.to_int64(args[2])]
        if not hu then return end
        local hs = thread.get_hook_storage()
        local saved = {}
        local nf = (cfg.pawn_prev_move == false) and 2 or 3 -- 0.9.177-dev21: the move state can be left out (feel A/B)
        for i, f in ipairs(R.PIPFIX_FIELDS) do
            if i > nf then break end
            local cur, prev = hu:get_field(f[1]), hu:get_field(f[2])
            if type(cur) == "number" and type(prev) == "number" and cur ~= prev then
                hu:set_field(f[1], prev)
                saved[i] = { cur, prev }
            end
        end
        hs.pf_h, hs.pf_saved = hu, saved
    end, function(retval)
        local hs = thread.get_hook_storage()
        local hu, saved = hs and hs.pf_h, hs and hs.pf_saved
        if hu and saved then
            hs.pf_h, hs.pf_saved = nil, nil
            for i, sv in pairs(saved) do
                local f = R.PIPFIX_FIELDS[i][1]
                if hu:get_field(f) == sv[2] then hu:set_field(f, sv[1]) end -- unchanged by the processor: put the reset value back
            end
            R.pipfix_n = R.pipfix_n + 1
        end
        return retval
    end)
    log_msg("pawn input state fix: hooked PlayerInputProcessor.update")
end
pcall(R.pipfix_install)

-- 0.9.177-dev24 the root fix: run a played pawn's input where the Arisen's runs. Read live (agent bridge, 2026-11-24):
-- the Arisen and every pawn carry the same components in the same order (Character 6, ActionManager 7, Human 16);
-- the game runs a character's input processor from Character.update, so the Arisen's input sees his state before
-- his Human.update clears it. DPC runs a played pawn's processor from the Arisen's app.Player.update (component 91,
-- v0.7.5), which comes after the pawn's Human.update: the processor saw the cleared state, and dev5's fix put three
-- saved values back (the move state among them put targeting off, by the blind tests). Here the processor runs in a
-- pre-hook on the pawn's own Human.update instead, so it sees everything the Arisen's would, nothing faked; the
-- app.Player.update slot then skips that pawn for the frame. Main played pawn, player 2's pawn and players 3+.
R.io_frame, R.io_map, R.io_n = 0, {}, 0
R.io_tick = function()
    R.io_frame = R.io_frame + 1
    local m = {}
    if cfg.pawn_input_order and cfg.pawn_prev_state ~= false then
        if state.active and native.pip and not native.failed and native.drive == "player" and state.pawn_human then
            local a = addr_of(state.pawn_human)
            if a and a ~= 0 then m[a] = "main" end
        end
        local function add(sl)
            if sl and sl.active and sl.pip and not sl.failed and not sl.drive_pre and sl.human then
                local a = addr_of(sl.human)
                if a and a ~= 0 then m[a] = sl end
            end
        end
        add(R.s2)
        if R.np and R.np.slots then for _, sl in pairs(R.np.slots) do add(sl) end end
    end
    R.io_map = m
    R.io_any = next(m) ~= nil
end
R.io_run = function(e)
    if e == "main" then
        local pip = native.pip
        if not (state.active and pip and not native.failed) or R.main_down.down or native.io_ran == R.io_frame then return end
        native.io_ran = R.io_frame
        coop_target_tick()
        R.dash_keep(state.pawn_input)
        if R.p1_main_clamp then pcall(R.p1_main_clamp) end -- 0.9.179-dev6
        local ok, err = pcall(pip.call, pip, "update")
        native.frames = native.frames + 1
        if R.free_face then pcall(R.free_face, state.pawn_chara) end -- dev133
        if R.aim_point then R.aim_point() end
        if R.after_input then R.after_input(state.pawn_chara, pip) end -- dev36
        if not ok then
            native.errors = native.errors + 1
            if native.errors >= 5 then native.failed = true end
        end
    else
        local s = e
        if not (s.active and s.pip and not s.failed) or s.down or s.io_ran == R.io_frame then return end
        s.io_ran = R.io_frame
        pcall(R.s2_target, s)
        R.s2_pre(s)
        local ok, err = pcall(s.pip.call, s.pip, "update")
        s.frames = s.frames + 1
        if R.free_face then pcall(R.free_face, s.chara) end -- dev133
        if R.after_input then R.after_input(s.chara, s.pip) end -- 0.9.180-dev56
        if not ok then
            s.errors = s.errors + 1
            s.err = tostring(err)
            if s.errors >= 5 then
                s.failed = true
                R.cp_event(R.cp_label(s.player or 2) .. "'s controls failed: " .. s.err)
            end
        end
    end
    R.io_n = R.io_n + 1
end
R.io_install = function()
    local td = sdk.find_type_definition("app.Human")
    local m = td and td:get_method("update")
    if not m then log_msg("pawn input order: Human.update not found (game update?)"); return end
    sdk.hook(m, function(args)
        if not R.io_any then return end -- the common path: one flag
        local e = R.io_map[sdk.to_int64(args[2])]
        if e then R.io_run(e) end
    end, function(r) return r end)
    log_msg("pawn input order: hooked Human.update")
end
pcall(R.io_install)

-- 0.9.177-dev25 (reported: a played main pawn seemed to try to attack the Arisen's target; normal attacks turned away from goblins half the time, Blink Strike went to far targets). Read in
-- DD2.exe 4.1: every enemy's lock-on entry (app.LockOnTargetWork: DirectionFromPlayer, DistanceSQFromPlayer,
-- DistanceXZSQFromPlayer) is measured from LockOnTargetManager.calcPlayerPos, which reads CharacterManager.ManualPlayer
-- (+0x160, the Arisen) and adds 1.3 m. A played pawn's lock-on ranks and range-checks its candidates with those, so
-- it took enemies near and in front of the Arisen. For that one call, ManualPlayer is the played pawn (single
-- player only; in co-op player 1 is the Arisen). A spy the same day showed the pawn AI's attack commands
-- (actinter AttackBase.updateTarget and the rest) never ran on the played pawn: not the cause.
-- dev26: dev25 hooked only calcPlayerPos, which never ran in play (counter 0). The per-enemy pass,
-- LockOnTarget.updateWorks, reads ManualPlayer itself (the CharacterManager static, +0x160, its Transform +0x850) and
-- passes that position to each LockOnTargetWork.update. Both get the swap now.

R.lop_n, R.lop_calls = 0, {}
R.lop_pre = function(key)
    if not (cfg.pawn_lockon_from_pawn and state.active and not coop.active) then return end
    local pw = state.pawn_chara
    if not pw then return end
    local cm = R.lop_cm
    if not cm then cm = sdk.get_managed_singleton("app.CharacterManager"); R.lop_cm = cm end
    if not cm then return end
    local cur = cm:get_field("<ManualPlayer>k__BackingField")
    if not cur or cur:get_address() == pw:get_address() then return end
    cm:set_field("<ManualPlayer>k__BackingField", pw)
    local hs = thread.get_hook_storage()
    hs.lop_cm, hs.lop_cur, hs.lop_key = cm, cur, key
end
R.lop_post = function(retval)
    local hs = thread.get_hook_storage()
    local cm, cur = hs and hs.lop_cm, hs and hs.lop_cur
    if cm and cur then
        cm:set_field("<ManualPlayer>k__BackingField", cur)
        R.lop_n = R.lop_n + 1
        local k = hs.lop_key or "?"
        R.lop_calls[k] = (R.lop_calls[k] or 0) + 1
        hs.lop_cm, hs.lop_cur, hs.lop_key = nil, nil, nil
    end
    return retval
end
R.lop_install = function()
    local hooked = 0
    -- dev27: counted live, neither calcPlayerPos nor updateWorks is ever entered as a call (both are inlined, so
    -- hooks on them never fire; 0.9.179 stopped hooking them); LockOnTarget.lateUpdate (each enemy, every frame) and
    -- LockOnTargetManager.update (once a frame) are, and LockOnTargetWork.update(vec3) under them. The swap covers those two.
    -- dev19: not LockOnTarget.lateUpdate any more: it is a motion callback on job threads, and a ManualPlayer swap there
    -- raced (other threads saw the pawn as "the player" mid-frame, and some parts were measured from the Arisen). Each
    -- enemy part is now measured again from the pawn in LockOnTargetWork.update's post-hook (R.lkv, aim_binds.lua).
    for _, e in ipairs({ { "app.LockOnTargetManager", "update" } }) do
        local td = sdk.find_type_definition(e[1])
        local m = td and td:get_method(e[2])
        if m then
            local key = e[2]
            sdk.hook(m, function(args) R.lop_pre(key) end, R.lop_post)
            hooked = hooked + 1
        else
            log_msg("lock-on from the pawn: " .. e[1] .. "." .. e[2] .. " not found (game update?)")
        end
    end
    log_msg("lock-on from the pawn: " .. hooked .. " hook(s)")
end
pcall(R.lop_install)

-- 0.9.177-dev31 pilot (hooks installed only once it is switched on): the played pawn is "the player" for its own code (cfg.pawn_player_identity, off by default).
-- Player-identity audit (claude/player-identity-audit.md, tools/audit): 316 methods in DD2.exe 4.1 compare something
-- with CharacterManager.ManualPlayer right after reading it ("am I the player?"), the rest only use the player as a
-- reference point. The ones below run for one character (the played pawn's input processor, movement selector,
-- actions, hit controller, stamina / catch / door controllers, its Human); while one of them runs FOR the played pawn,
-- ManualPlayer is the pawn and is put back right after (the dev27 swap, scoped). Not swapped, on purpose: the world
-- around the player (weather, fog, terrain loading, spawning), quests, talk, menus and the pawns' AI. Single player
-- only (in co-op player 1 is the Arisen). Each hook counts its swaps (R.pid.n) so a hook that is never entered
-- (inlined) shows as 0 (debugging lesson 4).
R.PID_TARGETS = {
    -- input: left out, decided 2026-11-24 (DPC needs its own handling of curatives). PlayerInputProcessor.update's player branch runs the game's own D-pad item shortcuts
    -- (ItemShortcutProcessor.update); DPC's quick items (R.item_tick) stay the only ones for a played pawn.

    input = {},
    move = { { "app.HumanActionSelector", "requestLocomotionImpl" }, { "app.HumanActionSelector", "requestEndUpperBodyLivOrRolOnRun" },
             { "app.HumanNormalLocomotionAction", "updateSpeedUpOnStartDash" }, { "app.HumanStrafeAction", "update" },
             { "app.HumanStrafeAction", "isRunSpeed" }, { "app.HumanPreventFallController", "updatePreventFallSetting" },
             { "app.StartClimbLadder", "update" }, { "app.StartClimbRope", "update" }, { "app.PrepareSpringboard", "update" },
             { "app.DodgeOfRing", "update" }, { "app.HumanInterruptActionRequester", "processLandingAction" },
             { "app.HumanStaminaController", "calcAdditionalConsumeFactorByEquipment" }, { "app.HumanStaminaController", "callStaminaSE" } },
    spell = { { "app.HumanPrepareSpell", "updateStatusForPlayer" }, { "app.HumanPrepareSpell", "checkAttackRange" },
              { "app.HumanPrepareSpell", "getSpellEffectOffset" }, { "app.HumanReadySpell", "updateStatusForPlayer" },
              { "app.HumanReadySpell", "getSpellEffectOffset" }, { "app.CastFrigor", "calcTargetPosition" },
              { "app.CastFirestorm", "update" }, { "app.CastFirestorm", "updateStatusOnPlayer" }, { "app.HumanCastMagicBook", "createShell" },
              { "app.CharacterAction", "createShellRequestInfo" }, { "app.JobMagicUserNormalShot", "requestShell" },
              { "app.Job03ActionController", "updateSpellBreakPos" } },
    skill = { { "app.JobArcherArrowShooter", "setup" }, { "app.JobArcherArrowShooter", "shoot" },
              { "app.Job02DashJumpShootFullBodyAction", "start" }, { "app.Job02FullBlast", "updateShoot" }, { "app.Job02PrepareFullBend", "start" },
              { "app.Job02ReadyFullBlast", "start" }, { "app.Job02ShootHeavyRain", "start" }, { "app.Job02_PrepareMeteorShot", "start" },
              { "app.Job02_PrepareMeteorShot", "end" }, { "app.Job04CastSnatch", "onAttackCheckHit" }, { "app.Job04CreateShell", "execute" },
              { "app.Job05CanFinishingMove", "start" }, { "app.Job05ParryController", "setup" }, { "app.Job05ScarletVowController", "start" },
              { "app.Job07DragonStingerCommon", "isTargetPress" }, { "app.Job07GungnirShoot", "start" }, { "app.Job07PsychoShoot", "getTargetPosition" },
              { "app.Job07QuickShield", "addList" }, { "app.Job08ActionController", "setup" }, { "app.Job08ChangeArrow", "update" },
              { "app.Job08HumanShootArrowAim", "start" }, { "app.Job08ReadySeriesArrow", "start" }, { "app.Job08SeriesArrowShootArrow", "start" },
              { "app.Job09ActionController", "setup" }, { "app.Job09CastAttackSmoke", "onAttackHit" }, { "app.Job09CreateShell", "execute" },
              { "app.Job09PrepareSmokeGiants", "getTargetPos" } },
    combat = { { "app.HitController", "checkGuard" }, { "app.HitController", "checkGuardBit" }, { "app.HitController", "checkQuickShield" },
               { "app.HitController", "checkAttackCollisionHit" }, { "app.HitController", "requestCollider" }, { "app.HitController", "requestSeqCollider" },
               { "app.HitController", "setDamageReaction" }, { "app.GuardSuccess", "start" }, { "app.GuardBreak", "start" },
               { "app.HumanJustGuardSuccess", "start" }, { "app.CommonDamageReaction", "setDamageReaction" },
               { "app.CommonDamageReaction", "checkForFinishingMove" }, { "app.CommonDamageReaction", "setDieReaction" },
               { "app.DamageDownDamage", "start" }, { "app.DamageShirnkAir", "getShrinkType" }, { "app.DamageRagdollBlow", "onBumpCommon" },
               { "app.HumanCatchProcessor", "isEnableFinishingMoveCharacter" }, { "app.HumanCatchProcessor", "processFinishingMove" },
               { "app.HumanCatchProcessor", "startHoldDown" }, { "app.ChangeActionOnAttackHit", "Hit_AttackHitHandler" },
               -- dev36 (decided: a played pawn can hit friendly and neutral characters where the Arisen can): the Arisen's rules for hitting friends / neutrals, on the played pawn's own Human

               { "app.Human", "isEnableFriendOrNeutralHitCommon" }, { "app.Human", "Hit_AtkCalcDamageEndHandlerOnParty" } },
    interact = { { "app.OpenDoorController", "update" }, { "app.OpenDoorController", "processDoor" }, { "app.OpenDoorController", "calcResults" },
                 { "app.Human", "Chara_CanInteractHandler" }, { "app.Character", "updateStandGimmick" } },
    human = { { "app.Human", "update" }, { "app.Human", "lateUpdate" } },
    -- dev35 feedback to the human (tools/audit/identity_status_4.1.0.0.md): "the player" here means whoever the human
    -- plays, whichever character the call is for. ManualPlayer is the played pawn for the whole call, so the Arisen's
    -- calls take the non-player path (no feedback) and the pawn's take the player path. any = true: no owner check.
    feedback = { { "app.DepthOcclusionController", "update", any = true }, { "app.BrineEffectGenerator", "callPadSE", any = true },
                 { "app.ActionShakeReticleController", "start", any = true }, { "app.Player", "statusConditionVibration", any = true },
                 { "app.VibrationRequestAction", "start", any = true }, { "app.ResetCameraToLockOnTarget", "setCameraAngle", any = true },
                 { "app.HumanDisableGetUpCommon", "callUIEffectIfNeeded", any = true } },
}
R.pid = { on = false, pawn = 0, human = 0, sel = 0, pip = 0, cache = {}, n = {}, hooked = 0, missing = {} }
R.PID_CHARA_FIELDS = { "Chara", "<Chara>k__BackingField", "<Character>k__BackingField", "<CachedCharacter>k__BackingField" }
R.PID_HUMAN_FIELDS = { "Human", "<Human>k__BackingField" }
R.pid_owns = function(a)
    local P = R.pid
    if a == P.pawn or a == P.human or a == P.sel or a == P.pip then return true end
    local okr, res = pcall(function()
        local o = sdk.to_managed_object(a)
        if not o then return false end
        for _, f in ipairs(R.PID_CHARA_FIELDS) do
            local v = o:get_field(f)
            if v then return v:get_address() == P.pawn end
        end
        for _, f in ipairs(R.PID_HUMAN_FIELDS) do
            local v = o:get_field(f)
            if v then return v:get_address() == P.human end
        end
        return false
    end)
    return okr and res or false
end
R.pid_tick = function()
    local P = R.pid
    if cfg.pawn_player_identity and not P.installed then P.installed = true; pcall(R.pid_install) end
    local on = cfg.pawn_player_identity and state.active and not coop.active and not (R.cp and R.cp.on) and state.pawn_chara ~= nil
    P.on = on and true or false
    if not P.on then return end
    -- the swap changes a field the whole game reads: only ever on the main (script) thread (thread.get_id, REFramework)
    if thread.get_id then P.tid = thread.get_id() end
    local pw = addr_of(state.pawn_chara) or 0
    if pw ~= P.pawn then P.pawn, P.cache = pw, {} end
    P.human = state.pawn_human and addr_of(state.pawn_human) or 0
    P.sel = state.pawn_sel_addr or 0
    P.pip = native.pip and addr_of(native.pip) or 0
    if not P.cm then P.cm = sdk.get_managed_singleton("app.CharacterManager") end
end
R.pid_install = function()
    local P = R.pid
    for grp, list in pairs(R.PID_TARGETS) do
        for _, e in ipairs(list) do
            local td = sdk.find_type_definition(e[1])
            local m = td and td:get_method(e[2])
            if m then
                local key = e[1]:gsub("^app%.", "") .. "." .. e[2]
                local any = e.any
                P.n[key] = 0
                sdk.hook(m, function(args)
                    if not P.on or (cfg.pid_groups and cfg.pid_groups[grp] == false) then return end
                    if P.tid and thread.get_id() ~= P.tid then P.off_thread = (P.off_thread or 0) + 1; return end
                    if not any then
                        local a = sdk.to_int64(args[2])
                        local c = P.cache[a]
                        if c == nil then c = R.pid_owns(a); P.cache[a] = c end
                        if not c then return end
                    end
                    local cm = P.cm
                    if not cm then return end
                    local cur = cm:get_field("<ManualPlayer>k__BackingField")
                    if not cur or cur:get_address() == P.pawn then return end -- already swapped further up the stack
                    cm:set_field("<ManualPlayer>k__BackingField", state.pawn_chara)
                    local hs = thread.get_hook_storage()
                    hs.pid_cur = cur
                    P.n[key] = P.n[key] + 1
                end, function(retval)
                    local hs = thread.get_hook_storage()
                    local cur = hs and hs.pid_cur
                    if cur then
                        hs.pid_cur = nil
                        pcall(P.cm.set_field, P.cm, "<ManualPlayer>k__BackingField", cur)
                    end
                    return retval
                end)
                P.hooked = P.hooked + 1
            else
                P.missing[#P.missing + 1] = e[1] .. "." .. e[2]
            end
        end
    end
    log_msg(string.format("player identity pilot: %d hooks, %d not found%s", P.hooked, #P.missing,
        #P.missing > 0 and (" (" .. table.concat(P.missing, ", ") .. ")") or ""))
end
re.on_pre_application_entry("UpdateBehavior", function() pcall(R.pid_tick) end)
re.on_pre_application_entry("UpdateBehavior", function() pcall(R.io_tick) end)

-- 0.9.177 (reported: the game's pickup prompt still showed, and seemed to work, when the script-driven Arisen walked near loot or people). The game computes its interact prompt for the player character in
-- InteractManager.updateHighestPriorityObjectForPlayer, gated by isEnablePlayerInteract (its only caller, DD2.exe 4.1).
-- While a pawn is played in single player, that gate answers false: no prompt, and the interact button can't make the
-- Arisen loot, talk or examine. DPC's own pawn prompt doesn't use it. In co-op the Arisen is player 1's, so it stays.

function R.arisen_interact_install()
    local td = sdk.find_type_definition("app.InteractManager")
    local m = td and td:get_method("isEnablePlayerInteract")
    if not m then log_msg("Arisen interact block: isEnablePlayerInteract not found (game update?)"); return end
    sdk.hook(m, nil, function(retval)
        local A = R.ar_int
        local co = coop.active or (R.cp and R.cp.on)
        local played = co and R.cp and R.cp.ar2 and cfg.coop_arisen_prompt ~= false -- dev53: somebody sits on the Arisen
        if state.active and not coop.active and not played and cfg.arisen_no_interact ~= false then return sdk.to_ptr(0) end
        if co and cfg.coop_no_talk_players ~= false then
            local ok, e = pcall(R.ar_int_no_talk)
            if not ok then A.err = A.err + 1; A.last_err = tostring(e) end
        end
        return retval
    end)
end
-- 0.9.180-dev53 (the tester, player 3 on the Arisen, player 1 on a pawn: player 3 had no loot prompt). Three things kept it from him:
--   * the rule above took 'a pawn is played and this is not classic co-op' for 'nobody plays the Arisen'. With player 1 on a
--     pawn or on keyboard and mouse the Arisen is a seat of his own (R.cp.ar2).
--   * the game's pick is for whoever player 1's camera sees (MainCameraController.isInside): Split Screen lends that player's
--     view around InteractManager.onUpdate (arisen_prompt_own_view).
--   * the game's icon, its talk icon and the button guide are drawn in player 1's view with player 1's button. While it is
--     another player's, they are kept back and the same words go to R.prompts_draw (cards.lua), in that player's view.
-- His button: InteractManager reads the Interact bit of the Arisen's own input, which holds player 1's keys until the Arisen's
-- processor has run. For that one call it holds the press of whoever plays him.
R.ar_int = { n = 0, uses = 0, err = 0, talks = 0, msgs = {} }
-- who the pick is for: the card of the player on the Arisen, when it isn't player 1
R.ar_int_seat = function()
    local c = R.cp
    if not (c and c.on) or cfg.coop_arisen_prompt == false then return nil end
    if c.ar2 then return R.ar2_view, true end
    if coop.active and c.arisen_side == 2 and R.views_on() then R.c2view = R.c2view or {}; return R.c2view, false end
    return nil
end
-- players stand close together: the game offers "Talk" with every party pawn, and a pawn nearer than the loot takes the prompt.
-- Another player's character is no one to talk to. (On the list the game has just filled, before it picks.)
R.ar_int_no_talk = function()
    local im = sdk.get_managed_singleton("app.InteractManager")
    local l = im and im:get_field("InteractivesForPlayer")
    local n = l and l:call("get_Count") or 0
    if n == 0 then return end
    local mine = {}
    for _, ch in pairs(R.players()) do if not R.is_down(ch) then mine[ch:call("get_GameObject"):get_address()] = true end end
    for i = n - 1, 0, -1 do
        local pt = l:call("get_Item", i)
        local o = pt and pt:get_field("Object")
        local go = o and o:get_field("<Owner>k__BackingField")
        if go and mine[go:get_address()] then
            local d = o:get_field("DataList"):call("get_Item", pt:get_field("PointNo") or 0)
            if d and d:get_field("IconType") == 5 then l:call("RemoveAt", i); R.ar_int.talks = R.ar_int.talks + 1 end -- 5 = Talk
        end
    end
end
-- the game's own words for it, in the game's language
R.ar_int_words = function(p)
    local g = sdk.to_valuetype(p, "System.Guid")
    if not g then return nil end
    local key, now = string.format("%x-%x", g:read_qword(0), g:read_qword(8)), os.clock()
    local c = R.ar_int.msgs[key]
    if not c or now - c.t > 30 then
        R.msg_m = R.msg_m or sdk.find_type_definition("via.gui.message"):get_method("get(System.Guid)")
        local t = R.msg_m:call(nil, g)
        if type(t) ~= "string" or t == "" or t:find("<", 1, true) then t = nil end
        c = { t = now, s = t }
        R.ar_int.msgs[key] = c
    end
    return c.s
end
R.ar_int_begin = function()
    local A = R.ar_int
    A.on, A.bits, A.got = false, nil, nil
    local v, own = R.ar_int_seat()
    if not v then A.prev = nil; return end
    A.v, A.on = v, true
    if not own then return end
    local inp, bit = state.arisen_input, (S.ACTION_FLAGS or {}).Interact or 0
    if not inp or bit == 0 then return end
    local src = R.ar2_src
    local held = src ~= nil and os.clock() < (src.until_t or 0) and (src.want & bit) ~= 0
    local press = held and A.prev == false
    A.prev = held
    local on, trg = inp:get_field("ButtonOnFlags") or 0, inp:get_field("ButtonTriggerFlags") or 0
    A.bits = { inp, on, trg }
    inp:set_field("ButtonOnFlags", (on & ~bit) | (held and bit or 0))
    inp:set_field("ButtonTriggerFlags", (trg & ~bit) | (press and bit or 0))
    if press then A.uses = A.uses + 1 end
end
R.ar_int_end = function()
    local A = R.ar_int
    if A.bits then
        local b = A.bits
        A.bits = nil
        b[1]:set_field("ButtonOnFlags", b[2]); b[1]:set_field("ButtonTriggerFlags", b[3])
    end
    if not A.on then return end
    A.on = false
    local v, g = A.v, A.got
    if not g then v.int_label, v.int_pos = nil, nil; return end
    A.n = A.n + 1
    v.int_label, v.int_pos = g.text or "Use", g.pos
end
function R.ar_int_install()
    local A = R.ar_int
    local function hook(tn, mn, pre, post)
        local td = sdk.find_type_definition(tn)
        local m = td and td:get_method(mn)
        if not m then A.missing = (A.missing or "") .. mn .. " "; log_msg("Arisen prompt: " .. tn .. "." .. mn .. " not found (game update?)"); return end
        sdk.hook(m, pre, post)
    end
    local function safe(f, ...)
        local ok, e = pcall(f, ...)
        if not ok then A.err = A.err + 1; A.last_err = tostring(e) end
    end
    hook("app.InteractManager", "onUpdate", function() if R.cp and R.cp.on then safe(R.ar_int_begin) end end,
        function(rv) if A.on or A.bits then safe(R.ar_int_end) end; return rv end)
    -- reqDraw(vec3 place, Guid words, GameObject, bool); reqDispCommon(float, Guid words) = the talk and the hold icon
    hook("app.ui020701", "reqDraw", function(args)
        if not A.on then return end
        safe(function()
            local p = sdk.to_valuetype(args[3], "via.vec3")
            A.got = { pos = { p:read_float(0), p:read_float(4) - 0.35, p:read_float(8) } }
            A.got.text = R.ar_int_words(args[4])
        end)
        return sdk.PreHookResult.SKIP_ORIGINAL
    end, function(rv) return rv end)
    hook("app.ui021301", "reqDispCommon", function(args)
        if not A.on then return end
        safe(function()
            A.got = {}
            local pt = sdk.get_managed_singleton("app.InteractManager"):get_field("HighestPriorityObjectForPlayer")
            local q = pt:get_field("Object"):get_field("<Owner>k__BackingField"):call("get_Transform"):call("get_Position")
            A.got.pos = { q.x, q.y + 1.2, q.z }
            A.got.text = R.ar_int_words(args[4])
        end)
        return sdk.PreHookResult.SKIP_ORIGINAL
    end, function(rv) return rv end)
    hook("app.ui010201", "setInteractMsgId", function() if A.on then return sdk.PreHookResult.SKIP_ORIGINAL end end, function(rv) return rv end)
end
pcall(R.arisen_interact_install)
pcall(R.ar_int_install)
re.on_pre_application_entry("UpdateBehavior", function() pcall(R.pipfix_tick) end)

-- 0.9.177-dev4 (dev): order probe hooks. Only active while R.op is set (a few seconds); one integer compare otherwise.
function R.op_install()
    local function who(addr_h)
        local ph = state.pawn_human and addr_of(state.pawn_human)
        if ph and addr_h == ph then return "pawn" end
        local ah = R.op and R.op.arisen_h
        if ah and addr_h == ah then return "Arisen" end
        return nil
    end
    local function note(kind, name, extra)
        local o = R.op
        o.seq = o.seq + 1
        local f = R.op_frame or 0
        local row = o.rows[f] or {}
        o.rows[f] = row
        row[#row + 1] = string.format("%s:%s%s#%d", name, kind, extra or "", o.seq)
    end
    local tdh = sdk.find_type_definition("app.Human")
    local mh = tdh and tdh:get_method("update")
    if mh then
        sdk.hook(mh, function(args)
            local o = R.op
            if not o or os.clock() > o.until_t then return end
            local h = sdk.to_int64(args[2])
            local w = who(h)
            if w then
                local hu = sdk.to_managed_object(args[2])
                note("Human.update", w, "(atk " .. tostring(field(hu, "<AttackState>k__BackingField")) .. ")")
            end
        end, function(r) return r end)
    end
    local tdp = sdk.find_type_definition("app.PlayerInputProcessor")
    local mp = tdp and tdp:get_method("update")
    if mp then
        sdk.hook(mp, function(args)
            local o = R.op
            if not o or os.clock() > o.until_t then return end
            local this = sdk.to_int64(args[2])
            local w = (native.pip and this == addr_of(native.pip)) and "pawn" or "Arisen" -- the only other pip outside co-op
            if w then
                local hu = (w == "pawn") and state.pawn_human or nil
                if w == "Arisen" and o.arisen_h then hu = sdk.to_managed_object(o.arisen_h) end
                note("pip.update", w, hu and ("(atk " .. tostring(field(hu, "<AttackState>k__BackingField")) .. ")") or "")
            end
        end, function(r) return r end)
    end
    re.on_pre_application_entry("UpdateBehavior", function()
        local o = R.op
        if not o then return end
        R.op_frame = (R.op_frame or 0) + 1
        if not o.arisen_h then
            pcall(function()
                local cm = sdk.get_managed_singleton("app.CharacterManager")
                local pl = cm and call(cm, "get_ManualPlayer")
                local hu = pl and call(pl, "get_Human")
                o.arisen_h = hu and addr_of(hu)
            end)
        end
        if os.clock() > o.until_t then
            local keys = {}
            for f in pairs(o.rows) do keys[#keys + 1] = f end
            table.sort(keys)
            log_msg(string.format("order probe: %d frames (played pawn: %s)", #keys, tostring(state.active and state.pawn_name)))
            for i, f in ipairs(keys) do
                if i > 12 then break end
                log_msg("order probe f" .. f .. ": " .. table.concat(o.rows[f], "  "))
            end
            R.op = nil
        end
    end)
end
if R.dev then pcall(R.op_install) end

-- A played pawn's buttons are read for HIS vocation (0.9.180-dev70; the tester, a Fighter pawn with an Archer Arisen: R1 and the face buttons fired skills; R1 should turn the shield). Once per input update
-- app.UserInput.update hands the new presses to the owner's PlayerInputProcessor.customizeButtonTrigger (0x4f2a090), which
-- keeps the actions that fit THAT processor's character: R1 (Shift1OnlySpecificJob) is a second skill shift when his
-- vocation is Archer or Magick Archer (0x4f2a1d2), and none of the skills go through while he climbs or carries something.
-- DPC gives a played pawn the flags of the ARISEN's input, so the Arisen's vocation and state decided. While player 1
-- plays a pawn the call runs on the pawn's own processor: the flags the game would build if the pawn were its player.
-- (Found in 0.9.176-dev11 as exp_pawn_cbt for another report, where it changed nothing, and left off until now.)
-- In co-op with the Arisen played (coop.active) the Arisen's input is the Arisen's, and the pawn's player has DPC's own
-- button map, which knows the pawn's vocation (coop.pad_input).

R.cbt = { src = 0, dst = 0, n = 0 }
R.cbt_tick = function()
    local c = R.cbt
    if cfg.pawn_button_rules ~= false and state.active and not coop.active and native.pip and not native.failed
        and state.arisen_pip_addr and state.arisen_pip_addr ~= 0 then
        c.src, c.dst = state.arisen_pip_addr, addr_of(native.pip) or 0
    else
        c.src, c.dst = 0, 0
    end
end
-- the game itself reads R1 / R2 ... for the played pawn's vocation (puppeteer.lua: DPC's own aimed skills stand back)
R.cbt_on = function() return R.cbt.hooked == true and R.cbt.dst ~= 0 end
do
    local td = sdk.find_type_definition("app.PlayerInputProcessor")
    local m = td and td:get_method("customizeButtonTrigger(System.UInt64, System.UInt64, via.hid.GamePadButton, System.Collections.Generic.IReadOnlyList`1<app.CharacterPadAssign.Info>)")
    m = m or (td and td:get_method("customizeButtonTrigger"))
    if m then
        sdk.hook(m, function(args)
            local c = R.cbt
            if c.src == 0 or c.dst == 0 or sdk.to_int64(args[2]) ~= c.src then return end
            args[2] = sdk.to_ptr(c.dst)
            c.n = c.n + 1
        end, function(retval) return retval end)
        R.cbt.hooked = true
    else
        log_msg("Pawn input by the pawn's vocation: customizeButtonTrigger not found (game update?)")
    end
end
re.on_pre_application_entry("UpdateBehavior", function() pcall(R.cbt_tick) end)

-- 0.9.176-dev13 probe: does the played pawn's processor ever take the game's cancel path? For 1.5 s after an L2
-- press during a skill, log every call (with its result) to the methods the game uses to cancel a skill.
R.cprobe = { until_t = 0, n = 0 }
if R.dev then -- dev builds only
    local function probe(tn, sig, label)
        local td = sdk.find_type_definition(tn)
        local m = td and td:get_method(sig)
        if not m then log_msg("cancel probe: " .. tn .. "." .. sig .. " not found"); return end
        sdk.hook(m, function(args)
            if os.clock() > R.cprobe.until_t then return end
            local hs = thread.get_hook_storage()
            hs.cp_this = sdk.to_int64(args[2])
            hs.cp_a = args[3] and sdk.to_int64(args[3]) or nil
        end, function(retval)
            if os.clock() > R.cprobe.until_t or R.cprobe.n > 200 then return retval end
            local hs = thread.get_hook_storage()
            if not hs or not hs.cp_this then return retval end
            R.cprobe.n = R.cprobe.n + 1
            local who = (native.pip and hs.cp_this == addr_of(native.pip)) and "pawn pip"
                or (hs.cp_this == state.arisen_pip_addr) and "Arisen pip" or string.format("%x", hs.cp_this)
            log_msg(string.format("cancel probe: %s by %s arg=%s -> %s", label, who,
                hs.cp_a and string.format("%x", hs.cp_a) or "-", tostring(sdk.to_int64(retval) & 0xFF)))
            hs.cp_this = nil
            return retval
        end)
    end
    probe("app.PlayerInputProcessor", "processCancelSkill", "processCancelSkill")
    probe("app.PlayerInputProcessorDetail", "acceptCancel", "acceptCancel")
    probe("app.PlayerInputProcessorDetail", "isSkillCancelableMagic", "isSkillCancelableMagic")
    probe("app.PlayerInputProcessorDetail", "isSkillCancelable", "isSkillCancelable")
    -- dev2: the exact values isSkillCancelable reads (DD2.exe 4.1), read inside the call: Detail.Param.Human.AttackState
    -- must be 3 (Skill) and Character.EachTempStatus.PrevData bit 38 (PrepareSkill) set. Job03 first checks two action
    -- hashes. Logged once per L2 press window.
    do
        local td = sdk.find_type_definition("app.PlayerInputProcessorDetail")
        local m = td and td:get_method("isSkillCancelable")
        if m then
            sdk.hook(m, function(args)
                if os.clock() > R.cprobe.until_t or (R.cprobe.vals or 0) > 6 then return end
                pcall(function()
                    local det = sdk.to_managed_object(args[2])
                    local hu = field(field(det, "Param"), "Human")
                    local ch = hu and field(hu, "<Chara>k__BackingField")
                    local ts = ch and field(ch, "<EachTempStatus>k__BackingField")
                    local d, pd = ts and field(ts, "Data") or 0, ts and field(ts, "PrevData") or 0
                    local am = ch and field(ch, "<ActionManager>k__BackingField")
                    local h1 = am and call(am, "getCurrentActionHash", 1)
                    R.cprobe.vals = (R.cprobe.vals or 0) + 1
                    log_msg(string.format("in isSkillCancelable: pawn=%s AttackState=%s PrevData38=%d Data38=%d Data37=%d L1hash=%x",
                        tostring(ch and state.pawn_chara and addr_of(ch) == addr_of(state.pawn_chara)), tostring(field(hu, "<AttackState>k__BackingField")),
                        (pd >> 38) & 1, (d >> 38) & 1, (d >> 37) & 1, (h1 or 0) & 0xFFFFFFFF))
                end)
            end, function(r) return r end)
        end
    end
    probe("app.Job03InputProcessor", "isSkillCancelable", "Job03.isSkillCancelable")
    probe("app.PlayerInputProcessor", "processSheathe", "processSheathe")
    probe("app.HumanActionSelector", "requestSheatheWeapon", "requestSheatheWeapon")
end

R.pf_restore_all = function(why)
    pcall(function() -- 0.9.172: the listener's offset back (not during a load: the object may be gone; a new one starts clean)
        local L = R.lis
        local loading = tostring(why or ""):find("loading") ~= nil
        if L.wrote and L.comp and L.off0 and not loading and sdk.is_managed_object(L.comp) then L.comp:set_field("_Offset", L.off0) end
        L.wrote = false
        if loading then L.comp, L.comp_addr = nil, nil end
        L.want, L.want_prev = nil, nil
    end)
    pcall(R.pf_voice_restore, why)
    pcall(R.pf_listener_tick, nil)
    if R.mp_swapped then -- a window left open (should not happen): put the Arisen back
        local sw = R.mp_swapped
        R.mp_swapped = nil
        pcall(sw.cm.set_field, sw.cm, R.MP_FIELD, sw.old)
    end
end
re.on_pre_application_entry("UpdateBehavior", function() pcall(R.pf_tick) end)
re.on_application_entry("LateUpdateBehavior", function() pcall(R.pf_listener_pos) end)
