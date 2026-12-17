-- Direct Pawn Control: things the game gives the Arisen only, found by its question what kind of character this is.
-- Part of DirectPawnControl.lua, which loads the files in this folder in order.
-- Never run on its own: REFramework only runs the files directly in reframework/autorun.
local S = require("DirectPawnControl/shared")
local cfg, R, log_msg, state = S.cfg, S.R, S.log_msg, S.state

-- 0.9.180-dev57, from a search of the whole decompile. The game asks "is this the player" in three ways: ManualPlayer, the Arisen's CharacterID, and
-- Character.isKindOf(1). The third was never searched before (tools/audit/gaps_4.1.0.0.md has the whole list). What it
-- showed for a pawn somebody plays, each rebuilt here from DD2.exe 4.1, with that pawn's own buttons (the input DPC gives
-- their processor), nothing global touched, so it may run on job threads:
--  1 a monster's grab      app.StruggleController.checkStruggle (0x24f3a0): mashing only counts for the Arisen's id.
--  2 a person's hold       app.CaughtController.updateEscape (0xb7dd10): only a character with an InputProcessor (the Arisen)
--                          gets the LeverGachaController; anyone else waits for a timer, which can be "never".
--  3 the Warrior's counter app.Job05CounterAttack.start (0x8ffa080): a party pawn's perfect counter is a dice roll
--                          (getPawnJustGuardPer), the Arisen's is timing.
--  4 steering in the air   app.Human.updateMoveOnAir (0x1d0b50) returns unless kind 1. The stick's share of it
--                          (controlMoveOnAir, from the processor) is worked out for a played pawn already.
--  5 throwing what you carry  Carry- and ObjectCarryActionSelector.getNormalAttackAction: anyone but the Arisen always gets the
--                          aimed throw, which goes where the AI's aim point is. The Arisen throws ahead unless he aims.
--  6 leaving a seat, crank, ...  app.GimmickBase.isInputInteractCancel(UInt32) (0x7fc7b0): the cancel button only counts for kind 1.
--  7, 8 (dev58) three helpers only app.Player owns, so only the Arisen has them; each is the game's
--    own class, given to a played pawn as it is (app.Player.start / update, 0x5f574a0 / 0x4b0fc70):
--    InputRootMoveController  moves whose motion has an InputRootMoveTrack bend toward the stick while they run;
--    PlayerFrontPenetrationAvoider  an Archer, Mage, Sorcerer or Magick Archer aiming stops at a wall instead of walking in;
--    PlayerFrontMoveStopperOnCharacter  climbing a monster, they stop at its edge instead of running off.
-- The reverse: an Arisen nobody plays has no buttons, so he never shook a monster off and never left a hold. He gets what
-- the game gives a pawn (the one roll per grab, the timer).
-- Switch solo_parity; counts R.sp.

R.sp = { played = {}, idle = nil, n = { struggle = 0, escape = 0, counter = 0, cancel = 0, bend = 0, own = 0, air = 0, throw = 0, idle = 0 }, err = 0, tid = {}, hold = {} }
local SP = R.sp
local function adr(o) return o and o:get_address() or 0 end
local function guard(f, ...)
    local ok, e = pcall(f, ...)
    if ok then return end
    SP.err, SP.last_err = SP.err + 1, tostring(e)
    if SP.err == 20 then log_msg("solo parity switched off after 20 errors: " .. SP.last_err) end
end
local function on() return cfg.solo_parity ~= false and SP.err < 20 end
R.sp_tick = function()
    local t, idle = {}, nil
    if on() and state.active and R.players then
        local ar = adr(state.arisen_chara)
        for _, ch in pairs(R.players()) do
            local a = adr(ch)
            if a ~= 0 and a ~= ar then t[a] = ch end
        end
        if ar ~= 0 and not R.ar_is_played() then idle = ar end
    end
    SP.played, SP.idle, SP.any = t, idle, next(t) ~= nil
end
re.on_pre_application_entry("UpdateBehavior", function() pcall(R.sp_tick) end)

local function hook(tn, mn, pre, post)
    local td = sdk.find_type_definition(tn)
    local m = td and td:get_method(mn)
    if not m then log_msg("solo parity: " .. tn .. "." .. mn .. " not found (game update?)"); return end
    sdk.hook(m, pre, post)
end

-- 1. a monster's grab. Runs once a frame while a monster holds somebody, right after the game's own step, which does nothing
-- for a pawn. Same order, same numbers: the buttons of the game's mask, or the stick past 0.35.
R.SP_MASK, R.SP_STICK = 0x2000001028403fbe, 0.35 -- read from the game's data 2026-12-14
R.sp_wants = function(ch)
    local inp = ch:call("get_Input")
    if not inp then return false end
    return ((inp:get_field("ButtonOnFlags") or 0) & R.SP_MASK) ~= 0 or (inp:get_field("<AxisMagnitudeL>k__BackingField") or 0) >= R.SP_STICK
end
R.sp_struggle = function(sc, track)
    local mon = sc:get_field("<Chara>k__BackingField")
    local cc = mon and mon:get_field("<CatchController>k__BackingField")
    local ch = cc and cc:get_field("CaughtChara")
    local a = adr(ch)
    if a == 0 then return end
    local set = sc:get_field("<Setting>k__BackingField")
    if a == SP.idle then
        -- nobody plays him: the pawns' one roll for this grab (StruggleController.update), at the game's moment for it
        if track:get_field("IsStruggleForcusTiming") and not sc:get_field("<IsPawnStruggleCheck>k__BackingField") then
            sc:set_field("<IsPawnStruggleCheck>k__BackingField", true)
            if math.random(0, 100) < (set:get_field("_PawnStruggleFocusChance") or 0) then
                sc:set_field("<IsStruggleForcus>k__BackingField", true); SP.n.idle = SP.n.idle + 1
            end
        end
        return
    end
    if not SP.played[a] then return end
    sc:set_field("<IsPawnStruggleCheck>k__BackingField", true) -- their own buttons decide, not the pawns' roll
    local tm = sc:get_field("<StruggleCheckTimer>k__BackingField")
    tm:call("update(System.Single)", (mon:call("get_DeltaTime") or 0.0) + 0.0)
    if not track:get_field("IsCanStruggleTiming") or cc:call("isNotEscapeStatusCondition") then
        sc:call("setIsStruggle(System.Boolean)", false)
    else
        if tm:get_field("_IsFinish") then
            sc:call("setIsStruggle(System.Boolean)", false)
            tm:call("restart()")
        end
        local now = sc:get_field("<IsStruggle>k__BackingField")
        if not now and R.sp_wants(ch) and (cc:call("getCaughtChraStamina") or 0) > 1.0 then
            sc:call("setIsStruggle(System.Boolean)", true)
            sc:call("addStrugglePoint(System.Single)", (set:get_field("_StrugglePoint") or 0.0) + 0.0)
            now = true
            SP.n.struggle = SP.n.struggle + 1
        end
        if now then
            local wr = sc:get_field("<WorkRate>k__BackingField")
            wr:set_field("NextRateValue", (wr:get_field("NextRateValue") or 1.0) * (set:get_field("_StruggleWorkRate") or 1.0))
            cc:call("addCaughtCharaStamina(System.Int32)", set:get_field("_StruggleSubStaiminaID"))
        end
    end
    if (sc:get_field("<StruggleFocusPoint>k__BackingField") or 0) >= (set:get_field("_StruggleFocusThreshold") or math.huge) then
        sc:set_field("<IsStruggleForcus>k__BackingField", true)
    end
end
hook("app.StruggleController", "checkStruggle(app.StruggleTrack)", function(args)
    local hs = thread.get_hook_storage()
    hs.sp_sc, hs.sp_tr = nil, nil
    if SP.any then hs.sp_sc, hs.sp_tr = args[2], args[3] end
end, function(rv)
    local hs = thread.get_hook_storage()
    local sc, tr = hs.sp_sc, hs.sp_tr
    hs.sp_sc, hs.sp_tr = nil, nil
    if sc and tr then guard(function() R.sp_struggle(sdk.to_managed_object(sc), sdk.to_managed_object(tr)) end) end
    return rv
end)

-- 2. a person's hold. The pawn's timer stays as the game runs it (it plays the resisting moves); on top of it the game's own
-- lever counter, filled as CaughtController.setupEscape fills the Arisen's. The timer only moves on frames on which the
-- game lets somebody out (not while stunned, hit, dead, ...), and by that frame's time, so it says when and how much.
R.sp_escape = function(c, t0)
    local ch = c:get_field("Owner")
    local a = adr(ch)
    local set = c:get_field("CurrentSetting")
    if a == 0 or not set then return end
    local t1, rt = c:get_field("EscapeTimer") or 0, c:get_field("Routine") or 0
    if rt > 2 then return end
    if a == SP.idle then
        local sec = set:get_field("EscapeSec") or -1
        if sec < 0 or c:get_field("IsDisableEscapeInternal") or c:get_field("IsTempDisableEscape") or t1 ~= t0 then return end
        t1 = t0 + (ch:call("get_DeltaTime") or 0) * (c:get_field("<EscapeSpeed>k__BackingField") or 1) / 60.0
        c:set_field("EscapeTimer", t1 + 0.0)
        if t1 >= sec then c:set_field("Routine", 3); SP.n.idle = SP.n.idle + 1 end
        return
    end
    if not SP.played[a] or t1 <= t0 then return end
    local g, val = c:get_field("Gacha"), set:get_field("GachaValue") or 0
    if not g or val <= 0 then return end
    local k = adr(c)
    if t0 == 0 or SP.hold[k] ~= a then -- a new hold
        SP.hold[k] = a
        g:set_field("<stunFrame>k__BackingField", val + 0.0); g:set_field("Frame", val + 0.0); g:set_field("<oldLeverL>k__BackingField", 0.0)
    end
    if g:call("update(app.Character, System.Single)", ch, (t1 - t0) * 60.0) then
        SP.hold[k] = nil
        c:set_field("Routine", 3)
        SP.n.escape = SP.n.escape + 1
    end
end
hook("app.CaughtController", "updateEscape()", function(args)
    local hs = thread.get_hook_storage()
    hs.sp_c = nil
    if SP.any then
        local ok, t0 = pcall(function() return sdk.to_managed_object(args[2]):get_field("EscapeTimer") end)
        if ok and t0 then hs.sp_c, hs.sp_t0 = args[2], t0 end
    end
end, function(rv)
    local hs = thread.get_hook_storage()
    local c = hs.sp_c
    hs.sp_c = nil
    if c then guard(function() R.sp_escape(sdk.to_managed_object(c), hs.sp_t0) end) end
    return rv
end)

-- 3. the Warrior's counter: the roll's chance is 0 for a played pawn, on the thread its action starts on. The other reason
-- the game has for a sure counter (the frame's own state) stays.
hook("app.Job05CounterAttack", "start(via.behaviortree.ActionArg)", function(args)
    if not SP.any then return end
    guard(function()
        local act = sdk.to_managed_object(args[2])
        local ch = act and act:get_field("<Character>k__BackingField")
        if ch and SP.played[adr(ch)] then SP.tid[thread.get_id()] = true end
    end)
end, function(rv) SP.tid[thread.get_id()] = nil; return rv end)
hook("app.Job05Parameter.CounterAttackParameter", "getPawnJustGuardPer", function() end, function(rv)
    if not SP.tid[thread.get_id()] then return rv end
    SP.n.counter = SP.n.counter + 1
    return sdk.float_to_ptr(0.0)
end)

-- 4. steering in the air: Human.updateMoveOnAir, step for step, right after the pawn's processor (which sets the three factors)
-- and before their own update. Nothing runs on the ground.
local function curve(c, x) return c and c:call("evaluate(System.Single)", x + 0.0) or 0.0 end
R.sp_air = function(ch)
    if not on() or not SP.played[adr(ch)] then return end
    local ts = ch:get_field("<TempStatus>k__BackingField")
    if not ts or ((ts:get_field("PrevData") or 0) & 0x801) ~= 0 then return end -- Ground, Damage
    local ff = ch:get_field("<FreeFallCtrl>k__BackingField")
    if not (ff and ff:get_field("<IsActive>k__BackingField")) then return end
    local am = ch:call("get_ActionManager")
    local rq = am:get_field("IsRequestedList")
    if rq and rq:call("get_Count") > 0 and rq:call("get_Item", 0) == true then return end
    local cur = am:get_field("CurrentAction")
    if cur and ((cur:get_field("Hash") or 0) & 0xffffffff) == 0x73f0ccc1 then return end
    local hu = ch:call("get_Human")
    local jp = hu:get_field("<Param>k__BackingField"):get_field("ActionParam"):get_field("JumpParam")
    local dt = (hu:call("get_DeltaTime") or 0.0)
    local lr, raw, fb = hu:get_field("FactorControlLeftRightOnAir"), hu:get_field("RawFactorControlFrontBackOnAir"), hu:get_field("FactorControlFrontBackOnAir")
    local tr = ch:call("get_Transform")
    local mx, my, mz, moved = 0.0, 0.0, 0.0, false
    local function add(v, k) mx, my, mz, moved = mx + v.x * k, my + v.y * k, mz + v.z * k, true end
    local side = curve(jp:get_field("AnimationLeftRightSpeed"), math.abs(lr))
    if side > 0 then add(tr:call("get_AxisX"), (lr < 0 and -side or side) * dt / 60.0) end
    local rate = hu:get_field("RateHorizontalSpeedOnAir")
    local keep = 1.0 - curve(jp:get_field("AnimationReduceFactorJumpHorizontalSpeed"), raw)
    local low = curve(jp:get_field("AnimationMinRateJumpHorizontalSpeed"), raw)
    local r2 = keep <= 0 and 0.0 or rate * math.min(keep, 1.0) ^ dt
    if low > r2 then r2 = math.min(rate, low) end
    rate = math.max(0.0, math.min(1.0, r2))
    hu:set_field("RateHorizontalSpeedOnAir", rate + 0.0)
    local v = ff:call("get_InitialFrameSpeed")
    if rate < 1.0 then add({ x = v.x, y = 0.0, z = v.z }, -(1.0 - rate) * dt) end
    local front = curve(jp:get_field("AnimationMinFrontSpeed"), fb) / 60.0
    if front > 0 then
        local have = math.sqrt(v.x * v.x + v.z * v.z) * rate
        if front > have then add(tr:call("get_AxisZ"), (front - have) * dt) end
    end
    local back = curve(jp:get_field("AnimationBackSpeed"), fb)
    if back > 0 then add(tr:call("get_AxisZ"), -back * dt / 60.0) end
    if not moved then return end
    local f = hu:get_field("<FactorMoveSpeedOnAir>k__BackingField") or 1.0
    local p = tr:call("get_Position")
    local x, y, z = p.x + mx * f, p.y + my * f, p.z + mz * f
    if not (x == x and y == y and z == z) or math.abs(mx * f) > 2.0 or math.abs(mz * f) > 2.0 then return end
    tr:call("set_Position", Vector3f.new(x, y, z))
    SP.n.air = SP.n.air + 1
end

-- 5. throwing what you carry. Aiming is the Arisen's aimed throw; the point it goes to is the pawn's aim point, put on
-- their own camera's line by R.caster_aim_one while they aim (20 m, as app.Player.update does while catching or carrying).
R.SP_AIM = { [0x92d54a6c] = true, [0x4e5168fb] = true } -- CarryAim, CarryObjectAim
R.sp_carry_aim = function(ch)
    if not on() or not SP.played[adr(ch)] then return false end
    local am = ch:call("get_ActionManager")
    return am ~= nil and R.SP_AIM[(am:call("getCurrentActionHash(System.UInt32)", 1) or 0) & 0xffffffff] == true
end
local function throw(tn, ground, air)
    local strs = {}
    hook(tn, "getNormalAttackAction", function(args)
        local hs = thread.get_hook_storage()
        hs.sp_throw = SP.any and args[2] or nil
    end, function(rv)
        local hs = thread.get_hook_storage()
        local p = hs.sp_throw
        hs.sp_throw = nil
        if not p then return rv end
        local out = rv
        guard(function()
            local ch = sdk.to_managed_object(p):get_field("<Chara>k__BackingField")
            if not ch or not SP.played[adr(ch)] or R.sp_carry_aim(ch) then return end
            local g = ((ch:get_field("<TempStatus>k__BackingField"):get_field("PrevData") or 0) & 1) ~= 0
            local n = g and ground or air
            if not strs[n] then local o = sdk.create_managed_string(n); strs[n] = o.add_ref and o:add_ref() or o end
            out = sdk.to_ptr(strs[n])
            SP.n.throw = SP.n.throw + 1
        end)
        return out
    end)
end
throw("app.CarryActionSelector", "CarryThrow", "CarryThrowAir")
throw("app.ObjectCarryActionSelector", "ThrowObject", "ThrowObjectAir")

-- 6. leaving what they sit on or turn: their own cancel button
hook("app.GimmickBase", "isInputInteractCancel(System.UInt32)", function(args)
    local hs = thread.get_hook_storage()
    hs.sp_g = SP.any and args[2] or nil
    hs.sp_i = hs.sp_g and (sdk.to_int64(args[3]) & 0xffffffff) or nil
end, function(rv)
    local hs = thread.get_hook_storage()
    local g, i, out = hs.sp_g, hs.sp_i, rv
    hs.sp_g = nil
    if not g then return rv end
    guard(function()
        local l = sdk.to_managed_object(g):get_field("InteractCharaList")
        local ch = l and i < l:get_size() and l:get_element(i)
        if not ch or not SP.played[adr(ch)] then return end
        local f = S.ACTION_FLAGS and S.ACTION_FLAGS.GimmickCancel or 0
        if f ~= 0 and ((ch:call("get_Input"):get_field("ButtonTriggerFlags") or 0) & f) == f then out = sdk.to_ptr(1); SP.n.cancel = SP.n.cancel + 1 end
    end)
    return out
end)

-- 7, 8. the Arisen's own helpers, one set per played pawn, made once (the bend's track stays registered on that pawn's
-- SequenceController; without its update it does nothing, so a pawn nobody plays any more is as before).
R.sp_own = {}
local function mk(tn)
    local o = sdk.create_instance(tn)
    return o and (o.add_ref and o:add_ref() or o)
end
R.sp_helpers = function(ch)
    local a, hu = adr(ch), ch:call("get_Human")
    if not hu then return nil end
    local o = R.sp_own[a]
    if o and o.hu == adr(hu) then return o end
    o = { hu = adr(hu) }
    local r = mk("app.InputRootMoveController")
    if r then
        if not r:get_field("InputRootMoveTrack") then r:call(".ctor") end -- the track comes from the constructor
        r:call("setup(app.Human)", hu)
        o.root = r
    end
    o.avoid, o.stop = mk("app.PlayerFrontPenetrationAvoider"), mk("app.PlayerFrontMoveStopperOnCharacter")
    if o.avoid then o.avoid:call("setup(app.Character, app.Human)", ch, hu) end
    if o.stop then o.stop:call("setup(app.Character, app.Human)", ch, hu) end
    R.sp_own[a] = o; SP.n.own = SP.n.own + 1
    return o
end
-- what app.Player.update does with them each frame, and the stick's part from PlayerInputProcessor.updateRootMoveInput
-- (0x85fd9a0), which a pawn's processor skips (it has no Player): the stick's world angle (its own camera, calcInputAngleRad)
-- in degrees while the stick is past 0.35, else none.
-- InputRootMoveDeg is a Nullable<float> (has-value byte, then the float at 4), written through a ValueType Lua owns, never by
-- address into the controller (CLAUDE.md: memory of an object Lua made can be reused).
local function deg(r, v)
    if not SP.nv then SP.nv = ValueType.new(sdk.find_type_definition("System.Nullable`1<System.Single>")) end
    local nv = SP.nv
    nv:write_byte(0, v and 1 or 0); nv:write_float(4, (v or 0.0) + 0.0)
    -- 0.9.182-dev1: by the game's own setter. set_field copies the type's whole size, 0x18 bytes into these 8: the field ends 8 bytes before the
    -- object does, so every frame 8 bytes behind it were zeroed, the memory manager's own (froze the game 2026-12-16: a free block of size 0).
    r:call("set_InputRootMoveDeg", nv)
end
R.sp_bend = function(ch, pip)
    if not on() or not SP.played[adr(ch)] then return end
    local o = R.sp_helpers(ch)
    if not o then return end
    if o.avoid then o.avoid:call("update()") end
    if o.stop then o.stop:call("update()") end
    local r = o.root
    if not r then return end
    local inp = ch:call("get_Input")
    local det = pip and pip:get_field("Detail")
    if inp and det and ((inp:get_field("<AxisMagnitudeL>k__BackingField") or 0) >= 0.35 or inp:get_field("<IsAutoPad>k__BackingField")) then
        local rad = det:call("calcInputAngleRad")
        local ax = inp:get_field("_AxisL")
        deg(r, rad and rad * 57.2957763671875)
        if rad and ax then r:set_field("<InputAxisL>k__BackingField", Vector2f.new(ax.x + 0.0, ax.y + 0.0)) end
    else deg(r, nil) end
    r:call("update()")
    SP.n.bend = SP.n.bend + 1
end

-- right after a played pawn's own processor, at every place that runs one
R.after_input = function(ch, pip)
    if R.spell_turn then pcall(R.spell_turn, ch) end
    if ch then guard(R.sp_air, ch); guard(R.sp_bend, ch, pip) end
end
