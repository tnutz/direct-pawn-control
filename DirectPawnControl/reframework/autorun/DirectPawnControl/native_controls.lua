-- Direct Pawn Control: native Arisen controls: a per-pawn PlayerInputProcessor driven from DPC.
-- Part of DirectPawnControl.lua, which loads the files in this folder in order (this one is 07 of 26).
-- Never run on its own: REFramework only runs the files directly in reframework/autorun.
local S = require("DirectPawnControl/shared")
local dev_error, cfg, R, log_msg, same_obj, call = S.dev_error, S.cfg, S.R, S.log_msg, S.same_obj, S.call
local field, set_field, JOB_NAMES, get_party, state = S.field, S.set_field, S.JOB_NAMES, S.get_party, S.state
local brain, coop, brain_pos, brain_facing = S.brain, S.coop, S.brain_pos, S.brain_facing
local brain_angdiff, brain_alive, SET_TARGET_SIG = S.brain_angdiff, S.brain_alive, S.SET_TARGET_SIG
local REMOVE_TARGET_SIG, brain_lock_apply = S.REMOVE_TARGET_SIG, S.brain_lock_apply
local brain_lock_restore, brain_restore_input = S.brain_lock_restore, S.brain_restore_input

-- ----------------------------------------------------------------------------
-- Native Arisen controls (v0.7.0): a per-pawn app.PlayerInputProcessor driven from DPC
-- ----------------------------------------------------------------------------
local native = { pip = nil, param = nil, lock = nil, job = nil, errors = 0, failed = false, frames = 0,
    drive = "player", hook_frames = 0, hook_input_frames = 0, mirror_input_frames = 0, t_start = 0 }

local function native_release()
    -- Just drop the references. (o:release() logged warnings.)
    native.pip, native.lock = nil, nil
    native.param, native.job, native.errors, native.failed, native.frames = nil, nil, 0, false, 0
    native.hook_frames, native.hook_input_frames, native.mirror_input_frames = 0, 0, 0
end

local function native_build()
    native_release()
    if not cfg.native_controls then return false end
    if cfg.native_skip_thief and state.pawn_job == 4 then
        log_msg("Native controls skipped for Thief (native_skip_thief) -> Mode 2 puppeteer")
        return false
    end
    local pw, hu, apip = state.pawn_chara, state.pawn_human, state.arisen_pip
    if not (pw and hu and apip) then return false end
    local ok, err = pcall(function()
        local pip = sdk.create_instance("app.PlayerInputProcessor"):add_ref()
        local track = hu:get_field("Track")
        pip:call("set_Chara", pw)
        pip:call("set_Human", hu)
        pip:call("set_PlayerTrack", track)
        pip:set_field("Camera", apip:get_field("Camera"))
        -- setup takes (Character, PlayerTrack). A bare setup() is rejected by REFramework ("Invalid number of
        -- arguments") and silently skipped, leaving the processor half-initialised (suspected Thief crash).
        pip:call("setup(app.Character, app.PlayerTrack)", pw, track)
        if not pip:get_field("Camera") then pip:set_field("Camera", apip:get_field("Camera")) end
        pip:call("selectProcessor")
        -- Lock-on: by default use the Arisen's own LockOnController, which DPC already rebinds to the pawn
        -- (Chara = pawn) at possession and which app.Player keeps updating. v0.7.0/0.7.1 built an orphan
        -- controller nobody else updates; LockOnController does async target finding (FindTargetMutex), and
        -- both Thief crashes were on engine worker threads during target-seeking skills.
        local alock = apip:get_field("Param"):get_field("LockOnCtrl")
        local lock = alock
        if cfg.native_own_lockon or not alock then
            lock = sdk.create_instance("app.LockOnController"):add_ref()
            lock:call("setup", pw, alock and alock:get_field("<ParamList>k__BackingField"))
        end
        local param = pip:get_field("Param")
        param:set_field("Chara", pw)
        param:set_field("Human", hu)
        param:set_field("PlayerTrack", track)
        param:set_field("LockOnCtrl", lock)
        -- The Arisen's Details all share pip.Param; a fresh pip leaves theirs nil.
        local di = pip:get_field("DetailInstances")
        for i = 0, di:get_Length() - 1 do
            local d = di[i]
            if d then d:set_field("Param", param) end
        end
        native.pip, native.param, native.lock = pip, param, lock
    end)
    if not ok then
        log_msg("Native controls: build failed (" .. tostring(err) .. ") -> using Mode 2 puppeteer")
        native_release()
        native.failed = true
        return false
    end
    native.job = state.pawn_job
    native.drive = cfg.native_drive or "player"
    native.t_start = os.clock()
    log_msg("Native controls ON for " .. tostring(state.pawn_name) .. " (" .. tostring(native.pip:get_field("Detail") and native.pip:get_field("Detail"):get_type_definition():get_name()) .. ")")
    return true
end

-- 0.9.172-dev13 played pawn sprint. pawn-dash-2 (2026-11-20): Dash held on the pawn's input, the pawn's processor
-- set DashSwitch + IsDash on the press with DashTriggerKeepTime 30, and dropped both when that ran out although
-- Dash was still held; the Arisen kept sprinting on the same held Dash. app.CharacterInput has DashOptionHandle (an
-- EnumOptionHandle<app.OptionTriggerType>: Trigger 0 / Hold 1, the game's Dash option) and isConvertDashToKeepDash;
-- the pawn's own CharacterInput carries no such handle from the player's options. Give it the Arisen's.
R.dash_opt_take = function(inp)
    if not (cfg.native_dash_opt and inp and state.arisen_input) then return nil end
    local orig
    local ok, err = pcall(function()
        orig = inp:get_field("DashOptionHandle")
        local h = state.arisen_input:get_field("DashOptionHandle")
        if h then inp:set_field("DashOptionHandle", h) end
    end)
    if not ok then dev_error("dash option", err) end
    return { v = orig }
end
R.dash_opt_put = function(inp, saved)
    if not (inp and type(saved) == "table") then return end
    pcall(function() inp:set_field("DashOptionHandle", saved.v) end)
end
-- v0.9.167 hip bow skills (see the main-loop block): hold the aim flags while a played Archer's skill is in its
-- Prepare / Ready / charge stage. st keeps whether it was holding (counted once per hold).
R.hip_main = {}
R.hip_aim_hold = function(inp, chara, st)
    local _, up = R.node_names(chara) -- node_names is defined further down
    up = up or ""
    local hold = up:find("Job02_SkillAttack", 1, true) ~= nil and up:find("Cancel", 1, true) == nil
        and (up:find("Prepare", 1, true) or up:find("Ready", 1, true) or up:find("Charge", 1, true)) ~= nil
    local AIMF = (S.ACTION_FLAGS["AimHold"] or 0) | (S.ACTION_FLAGS["JobSpecialAction"] or 0)
    if hold and AIMF ~= 0 then
        local on0 = field(inp, "ButtonOnFlags") or 0
        if (on0 & AIMF) ~= AIMF then
            set_field(inp, "ButtonOnFlags", on0 | AIMF)
            if not st.on then R.hip_aim_n = (R.hip_aim_n or 0) + 1 end
        end
        st.on = true
    else
        st.on = false
    end
end
-- right before an extra played pawn's processor update (player 2's R.s2, players 3+)
R.s2_pre = function(s)
    R.dash_keep(s.input)
    if cfg.pawn_hip_skill_aim and s.job == 2 and s.input and s.chara then
        s.hip = s.hip or {}
        pcall(R.hip_aim_hold, s.input, s.chara, s.hip)
    end
end
-- 0.9.179-dev19 (Nexus report 2026-11-28: one press keeps the Arisen sprinting, a pawn needs the button held; seen in a side-by-side race with left-stick clicks, where the pawn slowed down).
-- Read from the game (4.1.0.0): PlayerInputProcessor.updateDashRequest keeps RequestDash while Dash is held, or while
-- Human.IsDash is true; IsDash is cleared by Human.update every frame and set again by the locomotion action only while
-- the move speed is at sprint speed. The Arisen's sprint stays at that speed through
-- HumanNormalLocomotionAction.updateSpeedUpOnStartDash, which runs for CharacterManager.ManualPlayer only (on the
-- player-identity list), so after a tap the pawn's speed settles, IsDash drops and the request ends. A tapped sprint
-- (the Sprint option on "press once", OptionTriggerType 0) is latched here per input: Dash (and KeepDash) are held for
-- the pawn while the left stick stays pushed, as if the button were held, and the latch ends once the stick is let go.

R.dash_latch = {}
R.dash_opt = function()
    local now = os.clock()
    if R.dash_opt_t and now - R.dash_opt_t < 1.0 then return R.dash_opt_v end
    R.dash_opt_t = now
    pcall(function()
        local h = state.arisen_input and state.arisen_input:get_field("DashOptionHandle")
        R.dash_opt_v = h and h:call("get_CurrentValue") or nil
    end)
    return R.dash_opt_v
end
R.dash_keep = function(inp)
    if not (cfg.native_dash_keep and inp) then return end
    local fd, fk = S.ACTION_FLAGS.Dash or 0, S.ACTION_FLAGS.KeepDash or 0
    if fd == 0 or fk == 0 then return end
    pcall(function()
        local on = inp:get_field("ButtonOnFlags") or 0
        if cfg.native_sprint_latch ~= false then
            local a = inp:get_address()
            local la = R.dash_latch[a]
            local mag = inp:get_field("<AxisMagnitudeL>k__BackingField") or 0.0
            local trg = inp:get_field("ButtonTriggerFlags") or 0
            if (trg & fd) ~= 0 and R.dash_opt() == 0 then
                la = { low = 0 }
                R.dash_latch[a] = la
                R.dash_latches = (R.dash_latches or 0) + 1
            end
            if la then
                if mag < 0.3 then la.low = la.low + 1 else la.low = 0 end
                if la.low > 6 then
                    R.dash_latch[a] = nil
                elseif (on & fd) == 0 then
                    on = on | fd
                    R.dash_held_n = (R.dash_held_n or 0) + 1
                end
            end
        end
        if (on & fd) ~= 0 then inp:set_field("ButtonOnFlags", on | fk) end
    end)
end

local coop_target_tick -- v0.9.12, defined below (after native_release / native_build)
-- Returns true when the native processor handled this frame (DPC's puppeteer is then skipped).
local function native_tick()
    local pip = native.pip
    if not (cfg.native_controls and pip and not native.failed) then return false end
    if native.job ~= state.pawn_job then
        native.job = state.pawn_job
        if cfg.native_skip_thief and state.pawn_job == 4 then
            native_release()
            return false
        end
        pcall(pip.call, pip, "selectProcessor") -- vocation changed: pick that job's Detail
    end
    -- Self-check for the app.Player.update slot (see native_player_hook): fall back if it never fires or never
    -- sees the input DPC mirrored this frame.
    if native.drive == "player" then
        local age = os.clock() - native.t_start
        if age > 1.0 and native.hook_frames == 0 then
            native.drive = "pre"
            log_msg("Native controls: app.Player.update slot never fired -> driving at pre-UpdateBehavior")
        elseif native.mirror_input_frames > 120 and native.hook_input_frames == 0 then
            native.drive = "pre"
            log_msg("Native controls: input already cleared at app.Player.update -> driving at pre-UpdateBehavior")
        else
            return true -- the hook runs pip:update() this frame
        end
    end
    coop_target_tick()
    R.dash_keep(state.pawn_input)
    if R.p1_main_clamp then pcall(R.p1_main_clamp) end -- 0.9.179-dev6
    local ok, err = pcall(pip.call, pip, "update")
    native.frames = native.frames + 1
    if R.free_face then pcall(R.free_face, state.pawn_chara) end -- dev133
    if R.aim_point then R.aim_point() end
    if R.after_input then R.after_input(state.pawn_chara, pip) end -- dev36
    if ok then return true end
    return false
end


-- v0.9.12 co-op auto-target. In co-op player 2's pawn gets a LockOnController of its own (so it can't steal player 1's
-- lock-on), but nothing updates that controller, so it never had a target: skills like Burst Strike and pawn shots
-- went straight ahead with no homing. Each frame, right before the pawn's processor runs, pick the best enemy
-- (nearest, weighted by how far off the pawn's facing it is) and set it as that controller's target, the same call
-- the Arisen brain uses on his own lock-on (verified live 2026-11-10). No finder is called or hooked.
-- v0.9.140 the game's own lock-on ranges, read once per vocation and kept (requested: read the ranges from the game once and keep them). app.LockOnRangeParameterList (the lock-on
-- controller's ParamList): per vocation a list of entries (Default, NormalAttack, SubNormalAttack, CustomSkill per
-- skill, Special), each with distance / angle tiers. Kept as plain numbers: the longest distance of the vocation's
-- Default and attack entries, and the longest per skill. Read live 2026-11-17: Archer default 30 m (Meteor Shot 40),
-- Mystic Spearhand default 5 m, attacks 7 - 12.5 m. Normal possession needs no number at all (the game's own search
-- runs for the pawn with these ranges); co-op's auto-target uses them in place of the fixed 15 m.
R.lock_ranges = function(job)
    R.lock_range_cache = R.lock_range_cache or {}
    local c = R.lock_range_cache[job]
    if c ~= nil then return c or nil end
    R.lock_range_cache[job] = false -- one attempt per vocation, whatever happens
    local ok, err = pcall(function()
        local lk = native.lock or state.arisen_lockon_ctrl
        local pl = lk and lk:call("get_ParamList")
        local arr = pl and pl:get_field("Parameters")
        if not arr then return end
        local function longest(tp)
            local m, rs = 0, tp:get_field("Ranges")
            if rs then
                for i = 0, rs:call("get_Length") - 1 do
                    local rg = rs:call("Get", i)
                    local d = rg:get_field("Distance")
                    if rg:get_field("IsDisable") ~= true and type(d) == "number" and d > m then m = d end
                end
            end
            return m
        end
        for i = 0, arr:call("get_Length") - 1 do
            local jp = arr:call("Get", i)
            if jp:get_field("Job") == job then
                local out = { base = 0, skill = {}, n = 0 }
                local tps = jp:get_field("Parameters")
                for k = 0, tps:call("get_Length") - 1 do
                    local tp = tps:call("Get", k)
                    if tp:get_field("IsDisable") ~= true then
                        local at, d = tp:get_field("ActionType"), longest(tp)
                        out.n = out.n + 1
                        if at == 3 then
                            local id = tp:get_field("CustomSkillID")
                            if type(id) == "number" and d > (out.skill[id] or 0) then out.skill[id] = d end
                        elseif at ~= 4 and d > out.base then
                            out.base = d
                        end
                    end
                end
                if out.base > 0 then
                    R.lock_range_cache[job] = out
                    log_msg(string.format("Lock-on ranges from the game for %s: %.1f m (%d entries)", JOB_NAMES[job] or ("job " .. tostring(job)), out.base, out.n))
                end
                return
            end
        end
    end)
    if not ok then dev_error("lock ranges", err) end
    return R.lock_range_cache[job] or nil
end
-- the longest range the played pawn can use right now: its vocation's own, or a longer one of an equipped skill
R.lock_range_now = function()
    local c = state.pawn_job and R.lock_ranges(state.pawn_job)
    if not c then return nil end
    local r = c.base
    for _, id in ipairs(state.pawn_skills or {}) do
        local d = c.skill[id]
        if d and d > r then r = d end
    end
    return r
end

R.OVERLAY_CAMS = { [0] = true, [1] = true, [2] = true, [3] = true, [5] = true, [6] = true, [7] = true, [8] = true, [9] = true, [15] = true }

-- 0.9.172-dev24: an enemy's body radius (its character controller's, capped at 8 m), cached per object
R.radius_cache = setmetatable({}, { __mode = "k" })
R.body_radius = function(e)
    local v = R.radius_cache[e]
    if v == nil then
        local ok, r = pcall(function() return e:call("get_OriginalCharaControllerRadius") end)
        v = (ok and type(r) == "number" and r > 0) and math.min(r, 8.0) or 0.0
        R.radius_cache[e] = v
    end
    return v
end

R.ta_colors = { { "Gold", 0x20B0FF }, { "Cyan", 0xFFD040 }, { "Green", 0x50E050 }, { "Magenta", 0xF050E0 },
                 { "Red", 0x4040FF }, { "White", 0xF0F0F0 } }
R.ta = { pin = nil, r3_t = nil, flick = 0, req = nil }
-- 0.9.173, the strongest colours first: the default per player and the menu order. The numbers in R.ta_colors stay as they were, because saved
-- settings store them; only the order shown and the defaults change.

R.COLOR_ORDER = { 2, 6, 3, 4, 5, 1 }
R.np_color = function(n) return R.COLOR_ORDER[n] or 1 end -- index into R.ta_colors
-- 0.9.173-dev1: one colour
-- per player drives their target dot, their join / kept glow and Camera Distance's off-screen marker. Players 1 and 2
-- keep the marker-colour settings they already had; players 3+ are in cfg.coop_colors["p<n>"].
-- n = the seat (dev51); the settings window and anything that counts people asks R.person_color
R.player_color = function(n) return R.person_color(R.person and R.person(n) or n) end
R.person_color = function(n)
    local v
    if n == 1 then v = cfg.coop_aim_p1_color elseif n == 2 then v = cfg.coop_aim_p2_color
    else v = (cfg.coop_colors or {})["p" .. n] end
    v = math.tointeger(tonumber(v) or 0)
    if not v or not R.ta_colors[v] then v = R.np_color(n) end
    return v
end
R.set_player_color = function(n, v)
    if n == 1 then cfg.coop_aim_p1_color = v elseif n == 2 then cfg.coop_aim_p2_color = v
    else cfg.coop_colors = cfg.coop_colors or {}; cfg.coop_colors["p" .. n] = v end
end
R.player_abgr = function(n) return 0xFF000000 | R.ta_colors[R.player_color(n)][2] end
-- The game's rim lights come in fixed colours: each marker colour gets the closest one. White: Counterslash, pure white and steady (white-glow-2, 2026-11-22). Tried before: AstralBody (not white), RimLightInteractGimmic
-- (white but flashing, too much for co-op). The Preview button in the settings shows each one.

R.COLOR_GLOWS = { [1] = "RimLightInteractLarge", [2] = "AstralPlayer", [3] = "ChRecovery", [4] = "RimLightSummon",
                  [5] = "Berserker", [6] = "Counterslash" }
R.player_glow = function(n) return R.COLOR_GLOWS[R.player_color(n)] or "AstralPlayer" end
R.ta_note = function(text) R.note = { text = text, t_end = os.clock() + 1.5 } end
R.ta_p1_target = function()
    local c = nil
    pcall(function()
        local t = state.arisen_lockon_ctrl and state.arisen_lockon_ctrl:call("get_Target")
        c = t and t:call("get_Character")
    end)
    if c and brain_alive(c) then return c end
    return nil
end
R.ta_p2_input = function(btn, pv, srx, sry)
    local a = R.ta
    if R.own_view_aim() then -- dev54: in split screen the right stick and R3 are the camera's, as alone: they pick no targets
        a.req, a.pin, a.r3_t, a.fl_t0 = nil, nil, nil, nil
        R.part.pw.hold = nil
        return btn
    end
    local r3 = pv.RStickPush or 0x2000
    local now = os.clock()
    local rx, ry = srx or S.pad_stick_rx or 0.0, sry or S.pad_stick_ry or 0.0 -- dev93: or the stick given (pawns mode)
    -- dev88: R3 held + right stick = parts of his target (R.part_input); then the R3 tap / long press does nothing
    local held = (btn & r3) ~= 0
    local used = false
    if cfg.coop_aim_parts ~= false then
        local cur = coop.tgt
        if cur and not brain_alive(cur) then cur = nil end
        used = R.part_input(R.part.pw, held, rx, ry, cur)
        if R.part.pw.used then a.r3_long = true end
    end
    if held then
        if not a.r3_t then a.r3_t, a.r3_long = now, false end
        if not a.r3_long and now - a.r3_t >= 0.6 then a.r3_long = true; a.req = "p1" end
    elseif a.r3_t then
        if not a.r3_long and not used then a.req = "toggle" end
        a.r3_t = nil
    end
    if R.part.pw.hold then return btn & ~r3 end
    if cfg.coop_aim_flick == "quick" then
        if a.flick == 0 then
            if not state.is_aiming and math.abs(rx) > 0.7 and math.abs(rx) > math.abs(ry) * 1.2 then
                a.flick = rx > 0 and 1 or -1
                a.req = a.flick > 0 and "right" or "left"
            end
        elseif math.abs(rx) < 0.3 then
            a.flick = 0
        end
        return btn & ~r3
    end
    -- 0.9.172 (reported: the target still changed with the right stick): a deliberate flick only.
    -- From rest, the stick reaches near-full sideways within 0.2 s, then comes back to rest within 0.5 s; the switch
    -- happens on the way back. Resting a thumb on the stick, a slow push or holding it out does nothing.
    -- dev11: coop-aim-2 counted flicks in pairs 0.2 - 0.4 s apart: the stick springs back past centre and the
    -- rebound read as a second flick. A new flick now needs the stick at rest for 0.12 s first, and none starts
    -- within 0.3 s of the last one.
    a.who = "pawn side"
    local d = R.flick_step(a, rx, ry, now)
    if d and not state.is_aiming then a.req = d > 0 and "right" or "left" end
    return btn & ~r3
end
-- 0.9.172-dev20: the deliberate-flick detector (was inline for player 2), shared with player 1. State a; returns
-- 1 / -1 on the frame a flick completes (stick back at rest), else nil.
-- dev111 (reported on dev110: some flicks did nothing. Small quick ones were kept from the camera and did not switch the target either). The camera gate (R.cam_gate) and the flick detector judged a push by different rules, so a short push
-- short of 0.85 was held back from the camera and not a flick either. Now one rule decides every push, judged when
-- it comes back to rest:
--   * short push: back to rest while the camera is still holding it back (R.FLICK.hold, 0.12 s), at least 0.4
--     sideways, more sideways than up / down -> a flick. The camera never moved, so it never falls in a gap.
--   * full flick: 0.7 sideways within 0.12 s of leaving rest (the camera stays still for the whole push), back to
--     rest within 0.5 s -> a flick. Held out longer = none (0.9.172).
--   * anything else is the camera's (it moves after 0.12 s).
-- No wait between flicks. The spring-back past centre is told apart by how it moves: the other way, within 0.15 s of
-- the flick, with under 0.05 s at rest between. Each push is logged in R.flick_log (last 24) with the reason.



R.FLICK = { hold = 0.12, small = 0.35, small_dur = 0.2, fire = 0.7, rise = 0.12, held = 0.35, rest = 0.25, rb_rest = 0.05, rb_win = 0.15 }
R.flick_log = {}
local function flick_note(a, res, dur)
    local L = R.flick_log
    L[#L + 1] = string.format("%.2f %s %s peak %.2f up %.2f, %.2fs, rest before %.2f", os.clock(), tostring(a.who or "?"), res,
        a.fl_pk or 0, a.fl_pky or 0, dur or 0, a.fl_rest_len or -1)
    if #L > 24 then table.remove(L, 1) end
end
R.flick_step = function(a, rx, ry, now)
    local F = R.FLICK
    local m = math.sqrt(rx * rx + ry * ry)
    if m < F.rest then
        local out = nil
        if a.fl_t0 and a.fl_fired then -- dev123: this push already counted on the way out
            a.fl_rel_t = now
            a.fl_t0, a.fl_fired = nil, nil
        end
        if a.fl_t0 then -- a push ended: judge it
            local dur = now - a.fl_t0
            local pk = a.fl_pk or 0.0
            local dir = pk > 0 and 1 or -1
            local side = math.abs(pk) >= (a.fl_pky or 0.0)
            -- dev112: + 0.05 s so a push let go just as the camera takes it over (R.cam_gate, at F.held) still counts
            local big = a.fl_big_t ~= nil and now - a.fl_big_t <= F.held + 0.05
            -- dev112: up to 0.2 s (log: a 0.16 s flick to 0.59 went to the camera for a few frames and felt eaten)
            local small = dur <= F.small_dur and math.abs(pk) >= F.small
            local why
            if not side then why = "up / down"
            elseif not (big or small) then why = a.fl_big_t and "held out" or (dur <= F.small_dur and "too small" or "camera")
            elseif a.fl_rest_len == nil then why = "never at rest"
            elseif dir ~= a.fl_last_dir and a.fl_rel_t and a.fl_t0 - a.fl_rel_t <= F.rb_win and a.fl_rest_len < F.rb_rest then why = "spring-back" end
            if why then flick_note(a, why, dur)
            else
                out = dir
                a.fl_last_dir, a.fl_rel_t = dir, now
                a.flick_n = (a.flick_n or 0) + 1
                flick_note(a, dir > 0 and "RIGHT" or "LEFT", dur)
            end
            a.fl_t0 = nil
        end
        if not a.fl_rest then a.fl_rest = now end
        return out
    end
    if not a.fl_t0 then -- a push starts
        a.fl_t0, a.fl_big_t, a.fl_pk, a.fl_pky = now, nil, 0.0, 0.0
        a.fl_rest_len = a.fl_rest and (now - a.fl_rest) or nil
        a.fl_rest = nil
    end
    if math.abs(rx) > math.abs(a.fl_pk) then a.fl_pk = rx end
    if math.abs(ry) > a.fl_pky then a.fl_pky = math.abs(ry) end
    -- swung through to the other side: judged by the larger swing
    if a.fl_pk ~= 0.0 and (rx > 0) ~= (a.fl_pk > 0) and math.abs(rx) > 0.5 then a.fl_big_t = nil end
    if not a.fl_big_t and math.abs(rx) >= F.fire and math.abs(rx) >= math.abs(ry) and now - a.fl_t0 <= F.rise then
        a.fl_big_t = now
        -- dev123 (reported: a flick out and hold did not move the target, and later the camera turned): a full flick (0.7 sideways within 0.12 s) switches the target the moment it gets there, held or
        -- not; holding on after that still hands the stick to the camera (R.cam_gate, eased). The checks are the same
        -- as at the end of a push: sideways, seen at rest first, not the spring-back.


        local dir = rx > 0 and 1 or -1
        local why
        if a.fl_rest_len == nil then why = "never at rest"
        elseif dir ~= a.fl_last_dir and a.fl_rel_t and a.fl_t0 - a.fl_rel_t <= F.rb_win and a.fl_rest_len < F.rb_rest then why = "spring-back" end
        if not why and cfg.coop_flick_on_out ~= false then
            a.fl_fired = true
            a.fl_last_dir = dir
            a.flick_n = (a.flick_n or 0) + 1
            flick_note(a, (dir > 0 and "RIGHT" or "LEFT") .. " (on the way out)", now - a.fl_t0)
            return dir
        end
    end
    return nil
end
-- dev113 (reported on dev112: a left flick did nothing; flick log: the player was already on the leftmost goblin). A flick toward an edge with nothing further that way wraps round to
-- the farthest enemy on the other side, so every flick changes the target when there is another one
-- (coop_aim_flick_wrap, on). items: { e = enemy, sx = screen x }. The outcome goes into R.flick_log.
-- dev115 (reported: a missed flick; flick log: 'no other enemy (0 others)' with two goblins near): flick picks ran in the game-update callback and
-- placed enemies with draw.world_to_screen, which belongs to the drawing callback and there sometimes answers nothing,
-- so every enemy was skipped. Now the side order comes from the camera itself: the tangent of each enemy's angle left
-- or right of where the camera looks (only the order matters). Enemies behind the camera or far outside the view
-- (beyond about 55 degrees) are not candidates.
-- dev116 (still missed on dev115, with three goblins in range): when the camera
-- can't be read the side order falls back to the character's own facing (from his position, sideways = his right),
-- and the last good camera is reused for up to 1 s first. R.view_src says which one a pick used (in the flick log).


R.view_cam = function(ch)
    local ok, m, p = pcall(function()
        local tr = R.primary_cam():call("get_GameObject"):call("get_Transform")
        return tr:call("get_WorldMatrix"), tr:call("get_Position")
    end)
    local now = os.clock()
    if ok and m and p then
        local r, z = m[0], m[2] -- right; the camera looks along -z
        local c = { px = p.x, py = p.y, pz = p.z, rx = r.x, ry = r.y, rz = r.z, fx = -z.x, fy = -z.y, fz = -z.z }
        if c.fx == c.fx and (c.fx ~= 0 or c.fz ~= 0) then
            R.view_good, R.view_good_t, R.view_src = c, now, "camera"
            return c
        end
    end
    if R.view_good and now - (R.view_good_t or 0) < 1.0 then R.view_src = "last camera"; return R.view_good end
    if ch then
        local x, y, z = brain_pos(ch)
        local f = brain_facing(ch)
        if x and f then
            R.view_src = "facing"
            local fx, fz = math.sin(f), math.cos(f)
            -- right of facing (x, z) is (-z, x) or (z, -x): checked against the camera's convention in the fake game
            return { px = x, py = y + 1.2, pz = z, rx = -fz, ry = 0, rz = fx, fx = fx, fy = 0, fz = fz }
        end
    end
    R.view_src = "none"
    return nil
end
R.view_x = function(c, x, y, z)
    if not (c and x) then return nil end
    local vx, vy, vz = x - c.px, (y + 1.2) - c.py, z - c.pz
    local f = vx * c.fx + vy * c.fy + vz * c.fz
    if f < 0.3 then return nil end
    local t = (vx * c.rx + vy * c.ry + vz * c.rz) / f
    if math.abs(t) > 1.45 then return nil end
    return t
end
R.SIDE_EPS = 0.002 -- dev115: in view-tangent units (was 1 pixel)
R.side_pick = function(items, cx, dir, who)
    local pick, gap, far, fgap = nil, nil, nil, nil
    for _, it in ipairs(items) do
        local dx = it.sx - cx
        if (dir > 0 and dx > R.SIDE_EPS) or (dir < 0 and dx < -R.SIDE_EPS) then
            if not gap or math.abs(dx) < gap then pick, gap = it, math.abs(dx) end
        elseif math.abs(dx) > R.SIDE_EPS then
            if not fgap or math.abs(dx) > fgap then far, fgap = it, math.abs(dx) end
        end
    end
    R.side_last_n = #items -- dev118: 0 = nothing could be placed this time (the caller retries)
    local how = "next"
    -- dev119 (going round to the other side was not intuitive): off by
    -- default; a new key (coop_aim_wrap) so a config saved with dev113's on does not keep it
    if not pick and far and cfg.coop_aim_wrap == true then pick, how = far, "wrapped" end
    local L = R.flick_log
    L[#L + 1] = string.format("%.2f %s   -> %s (%d others; %s)", os.clock(), tostring(who or "?"),
        pick and (how .. " " .. tostring(call(pick.e, "get_CharaIDString"))) or "no other enemy", #items,
        tostring(R.side_dbg or ("view " .. tostring(R.view_src))))
    R.side_dbg = nil
    if #L > 24 then table.remove(L, 1) end
    return pick and pick.e or nil
end
-- 0.9.172-dev20: camera share of a right stick when flicks are targeting: nothing for the first 0.12 s after it
-- leaves rest, and nothing at all for a push that reaches full sideways within 0.2 s (a flick) until it is back at
-- rest. A slow push turns the camera after that short delay.
R.cam_gate = function(g, rx, ry, now)
    local F = R.FLICK
    if math.sqrt(rx * rx + ry * ry) < F.rest then g.t0, g.fl = nil, false; return 0.0, 0.0 end -- dev111: same rest as flicks
    if not g.t0 then g.t0, g.fl, g.ease_t0 = now, false, nil end
    -- dev111: the same push the flick detector takes (R.FLICK) keeps the camera still
    if not g.fl and math.abs(rx) >= F.fire and math.abs(rx) >= math.abs(ry) and now - g.t0 <= F.rise then g.fl, g.fl_t = true, now end
    -- dev112 (reported: a small push left that slowly grew to full range did not move the camera either; flick log: held out for 5.53 s): a flick held out past R.FLICK.held (0.5 s) is
    -- no flick any more (the detector says "held out"), so the camera takes the push from then on instead of the stick
    -- being dead until it went back to rest.
    -- dev114, the camera eases in when it takes over from a flick: coop_flick_cam_takeover (on; off = a
    -- held-out flick keeps the camera still until the stick is back at rest, as before dev112), coop_flick_cam_ease
    -- (seconds from still to the stick's full speed, smoothstep; 0 = at once).
    -- dev124, an adjustable wait before it does: coop_flick_cam_delay (s, default 0.2; was R.FLICK.held, 0.35)




    if g.fl and cfg.coop_flick_cam_takeover ~= false and now - g.fl_t > (cfg.coop_flick_cam_delay or 0.2) then g.fl, g.ease_t0 = false, now end
    if g.fl or now - g.t0 < F.hold then return 0.0, 0.0 end
    if g.ease_t0 then
        local e = cfg.coop_flick_cam_ease or 0.6
        local k = e > 0 and math.min(1.0, (now - g.ease_t0) / e) or 1.0
        if k >= 1.0 then g.ease_t0 = nil else k = k * k * (3.0 - 2.0 * k); return rx * k, ry * k end
    end
    return rx, ry
end
R.ta_sx = function(c)
    local ok, sp = pcall(draw.world_to_screen, Vector3f.new(c.x, c.y + 1.2, c.z))
    if ok and sp then return sp.x end
    return nil
end
R.ta_resolve = function(req, best, bd, cands)
    local a = R.ta
    local function find(ch)
        for _, c in ipairs(cands) do if same_obj(c.e, ch) then return c end end
        return nil
    end
    if req == "toggle" then
        if a.pin then
            a.pin = nil
            R.ta_note("Player " .. R.person(R.main_seat()) .. ": automatic target")
        else
            a.pin = coop.tgt or best
            if a.pin then R.ta_note("Player " .. R.person(R.main_seat()) .. ": target kept") end
        end
    elseif req == "p1" then
        local t = R.ta.p1 or R.ta_p1_target()
        if t and find(t) then
            a.pin = t
            R.ta_note("Player " .. R.person(R.main_seat()) .. ": same target as the Arisen's player")
        else
            R.ta_note("Player 1 has no target in range")
        end
    elseif req == "left" or req == "right" then
        local cur = find(a.pin or coop.tgt)
        local vc = R.view_cam(state.pawn_chara) -- dev115: camera-based side order
        local cx = (cur and R.view_x(vc, cur.x, cur.y, cur.z)) or 0.0
        local items = {}
        for _, c in ipairs(cands) do
            if not (cur and same_obj(c.e, cur.e)) then
                local sx = R.view_x(vc, c.x, c.y, c.z)
                if sx then items[#items + 1] = { e = c.e, sx = sx } end
            end
        end
        R.side_dbg = string.format("cands %d, view %s", #cands, tostring(R.view_src)) -- dev116
        local pick = R.side_pick(items, cx, req == "right" and 1 or -1, "pawn side") -- dev113: wraps
        if pick then a.pin = pick end
        -- dev118 (lab and log: "-> no other enemy (0 others; cands 0)" then, 0.03 s later, "-> next (cands 3)"): the target
        -- tick runs from more than one place in a frame and the enemy list can be empty in one of them; a flick
        -- that met an empty list is tried again on the next ticks for up to 0.3 s instead of being lost.
        if not pick and #items == 0 then a.req_retry, a.req_retry_until = req, os.clock() + 0.3 end
    end
    if a.pin then
        local c = find(a.pin)
        if c and brain_alive(a.pin) then return a.pin, c.d end
        -- dev97 (reported: the target ring of a played pawn went on and off without any input; recorder: the kept target was dropped with no candidates): the candidates are the enemies in his facing cone,
        -- so a kept target was dropped whenever he turned away. Kept while it lives and is within 1.5 x the range.

        if brain_alive(a.pin) and state.pawn_chara then
            local px, _, pz = brain_pos(state.pawn_chara)
            local ex, _, ez = brain_pos(a.pin)
            if px and ex then
                local d = math.sqrt((ex - px) ^ 2 + (ez - pz) ^ 2)
                if d <= (coop.tgt_range or cfg.coop_target_range or 15.0) * 1.5 then return a.pin, d end
            end
        end
        a.pin = nil
    end
    return best, bd
end
R.ta_bones = { "Spine_2", "Spine_1", "Spine_0", "Hip" }
R.ta_joints, R.ta_last = {}, {}
R.ta_screen = function(ch)
    local okad, a = pcall(ch.get_address, ch)
    if not okad then return nil end
    local now = os.clock()
    local x, y
    pcall(function()
        local tf = ch:call("get_Transform")
        local body = tf:call("get_Position")
        if not body then return end
        local j = R.ta_joints[a]
        if j == nil then
            j = false
            for _, bn in ipairs(R.ta_bones) do
                local okj, jj = pcall(tf.call, tf, "getJointByName(System.String)", bn)
                if okj and jj then j = jj; break end
            end
            R.ta_joints[a] = j
        end
        local px, py, pz = body.x, body.y + 1.2, body.z
        if j then
            local okp, jp = pcall(j.call, j, "get_Position")
            if okp and jp then
                local dx, dy, dz = jp.x - body.x, jp.y - body.y, jp.z - body.z
                if dx * dx + dy * dy + dz * dz < 144 then px, py, pz = jp.x, jp.y, jp.z else R.ta_joints[a] = nil end
            end
        end
        local sp = draw.world_to_screen(Vector3f.new(px, py, pz))
        if sp then x, y = sp.x, sp.y end
    end)
    if x then
        R.ta_last[a] = { x = x, y = y, t = now }
        return x, y
    end
    local l = R.ta_last[a]
    if l and now - l.t < 0.4 then return l.x, l.y end
    return nil
end
R.ta_calc = function() end
-- dev128 (no target ring while aiming: Archer free aim shoots where the body faces, so the
-- ring on the lock target only gets in the way): is the played character ch holding the aim button? Read from his
-- own input's ButtonOnFlags (AimHold). The hip bow skills' held aim (R.hip_aim_hold) does not count: those shots go
-- to the target, so the ring stays.
R.aim_latch = {}
R.aim_tail = {}
R.aim_held_of = function(ch)
    if not ch then return false end
    local AIMF = S.ACTION_FLAGS and S.ACTION_FLAGS["AimHold"] or 0
    if AIMF == 0 then return false end
    local a = ch:get_address()
    -- only the bow vocations aim (Archer 2, Magick Archer 8): a Mage's or Sorcerer's R1 is a shield spell (the tester)
    local function hit(c, inp, hip, job)
        if not (c and inp) or c:get_address() ~= a then return nil end
        if job == nil then
            pcall(function() job = c:call("get_Human"):call("get_JobContext"):get_field("CurrentJob") end)
        end
        if job ~= 2 and job ~= 8 then return false end
        local on = ((field(inp, "ButtonOnFlags") or 0) & AIMF) ~= 0
        -- dev130 (live log, final-2: Triad Shot fired from held aim snapped to the ogre): a skill started while the
        -- player holds aim also turns on DPC's hip-skill hold (R.hip_aim_hold sees Job02_SkillAttack ... Prepare), which
        -- counted as "not aiming", so DPC wrote the target again for the whole skill. Aim held before the skill
        -- started stays aim until the button is let go (R.aim_latch, per character).
        local res
        if hip and hip.on then
            res = (R.aim_latch[a] and on) and true or false
        else
            res = on
        end
        -- dev131 (live log on dev130: "still snaps"): the aimed arrow leaves as the aim button is LET GO (AimHold drops
        -- the frame ShootNormalArrow / Shoot<Skill> starts), so DPC wrote the target that frame and the shot went to
        -- it. Aim stays on through the shot it fired: while his upper body is in that shot or its AimCancel (dev136: or any of his skill's nodes), at most 8 s.
        local now = os.clock()
        if res then
            R.aim_latch[a] = true
            R.aim_tail[a] = nil
            return true
        end
        if R.aim_latch[a] then
            R.aim_latch[a] = nil
            -- dev133: 3 s (Triad Shot / Whirling Arrow shoot for up to ~2 s; at 1 s the lock came back mid-skill).
            -- dev136 (bow_aim_lab, dev135): Triad Shot from aim stays in ShootTriadShot for 5+ s, and on player 2's pawn the
            -- face button of a skill drops AimHold (R1 + face becomes a skill press) before the skill's Prepare node, so
            -- the aim ended at Prepare and every skill from aim snapped. The tail now lasts while the upper body is in
            -- any of his skill's nodes (Prepare / Ready / Shoot), the aimed shot or AimCancel, up to 8 s.
            R.aim_tail[a] = now + 8.0
        end
        local tail = R.aim_tail[a]
        if tail then
            local up = ""
            pcall(function() local _, u = R.node_names(c); up = u or "" end)
            if now < tail and (up:find("Shoot", 1, true) or up:find("AimCancel", 1, true) or up:find("StartAim", 1, true)
                or up:find("SkillAttack", 1, true)) then
                return true
            end
            R.aim_tail[a] = nil
        end
        return false
    end
    local r = hit(state.pawn_chara, state.pawn_input, R.hip_main, state.pawn_job)
    if r == nil and R.s2 and R.s2.active then r = hit(R.s2.chara, R.s2.input, R.s2.hip, R.s2.job) end
    if r == nil then
        for _, sl in pairs(R.np and R.np.slots or {}) do
            if sl.active then r = hit(sl.chara, sl.input, sl.hip, sl.job); if r ~= nil then break end end
        end
    end
    if r == nil then r = hit(state.arisen_chara, state.arisen_input, nil, nil) end
    return r == true
end
R.ta_aimfa = {}
-- dev132 (reported on dev131: an aimed arrow now goes where it should, skills still snap to a target; dev129/130 logs: the
-- lock-on and AimCharacter are set on the very frame a skill's Prepare node starts, before DPC can drop them): the game
-- finds that target itself, LockOnController.findAndSetTarget (called from LockOnController.updateLockOn, which the
-- input processor runs with the skill's lock-on option; see R.sr_rt_hook). While a played bow user aims, that search
-- is skipped for his controller (R.free_aim_locks, by address): his skill goes where he aims, like the arrow.
-- Main thread (the processor update DPC calls in UpdateBehavior); allocation-free when nobody aims.
R.free_aim_locks = {}
R.free_aim_last = -10.0
-- marks expire after 0.5 s unrefreshed (a character no longer played never leaves his lock-on skipping)
R.free_aim_mark = function(lk, on)
    if not lk then return end
    local a = lk:get_address()
    if on then
        local now = os.clock()
        R.free_aim_locks[a] = now
        R.free_aim_last = now
    elseif R.free_aim_locks[a] then
        R.free_aim_locks[a] = nil
    end
end
-- 0.9.180-dev22 (reported, split screen: when player 2 casts from very far away, the ring shows on the enemy for a moment; recorded: she stood ~140 m from the griffin, the Arisen ~6 m). The distances in the game's lock-on list
-- are the Arisen's until a chant runs (R.lkv). The skill press itself searches first (PlayerInputProcessorDetail
-- .processCustomSkill -> updateLockOn -> findAndSetTarget), so she locked what is near HIM; once measured from her it
-- was too far and the game let go. So what this search picks for a played character other than the Arisen in split
-- screen is checked against that character's own distance: past the longest range the game gives the vocation, it is
-- dropped right there. Same thread as the search (see above). Switch split_lock_own_range; counts R.lfar.

R.lfar = { n = 0, err = 0 }
R.lfar_range = function(ch)
    local a, job = ch:get_address(), nil
    if state.pawn_chara and a == state.pawn_chara:get_address() then job = state.pawn_job
    elseif R.s2 and R.s2.active and R.s2.chara and a == R.s2.chara:get_address() then job = R.s2.job
    else
        for _, sl in pairs(R.np and R.np.slots or {}) do
            if sl.active and sl.chara and a == sl.chara:get_address() then job = sl.job end
        end
    end
    local c = job and R.lock_ranges(job)
    if not c then return nil end
    local m = c.base
    for _, d in pairs(c.skill) do if d > m then m = d end end
    return m
end
R.lfar_check = function(lk)
    local ch = lk:get_field("Chara")
    if not ch then return end
    if state.arisen_chara and ch:get_address() == state.arisen_chara:get_address() then return end
    local t = lk:call("get_Target")
    local e = t and t:call("get_Character")
    if not e then return end
    local max = R.lfar_range(ch)
    if not max then return end
    local p, q = ch:call("get_Transform"):call("get_Position"), e:call("get_Transform"):call("get_Position")
    local d = math.sqrt((p.x - q.x) ^ 2 + (p.y - q.y) ^ 2 + (p.z - q.z) ^ 2)
    if d - R.body_radius(e) > max + 5.0 then -- 5 m: a large enemy's parts reach further than its middle
        R.ar_lock_drop(lk)
        R.lfar.n, R.lfar.d, R.lfar.max = R.lfar.n + 1, d, max
    end
end
R.free_aim_pre = function(args)
    local now = os.clock()
    if cfg.split_lock_own_range ~= false and state.active and R.lfar.err < 20 and R.views_on and R.views_on() then
        thread.get_hook_storage()["lfar"] = args[2]
    end
    if now - R.free_aim_last > 0.5 then return nil end
    local t = R.free_aim_locks[sdk.to_int64(args[2])]
    if not t or now - t > 0.5 then return nil end
    R.free_aim_skips = (R.free_aim_skips or 0) + 1
    thread.get_hook_storage()["fa_skip"] = true
    return sdk.PreHookResult.SKIP_ORIGINAL
end
R.free_aim_post = function(retval)
    local hs = thread.get_hook_storage()
    local la = hs["lfar"]
    hs["lfar"] = nil
    if hs["fa_skip"] then hs["fa_skip"] = nil; return sdk.to_ptr(0) end
    if la then
        local ok, err = pcall(function()
            local lk = sdk.to_managed_object(la)
            if lk then R.lfar_check(lk) end
        end)
        if not ok then R.lfar.err = R.lfar.err + 1; R.lfar.last_err = tostring(err) end
    end
    return retval
end
R.free_aim_hook = function()
    if R.free_aim_hooked then return end
    R.free_aim_hooked = true
    local td = sdk.find_type_definition("app.LockOnController")
    local m = td and td:get_method("findAndSetTarget")
    if not m then R.free_aim_hook_err = "no app.LockOnController.findAndSetTarget"; return end
    local ok, err = pcall(sdk.hook, m, R.free_aim_pre, R.free_aim_post)
    if not ok then R.free_aim_hook_err = tostring(err) end
end
pcall(R.free_aim_hook)
-- dev130: while a played bow user aims, any lock-on (the game's finder sets one as a skill starts) is dropped
R.free_aim_unlock = function(lk, st)
    if not lk then return end
    local has = false
    pcall(function() local t = lk:call("get_Target"); has = t ~= nil and t:call("get_Character") ~= nil end)
    if has then R.ar_lock_drop(lk); st.free_unlock_n = (st.free_unlock_n or 0) + 1 end
end
R.ta_draw = function(hh)
    R.ta_dbg = nil
    -- dev58: the split screen has its own switch (off by default)
    local split_now = R.views_now and R.views_now()
    local mk_on = split_now and cfg.coop_aim_markers_split or (not split_now and cfg.coop_aim_markers)
    local pm = R.pawns_mode and R.pawns_mode()
    if not (cfg.coop_aim and mk_on and (coop.active or pm) and state.active) then return end
    local t1 = R.ta.p1 or R.ta_p1_target()
    local t2 = coop.tgt
    if t2 and not brain_alive(t2) then t2 = nil end
    if pm then t1 = R.s2 and R.s2.active and R.s2.tgt or nil end -- dev93: player 2's pawn (second_pawn's target)
    if t1 and not brain_alive(t1) then t1 = nil end
    -- dev87, small marks for everyone on a shared screen: with the
    -- Arisen played by player 2+ on a shared screen, the Arisen's dot is his pawn-style target (R.art, what his spells
    -- use) in his player's colour, and the pawn's dot is in player 1's colour
    local c1, c2 = R.player_color(1), R.player_color(R.s2 and R.s2.active and R.s2.player or 2)
    if pm then c1, c2 = R.player_color(R.s2 and R.s2.player or 2), R.player_color(1) end
    if R.art_on and R.art_on() then
        t1 = R.art_target()
        c1, c2 = R.player_color(2), R.player_color(1)
        pcall(function()
            for pn, ch in pairs(R.players()) do
                if ch and state.arisen_chara and ch:get_address() == state.arisen_chara:get_address() then c1 = R.player_color(pn)
                elseif ch and state.pawn_chara and ch:get_address() == state.pawn_chara:get_address() then c2 = R.player_color(pn) end
            end
        end)
    end
    local same = t1 and t2 and same_obj(t1, t2)
    local k = hh / 2160.0 * (cfg.coop_aim_size or 1.0)
    local r = 13.0 * k
    local drawn = 0
    local function dot(ch, colix, dx, pin, part, fa)
        local x, y
        if part then -- dev88: on the chosen part
            local px, py, pz = R.part_pos(part)
            local sp = px and draw.world_to_screen(Vector3f.new(px, py, pz))
            if sp then x, y = sp.x, sp.y + 70.0 * k end
        end
        if not x then x, y = R.ta_screen(ch) end
        if not x then return end
        local c = (R.ta_colors[colix or 1] or R.ta_colors[1])[2]
        x, y = x + dx * k, y - 70.0 * k
        -- dev107: fa = fading-out strength (1 = solid)
        local function A(a) return (math.floor(a * (fa or 1.0)) & 0xFF) << 24 end
        draw.filled_circle(x, y, r + 3.0 * k, A(0xD0), 20)
        draw.filled_circle(x, y, r, A(0xF0) | c, 20)
        draw.filled_circle(x, y, r * 0.35, A(0xF0) | 0xFFFFFF, 12)
        if pin then
            draw.outline_circle(x, y, r + 7.0 * k, A(0xD0), 24)
            draw.outline_circle(x, y, r + 6.0 * k, A(0xF0) | c, 24)
        end
        drawn = drawn + 1
    end
    -- 0.9.172-dev36: players 3+ get their dots too (P3 green, P4 magenta, P5 red, then white); dots on the same
    -- enemy sit side by side
    local list = {}
    -- dev101: in both-pawns co-op t1 is player 2's pawn's target, and his part is his own (R.s2.part_sd)
    local sd1 = pm and (R.s2 and R.s2.part_sd) or R.part.ar
    local own1 = pm and R.s2 and R.s2.chara or state.arisen_chara
    if t1 then list[#list + 1] = { t1, c1, (R.ta.p1 ~= nil and R.art_on and R.art_on()) or (pm and R.s2 and R.s2.pin ~= nil) or false, part = R.part_of(sd1, t1), own = own1 } end
    if t2 then list[#list + 1] = { t2, c2, R.ta.pin ~= nil, part = R.part_of(R.part.pw, t2), own = state.pawn_chara } end
    for n, sl in pairs(R.np and R.np.slots or {}) do
        if sl.active and sl.tgt and brain_alive(sl.tgt) then list[#list + 1] = { sl.tgt, R.player_color(n), sl.pin ~= nil, part = R.part_of(sl.part_sd, sl.tgt), own = sl.chara } end -- dev101: his part
    end
    -- dev107 (reported: only a brief flash of the target ring after a hip shot at a pig): a player's dot that goes away (no target any more) fades out
    -- over coop_aim_fade seconds on the enemy it was on, as long as that enemy lives. A new target ends the fade.

    local now = os.clock()
    local fade = cfg.coop_aim_fade or 1.0
    R.ta_fade = R.ta_fade or {}
    local have = {}
    -- dev128: while his player holds aim the dot fades out over coop_aim_aim_fade seconds (and back in when he lets go)
    local afade = cfg.coop_aim_aim_fade or 0.25
    local dt = math.min(0.1, math.max(0.0, now - (R.ta_aim_t or now)))
    R.ta_aim_t = now
    for _, it in ipairs(list) do
        have[it[2]] = true
        local held = cfg.coop_aim_hide_aiming ~= false and it.own ~= nil and R.aim_held_of(it.own)
        local v = R.ta_aimfa[it[2]] or 1.0
        local step = afade > 0 and dt / afade or 1.0
        if held then v = math.max(0.0, v - step) else v = math.min(1.0, v + step) end
        R.ta_aimfa[it[2]] = v
        it.fa = v
        R.ta_fade[it[2]] = { ch = it[1], t = now, pin = it[3], part = it.part, fa = v }
    end
    for colix, f in pairs(R.ta_fade) do
        if not have[colix] then
            local age = now - f.t
            if fade > 0 and age < fade and brain_alive(f.ch) then
                list[#list + 1] = { f.ch, colix, f.pin, part = f.part, fa = (1.0 - age / fade) * (f.fa or 1.0) }
            else
                R.ta_fade[colix] = nil
            end
        end
    end
    local per = {}
    for _, it in ipairs(list) do
        local a = it[1]:get_address()
        per[a] = (per[a] or 0) + 1
        it[4] = per[a]
    end
    for _, it in ipairs(list) do
        local cnt = per[it[1]:get_address()]
        if (it.fa or 1.0) > 0.01 then dot(it[1], it[2], (it[4] - (cnt + 1) * 0.5) * 36, it[3], it.part, it.fa) end
    end
    R.ta_dbg = string.format("aim: P1 %s | P2 %s%s | dots %d", t1 and "locked" or "none",
        t2 and tostring(coop.tgt_name or "?") or "none", R.ta.pin and " (kept)" or "", drawn)
end

-- 0.9.179-dev31 (reported: player 2 on a Mage had no target rings): the game's spell lock-on rings
-- (ui020802, fed by app.Player.drawLockOnPoint) follow one character only, the Arisen, and draw in player 1's view.
-- In co-op every other played caster gets DPC's ring on its spell target while it chants: PrepareSpell (TempStatus
-- PrevData bit 37) on, target = the character's AimCharacter (the game's aim target, set by
-- LockOnController.setAimTargetInfoToCharacter for every player's lock-on) or DPC's own co-op target. In split screen
-- the ring goes only into that player's view. The character the game's rings already follow is skipped when its
-- player's view is the one those rings draw in (player 1), or on a shared screen.
R.cs = { n = 0, last = {} }
R.cs_point = function(ch)
    local tf = ch:call("get_Transform")
    local body = tf:call("get_Position")
    if not body then return nil end
    local px, py, pz = body.x, body.y + 1.2, body.z
    local a = ch:get_address()
    local j = R.ta_joints[a]
    if j == nil then
        j = false
        for _, bn in ipairs(R.ta_bones) do
            local okj, jj = pcall(tf.call, tf, "getJointByName(System.String)", bn)
            if okj and jj then j = jj; break end
        end
        R.ta_joints[a] = j
    end
    if j then
        local okp, jp = pcall(j.call, j, "get_Position")
        if okp and jp then
            local dx, dy, dz = jp.x - body.x, jp.y - body.y, jp.z - body.z
            if dx * dx + dy * dy + dz * dz < 144 then px, py, pz = jp.x, jp.y, jp.z end
        end
    end
    return px, py, pz
end
local function cs_chanting(ch)
    local ok, on = pcall(function()
        local ts = ch:get_field("<EachTempStatus>k__BackingField")
        return ts and (((ts:get_field("PrevData") or 0) >> 37) & 1) == 1
    end)
    return ok and on == true
end
-- who needs a DPC ring this frame: { { pn, chara, target } }
R.cs_targets = function(split)
    local out = {}
    if cfg.coop_spell_rings == false or not (coop.active or (R.cp and R.cp.on)) then return out end
    -- dev87: on one shared screen the dots above the
    -- targets are the target marks for everyone; the big rings only in split screen (coop_spell_rings_shared to bring
    -- them back)

    if not split and cfg.coop_spell_rings_shared ~= true then return out end
    local okp, pl = pcall(R.players)
    if not okp or type(pl) ~= "table" then return out end
    local gui_ch = state.arisen_chara -- in co-op the game's rings follow the Arisen (R.sr_hook swaps only solo)
    for pn, ch in pairs(pl) do
        if ch and cs_chanting(ch) then
            -- dev32 (the missing rings depended on whether the Arisen is played, not on which player): the played Arisen always has the game's rings, whoever plays him
            -- dev79 (the tester, split screen, player 2 on the Arisen: no rings on the cyclops, a gold ring sliding across the
            -- panes): the game's rings draw on the whole screen from player 1's camera, so in split screen the Arisen
            -- played by player 2+ gets DPC's ring in his own view, and the game's are held back (R.sr_hook)

            local is_ar = gui_ch and ch:get_address() == gui_ch:get_address()
            local art = is_ar and not split and R.art_target and R.art_target() or nil -- dev86
            local skip = is_ar and cfg.coop_ring_arisen ~= true and not (split and pn ~= 1) and not art
            skip = skip or R.sr_game_ring(ch) -- dev63
            if not skip then
                local tgt = art
                if not tgt then pcall(function() tgt = ch:get_field("<AimCharacter>k__BackingField") end) end
                if not (tgt and brain_alive(tgt)) then
                    tgt = nil
                    if state.pawn_chara and ch:get_address() == state.pawn_chara:get_address() then tgt = coop.tgt
                    elseif R.s2 and R.s2.active and R.s2.chara and ch:get_address() == R.s2.chara:get_address() then tgt = R.s2.tgt
                    else
                        for _, sl in pairs(R.np and R.np.slots or {}) do
                            if sl.active and sl.chara and ch:get_address() == sl.chara:get_address() then tgt = sl.tgt end
                        end
                    end
                    if tgt and not brain_alive(tgt) then tgt = nil end
                end
                if tgt then out[#out + 1] = { pn = pn, ch = ch, tgt = tgt } end
            end
        end
    end
    return out
end
-- the lock-on point a played caster's own lock-on controller holds on tgt (nil when it holds nothing on tgt): the
-- main played pawn's controller (S.native.lock); world = universal - (the target's universal - world position)
R.cs_lock_point = function(ch, tgt)
    if not (state.pawn_chara and native.lock and ch:get_address() == state.pawn_chara:get_address()) then return nil end
    local tl = native.lock:get_field("Targets")
    local n = tl and tl:call("get_Count") or 0
    local ta = tgt:get_address()
    for i = 0, n - 1 do
        local w = tl:call("get_Item", i)
        local c = w and w:get_field("<Character>k__BackingField")
        if c and c:get_address() == ta then
            local tf = tgt:call("get_Transform")
            local p, u = tf:call("get_Position"), tf:call("get_UniversalPosition")
            local ux, uy, uz = w:read_double(0x70), w:read_double(0x78), w:read_double(0x80)
            local x, y, z = ux - (u.x - p.x), uy - (u.y - p.y), uz - (u.z - p.z)
            if (x - p.x) ^ 2 + (z - p.z) ^ 2 < 900 and math.abs(y - p.y) < 40 then return x, y, z end
            return nil
        end
    end
    return nil
end
-- one ring of small white-gold sparks with a few stars: n sparks on radius r, u = 1 / 1080 of the view's height
R.cs_sparks = function(x, y, r, u, n, t)
    local spin = t * 0.35
    draw.outline_circle(x, y, r, 0x2870C8F8, 64)
    for i = 0, n - 1 do
        local a = spin + i * 2.0 * math.pi / n
        local wob = 1.0 + 0.03 * math.sin(i * 1.7 + t * 2.0)
        local dx, dy = x + math.cos(a) * r * wob, y + math.sin(a) * r * wob
        local tw = 0.55 + 0.45 * math.sin(i * 2.3 + t * 5.0)
        local al = math.floor(0x50 + 0xAF * tw)
        draw.filled_circle(dx, dy, 3.2 * u, ((al // 4) << 24) | 0x40A8F8, 8)
        draw.filled_circle(dx, dy, 1.6 * u, (al << 24) | 0xA8E4FF, 6)
        if i % 9 == 0 then -- a star: two thin crossed diamonds
            local s, w = 6.0 * u * (0.7 + 0.3 * tw), 1.0 * u
            local c = (al << 24) | 0xB8F0FF
            draw.filled_quad(dx - s, dy, dx, dy - w, dx + s, dy, dx, dy + w, c)
            draw.filled_quad(dx, dy - s, dx + w, dy, dx, dy + s, dx - w, dy, c)
        end
    end
end
-- 0.9.180-dev47 (reported: player 2 on a Magick Archer Arisen got no target rings): the Magick Archer's rings are another
-- layer (app.ui020804: the big ring in the middle of the screen while he aims, and one ring on each target he has locked, with
-- how many arrows go there). It is drawn in player 1's view, placed by player 1's camera, and R.ring_hook hides it while
-- player 1 plays a pawn. So for the Arisen played by player 2+ in split screen both are drawn here, in his own view, from the
-- game's values: app.Player.drawReticle (lateUpdate) sets IsUseLockOnUI in the frames it shows the rings (update clears it);
-- the big ring's radius is MagicBowReticleScale x half the height of the screen, the circle a target must be in to be locked
-- (LockOnController.isInRangeBasedOnCameraAxis); hidden once all MagicBowLockOnCount targets are taken, as the layer
-- does (setDraw); the targets are his lock-on's. Switch: split_bow_rings.
-- dev48: only when Split Screen (0.2.2-dev72) does not draw the game's own layer in that view (S.bowrings)
R.ma = { n = 0, err = 0 }
R.ma_game = function()
    local ss = _G.DPC_SplitScreen
    return ss ~= nil and ss.active == true and ss.bowrings ~= nil and ss.bowrings.e ~= nil
end
R.ma_marks = function(out, ch, tl) -- the targets in a lock-on, each once, in the scene's coordinates
    local tf = ch:call("get_Transform")
    local p, u = tf:call("get_Position"), tf:call("get_UniversalPosition")
    local by = {}
    for i = 0, out.n - 1 do
        local w = tl:call("get_Item", i)
        if w then
            local a = w:get_address()
            local m = by[a]
            if m then m.n = m.n + 1 -- the same point again: one ring, two arrows
            else
                m = { x = w:read_double(0x70) - (u.x - p.x), y = w:read_double(0x78) - (u.y - p.y), z = w:read_double(0x80) - (u.z - p.z), n = 1 }
                by[a], out.marks[#out.marks + 1] = m, m
            end
        end
    end
end
-- 0.9.180-dev66 (found in an audit: a pawn Magick Archer had no rings): the same for a played pawn, whoever plays them (a mod can
-- give a pawn this vocation). The game works the rings out in app.Player only, so its steps are done here from the pawn's own data:
--   shown (app.Player.drawReticle, 0x3dcda0): while the Aim status is on; the full body action is the aim locomotion (0xB91C964), or
--     the upper body is in a Ready or Shoot action (Job08ActionController's sets); not with the skills 0x50, 0x51 and 0x53;
--   size (updateReticle, setReticleScale): RateRadius of the pawn's lock-on range for this arrow, skill and walking speed (the circle
--     a target must be in), times the skill's own factor (0x5A grows with its targets, 0x75 has a size of its own);
--   how many (processMagicBowLockOn, 0x3dc290): MultiLockOnCount of the arrow or skill.
R.ma.SKILL = { [0x52] = "FrostTraceParam", [0x54] = "ThunderChainParam", [0x5B] = "SpiritArrowParam", [0x75] = "DivineArrowParam" }
R.ma.in_set = function(name, h)
    local s = R.ma.sets
    if not s then s = {}; R.ma.sets = s end
    if s[name] == nil then
        local f = sdk.find_type_definition("app.Job08ActionController"):get_field(name)
        s[name] = f and f:get_data(nil) or false
        if s[name] then s[name] = s[name]:add_ref() end
    end
    return s[name] and s[name]:call("Contains", h) == true or false
end
R.lock_of = function(ch) -- the lock-on a played pawn's input processor uses
    local a = ch:get_address()
    if state.pawn_chara and a == state.pawn_chara:get_address() then return native.lock end
    if R.s2 and R.s2.active and R.s2.chara and a == R.s2.chara:get_address() then return R.s2.lock end
    for _, sl in pairs(R.np and R.np.slots or {}) do if sl.active and sl.chara and a == sl.chara:get_address() then return sl.lock end end
end
R.aim_bit = function(ch)
    local ts = ch:get_field("<EachTempStatus>k__BackingField")
    return ts ~= nil and (((ts:get_field("PrevData") or 0) >> 36) & 1) == 1
end
R.ma_pawn = function(pn, ch)
    if not (R.aim_held_of(ch) or R.aim_bit(ch)) then return nil end
    local hu, am = ch:call("get_Human"), ch:call("get_ActionManager")
    local full, up = am:call("getCurrentActionHash(System.UInt32)", 0), am:call("getCurrentActionHash(System.UInt32)", 1)
    if full ~= 0xB91C964 then
        if up == 0x5B423E1C or R.ma.in_set("WithoutAimAttacks", up) or R.ma.in_set("Prepares", up) then return nil end
        if not (R.ma.in_set("Readies", up) or R.ma.in_set("Shoots", up)) then return nil end
    end
    local skill, att = hu:call("get_CustomSkillState"), hu:call("get_AttackState")
    if skill == 0x50 or skill == 0x51 or skill == 0x53 then return nil end
    local lock, jc = R.lock_of(ch), hu:call("get_Job08ActionCtrl")
    if not (lock and jc) then return nil end
    local cs, normal = att == 3 and skill or 0, att == 1 or att == 2
    local tl = lock:get_field("Targets")
    local out = { pn = pn, scale = -1.0, max = 1, n = tl and tl:call("get_Count") or 0, marks = {} }
    R.ma_marks(out, ch, tl)
    if up == 0x1D9ADFFC then return out end -- the game takes the big ring away in this one
    local jp = hu:get_field("<Param>k__BackingField"):get_field("JobParam"):get_field("Job08Parameter")
    local sc, focus = hu:call("get_SkillContext"), jc:get_field("<ArrowType>k__BackingField") == 1
    local function ex(id) local c = hu:get_field("<ExSkillChecker>k__BackingField"); return c ~= nil and c:call("hasExSkill(app.HumanCustomSkillID)", id) == true end
    local mp, lv2
    if normal then mp, lv2 = jp:get_field("AimArrowParam"), sc:call("isNormalSkillEnable(app.HumanNormalSkillID)", 31) == true
    elseif R.ma.SKILL[cs] then mp, lv2 = jp:get_field(R.ma.SKILL[cs]), sc:call("getCustomSkillLevel(app.HumanCustomSkillID)", cs) == 2
    elseif cs == 0x57 then if ex(cs) then out.max = jp:get_field("LifeReturnParam"):get_field("MultiParam"):get_field("MultiLockOnCount") end
    elseif cs == 0x5A then
        local two = sc:call("isCustomSkillReachLevel(app.HumanCustomSkillID, app.HumanCustomSkillLevelNo)", cs, 2) == true or ex(cs)
        out.max = jp:get_field("SeriesArrowParam"):get_field(two and "MultiLockOnCountLv2" or "MultiLockOnCount")
    end
    if mp then
        mp = mp:get_field("MultiLockOnParam")
        focus, lv2 = focus and mp:get_field("IsSettingFocus") == true, lv2 and mp:get_field("IsSettingLv2") == true
        out.max = mp:get_field(focus and (lv2 and "SettingFocusAndLv2" or "SettingFocus") or (lv2 and "SettingLv2" or "Setting")):get_field("MultiLockOnCount")
    end
    if not R.ma.info then R.ma.info = sdk.create_instance("app.LockOnRangeParameter.RequestParameterInfo"):add_ref() end
    local q = R.ma.info
    q:set_field("<Job>k__BackingField", 8)
    q:set_field("<ActionType>k__BackingField", normal and 4 or (cs ~= 0 and 3 or 0))
    q:set_field("<CustomSkillID>k__BackingField", cs)
    q:set_field("<ActionID>k__BackingField", jc:call("getLockOnActionID(app.HumanCustomSkillID, System.Single)", cs, hu:call("get_MoveSpeedTypeValue")))
    local pl = lock:get_field("<ParamList>k__BackingField")
    local tp = pl and pl:call("getTypeParameter(app.LockOnRangeParameter.RequestParameterInfo)", q)
    local rg = tp and tp:get_field("Ranges")
    local k = rg and rg:get_size() or 0
    if k > 0 then
        local f = 1.0
        if cs == 0x5A then f = jp:get_field("SeriesArrowParam"):get_field("ReticleSizeScale"):call("evaluate(System.Single)", out.n + 0.0)
        elseif cs == 0x75 then f = jp:get_field("DivineArrowParam"):get_field("ReticleSize") end
        out.scale = rg:get_element(k - 1):get_field("RateRadius") * f -- the last range counts, as in setReticleScale
    end
    return out
end
R.ma_state = function()
    if cfg.split_bow_rings == false or not (R.ar_split_p2 and R.ar_split_p2()) then return nil end
    if R.ma_game() then return nil end -- dev48: the game's own rings are in his view
    local pl, ar = state.arisen_player_comp, state.arisen_chara
    if not (pl and ar) or pl:get_field("IsUseLockOnUI") ~= true then return nil end
    if ar:call("get_Human"):call("get_JobContext"):get_field("CurrentJob") ~= 8 then return nil end
    local pn
    for p, ch in pairs(R.players()) do if ch and ch:get_address() == ar:get_address() then pn = p end end
    if not pn then return nil end
    local out = { pn = pn, scale = pl:get_field("MagicBowReticleScale") or -1.0, max = pl:get_field("MagicBowLockOnCount") or 0, n = 0, marks = {} }
    -- the lock-on his input processor uses: his own (R.ar_lock), or the game's one in classic co-op
    local tl = ar:call("get_InputProcessor"):get_field("Param"):get_field("LockOnCtrl"):get_field("Targets")
    out.n = tl and tl:call("get_Count") or 0
    R.ma_marks(out, ar, tl)
    return out
end
R.ma_draw = function()
    local e = R.ma_state()
    R.ma.last = e
    local views = R.views_now and R.views_now()
    if e then R.ma_one(e, views and R.view_of(views, e.pn)) end
    if R.ma.pawns and os.clock() - R.ma.pawns_t < 0.1 then
        for pn, p in pairs(R.ma.pawns) do R.ma_one(p, R.aim_view(views, pn)) end
    end
end
-- the pawns' rings are worked out here, on the game's thread (they need an object of the game written), and drawn from the result
R.ma_tick = function()
    R.ma.pawns = nil
    if not state.active or cfg.split_bow_rings == false or R.ma.err >= 20 then return end
    if not (R.views_on and R.views_on()) and (coop.active or (R.cp and R.cp.on)) then return end -- a shared screen: dots
    for pn, ch in pairs(R.players()) do
        if ch and not (state.arisen_chara and ch:get_address() == state.arisen_chara:get_address()) and R.job_of(ch) == 8 then
            local p = R.ma_pawn(pn, ch)
            if p then R.ma.pawns = R.ma.pawns or {}; R.ma.pawns[pn], R.ma.pawns_t = p, os.clock() end
        end
    end
end
re.on_application_entry("LateUpdateBehavior", function()
    local ok, err = pcall(R.ma_tick)
    if not ok then R.ma.err = R.ma.err + 1; R.ma.last_err = tostring(err) end
end)
R.ma_one = function(e, v)
    if not v then return end
    local t, u = os.clock(), v.h / 1080.0
    if e.scale > 0.0 and (e.max <= 0 or e.n < e.max) then
        local r = e.scale * v.h * 0.5
        R.cs_sparks(v.x + v.w * 0.5, v.y + v.h * 0.5, r, u, math.max(48, math.min(160, math.floor(r / u / 3.5))), t)
    end
    for _, m in ipairs(e.marks) do
        local x, y
        if v.solo then
            local sp = draw.world_to_screen(Vector3f.new(m.x, m.y, m.z))
            if sp then x, y = sp.x, sp.y end
        else x, y = R.vproj(v, m.x, m.y, m.z) end
        if x then
            R.cs_sparks(x, y, 34.0 * u * (cfg.coop_aim_size or 1.0), u, 36, t)
            if m.n > 1 then draw.text("x" .. m.n, x + 38.0 * u, y - 30.0 * u, 0xF0B8F0FF) end
        end
    end
    R.ma.n = R.ma.n + 1
end
-- app.Player.lateUpdate also takes the "locked by the rings" mark off the Player's lock-on targets when the rings are not shown
-- (clearLockOnByUI); his own lock-on is another object, so it gets the same step here, after the game's
re.on_application_entry("LateUpdateBehavior", function()
    if not (R.ar_lock and R.ar_lock_was_played) or R.ma.err >= 20 then return end
    local ok, err = pcall(function()
        local pl, ar = state.arisen_player_comp, state.arisen_chara
        if not (pl and ar) or pl:get_field("IsUseLockOnUI") == true then return end
        local ts = ar:get_field("<EachTempStatus>k__BackingField")
        if ts and (((ts:get_field("Data") or 0) >> 39) & 1) == 1 then return end
        R.ar_lock:call("clearLockOnByUI")
        R.ma.ui_n = (R.ma.ui_n or 0) + 1
    end)
    if not ok then R.ma.err = R.ma.err + 1; R.ma.last_err = tostring(err) end
end)
R.cs_draw = function(hh)
    local views = R.views_now and R.views_now()
    local list = R.cs_targets(views ~= nil)
    R.cs.last = list
    if #list == 0 then return end
    local k = hh / 2160.0 * (cfg.coop_aim_size or 1.0)
    local t = os.clock()
    for _, e in ipairs(list) do
        local okw, px, py, pz = pcall(R.cs_point, e.tgt)
        -- 0.9.180-dev16 (reported: player 2's Mage could not target the griffin's parts, the ring stayed on the body; read live: player 2's pawn's lock-on target was the griffin's Head_0): the ring goes on the part
        -- the caster's lock-on holds (LockOnTargetWork.LockOnPos, universal, as the game's own ring reads it)

        local okl, lx, ly, lz = pcall(R.cs_lock_point, e.ch, e.tgt)
        if okl and lx then px, py, pz, okw = lx, ly, lz, true end
        if okw and px then
            local x, y
            if views then
                local v = R.view_of(views, e.pn)
                if v then x, y = R.vproj(v, px, py, pz) end
            else
                local sp = draw.world_to_screen(Vector3f.new(px, py, pz))
                if sp then x, y = sp.x, sp.y end
            end
            if x and views and cfg.coop_ring_game_look ~= false then
                -- 0.9.180-dev16 (DPC's plain circle looked poor beside a screenshot of the game's rings on a solo-played
                -- Mage's target): the game's look in that player's view: one ring of small white-gold sparks, a few
                -- four-point stars among them, turning slowly and shimmering; radius 80 of 1080 units of the view
                local v = R.view_of(views, e.pn)
                local u = (v and v.h or hh) / 1080.0 * (cfg.coop_aim_size or 1.0)
                R.cs_sparks(x, y, 80.0 * u, u, 72, t) -- denser and warmer (was 44, pale white-gold)
                R.cs.n = R.cs.n + 1
            elseif x then
                local c = (R.ta_colors[R.player_color(e.pn)] or R.ta_colors[1])[2]
                local r = (46.0 + 4.0 * math.sin(t * 6.0)) * k
                draw.outline_circle(x, y, r + 2.0 * k, 0xC0000000, 40)
                draw.outline_circle(x, y, r, 0xF0000000 | c, 40)
                draw.outline_circle(x, y, r * 0.55, 0xE0000000 | c, 32)
                draw.filled_circle(x, y, 4.0 * k, 0xF0FFFFFF, 10)
                R.cs.n = R.cs.n + 1
            end
        end
    end
end

R.ta_p1_pick = function()
    local ds = imgui.get_display_size()
    local cx, cy = (ds and ds.x or 1920) * 0.5, (ds and ds.y or 1080) * 0.5
    local ax, _, az = brain_pos(state.arisen_chara)
    if not ax then return nil end
    local best, bs, cur_sc = nil, nil, nil
    local em = sdk.get_managed_singleton("app.EnemyManager")
    local arr = em and call(em, "getAllEnemies")
    local n = arr and call(arr, "get_Count") or 0
    for i = 0, n - 1 do
        local ok, e = pcall(function() return arr[i]:get_field("_Chara") end)
        if ok and e and brain_alive(e) then
            local ex, ey, ez = brain_pos(e)
            if ex and (ex - ax) ^ 2 + (ez - az) ^ 2 <= 45.0 ^ 2 then
                local oks, sp = pcall(draw.world_to_screen, Vector3f.new(ex, ey + 1.2, ez))
                if oks and sp and sp.x > 0 and sp.y > 0 and sp.x < cx * 2 and sp.y < cy * 2 then
                    local sc = (sp.x - cx) ^ 2 + (sp.y - cy) ^ 2
                    if R.ta.p1 and same_obj(e, R.ta.p1) then cur_sc = sc end
                    if not bs or sc < bs then best, bs = e, sc end
                end
            end
        end
    end
    -- 0.9.172-dev11: R3 "on the same goblin" picked its neighbour in coop-aim-2 (goblins 2.5 m apart), so the target
    -- never released. The current target counts as picked when it is nearly as central as the best one, or within
    -- 12 % of the screen height of the centre.
    if cur_sc and bs and (cur_sc <= bs * 2.25 or cur_sc <= (cy * 0.24) ^ 2) then return R.ta.p1 end
    return best
end
R.ta_p1_side = function(dir)
    local ax, _, az = brain_pos(state.arisen_chara)
    if not ax then return nil end
    local vc = R.view_cam(state.arisen_chara) -- dev115: camera-based side order
    local cx = 0.0
    local cur = R.ta.p1 or (R.art_target and R.art_target()) -- dev86: from the Arisen's automatic target too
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
            if ex and (ex - ax) ^ 2 + (ez - az) ^ 2 <= 45.0 ^ 2 then
                local sx = R.view_x(vc, ex, ey, ez)
                if sx then items[#items + 1] = { e = e, sx = sx } end
            end
        end
    end
    return R.side_pick(items, cx, dir, "P1 Arisen side")
end
-- 0.9.179-dev88, picking a monster's part with R3 held. A big monster has several lock-on points (LockOnTarget.Works: head, wings, legs ...; brain dev55).
-- While a player holds R3 with a target, each push of his right stick (past 0.6 from rest) steps the part to the
-- nearest one on screen in that direction; R3 released without a push keeps its old meaning (tap / long press). The
-- part is kept while the target stays the same: his dot sits on it, his lock-on (pawn every frame, the Arisen in
-- spells) and the Arisen's spell aim point use it. His camera stick does nothing while R3 is held.
-- side: R.part.ar (the Arisen's player: R.tp_p1) or R.part.pw (the played pawn's player).


R.part = { ar = {}, pw = {} }
-- dev96 (reported: with two enemies, picking a part tended to switch enemies): while a side's part modifier is held (R3 on its pad; for
-- player 1 also Alt or the middle button) its target is frozen: no automatic re-pick, no flick, no wheel switch. And a
-- part picked keeps that enemy afterwards (the pawn side's kept target R.ta.pin, the Arisen side's R.ta.p1), as an R3
-- keep does, until R3 lets go of it or it dies.

R.part_freeze = function(sd)
    if sd.hold then return true end
    -- dev99: Alt only
    local p1_kb = S.is_key_down_safe(0x12) == true or S.is_key_down_safe(0xA4) == true or S.is_key_down_safe(0xA5) == true
    if not p1_kb then return false end
    local p1_ar = false
    pcall(function() local c1 = R.players()[1]; p1_ar = c1 and state.arisen_chara and c1:get_address() == state.arisen_chara:get_address() end)
    return (sd == R.part.ar) == (p1_ar == true)
end
-- dev101: every player has a part state. Player 1 / the classic pawn side: R.part.ar / R.part.pw. Player 2's pawn in
-- both-pawns co-op (R.s2) and players 3+ (R.np.slots): sl.part_sd = { slot = sl }, kept on the slot (sl.pin).
R.part_sd_of = function(sl)
    if not sl then return nil end
    sl.part_sd = sl.part_sd or { slot = sl }
    return sl.part_sd
end
-- that player's right stick is out of the camera now (R3 held, or not yet back at centre after a part pick)
R.part_blocked = function(sd) return sd ~= nil and (sd.hold or sd.r3 or sd.cam_block) == true end
R.part_keep = function(sd, e)
    if sd and sd.slot then
        sd.slot.pin, sd.slot.tgt_next = e, 0
        return
    end
    if sd == R.part.pw then
        R.ta.pin = e
    elseif sd == R.part.ar and not (R.ta.p1 and same_obj(R.ta.p1, e)) then
        R.ta.p1 = e
        pcall(function() R.ta.p1_work = e:call("get_LockOnTarget"):call("get_work") end)
    end
end
R.part_works = function(e)
    local out = {}
    pcall(function()
        local works = e:call("get_LockOnTarget"):call("get_Works")
        local n = works and works:call("get_Count") or 0
        for i = 0, n - 1 do
            local w = works:call("get_Item", i)
            if w and w:call("get_isValid") and w:call("get_isLockOnEnable") then out[#out + 1] = w end
        end
    end)
    return out
end
R.part_pos = function(w)
    local ok, p = pcall(w.call, w, "calcLockOnPos")
    if ok and p then return p.x, p.y, p.z end
    return nil
end
-- the part of side sd that belongs to target e (nil: none chosen / another target)
R.part_of = function(sd, e)
    if not (sd and sd.work and e and sd.tgt_addr) then return nil end
    local ok, a = pcall(e.get_address, e)
    if ok and a == sd.tgt_addr then return sd.work end
    return nil
end
-- one frame of a side: held = R3 down, rx / ry = his right stick, e = his current target. Returns true while R3 is
-- held and the stick has been used (the R3 release must then do nothing).
R.part_input = function(sd, held, rx, ry, e)
    local m = math.sqrt(rx * rx + ry * ry)
    -- dev89 (reported: when R3 is let go the stick is often still off centre and moves the camera):
    -- after a held R3 that picked parts, his stick stays off the camera until it has been back under 0.3

    if sd.cam_block and m < 0.3 then sd.cam_block = false end
    sd.hold = held and e ~= nil
    -- dev97 (reported: R3 + stick sometimes moved the camera): the camera is off while R3 is
    -- held at all (sd.r3), with or without a target, and after the release if the stick was out while it was held
    sd.r3 = held
    if held and m >= 0.3 then sd.moved = true end
    if not held then
        local used = sd.used
        if used or sd.moved then sd.cam_block = true end
        sd.used, sd.armed, sd.moved = false, true, false
        return used
    end
    if m < 0.3 then sd.armed = true end
    -- dev92, several parts in one press: while R3 stays held, a push steps at once, then again every 0.3 s while the stick
    -- stays out (after 0.4 s), and at once when it swings to another direction (> 45 degrees)

    local now = os.clock()
    if not e or m < 0.6 then return sd.used end
    local ang = math.atan(rx, ry)
    if not sd.armed then
        local turned = sd.ang and math.abs(((ang - sd.ang + math.pi) % (2 * math.pi)) - math.pi) > math.rad(45)
        if not turned and now < (sd.next_t or 0) then return sd.used end
        sd.next_t = now + 0.3
    else
        sd.next_t = now + 0.4
    end
    sd.armed = false
    sd.ang = ang
    sd.used = true
    R.part_step(sd, e, rx, ry)
    return true
end
-- one step of side sd's part on target e toward screen direction (rx, ry) (dev94: shared by R3 + stick and the wheel)
R.part_step = function(sd, e, rx, ry)
    local m = math.sqrt(rx * rx + ry * ry)
    if m < 0.01 then return true end
    local works = R.part_works(e)
    if #works < 2 then return true end
    local cur = R.part_of(sd, e)
    local cx, cy
    local okc, cxx, cyy, czz = pcall(function()
        if cur then return R.part_pos(cur) end
        return R.cs_point(e)
    end)
    if okc and cxx then
        local sp = draw.world_to_screen(Vector3f.new(cxx, cyy, czz))
        if sp then cx, cy = sp.x, sp.y end
    end
    if not cx then return true end
    local ux, uy = rx / m, -ry / m -- screen y grows downward; stick up = ry > 0
    local best, bs = nil, nil
    for _, w in ipairs(works) do
        if not (cur and w == cur) then
            local x, y, z = R.part_pos(w)
            local sp = x and draw.world_to_screen(Vector3f.new(x, y, z))
            if sp then
                local dx, dy = sp.x - cx, sp.y - cy
                local d = math.sqrt(dx * dx + dy * dy)
                if d > 2.0 then
                    local cosang = (dx * ux + dy * uy) / d
                    if cosang > 0.5 then
                        local sc = d * (2.0 - cosang)
                        if not bs or sc < bs then best, bs = w, sc end
                    end
                end
            end
        end
    end
    if best then
        sd.work = best
        sd.tgt_addr = e:get_address()
        R.part_keep(sd, e)
        R.ta_note("Target part")
    end
    return true
end
-- dev94: the wheel cycles a target's parts in screen order (top to bottom, then left to right), wrapping round
R.part_cycle = function(sd, e, dir)
    local works = R.part_works(e)
    if #works < 2 then return end
    local L = {}
    for _, w in ipairs(works) do
        local x, y, z = R.part_pos(w)
        local sp = x and draw.world_to_screen(Vector3f.new(x, y, z))
        if sp then L[#L + 1] = { w = w, x = sp.x, y = sp.y } end
    end
    if #L < 2 then return end
    table.sort(L, function(a, b) if math.abs(a.y - b.y) > 20 then return a.y < b.y end return a.x < b.x end)
    local cur = R.part_of(sd, e)
    local i = 0
    for k, it in ipairs(L) do if cur and it.w == cur then i = k end end
    local n = (i == 0) and (dir > 0 and 1 or #L) or ((i - 1 + dir) % #L) + 1
    sd.work, sd.tgt_addr = L[n].w, e:get_address()
    R.part_keep(sd, e)
    R.ta_note("Target part")
end
-- dev94, the mouse wheel: the keyboard and mouse are player 1's; his mouse turns the shared camera, so
-- the wheel switches targets: up = the next enemy to the right, down = to the left; with the middle button held, up /
-- down cycle his target's parts, up = toward the top (R.part_cycle). Read from via.hid.Mouse's device (MouseDevice.get_WheelDelta,
-- found live). Goes to whatever player 1 plays: the Arisen (R.ta.p1, as his flick) or a pawn (coop.tgt's request).
-- dev95: while player 1
-- holds Alt, moving the mouse steps his target's part in that direction (every 40 px of travel, R.part_step) and the
-- mouse does not turn the camera: app.CameraManager's mouse rotation rates (_MouseYawSpeedRate, _MousePitchSpeedRate)
-- are 0 while Alt is held and put back when it is let go, when co-op ends and on a script reset.
R.altm = { saved = nil, ax = 0.0, ay = 0.0, t = 0 }
local ALT_RATES = { "_MouseYawSpeedRate", "_MousePitchSpeedRate" }
R.alt_mouse_restore = function()
    local A = R.altm
    if not A.saved then return end
    pcall(function()
        local cm = sdk.get_managed_singleton("app.CameraManager")
        if cm then for k, v in pairs(A.saved) do cm:set_field(k, v) end end
    end)
    A.saved = nil
end
re.on_script_reset(function() pcall(R.alt_mouse_restore) end)
-- a frame with no tick (co-op ended, nothing played) still puts the rates back once Alt is up
re.on_pre_application_entry("UpdateBehavior", function()
    if R.altm.saved and (os.clock() - (R.altm.seen or 0) > 0.2) then pcall(R.alt_mouse_restore) end
end)
R.alt_mouse_tick = function()
    local A, W = R.altm, R.wheel
    local alt = S.is_key_down_safe(0x12) == true or S.is_key_down_safe(0xA4) == true or S.is_key_down_safe(0xA5) == true
    local ui = S.is_ui_open and S.is_ui_open() or false
    -- dev99: a tap of Alt (down and
    -- up within 0.4 s, no wheel or mouse part pick while it was held) is player 1's R3 tap: keep the target / let it go.
    -- The middle button is the game's (camera faces the player's direction) and DPC no longer reads it.
    local now0 = os.clock()
    if alt and not ui then
        if not A.down_t then A.down_t, A.used = now0, false end
    elseif A.down_t then
        if not A.used and not ui and now0 - A.down_t <= 0.4 then R.alt_tap() end
        A.down_t, A.used = nil, false
    end
    if not alt or ui then
        A.ax, A.ay = 0.0, 0.0
        R.alt_mouse_restore()
        return
    end
    -- whose target: player 1's (the Arisen or his pawn), as the wheel
    local p1_ar = false
    pcall(function() local c1 = R.players()[1]; p1_ar = c1 and state.arisen_chara and c1:get_address() == state.arisen_chara:get_address() end)
    local sd = p1_ar and R.part.ar or R.part.pw
    local cur = p1_ar and (R.ta.p1 or (R.art_target and R.art_target()) or R.ta_p1_target()) or coop.tgt
    if cur and not brain_alive(cur) then cur = nil end
    if not cur then R.alt_mouse_restore(); return end
    A.seen = os.clock()
    if not A.saved then
        local cm = sdk.get_managed_singleton("app.CameraManager")
        if not cm then return end
        A.saved = {}
        for _, k in ipairs(ALT_RATES) do A.saved[k] = cm:get_field(k); cm:set_field(k, 0.0) end
    end
    local ok, d = pcall(W.dev.call, W.dev, "get_DeltaPosition")
    if not (ok and d) then return end
    A.ax, A.ay = A.ax + (d.x or 0.0), A.ay + (d.y or 0.0)
    local now = os.clock()
    if A.ax * A.ax + A.ay * A.ay >= 40.0 * 40.0 and now >= A.t then
        R.part_step(sd, cur, A.ax, -A.ay) -- screen y grows downward; R.part_step takes stick axes (up = +)
        A.ax, A.ay, A.t = 0.0, 0.0, now + 0.15
        A.used = true -- dev99: not a tap
    end
end
-- dev99: player 1's Alt tap = his R3 tap, on whichever side he plays (the Arisen: R.ta.p1_alt_tap, read by
-- R.ta_p1_tick; a pawn: R.ta.req = "toggle", as ta_p2_input does for R3)
R.alt_tap = function()
    -- dev100: also with both players on pawns (pawns mode, coop.active false), where player 1's side is his pawn
    if not ((coop.active or (R.pawns_mode and R.pawns_mode())) and cfg.coop_aim) or R.own_view_aim() then return end
    local p1_ar = false
    pcall(function() local c1 = R.players()[1]; p1_ar = c1 and state.arisen_chara and c1:get_address() == state.arisen_chara:get_address() end)
    R.alt_tap_n = (R.alt_tap_n or 0) + 1
    if p1_ar then R.ta.p1_alt_tap = true else R.ta.req = "toggle" end
end
R.wheel = { n = 0 }
R.wheel_tick = function()
    if cfg.coop_aim_wheel == false or not cfg.coop_aim or R.own_view_aim() then R.alt_mouse_restore(); return end
    local W = R.wheel
    if not W.dev then
        local ok, d = pcall(function()
            return sdk.call_native_func(sdk.get_native_singleton("via.hid.Mouse"), sdk.find_type_definition("via.hid.Mouse"), "get_Device")
        end)
        if not (ok and d) then W.err = "no mouse device"; return end
        W.dev = d
    end
    pcall(R.alt_mouse_tick)
    local ok, delta = pcall(W.dev.call, W.dev, "get_WheelDelta")
    if not ok or type(delta) ~= "number" or math.abs(delta) < 0.5 then return end
    if S.is_ui_open and S.is_ui_open() then return end
    local dir = delta > 0 and 1 or -1
    -- dev95 (pressing the wheel while rolling it is awkward, and the game uses that button):
    -- Alt held (either; the key check only sees the generic 0x12) + wheel = parts. dev99: the middle button no longer.

    local alt = S.is_key_down_safe(0x12) == true or S.is_key_down_safe(0xA4) == true or S.is_key_down_safe(0xA5) == true
    local mid = alt
    W.alt = alt
    if alt and R.altm then R.altm.used = true end -- dev99: Alt + wheel is not a tap
    local p1_ar = state.arisen_chara ~= nil and not (R.arisen_played_by_p2 and R.arisen_played_by_p2())
        and ((coop.active and not (R.cp and R.cp.mode == "pawns")) or (R.art_played and R.art_played()))
    pcall(function()
        local P = R.players()
        local c1 = P[1]
        if c1 and state.arisen_chara then p1_ar = c1:get_address() == state.arisen_chara:get_address() end
    end)
    W.n = W.n + 1
    if p1_ar then
        local cur = R.ta.p1 or (R.art_target and R.art_target()) or R.ta_p1_target()
        if mid then
            if cur then R.part_cycle(R.part.ar, cur, -dir) end
        else
            local pick = R.ta_p1_side(dir)
            if pick then
                R.ta_p1_release()
                R.ta.p1 = pick
                pcall(function() R.ta.p1_work = pick:call("get_LockOnTarget"):call("get_work") end)
                R.ta_note("Player 1: next target")
            end
        end
    else
        if mid then
            local cur = coop.tgt
            if cur and brain_alive(cur) then R.part_cycle(R.part.pw, cur, -dir) end
        else
            R.ta.req = dir > 0 and "right" or "left"
        end
    end
end
R.ta_p1_release = function()
    local t = R.ta
    if t.p1_set and state.arisen_lockon_ctrl then
        pcall(function()
            if t.p1_work then state.arisen_lockon_ctrl:call(REMOVE_TARGET_SIG, t.p1_work) end
        end)
        R.ar_lock_drop(state.arisen_lockon_ctrl) -- dev90: lock-on and AimCharacter
    end
    t.p1, t.p1_work, t.p1_set = nil, nil, false
end
-- 0.9.182-dev1 (live test of the shared screen): the controller of whoever plays the Arisen on one screen, nil without one. Two controllers:
-- R.tp_p1 (the roles are swapped). Player 1 on the keyboard or on a pawn of their own (R.cp.ar2, coop.active false): what
-- R.cp_pad_route read for the second seat. That arrangement had no flick, R3 or parts for the Arisen, and no attack went to the marked target.
R.ar_pad = function()
    if not coop.active and R.cp and R.cp.on and R.cp.ar2 then return R.s2 and R.s2.raw or nil end
    return R.tp_on() and R.tp_p1() or nil
end
R.ta_p1_tick = function()
    local t = R.ta
    local ar2 = not coop.active and R.cp ~= nil and R.cp.on == true and R.cp.ar2
    if not ((coop.active or ar2) and cfg.coop_aim and cfg.coop_aim_p1 and state.arisen_chara) or R.own_view_aim() then
        if t.p1 or t.p1_set then R.ta_p1_release() end
        return
    end
    if t.p1_frame == os.clock() then return end
    t.p1_frame = os.clock()
    local pv = (R.pad_values and R.pad_values() or {})
    local r3 = pv.RStickPush or 0x2000
    local pp = R.ar_pad() or {}
    local l3 = pv.LStickPush or 0x1000 -- L3 + R3: join / leave / take, left alone (as R.np_aim)
    local down = ((pp.b or 0) & r3) ~= 0 and not (ar2 and (pp.b & l3) ~= 0) -- dev99: the middle mouse button no longer (Alt tap below)
    -- dev88: R3 held + right stick = parts of the current target; the pick / release happens when R3 is let go, if
    -- the stick wasn't used
    local cur_t = t.p1 or (R.art_target and R.art_target()) or nil
    local used = cfg.coop_aim_parts ~= false and R.part_input(R.part.ar, down, pp.rx or 0.0, pp.ry or 0.0, cur_t) or false
    local edge = (not down) and t.p1_was and not used
    if cfg.coop_aim_parts == false then edge = down and not t.p1_was end
    if t.p1_alt_tap then edge = true; t.p1_alt_tap = false end -- dev99: player 1's Alt tap
    t.p1_was = down
    if t.p1 and not brain_alive(t.p1) then R.ta_p1_release() end
    if t.p1 then
        local ax, _, az = brain_pos(state.arisen_chara)
        local ex, _, ez = brain_pos(t.p1)
        if not (ax and ex) or (ex - ax) ^ 2 + (ez - az) ^ 2 > 60.0 ^ 2 then R.ta_p1_release() end
    end
    -- 0.9.172-dev20: player 1 flicks like player 2 (next enemy on that side of his current target, or of the screen
    -- centre). With coop_cam_turn "p1" only while he has a target (his stick is the camera otherwise).
    if R.ar_pad() and cfg.coop_aim_p1_flick ~= false then
        local p = pp
        t.f1 = t.f1 or {}
        t.f1.who = "P1 Arisen side"
        local d = R.flick_step(t.f1, p.rx or 0.0, p.ry or 0.0, os.clock())
        if R.part.ar.hold or R.part_freeze(R.part.ar) then d = nil end -- dev88/96: picking parts: no enemy switch
        if d and ((cfg.coop_cam_turn or "p1") ~= "p1" or t.p1 or (R.art_target and R.art_target())) then -- dev86: or the Arisen's automatic target
            local pick = R.ta_p1_side(d)
            if pick then
                R.ta_p1_release()
                t.p1 = pick
                pcall(function() t.p1_work = pick:call("get_LockOnTarget"):call("get_work") end)
                R.ta_note(ar2 and "Arisen: next target" or "Player 1: next target")
            end
        end
    end
    if edge and R.art_on and R.art_on() then
        -- dev97 (reported: player 2's R3 click often seemed to do nothing): with the automatic target the
        -- centre pick was usually that same enemy, so the tap did nothing visible. Now, as on a pawn: keep the
        -- target he has, or (kept) go back to automatic.
        edge = false
        if t.p1 then
            R.ta_p1_release()
            R.ta_note("Arisen: automatic target")
        else
            local k = R.art.tgt or R.ta_p1_pick()
            if k then
                t.p1 = k
                pcall(function() t.p1_work = k:call("get_LockOnTarget"):call("get_work") end)
                R.ta_note("Arisen: target kept")
            end
        end
    end
    if edge then
        local pick = R.ta_p1_pick()
        if not pick or (t.p1 and same_obj(pick, t.p1)) then
            local had = t.p1 ~= nil
            R.ta_p1_release()
            if had then R.ta_note("Player 1: target released") end
        else
            R.ta_p1_release()
            t.p1 = pick
            pcall(function() t.p1_work = pick:call("get_LockOnTarget"):call("get_work") end)
            R.ta_note("Player 1: target")
        end
    end
    -- 0.9.172: the Arisen's lock-on only while player 1 fights (a button other than sprint, or a mouse button,
    -- within the last second). Held all the time, the game's lock-on turned "up" into "toward the target": in
    -- coop-aim-1 the Arisen walked off screen toward a goblin while the tester pushed up. The marker stays regardless.
    local fighting = false
    pcall(function()
        local b = (R.tp_on() and R.tp_p1().b) or S.pad_buttons or 0
        -- 0.9.172-dev11: face buttons and shoulders / triggers only. coop-aim-2 showed the lock-on held while only
        -- walking: the merged pad word also carries the stick as Emu* direction bits (EmuLup 0x100000 ...) and the d-pad.
        -- dev90: not LT / LB. LT sheathes, LB only opens the skills (a
        -- skill press is a face button): with them in, a sheathe held the lock-on and snapped his run (dev89)
        -- dev91: new presses only (a held button kept it on while he ran), and not RT (Grab)
        b = b & ((pv.RUp or 0x10) | (pv.RDown or 0x20) | (pv.RLeft or 0x40) | (pv.RRight or 0x80) | (pv.RTrigTop or 0x400))
        local mb = (S.is_key_down_safe(0x01) or S.is_key_down_safe(0x02)) and 1 or 0
        local newp = (b & ~(t.p1_prev_b or 0)) ~= 0 or (mb == 1 and (t.p1_prev_m or 0) == 0)
        t.p1_prev_b, t.p1_prev_m = b, mb
        if newp then t.p1_fight_t = os.clock() end
        fighting = os.clock() - (t.p1_fight_t or -10) < (cfg.coop_aim_p1_assist_secs or 1.0)
    end)
    -- 0.9.179-dev84 (reported: the odd running happens only with the Arisen, not on a pawn; recorder: the Arisen played by player 2 turned to face an enemy and
    -- ran at it whatever the stick). The assist puts PLAYER 1's target on the ARISEN's lock-on, made when player 1 always
    -- played the Arisen. With player 2+ on the Arisen it locked player 2's character onto player 1's enemy, and
    -- "fighting" read R.tp_p1() - in that arrangement player 2's controller (roles swapped) - so player 2's own casts
    -- kept it on; lock-on makes "up" mean "toward the target" (0.9.172-dev9). Only while player 1 plays the Arisen now.

    local p1_on_arisen = not (R.arisen_played_by_p2 and R.arisen_played_by_p2()) and not (R.art_on and R.art_on()) -- dev89
    if t.p1 and t.p1_work and cfg.coop_aim_p1_assist and p1_on_arisen and state.arisen_lockon_ctrl and (fighting or cfg.coop_aim_p1_assist_always) then
        local ok = pcall(function()
            state.arisen_lockon_ctrl:call(SET_TARGET_SIG, R.part_of(R.part.ar, t.p1) or t.p1_work, false, false)
            state.arisen_lockon_ctrl:call("setAimTargetInfoToCharacter")
        end)
        t.p1_set = ok
    elseif t.p1_set and state.arisen_lockon_ctrl then
        pcall(function()
            if t.p1_work then state.arisen_lockon_ctrl:call(REMOVE_TARGET_SIG, t.p1_work) end
        end)
        R.ar_lock_drop(state.arisen_lockon_ctrl)
        t.p1_set = false
    end
end

-- 0.9.179-dev86 (the tester, shared-screen classic co-op, player 2 on the Arisen: his big target ring follows his body, so he could not switch it with a flick; it worked for the plain magic bolt, not for chanted spells). The game picks a chanted spell's target from his lock-on,
-- which follows his body. On one shared screen, with the Arisen played by player 2+, he now gets a played pawn's
-- target: automatic from where he faces (same range, cone, stickiness and grace as coop_target_tick), switched by his
-- player's flick or R3 (the existing "player 1" pick, R.ta.p1, which in that arrangement reads his controller,
-- R.tp_p1). His game lock-on is set to it only while he is in a spell (bits 36 / 37): a lock-on held while he runs
-- turns "up" into "toward the target" (0.9.172-dev9, dev84). The game's rings for him are held back and DPC's ring is
-- drawn (R.cs_targets). Split screen and player 1 on the Arisen: unchanged. Switch: coop_shared_ar_target.
-- dev90: dropping a lock-on DPC set on the Arisen also clears his aim target (Character.AimCharacter, which
-- setAimTargetInfoToCharacter wrote and the game turns him toward)




R.ar_lock_drop = function(lk)
    pcall(function() lk:call("clearLockOn") end)
    pcall(function() lk:call("clearCharacterAimTargetInfo") end)
end
R.art = { tgt = nil, next = 0, miss_t = nil, set = false, sets = 0 }
-- dev89 (the tester, player 1 on the Arisen, shared screen: gold rings that did not match the chosen part, and sheathing (LT) snapped the run toward the target):
-- whoever plays the Arisen on a shared screen gets this target, player 1 too. The player-1 assist (R.ta_p1_tick), which
-- held his lock-on for 1 s after any face / shoulder / trigger press - LT (sheathe) included - is off then.

R.art_played = function()
    local ar = state.arisen_chara
    if not ar then return false end
    local ok, on = pcall(function()
        for _, ch in pairs(R.players()) do if ch and ch:get_address() == ar:get_address() then return true end end
        return false
    end)
    return ok and on == true
end
R.art_on = function()
    return cfg.coop_shared_ar_target ~= false and state.arisen_chara ~= nil and R.shared_coop ~= nil and R.shared_coop()
        and R.art_played()
end
R.art_target = function()
    local a = R.art
    if not R.art_on() then return nil end
    if R.ta.p1 and brain_alive(R.ta.p1) then return R.ta.p1 end
    if a.tgt and brain_alive(a.tgt) then return a.tgt end
    return nil
end
R.art_tick = function()
    local a = R.art
    local ar = state.arisen_chara
    if not R.art_on() then
        if a.set and state.arisen_lockon_ctrl then R.ar_lock_drop(state.arisen_lockon_ctrl) end
        a.tgt, a.set = nil, false
        return
    end
    local now = os.clock()
    if R.part_freeze(R.part.ar) and a.tgt and brain_alive(a.tgt) then a.next = now + 0.1 end -- dev96: frozen while picking parts
    if now >= a.next then
        a.next = now + 0.1
        local px, _, pz = brain_pos(ar)
        if px then
            local face = brain_facing(ar)
            local r, cone = cfg.coop_target_range or 15.0, math.rad(cfg.coop_target_cone or 75.0)
            if cfg.coop_target_game_ranges and R.lock_range_now then r = R.lock_range_now() or r end
            local best, bs, held = nil, nil, nil
            local em = sdk.get_managed_singleton("app.EnemyManager")
            local arr = em and call(em, "getAllEnemies")
            local n = arr and call(arr, "get_Count") or 0
            for i = 0, n - 1 do
                local ok, e = pcall(function() return arr[i]:get_field("_Chara") end)
                if ok and e and brain_alive(e) then
                    local ex, _, ez = brain_pos(e)
                    if ex then
                        local dc = math.sqrt((ex - px) ^ 2 + (ez - pz) ^ 2)
                        local rad = R.body_radius(e)
                        local d = math.max(0.0, dc - rad)
                        local off = math.abs(brain_angdiff(math.atan(ex - px, ez - pz), face))
                        if rad > 0.0 then off = math.max(0.0, off - math.atan(rad, math.max(dc, 0.1))) end
                        local mine = a.tgt and same_obj(e, a.tgt)
                        if mine then held = { d = d, off = off } end
                        local keep = mine and 0.7 or 1.0
                        if d <= r and (off <= cone or d <= 5.0) then
                            local score = d * (1.0 + off / math.pi * 2.0) * keep
                            if not bs or score < bs then best, bs = e, score end
                        end
                    end
                end
            end
            -- dev128 (pig-ring-3 recording, P2 Sorcerer on the Arisen: the ring showed while chanting and went away at the cast): a target the game picked (an animal, not in EnemyManager's list) was only kept while the game's
            -- lock-on held it, and the game lets go as the spell is cast. It is now kept like an enemy of DPC's own: while
            -- in range and in front, plus the grace behind him. Still marked the game's, so DPC writes nothing for it.

            local kept_game = false
            if not best and not held and a.tgt and a.tgt_game and brain_alive(a.tgt) then
                local ex, _, ez = brain_pos(a.tgt)
                if ex then
                    local dc = math.sqrt((ex - px) ^ 2 + (ez - pz) ^ 2)
                    local d = math.max(0.0, dc - R.body_radius(a.tgt))
                    held = { d = d, off = math.abs(brain_angdiff(math.atan(ex - px, ez - pz), face)) }
                    kept_game = true
                end
            end
            if not best and held and held.d <= r * 1.2 then
                if held.off <= math.rad(150) then best, a.miss_t = a.tgt, nil
                else
                    a.miss_t = a.miss_t or now
                    if now - a.miss_t < (cfg.coop_target_grace or 1.5) then best = a.tgt end
                end
            elseif best then a.miss_t = nil end
            -- dev105, an animal is a target only when the game picked it: as dev104 on the
            -- pawn side, with no DPC target the game's own lock-on pick (an animal, a harpy past DPC's range) is the
            -- Arisen player's ring. Not the target DPC is dropping this tick (the controller may still hold it).
            local game_pick = nil
            if not best and cfg.coop_target_follow_game ~= false and state.arisen_lockon_ctrl then
                pcall(function()
                    local t = state.arisen_lockon_ctrl:call("get_Target")
                    local g = t and t:call("get_Character")
                    if g and brain_alive(g) and not same_obj(g, ar) and not (same_obj(g, a.tgt) and not a.tgt_game) -- dev108
                        and not (state.pawn_chara and same_obj(g, state.pawn_chara)) then
                        best = g
                        game_pick = g
                        R.tgt_game_ar_n = (R.tgt_game_ar_n or 0) + 1
                    end
                end)
            end
            if kept_game and best and not game_pick and same_obj(best, a.tgt) then game_pick = best end
            a.tgt = best
            a.tgt_game = (best ~= nil and game_pick ~= nil and same_obj(best, game_pick)) or nil
        end
    end
    -- the game's lock-on: his target while he is in a spell, nothing of DPC's otherwise
    local lk = state.arisen_lockon_ctrl
    if not lk then return end
    local in_spell = false
    pcall(function()
        local ts = ar:get_field("<EachTempStatus>k__BackingField")
        local d = (ts:get_field("Data") or 0) | (ts:get_field("PrevData") or 0)
        in_spell = ((d >> 36) & 3) ~= 0
    end)
    -- dev89: also for 0.6 s after an attack press (face buttons, RB, RT; mouse buttons when player 1 plays him), so
    -- his bolts, arrows and swings go to it too. Not LT / LB: sheathing held the lock-on and snapped his run (the tester)
    pcall(function()
        local pv = (R.pad_values and R.pad_values() or {})
        local q = R.ar_pad()
        local b = q and q.b or 0
        -- dev91 (reported: R2 still set off the snapped run on player 2's Arisen): a HELD button kept the window open (the 0.15 s
        -- "moving ends it" never came), and R2 / RT is Grab, not an attack. New presses only, face buttons and RB.
        b = b & ((pv.RUp or 0x10) | (pv.RDown or 0x20) | (pv.RLeft or 0x40) | (pv.RRight or 0x80) | (pv.RTrigTop or 0x400))
        local mouse = not (R.arisen_played_by_p2 and R.arisen_played_by_p2()) and (S.is_key_down_safe(0x01) or S.is_key_down_safe(0x02))
        local mb = mouse and 1 or 0
        local newp = (b & ~(a.prev_b or 0)) ~= 0 or (mb == 1 and (a.prev_m or 0) == 0)
        a.prev_b, a.prev_m = b, mb
        if newp then a.fight_t = now end
    end)
    local fighting = now - (a.fight_t or -10) < 0.6
    -- dev90: moving ends it at once (left stick pushed, no attack press for 0.15 s): a lock-on while he runs turns "up"
    -- into "toward the target"
    if fighting and now - (a.fight_t or -10) > 0.15 then
        pcall(function()
            local q = R.ar_pad() or {}
            local lx, ly = q.lx or 0.0, q.ly or 0.0
            if lx * lx + ly * ly > 0.25 then fighting = false end
            if not (R.arisen_played_by_p2 and R.arisen_played_by_p2()) and R.wasd then local kx, ky = R.wasd(); if (kx or 0) ~= 0 or (ky or 0) ~= 0 then fighting = false end end
        end)
    end
    local t = R.art_target()
    -- dev108: a target the game itself picked is left to the game: nothing written, and its lock-on never dropped
    local game_t = t and a.tgt_game and same_obj(t, a.tgt) and not R.ta.p1
    if game_t then a.set = false end
    -- dev129: not while a bow user holds aim (free aim follows his body)
    local aim_free = cfg.coop_free_aim ~= false and R.aim_held_of(ar)
    R.free_aim_mark(lk, aim_free) -- dev132
    if aim_free then R.free_aim_unlock(lk, a) end
    if (in_spell or fighting) and t and not game_t and not aim_free then
        local ok = pcall(function()
            local w = R.part_of(R.part.ar, t) or t:call("get_LockOnTarget"):call("get_work")
            lk:call(SET_TARGET_SIG, w, false, false)
            lk:call("setAimTargetInfoToCharacter")
        end)
        if ok then a.set = true; a.sets = a.sets + 1 end
    elseif a.set then
        R.ar_lock_drop(lk)
        a.set = false
    end
end
-- dev93 (the tester, both on pawns, shared screen: player 1's pawn had no target mark. On a shared screen nobody aims with the camera, so everyone needs one). Co-op with both players on pawns ("pawns" mode,
-- coop.active false) had no DPC target for player 1's pawn and no dots. Now player 1's pawn there gets the played
-- pawn's target (this function), read from his own controller (R.tp_p1: flicks, R3, R3 + stick parts), and the dots
-- show both pawns' targets.


R.pawns_mode = function()
    return R.cp ~= nil and R.cp.on == true and R.cp.mode == "pawns" and state.active == true and not coop.active
end
local function now_c() return os.clock() end
-- dev135: rule 6a, per player, not per character. The main played pawn (coop_target_tick) and player 2's pawn /
-- players 3+ (R.s2_target) had two copies of the automatic target, the game-pick rules and the lock-on write, and the
-- copies had drifted apart (player 2's had no body-edge distance, no keep-in-front / grace rule, no keep range, and
-- took another played character as the game's pick). Both now call these two functions. st is that player's target
-- state (coop for the main played pawn, the slot for the others): tgt, tgt_work, tgt_set, tgt_game, tgt_miss_t.
-- R.tgt_pick: one 0.1 s pick for character ch on lock-on lk. resolve(best, d, cands) may change the pick (flicks,
-- kept targets, part picking). Returns the new target and its distance, or false when ch has no position.

R.tgt_pick = function(st, ch, lk, r, resolve)
    local now = os.clock()
    local px, _, pz = brain_pos(ch)
    if not px then return false end
    local face = brain_facing(ch)
    local cone = math.rad(cfg.coop_target_cone or 75.0)
    local best, bs, bd = nil, nil, nil
    local cands = {}
    -- dev54 (split screen): the game picks from this player's own view (Split Screen lends it to their input processor); DPC only follows that
    -- pick below, for the rings, and writes nothing. DPC's pick by the body's facing is for the one camera of a shared screen.
    local own = R.own_view_aim()
    local em = not own and sdk.get_managed_singleton("app.EnemyManager") or nil
    local arr = em and call(em, "getAllEnemies")
    local n = arr and call(arr, "get_Count") or 0
    for i = 0, n - 1 do
        local ok, e = pcall(function() return arr[i]:get_field("_Chara") end)
        if ok and e and brain_alive(e) then
            local ex, ey, ez = brain_pos(e)
            if ex then
                -- 0.9.172-dev24: measured to the body's edge, not its centre: coop-climb-2 had no automatic target
                -- on a cyclops right next to player 2 (its centre is metres inside it) until he was very close
                local dc = math.sqrt((ex - px) ^ 2 + (ez - pz) ^ 2)
                local rad = R.body_radius(e)
                local d = math.max(0.0, dc - rad)
                -- 0.9.172-dev15: kept / flick targets come from this list. At r * 1.5 a short-range vocation (5 m
                -- lock-on) lost its kept goblin 9 - 13 m away the moment it moved (coop-aim-3: the ring jumped to
                -- the nearest enemy). Kept and flicked targets may be up to coop_aim_keep_range away.
                local cr = r * 1.5
                if cfg.coop_aim then cr = math.max(cr, cfg.coop_aim_keep_range or 30.0) end
                if d <= cr then cands[#cands + 1] = { e = e, x = ex, y = ey, z = ez, d = d } end
                local off = math.abs(brain_angdiff(math.atan(ex - px, ez - pz), face))
                -- dev25: a big body fills more of the view: the cone counts from its nearest edge
                if rad > 0.0 then off = math.max(0.0, off - math.atan(rad, math.max(dc, 0.1))) end
                local keep = same_obj(e, st.tgt) and 0.7 or 1.0 -- stickiness: don't flick between two enemies
                if d <= r and (off <= cone or d <= 5.0) then
                    local score = d * (1.0 + off / math.pi * 2.0) * keep
                    if not bs or score < bs then best, bs, bd = e, score, d end
                end
            end
        end
    end
    -- 0.9.172: the automatic target stays a moment after leaving the view cone (he turned to attack): the marker
    -- blinked off and on in coop-aim-1 (0.1-0.2 s gaps)
    if not best and not own and st.tgt and brain_alive(st.tgt) then
        local held = nil
        for _, c in ipairs(cands) do if same_obj(c.e, st.tgt) then held = c end end
        if held and held.d <= r * 1.2 then
            -- dev25: the markers "popped in and out" on a cyclops (coop-climb-2): the automatic target was dropped
            -- 0.6 s after the archer turned away to shoot or move. It now stays while it is in range and not
            -- behind her (within 150 degrees of where she faces), and coop_target_grace (1.5 s) more when behind.
            local off = math.abs(brain_angdiff(math.atan(held.x - px, held.z - pz), face))
            if off <= math.rad(150) then
                best, bd = st.tgt, held.d
                st.tgt_miss_t = nil
            else
                st.tgt_miss_t = st.tgt_miss_t or now
                if now - st.tgt_miss_t < (cfg.coop_target_grace or 1.5) then best, bd = st.tgt, held.d end
            end
        end
    else
        st.tgt_miss_t = nil
    end
    -- dev104 (the tester, P2 Archer in shared screen: shots hit enemies that had no target mark yet, such as far harpies and animals). A played pawn's
    -- processor runs the game's own target finder on its lock-on. DPC writes its target into it; with no DPC target (an
    -- animal is not in EnemyManager's list, a harpy out past DPC's range or cone) the finder picks one by itself and
    -- hip shots home in on it, with no ring. The finder's pick becomes the DPC target when DPC has none, so the ring
    -- shows what the shot goes to. Never another played character.

    local game_pick = nil
    if not best and (own or cfg.coop_target_follow_game ~= false) then
        pcall(function()
            local t = lk:call("get_Target")
            local g = t and t:call("get_Character")
            -- not the target DPC is dropping this tick: the controller still holds it until the clearLockOn below,
            -- and taking it back would keep an automatic target for ever. The finder's next pick counts.
            -- dev108 (reported: player 1's arrow went over the pig): only a target DPC picked itself and is
            -- dropping is refused; the game's own pick, adopted on the tick before, is kept.
            local dropping = same_obj(g, st.tgt) and not st.tgt_game
            if g and brain_alive(g) and not same_obj(g, ch) and not dropping and not R.tgt_is_played(g) then
                local gx, gy, gz = brain_pos(g)
                if gx then
                    best, bd = g, math.sqrt((gx - px) ^ 2 + (gz - pz) ^ 2)
                    game_pick = g
                    cands[#cands + 1] = { e = g, x = gx, y = gy, z = gz, d = bd }
                    R.tgt_game_n = (R.tgt_game_n or 0) + 1
                    R.tgt_game_last = tostring(call(g, "get_CharaIDString"))
                end
            end
        end)
    end
    if resolve and not own then best, bd = resolve(best, bd, cands) end
    -- dev108: a target the game picked is the game's: DPC writes nothing into the lock-on for it and never clears it
    local was_game = st.tgt_game
    st.tgt_game = (best ~= nil and game_pick ~= nil and same_obj(best, game_pick)) or nil
    if st.tgt_game then st.tgt_set = false end
    if not same_obj(best, st.tgt) then
        st.tgt, st.tgt_work = best, nil
        if best and not st.tgt_game then pcall(function() st.tgt_work = best:call("get_LockOnTarget"):call("get_work") end) end
        if st.tgt_set and not best and not was_game then
            pcall(lk.call, lk, "clearLockOn")
            st.tgt_set = false
        end
    end
    return best, bd
end
-- is c a character some player plays (the Arisen included)?
R.tgt_is_played = function(c)
    if not c then return false end
    if state.arisen_chara and same_obj(c, state.arisen_chara) then return true end
    if state.pawn_chara and same_obj(c, state.pawn_chara) then return true end
    if R.s2 and R.s2.active and R.s2.chara and same_obj(c, R.s2.chara) then return true end
    for _, sl in pairs(R.np and R.np.slots or {}) do if sl.active and sl.chara and same_obj(c, sl.chara) then return true end end
    return false
end
-- R.tgt_write: every frame, the player's target into his lock-on (his chosen part, if any), or, while a played bow user
-- aims, nothing (free aim):
-- dev129 (reported: an Archer holding R1 did not aim with the body but stayed locked on a spawned ogre; on a pig it worked): DPC wrote its target (the ogre) into the lock-on and the character's aim
-- target every frame, so held aim stayed on it; the pig was the game's pick, which DPC leaves alone. While a played
-- bow user holds aim, DPC writes nothing and drops what it set: free aim follows his body. Let go: it comes back.
-- dev130 (same log): as a skill starts from held aim the game's own finder locks the nearest enemy (lock-on and aim
-- target set with DPC writing nothing). While he aims, a lock that appears is dropped again (R.free_aim_unlock), and
-- dev132: the game's search on his lock-on is skipped (R.free_aim_mark).

R.tgt_write = function(st, lk, ch, sd, label)
    local aiming = cfg.coop_free_aim ~= false and R.aim_held_of and R.aim_held_of(ch)
    -- dev66: a Magick Archer's aim adds one target after another to the lock-on (Job08InputProcessor.processUpdateAimMultiLockOn).
    -- Free aim is the Archer's: here it skipped that search and took every target away again. In split screen, where the aim is the
    -- player's own camera, it is the game's, as for the Arisen (R.ar_lock_played); only what DPC had put there goes, once.
    if aiming and cfg.split_bow_rings ~= false and R.views_on and R.views_on() and R.job_of(ch) == 8 then
        R.free_aim_mark(lk, false)
        if st.tgt_set then R.ar_lock_drop(lk); st.tgt_set = false end
        st.ma_aim_n = (st.ma_aim_n or 0) + 1
        return
    end
    R.free_aim_mark(lk, aiming)
    aiming = aiming and (st.tgt_work or (st.tgt and R.own_view_aim()))
    if aiming then
        if st.tgt_set then R.ar_lock_drop(lk); st.tgt_set = false end
        st.free_aim_n = (st.free_aim_n or 0) + 1
        R.free_aim_unlock(lk, st)
    end
    -- 0.9.180-dev16 (the tester, split screen, player 2's Mage on a griffin: parts were targeted, but not as well as by the Arisen solo): in split screen
    -- the caster has his own camera, so while he chants (EachTempStatus bit 36 / 37) the game's own lock-on picks the
    -- target and part from his view, as for the Arisen solo; DPC's target (made for one shared camera) was written over
    -- it every frame (the body, or the part chosen with R3). Switch split_spell_game_target.

    local chant_free = false
    if cfg.split_spell_game_target ~= false and R.views_on and R.views_on() and ch then
        pcall(function()
            local ts = ch:get_field("<EachTempStatus>k__BackingField")
            chant_free = (((ts:get_field("Data") or 0) | (ts:get_field("PrevData") or 0)) >> 36) & 3 ~= 0
        end)
    end
    if chant_free then st.chant_free_n = (st.chant_free_n or 0) + 1; st.tgt_set = false; return end
    if st.tgt_work and not aiming then
        local ok, err = pcall(function()
            lk:call(SET_TARGET_SIG, (sd and R.part_of(sd, st.tgt)) or st.tgt_work, false, false) -- dev101: his chosen part
            lk:call("setAimTargetInfoToCharacter")
        end)
        if ok then
            st.tgt_set = true
            st.tgt_sets = (st.tgt_sets or 0) + 1
        else
            st.tgt_errs = (st.tgt_errs or 0) + 1
            if label then dev_error(label, err) end
            if st == coop and st.tgt_errs >= 20 then cfg.coop_auto_target = false; dev_error(label or "co-op target", "20 errors -> off") end
        end
    end
end
coop_target_tick = function()
    pcall(R.ta_p1_tick)
    pcall(R.art_tick)
    pcall(R.wheel_tick)
    local pm = R.pawns_mode()
    -- dev100 (reported, both on pawns after a clean install: no target rings, and the right sticks turned the camera as in the plain game; bridge: pawns mode, two controllers claimed, R.tp_on() false):
    -- R.tp_on needs coop.active, which is false in pawns mode, so dev93's player 1 input never ran. Player 1's own
    -- controller is read whenever both controllers are claimed (R.tp_tick runs in pawns mode and fills R.tp.p1v).

    if pm and cfg.coop_aim and (R.tp_on() or (cfg.coop_two_pads and R.tp.p1 and R.tp.p2 and R.tp.p1v)) then
        pcall(function()
            local v = R.tp_p1()
            R.ta_p2_input(v.b or 0, R.pad_values and R.pad_values() or {}, v.rx or 0.0, v.ry or 0.0)
        end)
    end
    if not ((coop.active or pm) and cfg.coop_auto_target and native.lock and state.pawn_chara) then return end
    if state.pawn_job == 4 and not cfg.coop_target_thief then return end
    local lk, pw = native.lock, state.pawn_chara
    -- never the Arisen player's lock-on. dev109 (reported, both on pawns: player 1 had no target ring; bridge: native.lock IS state.arisen_lockon_ctrl there): with both players on pawns nobody plays the Arisen, and
    -- the game's controller is player 1's pawn's (rebound at possession, run by app.Player), so this guard (a "player 1
    -- = the Arisen" assumption, rule 6a) left player 1's pawn with no target at all. It applies only in classic co-op.

    if not pm and state.arisen_lockon_ctrl and same_obj(lk, state.arisen_lockon_ctrl) then return end
    local now = os.clock()
    local areq = cfg.coop_aim and R.ta.req
    if areq then R.ta.req = nil; R.ta.req_retry = nil; coop.tgt_next = 0 end
    if not areq and R.ta.req_retry then -- dev118
        if now_c() < (R.ta.req_retry_until or 0) then areq = R.ta.req_retry; coop.tgt_next = 0 end
        R.ta.req_retry = nil
    end
    if R.part_freeze(R.part.pw) and coop.tgt and brain_alive(coop.tgt) then areq = nil; coop.tgt_next = now + 0.1 end -- dev96
    if now >= (coop.tgt_next or 0) then
        coop.tgt_next = now + 0.1
        local r = cfg.coop_target_range or 15.0
        if cfg.coop_target_game_ranges then r = R.lock_range_now() or r end
        coop.tgt_range = r
        local best, bd = R.tgt_pick(coop, pw, lk, r, cfg.coop_aim and function(b, d, cands) return R.ta_resolve(areq, b, d, cands) end or nil)
        if best == false then return end
        do
            coop.tgt_name = coop.tgt and tostring(call(coop.tgt, "get_CharaIDString")) or nil
            coop.tgt_dist = bd
        end
        if now >= (coop.tgt_status_t or 0) then coop.tgt_status_t = now + 0.5; coop.tgt_status_due = true end
    end
    R.tgt_write(coop, lk, pw, R.part.pw, "co-op target")
end

-- v0.9.14 quick skills: Numpad 1-6 make the selected pawn (the one F6 would possess) use skill slot 1-6 while
-- nobody is possessed. HumanActionSelector.requestCustomSkill does nothing on an AI pawn (bridge test
-- 2026-11-14: 1.5 s of requests, AI off, no change), so this hands the pawn's AI the skill's own action pack
-- with a target (bridge test: Blink Strike started 0.47 s after the request). Ordering a pawn skill this way is
-- the idea of the mod Pawn Tactical Wheel, whose table got this feature started; it is credited in the README.
-- v0.9.115: that borrowed table is gone. Which action pack belongs to which skill is read from the game itself
-- (quick.game_table below), so nothing about it ships with the mod.
local quick = { packs = {}, n = 0, last = nil, holds = {} }

-- v0.9.115 the game's own skill table. Every pawn's AI planner (app.goalplanning.AIGoalPlanning) points at the
-- same game asset, AppSystem/AI/GoalPlanning/CustomSkillDecisionRefData.user: one entry per weapon skill
-- (82, all six pawn vocations), each a list of decision packs whose decisions carry the skill ids they are for
-- (_HumanCustomSkillIDs), the action pack (_ActInterPack) and the kind of target (_Target, AITargetFlag: My 1,
-- Player 2, Enemy 4, Gimmick 16, Party 64). Found and read with the bridge on 2026-11-17 (dev/bridge/skills/
-- hv8, hv9). A skill usually has several packs (on a ledge, while climbing, charged, for one quest NPC ...);
-- the plain one is taken: file name contains the skill's own enum name, no situational marker, shortest name.
quick.SITUATIONAL = { "_npc", "_ch%d", "_gm%d", "cnt%d", "quest", "climb", "_spot", "_air", "_break", "_tired",
    "combo", "_multiple", "_concentrate", "_charged", "keepdistance", "_release", "_ground", "_around", "jumpatt",
    "gimmick", "_ex$", "_ex_", "_lv2", "_lvex", "_nrd", "neutral", "^common/", "^grimoire/", "^npc/", "^ch%d" }

function quick.elems(x)
    if not x then return {} end
    local ok, e = pcall(x.get_elements, x)
    return (ok and e) or {}
end

-- reads the asset once: quick.rows[skill id] = { { rel, file, flag, named, obj }, ... }
function quick.game_rows()
    if quick.rows then return quick.rows end
    local now = os.clock()
    if quick.rows_try_t and now - quick.rows_try_t < 5.0 then return nil end
    quick.rows_try_t = now
    local rows, n = {}, 0
    local ok, err = pcall(function()
        local gp_t = sdk.typeof("app.goalplanning.AIGoalPlanning")
        local cs = nil
        for _, e in ipairs(get_party()) do
            local go = e.chara and e.chara:call("get_GameObject")
            local gp = go and go:call("getComponent(System.Type)", gp_t)
            local gd = gp and gp:get_field("_AIGoalData")
            cs = gd and gd:get_field("_CSDecisions")
            if cs then break end
        end
        if not cs then return end
        for _, set in ipairs(quick.elems(cs:get_field("_CustomSkillDecisions"))) do
            local sid = set:get_field("_SKillID")
            if type(sid) == "number" then
                local list = rows[sid] or {}
                rows[sid] = list
                for _, pack in ipairs(quick.elems(set:get_field("_DecisionPackList"))) do
                    for _, d in ipairs(quick.elems(pack and pack:get_field("_Decisions"))) do
                        local ap = d:get_field("_ActInterPack")
                        local path = ap and ap:call("get_Path")
                        if path then
                            path = tostring(path)
                            local named = false
                            for _, v in ipairs(quick.elems(d:get_field("_HumanCustomSkillIDs"))) do
                                local x = (type(v) == "userdata") and v:get_field("value__") or v
                                if x == sid then named = true end
                            end
                            local rel = path:lower():gsub("\\", "/"):gsub("^.*actinterpackdata/", ""):gsub("%.user$", "")
                            list[#list + 1] = { path = path, rel = rel, file = rel:match("([^/]+)$") or rel,
                                flag = tonumber(d:get_field("_Target")) or 0, named = named, obj = ap }
                            n = n + 1
                        end
                    end
                end
            end
        end
    end)
    if not ok then dev_error("quick skill table", err); return nil end
    if n == 0 then return nil end
    quick.rows, quick.defs = rows, {}
    log_msg(string.format("Quick skills: read the game's skill table (%d action packs)", n))
    if R.dev then
        local out = {}
        for id in pairs(rows) do
            local d = quick.table_def(id)
            out[tostring(id)] = d and { name = S.SKILL_NAMES[id], pack = d.path, kind = d.kind, alt = d.alt, flag = d.flag, how = d.how } or { name = S.SKILL_NAMES[id], pack = false }
        end
        R.dump("DPC_skill_table.json", { note = "Read from the game: CustomSkillDecisionRefData.user", rows = n, skills = out }, 2)
    end
    return rows
end

function quick.situational(rel)
    for _, pat in ipairs(quick.SITUATIONAL) do if rel:find(pat) then return true end end
    return false
end

-- the plain action pack of one skill: { path, obj, flag, kind, alt, how } or nil
function quick.table_def(id)
    local rows = quick.game_rows()
    if not rows then return nil end
    if quick.defs[id] ~= nil then return quick.defs[id] or nil end
    local set = rows[id] or {}
    local name = S.SKILL_NAMES and S.SKILL_NAMES[id]
    name = (type(name) == "string" and name ~= "") and name:lower() or nil
    local cand, how = {}, "name"
    if name then for _, r in ipairs(set) do if r.file:find(name, 1, true) then cand[#cand + 1] = r end end end
    if #cand == 0 then how = "named"; for _, r in ipairs(set) do if r.named then cand[#cand + 1] = r end end end
    if #cand == 0 and name then
        how = "other entry"
        for _, s2 in pairs(rows) do for _, r in ipairs(s2) do if r.file:find(name, 1, true) then cand[#cand + 1] = r end end end
    end
    if #cand == 0 then
        local distinct, k = {}, 0
        for _, r in ipairs(set) do if not distinct[r.rel] then distinct[r.rel] = true; k = k + 1 end end
        if k >= 1 and k <= 6 then how = "only packs"; cand = set end
    end
    if #cand == 0 then quick.defs[id] = false; return nil end
    local plain = {}
    for _, r in ipairs(cand) do if not quick.situational(r.rel) then plain[#plain + 1] = r end end
    if #plain > 0 then cand = plain end
    local best = nil
    for _, r in ipairs(cand) do
        if not best or #r.rel < #best.rel or (#r.rel == #best.rel and r.rel < best.rel) then best = r end
    end
    local f = 0
    for _, r in ipairs(cand) do if r.rel == best.rel then f = f | r.flag end end
    local d = { path = best.path, obj = best.obj, flag = f, how = how }
    if (f & 4) ~= 0 or (f & 67) == 0 then
        d.kind = "enemy"
        -- the game also uses it without an enemy: on the pawn itself, or on an ally
        if (f & 1) ~= 0 then d.alt = "self" elseif (f & 66) ~= 0 then d.alt = "player" end
    elseif (f & 66) ~= 0 then d.kind = "player" else d.kind = "self" end
    quick.defs[id] = d
    return d
end

local function quick_arisen()
    local cm = sdk.get_managed_singleton("app.CharacterManager")
    return cm and call(cm, "get_ManualPlayer")
end

-- The enemy the player means: the Arisen's lock-on target, else the enemy nearest the middle of the screen
-- (within 35 deg and 45 m of the camera), else the enemy nearest the pawn within 25 m.
local function quick_pick_enemy(pawn)
    local ar = quick_arisen()
    local okl, locked = pcall(function()
        local pl = ar:get_GameObject():call("getComponent(System.Type)", sdk.typeof("app.Player"))
        local t = pl and R.player_lock(pl):call("get_Target")
        return t and t:call("get_Character")
    end)
    if okl and locked and brain_alive(locked) then return locked, "lock-on" end
    local em = sdk.get_managed_singleton("app.EnemyManager")
    local arr = em and call(em, "getAllEnemies")
    local n = arr and call(arr, "get_Count") or 0
    local cx, cy, cz, fx, fy, fz
    pcall(function()
        local tr = R.primary_cam():call("get_GameObject"):call("get_Transform")
        local p, q = tr:call("get_Position"), tr:call("get_Rotation")
        cx, cy, cz = p.x, p.y, p.z
        fx, fy, fz = -2.0 * (q.x * q.z + q.w * q.y), -2.0 * (q.y * q.z - q.w * q.x), -(1.0 - 2.0 * (q.x * q.x + q.y * q.y))
    end)
    local px, _, pz = brain_pos(pawn)
    local best, bs, near, nd = nil, nil, nil, nil
    for i = 0, n - 1 do
        local ok, e = pcall(function() return arr[i]:get_field("_Chara") end)
        if ok and e and brain_alive(e) then
            local ex, ey, ez = brain_pos(e)
            if ex and cx then
                local vx, vy, vz = ex - cx, (ey + 1.0) - cy, ez - cz
                local d = math.sqrt(vx * vx + vy * vy + vz * vz)
                if d > 0.1 and d < 45.0 then
                    local c = (vx * fx + vy * fy + vz * fz) / d
                    local off = math.deg(math.acos(math.max(-1.0, math.min(1.0, c))))
                    if off < 35.0 then
                        local score = off + d * 0.5
                        if not bs or score < bs then best, bs = e, score end
                    end
                end
            end
            if ex and px then
                local dp = math.sqrt((ex - px) ^ 2 + (ez - pz) ^ 2)
                if dp < 25.0 and (not nd or dp < nd) then near, nd = e, dp end
            end
        end
    end
    if best then return best, "screen" end
    if near then return near, "nearest" end
    return nil, nil
end

-- The pawn's own blackboard entry for the target (it carries weak points / body parts), else a fresh one.
local function quick_ai_target(pawn, tgt)
    local found = nil
    pcall(function()
        local bb = call(pawn, "get_AIBlackBoardController")
        local list = bb and bb:call("getTargetsOfType(app.AIDecisionDefine.AITargetFlag, app.ActionTargetUniqueTypeFlag, app.AIDecisionDefine.AIPositionFlag)", 8, 0, 0)
        local cnt = list and (tonumber(list:call("get_Count")) or 0) or 0
        local by = -1e9
        for i = 0, cnt - 1 do
            local at = list:call("get_Item", i)
            local oc = at and (at:get_field("<OwnerCharacter>k__BackingField") or at:get_field("<Character>k__BackingField"))
            if oc and same_obj(oc, tgt) then
                local y = 0
                pcall(function() y = at:get_field("<Transform>k__BackingField"):call("get_Position").y end)
                if not found or y > by then found, by = at, y end
            end
        end
    end)
    if found then return found end
    local at = sdk.create_instance("app.AITargetGameObject", true)
    if not at then return nil end
    at["<GameObject>k__BackingField"] = tgt:get_GameObject()
    at["<Character>k__BackingField"] = tgt
    at["<Owner>k__BackingField"] = tgt:get_GameObject()
    at["<OwnerCharacter>k__BackingField"] = tgt
    at["<ContextHolder>k__BackingField"] = tgt:get_Context()
    at["<Transform>k__BackingField"] = tgt:get_Transform()
    return at
end

-- v0.9.17: ask the pawn's own AI first. In battle it holds, for each equipped skill, decisions that name the
-- skill (AIDecision.HumanCustomSkillIDs), its action pack and the kind of target. Verified live 2026-11-15 on a
-- Fighter, a Thief and a Mage. Out of battle (or for a skill with no such decision) the game's table above is used.
function quick.game_def(pw, id)
    local best = nil
    pcall(function()
        local dm = pw:get_field("<AIDecisionMaker>k__BackingField")
        local list = dm:call("get_DecisionModule"):get_field("<MainDecisions>k__BackingField")
        local n = list:call("get_Count")
        for i = 0, n - 1 do
            local d = list:call("get_Item", i)
            local ids = d and d:get_field("<HumanCustomSkillIDs>k__BackingField")
            local hit = false
            if ids then
                for _, v in ipairs(ids:get_elements()) do
                    local x = (type(v) == "userdata") and v:get_field("value__") or v
                    if x == id then hit = true end
                end
            end
            if hit then
                local ap = d:get_field("<ActionPack>k__BackingField")
                local path = ap and tostring(ap:call("get_Path"))
                -- several variants can exist (e.g. _Ex, _COMEPL, _02): take the plainest (shortest) name
                if path and (not best or #path < #best.path) then
                    best = { obj = ap, path = path, flag = d:get_field("<Target>k__BackingField") or 0 }
                end
            end
        end
    end)
    if not best then return nil end
    local f = best.flag
    best.kind = ((f & 4) ~= 0) and "enemy" or ((((f & 2) ~= 0) or ((f & 64) ~= 0)) and "player" or "self")
    return best
end

-- v0.9.151 an ordered skill is kept. The order (blackboard values + ReqMainActInterPackData) was only a request:
-- the pawn's own decision maker stayed on and replaced it at its next evaluation, so a Fighter's Launchboard was
-- dropped almost at once. Pawn Tactical Wheel gives the same order and holds far longer; read in its script
-- (ai_engine.lua, fire_order): after the order it switches the pawn's AIDecisionMaker off (set_Enabled(false)) until
-- the action is over. The same is done here: decision maker off after the order, on again when the pawn's action
-- nodes are back at plain locomotion, when the action never started (2.5 s), at a time limit (8 s; 20 s for the
-- launch stances, skills 5 and 60), when the pawn goes down, is taken over, co-op starts, or scripts are reset.
-- Ordering a launch stance again while it is held ends it.
quick.STANCE = { [5] = true, [60] = true }
function quick.nodes(pw)
    local a, b = "", ""
    pcall(function()
        local fsm = pw:call("get_ActionManager"):get_field("Fsm")
        a = tostring(fsm:call("getCurrentNodeName(System.UInt32)", 0))
        b = tostring(fsm:call("getCurrentNodeName(System.UInt32)", 1))
    end)
    return a, b
end
function quick.hold_end(addr, why)
    local h = quick.holds[addr]
    if not h then return end
    quick.holds[addr] = nil
    pcall(function() h.dm:call("set_Enabled", true) end)
    log_msg(string.format("Quick skill: %s's own AI back on after %.1f s (%s)", tostring(h.name), os.clock() - h.t0, tostring(why)))
end
function quick.hold_start(pw, id, name)
    if not cfg.quick_skill_hold_ai then return end
    local addr = pw:get_address()
    quick.hold_end(addr, "new order")
    local dm = pw:get_field("<AIDecisionMaker>k__BackingField")
    if not dm then return end
    local n0, n1 = quick.nodes(pw)
    dm:call("set_Enabled", false)
    quick.holds[addr] = { pw = pw, dm = dm, id = id, name = name, t0 = os.clock(), n0 = n0, n1 = n1 }
end
function quick.hold_tick()
    if not next(quick.holds) then return end
    local now = os.clock()
    for addr, h in pairs(quick.holds) do
        local why
        if coop.active then why = "co-op"
        elseif state.active and state.pawn_chara and state.pawn_chara:get_address() == addr then why = "taken over"
        elseif call(h.pw, "get_IsDead") or call(h.pw, "get_IsDown") then why = "pawn down"
        else
            local a, b = quick.nodes(h.pw)
            local idle = a:find("Locomotion", 1, true) ~= nil and (b == "" or b:find("UpperBodyDefault", 1, true) ~= nil or b:find("Locomotion", 1, true) ~= nil)
            if not h.started then
                if not idle and (a ~= h.n0 or b ~= h.n1) then h.started = now
                elseif now - h.t0 > 2.5 then why = "the action did not start" end
            elseif idle then why = "action over"
            elseif now - h.t0 > (quick.STANCE[h.id] and 20.0 or 8.0) then why = "time limit" end
        end
        if why then quick.hold_end(addr, why); break end
    end
end
function quick.hold_end_all(why)
    for addr in pairs(quick.holds) do quick.hold_end(addr, why); if not next(quick.holds) then break end end
    for addr in pairs(quick.holds) do quick.hold_end(addr, why) end
end

local function quick_write(info)
    quick.last = info
    R.dump("DPC_quick.json", { n = quick.n, t = os.clock(), slot = info.slot, skill = info.skill,
        name = info.name, pawn = info.pawn, target = info.target, how = info.how, result = info.result, source = info.source })
end

local function quick_skill(slot, idx)
    -- v0.9.90: idx = an explicit party pawn (the selected one while another pawn is possessed)
    if coop.active or (state.active and idx == nil) then return end
    local party = get_party()
    local entry = nil
    for _, e in ipairs(party) do if e.idx == (idx or cfg.selected_pawn_idx) then entry = e end end
    if idx == nil then entry = entry or party[1] end
    if not entry then log_msg("Quick skill: no pawn"); return end
    local info = { slot = slot, pawn = entry.name }
    local pw = entry.chara
    if call(pw, "get_IsDead") or call(pw, "get_IsDown") then
        info.result = "pawn is down"; quick_write(info); log_msg("Quick skill: " .. entry.name .. " is down"); return
    end
    local id = entry.skills[slot] or 0
    info.skill = id
    info.name = (S.SKILL_NAMES and S.SKILL_NAMES[id]) or tostring(id)
    if id == 0 then info.result = "slot empty"; quick_write(info); log_msg("Quick skill: " .. entry.name .. " has nothing in slot " .. slot); return end
    local held = quick.holds[pw:get_address()]
    if held and held.id == id and quick.STANCE[id] then -- the stance is ordered again: end it
        quick.hold_end(pw:get_address(), "ordered again")
        pcall(function()
            -- 0.9.178-dev2 (from 0.9.177-dev1): not inside an object interaction (lean / sit / bathe: freeze, rule 24);
            -- the stance has already been let go above, the pawn's AI ends it once the interaction is over
            if R.busy_interact and R.busy_interact(pw) then R.abort_interact(pw); return end
            local ex = pw:call("get_AIDecisionMaker"):call("get_DecisionModule"):call("get_ActionInterface"):call("get_Executor")
            ex:call("forceEndAction")
        end)
        info.result = "stance ended"; quick_write(info); log_msg("Quick skill: " .. entry.name .. " leaves " .. info.name); return
    end
    local live = quick.game_def(pw, id)
    local def, pack_obj, pack_path, alt = nil, nil, nil, nil
    if live then
        def, pack_obj, pack_path, info.source = { live.path, live.kind }, live.obj, live.path, "game (live)"
    else
        local g = quick.table_def(id)
        if g then def, pack_obj, pack_path, alt, info.source = { g.path, g.kind }, g.obj, g.path, g.alt, "game (table)" end
    end
    if not def then info.result = "no pack for skill " .. id; quick_write(info); log_msg("Quick skill: no action pack known for skill " .. tostring(id)); return end
    local tgt, how
    if def[2] == "enemy" then
        tgt, how = quick_pick_enemy(pw)
        if not tgt and alt == "self" then tgt, how = pw, "self (no enemy)"
        elseif not tgt and alt == "player" then tgt, how = quick_arisen(), "Arisen (no enemy)" end
        -- v0.9.151 requested: with no enemy about the skill is still performed, on the spot (target = the pawn himself)
        if not tgt and cfg.quick_skill_no_target then tgt, how = pw, "self (no enemy about)" end
        if not tgt then info.result = "no enemy"; quick_write(info); log_msg("Quick skill: no enemy in view or near " .. entry.name); return end
    elseif def[2] == "self" then
        tgt, how = pw, "self"
    else
        tgt, how = quick_arisen(), "Arisen"
    end
    info.how = how
    info.target = tgt and tostring(call(tgt, "get_CharaIDString")) or "?"
    local ok, err = pcall(function()
        quick.exec = quick.exec or sdk.find_type_definition("app.AIBlackBoardExtensions"):get_method(
            "setBBValuesToExecuteActInter(app.AIBlackBoardController, app.ActInterPackData, app.AITarget)")
        local path = pack_path
        local u = pack_obj or quick.packs[path]
        if not u then u = sdk.create_userdata("app.ActInterPackData", path); quick.packs[path] = u end
        local bb = call(pw, "get_AIBlackBoardController")
        local at = quick_ai_target(pw, tgt)
        if not (u and bb and at) then error("pack/blackboard/target missing") end
        quick.exec:call(nil, bb, u, at)
        bb:call("set_ReqMainActInterPackData(app.ActInterPackData)", u)
        quick.last_addr, quick.last_t = pw:get_address(), os.clock()
        quick.hold_start(pw, id, entry.name)
    end)
    quick.n = quick.n + 1
    info.result = ok and "ordered" or ("error: " .. tostring(err))
    if not ok then dev_error("quick skill", err) end
    quick_write(info)
    log_msg(string.format("Quick skill %d: %s -> %s (%s, %s, %s)", slot, entry.name, info.name, info.target, info.result, tostring(info.source)))
end

-- v0.9.15 heal / revive and warp-to-me for the party, moved over from PawnCommander (its v2.4 code, which
-- which was played with). Every pawn; while a pawn is possessed, "me" is the possessed pawn and he isn't moved.
local function party_heal()
    local n = 0
    for _, e in ipairs(get_party()) do
        local ok = pcall(function()
            e.chara:call("recoverAll")
            if e.human then e.human:set_field("IsStartRecoverHpAndMaxHpCompletely", true) end
            local sm = e.chara:call("get_StaminaManager")
            if sm then sm:call("recoverAll") end
            if e.pawn then
                e.pawn:call("setPawnRevive", 0.0, false, false)
                e.pawn:call("cureAllScar")
            end
        end)
        if ok then n = n + 1 end
    end
    -- v0.9.80: the Arisen too (reported: it should heal the Arisen too and does not), unless switched off
    local ar_done = false
    if cfg.party_heal_arisen then
        ar_done = pcall(function()
            local ar = sdk.get_managed_singleton("app.CharacterManager"):call("get_ManualPlayer")
            ar:call("recoverAll")
            local hu = ar:call("get_Human")
            if hu then hu:set_field("IsStartRecoverHpAndMaxHpCompletely", true) end
            local sm = ar:call("get_StaminaManager")
            if sm then sm:call("recoverAll") end
        end)
    end
    log_msg("Healed / revived " .. n .. " pawn" .. (n == 1 and "" or "s") .. (ar_done and " and the Arisen" or ""))
end

local WARP_RING = { { 1.8, 0.5, 0.0 }, { -1.8, 0.5, 0.0 }, { 0.0, 0.5, -2.0 }, { 0.0, 0.5, 2.0 } }
local warp_checks = {}

local function warp_ring(e, pos, slot)
    pcall(e.chara.call, e.chara, "warp(via.vec3, app.CharacterWarpOption)",
        Vector3f.new(pos.x + slot[1], pos.y + slot[2], pos.z + slot[3]), nil)
end

local function party_warp_to_me()
    -- v0.9.40: it is a keyboard command, so "me" is whoever the keyboard drives: the possessed pawn in normal
    -- possession, the Arisen in co-op. v0.9.41: in co-op player 2's pawn comes too (coop_warp_p2, default on).
    local me = (state.active and not coop.active and state.pawn_chara) or quick_arisen()
    -- 0.9.179-dev6: in co-op "me" is player 1's character,
    -- whichever arrangement (classic co-op with player 2 on the Arisen made it player 2's)
    local p1c = R.p1_chara and R.p1_chara()
    if p1c then me = p1c end
    local p2_arisen = R.cp and R.cp.on and R.cp.char and R.cp.char[2] == "arisen"
    local xf = me and call(me, "get_Transform")
    local pos = xf and call(xf, "get_Position")
    if not pos then log_msg("Warp: no position for you"); return end
    -- safeWarp wants the universal (double) position; get_Position() sent pawns to garbage coordinates (PawnCommander)
    local upos = call(xf, "get_UniversalPosition")
    local pm = sdk.get_managed_singleton("app.PawnManager")
    local i = 0
    for _, e in ipairs(get_party()) do
        if not (same_obj(e.chara, me) or (state.active and same_obj(e.chara, state.pawn_chara) and not (coop.active and cfg.coop_warp_p2))) then
            i = i + 1
            local slot = WARP_RING[(i - 1) % #WARP_RING + 1]
            local ok = upos and pm and pcall(pm.call, pm, "safeWarp(app.Character, via.Position)", e.chara, upos)
            if not ok then warp_ring(e, pos, slot) end
            warp_checks[#warp_checks + 1] = { e = e, t = os.clock() + 0.3, pos = Vector3f.new(pos.x, pos.y, pos.z), slot = slot }
        end
    end
    -- 0.9.177 the 7 key brings the Arisen too while a pawn is played
    local ar = ""
    if state.active and not coop.active and not p2_arisen and cfg.party_warp_arisen ~= false and R.warp_arisen then
        if pcall(R.warp_arisen) then ar = " and the Arisen" end
    end
    log_msg("Warped " .. i .. " pawn" .. (i == 1 and "" or "s") .. ar .. " to you")
end

local function verify_warps()
    if #warp_checks == 0 then return end
    local now, keep = os.clock(), {}
    for _, w in ipairs(warp_checks) do
        if now < w.t then
            keep[#keep + 1] = w
        else
            local p = brain_pos(w.e.chara) and Vector3f.new(brain_pos(w.e.chara))
            local d = p and math.sqrt((p.x - w.pos.x) ^ 2 + (p.y - w.pos.y) ^ 2 + (p.z - w.pos.z) ^ 2)
            if not d or d ~= d or d > 60.0 then
                log_msg("Warp check failed for " .. tostring(w.e.name) .. " -> ring warp")
                warp_ring(w.e, w.pos, w.slot)
            end
        end
    end
    warp_checks = keep
end

-- v0.7.5: run the possessed pawn's PlayerInputProcessor inside the Arisen's app.Player.update, the point in the
-- frame where the game normally processes player input. (Defined after `native`; installed once at load.)
local function install_native_hook()
    local player_td = sdk.find_type_definition("app.Player")
    local player_upd = player_td and player_td:get_method("update")
    if player_upd then
        sdk.hook(
            player_upd,
            function(args)
                local pip = native.pip
                if not (state.active and pip and not native.failed and native.drive == "player") or R.main_down.down then return end
                native.hook_frames = native.hook_frames + 1
                if state.pawn_input and (field(state.pawn_input, "ButtonOnFlags") or 0) ~= 0 then
                    native.hook_input_frames = native.hook_input_frames + 1
                end
                if native.io_ran == R.io_frame then return end -- dev24: already run before the pawn's Human.update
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
            end,
            function(retval) return retval end
        )
    end

end
install_native_hook()

-- v0.8.2: the brain's app.Player.update hook (registered after the native hook, so the possessed pawn's processor
-- has already run this frame when it fires):
--   * lock his lock-on onto the brain's target for the duration of app.Player.update (restored in the post-hook)
--   * while a pawn is possessed, run his PlayerInputProcessor ourselves: app.Player.update stops calling it during
--     possession (verified: 0 calls in 584 frames even with IsEnable true). Skipped if the game itself ran it in
--     the last 0.25 s, so it can never double-update.
local function install_brain_player_hook()
    local player_td = sdk.find_type_definition("app.Player")
    local player_upd = player_td and player_td:get_method("update")
    if not player_upd then return end
    sdk.hook(
        player_upd,
        function(args)
            if coop.active and state.arisen_chara then
                -- co-op: player 1's Arisen must keep his own controls even if app.Player.update skips his
                -- processor while a pawn is possessed (seen with the brain)
                if os.clock() - (brain.game_pip_t or 0) < 0.25 then return end
                local pip = state.arisen_pip
                if pip then
                    brain.self_driving = true
                    local ok, err = pcall(pip.call, pip, "update")
                    brain.self_driving = false
                    coop.driven = (coop.driven or 0) + 1
                    if not ok then coop.err = "drive: " .. tostring(err); dev_error("coop.drive", err) end
                end
                return
            end
            if not brain.on then return end
            brain_lock_apply()
            if state.active and brain.ar then
                if os.clock() - (brain.game_pip_t or 0) < 0.25 then return end
                local pip = call(brain.ar, "get_InputProcessor")
                if pip then
                    brain.self_driving = true
                    local ok, err = pcall(pip.call, pip, "update")
                    brain.self_driving = false
                    brain.driven = (brain.driven or 0) + 1
                    if not ok then
                        brain.errs = brain.errs + 1
                        brain.err = "drive: " .. tostring(err)
                    end
                end
            end
        end,
        function(retval)
            if brain.lock_swapped then brain_lock_restore() end
            if state.active then brain_restore_input() end
            return retval
        end
    )
end
install_brain_player_hook()

-- shared with the modules loaded after this one (see shared.lua)
S.native, S.native_release, S.native_build = native, native_release, native_build
S.coop_target_tick, S.native_tick, S.quick, S.quick_arisen = coop_target_tick, native_tick, quick, quick_arisen
S.quick_pick_enemy, S.quick_skill, S.party_heal = quick_pick_enemy, quick_skill, party_heal
S.party_warp_to_me, S.verify_warps = party_warp_to_me, verify_warps
