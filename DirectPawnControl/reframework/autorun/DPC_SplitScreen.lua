-- DPC Split Screen: one view per player for Direct Pawn Control's couch co-op (two to four players).
--
-- Built on guitarguy1104's DD2CouchCoop (pre-alpha 1.0 build 12, shared with permission, 2026-11-19). From his findings:
--   * Player 2's view is drawn by the scene's spare "UserEditCamera" GameObject, given a via.render.RenderOutput.
--     Each view's RenderOutput gets a Region (via.Rect, 0..1 of the screen); each camera an AspectRatio to match.
--   * The camera pose is written into the camera Transform's world matrix (+0x80) and local position / rotation
--     (+0x30 / +0x40) at BeginRendering, after the game's own camera update. The layout is checked once first.
--   * The game moves characters relative to the main camera, so player 2's left stick is turned by the yaw between
--     the two views (here through DPC's API 1.3 set_view_turn).
--   * Post effects are copied from the main camera to player 2's (every via.render.* component except the output,
--     capture, depth of field and custom filters); directional lights cast shadows per RenderOutput; player 2 gets
--     a second sound listener and see-through controller; enemies player 1's camera culls stay drawn if player 2 sees
--     them.
-- Not taken: his native DLL (Wwise listener routing, TAA settings, primary camera), the cloned camera rig (planned
-- for a later build), the HUD copies and menu handling.

--
-- Found in game (2026-11-25): DLSS frame generation draws the extra views black and loses the graphics device when one
-- is switched off and on; upscaling and dynamic resolution are fine. The split stays off while frame generation is
-- on. 0.2: players 3 and 4 (three across, a 2 x 2 grid with a spare quarter, four across), DPC's bars and cards in
-- each player's own view (DPC 0.9.177-dev39, API set_view_list), the split kept through menus.
--
-- Needs Direct Pawn Control 0.9.177-dev39 or later. Settings: Script Generated UI > DPC Split Screen.

local VERSION = "0.2.4"
local CFG_FILE = "DPC_SplitScreen.json"

local cfg = {
    enabled = false, -- dev24: off by default (early release; the co-op camera row in DPC's settings turns it on)
    layout = 1, -- two players: 1 auto (side by side on wide screens), 2 side by side, 3 top and bottom
    layout3 = 1, -- three players: 1 auto (three across on wide screens), 2 three across, 3 a 2 x 2 grid
    layout4 = 1, -- four players: 1 a 2 x 2 grid, 2 four across
    spare = 2, -- three players in a grid, the fourth quarter: 1 blank, 2 an overview of the party from above
    menus_keep = true, -- keep the split behind the pause menu (no switch to one view and back); other menus: one view (dev26)
    fit_hud_16 = false,
    fit_hud_18 = false,
    fit_hud_21 = false,
    pfx_light_23 = false, pfx_light_30 = false,
    aim_frame_13 = false, -- 0.2.2-dev13: aim_frame_on turned on once (cleared by the main test PC bow crash lab, c5)
    hud_scale = 1.0, -- dev21: extra size for the fitted HUD (1 = the size the height fit gives; tried live)
    hud_stretch = true, -- 0.2.2-dev15: player 1's view 16:9 (side by side on 32:9): the HUD at its true shape (panels' resolution adjust set to Stretch) instead of the half-size height fit
    light_steady = true, -- 0.2.2-dev40: the bounced-light point clouds stay out of the shared light grid while split (rocks keep their shade)
    light_grid = true, -- 0.2.2-dev37: the game's bounced-light grid is built again when the split comes up
    map_views = true, -- 0.2.2-dev33: that minimap drawn by every view it lies in
    map_roads = true, -- 0.2.2-dev41: the roads on that minimap
    subs_shared = true, -- 0.2.4-dev1: the lines pawns and people speak, once across all views
    map_shared = true, -- 0.2.2-dev31: the minimap on the line between the views (middle of a grid), every player's arrow in their colour
    hud_narrow = true, -- 0.2.2-dev55: ... and in a view narrower than 16:9 (three or four across)
    hud_size = 0.75, -- 0.2.2-dev15: HUD pieces' size in that fit, each kept at its own screen edge (75 % looked best)
    fit_hud = true, -- dev21: on (height-only fit, the version that looked right). dev20: off (dev18's model failed in game too). dev18: on (model fitted to four in-game results, see gui_fit). dev17: off again (dev16 drew the HUD too big, into player 2's view). dev14: the game's HUD in player 1's view is laid out for that view's shape. dev15: off, experiment (see MODLOG: ScreenSize scales about the top-left corner, it cannot also move the HUD into the view)
    pcam = {}, -- dev13: players 2-4's Camera Distance preset by player ("p2" = index into CameraDistance_API.presets(); 0 / nil = this mod's Distance / Height)
    cam_distance = 3.6,
    cam_height = 1.5,
    aim_frame_on = true, -- 0.2.2-dev13: on again (the main test PC bow crash lab ran c5, this framing with the bow point, 60 s, 25 arrows, clean). 0.2.2-dev10: (dev8 aim_frame, on) off by default after the DEVICE_HUNG at player 2's first arrow on the second test PC. 0.2.2-dev8: a player 2-4 aiming a bow gets the game's aim camera framing (over the shoulder, closer) in their view
    cam_speed = 2.6, -- 0.2.2-dev32: 2.6 = the game's own turn speed (with stick_game)
    gyro_speed = 1.0, -- 0.2.2-dev32: factor on the game's own gyro speed (its sensitivity options apply as well)
    stick_game = true, -- 0.2.2-dev32: the right stick turns a view by the game's speeds, curve, easing and option
    invert_x = false,
    invert_y = false,
    fov_scale = 1.0,
    turn_flip = false, -- if player 2 walks the wrong way in his view, this flips the stick turn
    proc_view_swap = true,
    arisen_effect_own_view = true, -- 0.2.1-dev5: the Arisen played by player 2+: his chant effect (the glowing sigil) faces that player's view
    bow_rings_own_view = true, -- 0.2.2-dev72: ... and the game's own Magick Archer rings are drawn in that player's view (S.bowrings)
    arisen_lance_own_view = true, -- 0.2.2-dev74: player 2's view flies behind the Arisen's guided lance and his stick steers it
    arisen_prompt_own_view = true, -- 0.2.2-dev76: ... and he is offered the loot, doors and talks that player sees
    arisen_bow_own_view = true, -- 0.2.2-dev71: ... and his bow shots (Archer, Magick Archer) go where that player looks
    arisen_aim_own_view = true, -- 0.2.1-dev4: the Arisen played by player 2+ aims his chant (and spell) along that player's view -- 0.2.1-dev3: while player 2+'s input processor runs, the game's main camera controller reads that player's view (lock-on, spell aim, chant facing)
    divider = true,
    post_effects = true,
    shadows = true,
    sun_every_view = true, -- 0.2.2-dev82: the sun shines in players 2's and 4's views too
    listener = true,
    sound_from = 2, -- dev12: sound heard from 1 player 1's view (the game's), 2 the middle of the players (DPC 0.9.177-dev50+ moves the listener)
    sound_follow = true, -- dev20: players over 30 m apart: the sound is heard at the one in action, not from the middle, where neither is heard (DPC 0.9.180-dev20)
    see_through = true,
    near_hide = true, -- dev68: a player's character goes out of sight only in the view whose camera is right against it
    no_near_fade = true, -- dev11: players' characters don't fade out when player 1's camera is close (it faded them in every view)
    keep_seen = true, -- enemies player 2 sees are not culled by player 1's camera
    grass_views = true, -- 0.2.2-dev14: grass loads for every view, not only around player 1's camera (GridSceneDrawController)
    world_views = true, -- 0.2.2-dev46: the world is loaded around every player, not only the Arisen (S.world; on since dev48, tested)
    world_life = false, -- 0.2.2-dev52: enemies, people, animals and things appear around every player, not only the Arisen (S.life). Off since the crash of 2026-12-13, until a long test
    far_warn = true, -- 0.2.2-dev58: a player far from the Arisen gets a soft violet edge, an arrow to him and the distance (S.keep); nobody is brought back
    far_dist = 100, -- 0.2.2-dev58: from that far, metres
    map_big = true, -- 0.2.2-dev53: the other players and the pawns on the game's big map (S.big)
    occlusion_views = true, -- 0.2.2-dev24: lamps and objects hidden by the "behind something" check only when no view sees them
    own_pfx = false,
    pfx_enabled = true, -- 0.2.2-dev21: each copied effect is on only while the main camera's is (player 2's ray tracing was always on)
    own_pfx_light = true, -- 0.2.2-dev21: on again (ToneMapping + LDRPostProcess; soak tested) -- dev23: off again until tested (a GPU hang followed dev19; photo mode or these components) -- dev19: players 3-4's cameras get only the brightness / colour components (ToneMapping, ColorCorrect); all 19 crashed (dev7)
    mirror = true, -- dev10: keep hidden extra cameras on the main camera's pose while one view (stutter tests) -- dev7: build post-effect components on cameras this script makes (every crash came after that)
    view_scale = 1.0, -- dev6: render scale of players 2-4's views (RenderOutput ImageQuality x this), for the 4-view crash tests
    p2_output_id = 0, -- 0 = Tertiary (4) on a RenderOutput this script adds; 1 / 2 / 4 / 8 / 16 to try others
    fg_tip_shown = false, -- 0.2.2-dev1: the tip to lower the graphics settings instead, under the frame generation warning, shown once
    hud_pos_fix = true, -- 0.2.2-dev2: the game's world-anchored HUD (enemy bars, prompts, balloons) placed right in player 1's view (world_fit)
    guard = true, -- 0.2.2-dev4: before the split, players 2-4's quality is stepped down if graphics memory looks short
    guard_watch = true, -- 0.2.2-dev4: and stepped down further when frames run long for a while (past crashes: DXGI DEVICE_HUNG)
    guard_bpp = 160, -- 0.2.2-dev4: graphics memory per rendered pixel of an extra view, bytes (render targets; a guess)
    guard_slow_ms = 70, -- 0.2.2-dev4: frame time (2 s average) the watchdog counts as too slow
    guard_severe_ms = 150, -- 0.2.2-dev9: a 2 s average over this steps down two at once
    guard_refuse_over = true, -- 0.2.2-dev9: no split while graphics memory is already over budget (before any extra view)
    fg_auto_off = true, -- 0.2.2-dev3: frame generation held off (the engine's own "disable temporarily" flags) while co-op is on; put back after
}
do
    local ok, saved = pcall(json.load_file, CFG_FILE)
    if ok and type(saved) == "table" then
        for k, v in pairs(saved) do if cfg[k] ~= nil and type(cfg[k]) == type(v) then cfg[k] = v end end
    end
    if not cfg.pfx_light_23 then cfg.pfx_light_23 = true end
    if not cfg.pfx_light_30 then cfg.own_pfx_light, cfg.pfx_light_30 = true, true end -- 0.2.2-dev21: on once
    if not cfg.fit_hud_21 then cfg.fit_hud, cfg.fit_hud_21 = true, true end -- dev21: on once
    if not cfg.aim_frame_13 then cfg.aim_frame_on, cfg.aim_frame_13 = true, true end -- dev13: on once
    if cfg.sound_from == 3 then cfg.sound_from = 2 end -- dev17: "each player's own view" withdrawn (player 2's listener reaches no speaker without the native Wwise routing: nothing was heard from player 2 far away)

end
local function save_cfg() pcall(json.dump_file, CFG_FILE, cfg) end

local S = { version = VERSION, active = false, cfg = cfg, halted = nil, save = save_cfg, -- save: TestGuide 2.7.4
    st = { frames = 0, starts = 0, stops = 0, errors = 0, turns = 0, angle_fix = 0, kept = 0, suspended_by = nil,
        last_error = nil, why_off = nil } }
_G.DPC_SplitScreen = S
local st = S.st

local rlog = log
local function log(m) rlog.info("[DPC Split Screen] " .. tostring(m)) end
local function fail(where, err)
    st.errors = st.errors + 1
    st.last_error = where .. ": " .. tostring(err)
    log("ERROR " .. st.last_error)
end

-- ---------------------------------------------------------------------------------------------------------------
-- Math (quaternions as { x, y, z, w })
-- ---------------------------------------------------------------------------------------------------------------
local function qmul(a, b)
    return {
        a[4] * b[1] + a[1] * b[4] + a[2] * b[3] - a[3] * b[2],
        a[4] * b[2] - a[1] * b[3] + a[2] * b[4] + a[3] * b[1],
        a[4] * b[3] + a[1] * b[2] - a[2] * b[1] + a[3] * b[4],
        a[4] * b[4] - a[1] * b[1] - a[2] * b[2] - a[3] * b[3],
    }
end
local function qrotate(q, v)
    local p = qmul(qmul(q, { v[1], v[2], v[3], 0 }), { -q[1], -q[2], -q[3], q[4] })
    return { p[1], p[2], p[3] }
end
-- which way a camera looks along its Z (-1 or +1): measured when the split starts, from where player 1 stands
local FWD = { -1 }
local function cam_forward(q) return qrotate(q, { 0, 0, FWD[1] }) end
local function yaw_of(f) return math.atan(f[1] * FWD[1], f[3] * FWD[1]) end

-- ---------------------------------------------------------------------------------------------------------------
-- Game objects
-- ---------------------------------------------------------------------------------------------------------------
local WORLD_MATRIX_OFFSET, LOCAL_POSITION_OFFSET, LOCAL_ROTATION_OFFSET = 0x80, 0x30, 0x40
local P2_HOST = "UserEditCamera"
local SM_T = sdk.find_type_definition("via.SceneManager")
local RECT_T = sdk.find_type_definition("via.Rect")
local GO_CREATE = sdk.find_type_definition("via.GameObject"):get_method("create(System.String, via.Folder)")

local function scene()
    local sm = sdk.get_native_singleton("via.SceneManager")
    return sm and sdk.call_native_func(sm, SM_T, "get_CurrentScene")
end
-- managed arrays: get_elements where it exists, else get_size / get_element (dev2: findComponents returned an
-- array without get_elements in the first test)
local function elems(arr)
    if arr == nil then return {} end
    local out = {}
    -- dev3: get_elements gives a userdata list (not a Lua table) for via.Component[]; dev2 rejected it, so no post
    -- effects were copied and player 2's half drew black. Copy whatever it gives into a plain table.
    local ok, t = pcall(function() return arr:get_elements() end)
    if ok and t ~= nil then
        pcall(function() for i = 1, #t do out[#out + 1] = t[i] end end)
        if #out > 0 then return out end
    end
    pcall(function() for i = 0, arr:get_size() - 1 do out[#out + 1] = arr:get_element(i) end end)
    return out
end
local function rect(v)
    local r = ValueType.new(RECT_T)
    r.l, r.t, r.r, r.b = v[1], v[2], v[3], v[4]
    return r
end

local V = { main = nil, p2 = nil, matrix_ok = nil, layout_key = nil, disp_w = nil, disp_h = nil }
S.views = V

local function find_main()
    if V.main and pcall(function() assert(V.main.go:call("get_Valid")) end) then return V.main end
    V.main = nil
    local sc = scene()
    local go = sc and sc:call("findGameObject(System.String)", "MainCamera")
    if not go then return nil end
    local m = { go = go:add_ref() }
    m.cam = go:call("getComponent(System.Type)", sdk.typeof("via.Camera")):add_ref()
    m.ro = go:call("getComponent(System.Type)", sdk.typeof("via.render.RenderOutput")):add_ref()
    m.t = go:call("get_Transform"):add_ref()
    m.saved_aspect = m.cam:call("get_AspectRatio")
    local ctrls = sc:call("findComponents(System.Type)", sdk.typeof("app.MainCameraController"))
    local list = elems(ctrls)
    m.mcc = list[1] and list[1]:add_ref() or nil
    V.main = m
    return m
end

local function check_matrix(t)
    local w = t:call("get_WorldMatrix")
    for row = 0, 3 do
        local v = w[row]
        local want = { v.x, v.y, v.z, v.w }
        for c = 0, 3 do
            if math.abs(t:read_float(WORLD_MATRIX_OFFSET + row * 16 + c * 4) - want[c + 1]) > 1e-3 then return false end
        end
    end
    return true
end

-- 0.2.2-dev75 (reported: a Magick Archer Arisen played by player 3 faced sideways while aiming): a transform's own position and rotation (+0x30, +0x40)
-- are relative to its PARENT, and the engine makes the world matrix (+0x80) from them again after the frame is drawn. The matrix written
-- here is the picture; the own values are where the camera is from then on, when the game aims along it. Player 2's UserEditCamera
-- hangs under CameraControllers, which stays at minus the scene's origin (read live: -128, 0, 1280); the cameras made for
-- players 3 and 4 have no parent. dev74 took player 2's case for a rule (world + origin) and put 3 and 4 1.3 km away.
local function write_pose(t, pos, q)
    local lp, lq = pos, q
    local ok, err = pcall(function()
        local par = t:call("get_Parent")
        if not par then return end
        local p, r = par:call("get_Position"), par:call("get_Rotation")
        local inv = { -r.x, -r.y, -r.z, r.w }
        lp, lq = qrotate(inv, { pos[1] - p.x, pos[2] - p.y, pos[3] - p.z }), qmul(inv, q)
    end)
    if not ok then V.pose_err = (V.pose_err or 0) + 1; V.pose_last = tostring(err) end
    local rows = { qrotate(q, { 1, 0, 0 }), qrotate(q, { 0, 1, 0 }), qrotate(q, { 0, 0, 1 }) }
    for r = 1, 3 do
        local base = WORLD_MATRIX_OFFSET + (r - 1) * 16
        t:write_float(base, rows[r][1]); t:write_float(base + 4, rows[r][2])
        t:write_float(base + 8, rows[r][3]); t:write_float(base + 12, 0.0)
    end
    local base = WORLD_MATRIX_OFFSET + 48
    t:write_float(base, pos[1]); t:write_float(base + 4, pos[2]); t:write_float(base + 8, pos[3])
    t:write_float(base + 12, 1.0)
    t:write_float(LOCAL_POSITION_OFFSET, lp[1]); t:write_float(LOCAL_POSITION_OFFSET + 4, lp[2])
    t:write_float(LOCAL_POSITION_OFFSET + 8, lp[3])
    for i = 1, 4 do t:write_float(LOCAL_ROTATION_OFFSET + (i - 1) * 4, lq[i]) end
end
V.write_pose = write_pose -- for the offline test

-- post effects (guitarguy1104's build_pfx / copy_pfx)
local PFX_EXCLUDE = { ["via.render.RenderOutput"] = true, ["via.render.CaptureToTexture"] = true,
    ["via.render.DepthOfField"] = true, ["via.render.CustomFilter"] = true }
local function copyable(rt)
    local n = rt:get_full_name()
    return not (n:find("GameObject") or n:find("Ref$") or n:find("Component") or n:find("Transform")
        or n:find("Folder") or n:find("Camera") or n:find("Light"))
end
-- dev19 (reported: the third view was much brighter than the others): cameras this script makes
-- had no post effects since dev7 (the full set of 19 crashed the GPU), so no tone mapping / exposure / colour grading.
-- With own_pfx_light they get only these. Made once per camera and kept, like the rest.
-- 0.2.2-dev21: the main camera has no ColorCorrect; its colour grading is LDRPostProcess. ToneMapping + LDRPostProcess is
-- also all the game puts on its own BgCamera (read live), so this pair is a combination the engine already runs.
local PFX_LIGHT = { ["via.render.ToneMapping"] = true, ["via.render.LDRPostProcess"] = true }
-- 0.2.1-dev1: `rebuild` = after a talk, cutscene or loading screen. Read the main camera's post effects again (the
-- game can swap them in a scene), keep this view's own components and never create new ones then (making render
-- components over and over is what lost the GPU before).
local function build_pfx(p2, main, only, rebuild)
    for _, e in ipairs(p2.pfx or {}) do pcall(function() e.src:release() end); pcall(function() e.dst:release() end) end
    p2.pfx = {}
    for _, src in ipairs(elems(main.go:call("get_Components"))) do
        local td = src:get_type_definition()
        local tn = td:get_full_name()
        if tn:find("^via%.render%.") and not PFX_EXCLUDE[tn] and (not only or only[tn]) then
            local dst = p2.go:call("getComponent(System.Type)", sdk.typeof(tn))
            if dst == nil and not rebuild then
                dst = p2.go:call("createComponent(System.Type)", sdk.typeof(tn))
                if dst then p2.created[#p2.created + 1] = dst:add_ref() end
            end
            -- dev8: keep the getter / setter method objects (dev7 looked each one up by name on every copy)
            local setters, props = {}, {}
            for _, m in ipairs(td:get_methods()) do
                local n = m:get_name()
                if n:sub(1, 4) == "set_" and m:get_num_params() == 1 then setters[n:sub(5)] = m end
            end
            for _, m in ipairs(td:get_methods()) do
                local n, rt = m:get_name(), m:get_return_type()
                if n:sub(1, 4) == "get_" and m:get_num_params() == 0 and setters[n:sub(5)] and rt and copyable(rt)
                    and n ~= "get_CameraObject" then
                    props[#props + 1] = { g = m, s = setters[n:sub(5)] }
                end
            end
            if dst then p2.pfx[#p2.pfx + 1] = { src = src:add_ref(), dst = dst:add_ref(), props = props, tonemap = tn == "via.render.ToneMapping",
                rt = tn == "via.render.ExperimentalRayTrace" } end
        end
    end
end
-- dev8: one component per call (the caller spreads them over frames).
-- 0.2.1-dev1 (Nexus report: after a cutscene player 2's view had lower-quality shadows, light and textures until the
-- mod was reinstalled): a property that threw once was dropped for good, also when it failed only while a scene
-- swapped things around, so the view kept old values. Now it is held (not tried every pass: repeated caught engine
-- exceptions are a crash risk) and tried again at the next resync.
-- 0.2.2-dev21 (seen in screenshots: player 2's half bluer than player 1's, and after the 2 x 2 grid the lower half of it
-- black): Enabled belongs to the base class, so get_methods of the effect's own type never listed it, and player 2's
-- effects kept a new component's default: ray tracing ON while the game's setting (the main camera's) was off. Now
-- Enabled follows the main camera's. Player 2's ray tracing (when the game has it on) also goes off for a moment when
-- his view changes size: its lighting buffer kept the smaller view's height, so the rest of a taller view had no light.
local function copy_pfx_enabled(e)
    if cfg.pfx_enabled == false then return end
    local on = e.src:call("get_Enabled")
    if on == nil then return end
    if e.rt and os.clock() < (V.rt_hold or 0) then on = false end
    if e.dst:call("get_Enabled") ~= on then e.dst:call("set_Enabled", on); S.pfx_en_n = (S.pfx_en_n or 0) + 1 end
end
local function copy_pfx_one(e)
    local keep = {}
    pcall(copy_pfx_enabled, e)
    e.held = e.held or {}
    for _, pr in ipairs(e.props) do
        if pcall(function() pr.s:call(e.dst, pr.g:call(e.src)) end) then keep[#keep + 1] = pr else e.held[#e.held + 1] = pr end
    end
    e.props = keep
    if e.tonemap then pcall(function() e.dst:call("setAutoExposure", e.src:call("getAutoExposure")) end) end
end
local function copy_pfx(p2)
    for _, e in ipairs(p2.pfx or {}) do copy_pfx_one(e) end
end
S.pfx_diag = {}
local function pfx_count(v)
    local n, held = 0, 0
    for _, e in ipairs(v.pfx or {}) do n = n + #e.props; held = held + #(e.held or {}) end
    return n, held
end
-- 0.2.1-dev1: after a suspend (talk, cutscene, loading, special camera) read the main camera's post effects again and
-- copy everything once, held properties included.
local function resync(v, main, why)
    if not (cfg.post_effects and (not v.own or cfg.own_pfx or cfg.own_pfx_light)) then return end
    local before = pfx_count(v)
    build_pfx(v, main, (v.own and not cfg.own_pfx) and PFX_LIGHT or nil, true)
    copy_pfx(v)
    local n, held = pfx_count(v)
    local d = S.pfx_diag[v.key] or { resyncs = 0 }
    d.resyncs, d.comps, d.props, d.held, d.before, d.why = d.resyncs + 1, #(v.pfx or {}), n, held, before, why
    S.pfx_diag[v.key] = d
    log(string.format("view %s: post effects read again after %s: %d components, %d settings copied (%d before), %d held",
        tostring(v.key), tostring(why), #(v.pfx or {}), n, before, held))
end

-- second sound listener (guitarguy1104's add_p2_listener, without the native Wwise routing)
local LISTENER = "soundlib.SoundListener"
local function sound_call(m, arg) return sdk.find_type_definition("soundlib.SoundManager"):get_method(m):call(nil, arg) end
local function add_listener(p2, main)
    local p1l = main.go:call("getComponent(System.Type)", sdk.typeof(LISTENER))
    local l = p2.go:call("getComponent(System.Type)", sdk.typeof(LISTENER))
    p2.listener_created = l == nil
    if l == nil then l = p2.go:call("createComponent(System.Type)", sdk.typeof(LISTENER)) end
    if l == nil then return end
    l = l:add_ref()
    l:set_field("_ListenerIdx", 1)
    if p1l then
        for _, f in ipairs({ "_SyncFOV", "_SyncNearClipPlane", "_EnableAxisY", "_InvertAxisZ", "_Offset" }) do
            pcall(function() l:set_field(f, p1l:get_field(f)) end)
        end
    end
    p2.listener_go = p2.listener_go or GO_CREATE:call(nil, "DPCSplit_P2Listener", main.go:call("get_Folder"):call("get_Parent")):add_ref()
    pcall(function() l:call("set_OffsetGameObj", p2.listener_go) end)
    pcall(function() l:call("set_IsCalcDistanceDecayAtPlayerPos", false) end)
    pcall(function() l:set_field("_Camera", p2.cam) end)
    pcall(function() l:call("activateListener") end)
    pcall(sound_call, "addListener", l)
    p2.listener = l
    log("player 2's sound listener added")
end
local function remove_listener(p2, main)
    local l = p2.listener
    if not l then return end
    p2.listener = nil
    pcall(function() l:call("deactivateListener") end)
    pcall(sound_call, "removeListener", l)
    local p1l = main and main.go:call("getComponent(System.Type)", sdk.typeof(LISTENER))
    if p1l then pcall(sound_call, "addListener", p1l) end
end

local SEE_THROUGH = "app.SeeThroughController"
local function add_see_through(p2, main)
    local p1c = main.go:call("getComponent(System.Type)", sdk.typeof(SEE_THROUGH))
    local c = p2.go:call("getComponent(System.Type)", sdk.typeof(SEE_THROUGH))
    local created = c == nil
    if c == nil then c = p2.go:call("createComponent(System.Type)", sdk.typeof(SEE_THROUGH)) end
    if c == nil then return end
    c = c:add_ref()
    if p1c then for _, f in ipairs({ "_RayCheckIntervalFrame", "_RayRadius" }) do pcall(function() c:set_field(f, p1c:get_field(f)) end) end end
    c:set_field("_Camera", p2.cam)
    p2.see_through, p2.see_through_created, p2.see_through_c = c, created, c
end
local function remove_see_through(p2)
    local c = p2.see_through
    if not c then return end
    p2.see_through = nil
    pcall(function() c:call("set_Enabled", false) end)
end

local shadows = { saved = {} }
local SUN_T = sdk.typeof("via.render.DirectionalLight")
local shadow_t = 0
local function each_sun(fn)
    if not SUN_T then return end
    local sc = scene()
    local arr = sc and sc:call("findComponents(System.Type)", SUN_T)
    for _, l in ipairs(elems(arr)) do fn(l, l:get_address()) end
end
-- dev19 (reported: shadows popped in and out): the flag was set again only every 5 s and the game turns it back
-- off in between (new light objects as you move, time of day), so a view lost its shadows for up to 5 s. Now the
-- lights are found every 5 s (the scene search is the slow part) and their flag checked 5 times a second.
shadows.lights = {}
shadows.resets = 0
local function find_suns()
    local list = {}
    each_sun(function(l, a) list[#list + 1] = l:add_ref() end)
    shadows.lights = list
end
local function apply_shadows()
    for _, l in ipairs(shadows.lights) do
        pcall(function()
            local a = l:get_address()
            local now = l:call("get_PerRenderOutputShadowCast")
            if shadows.saved[a] == nil then shadows.saved[a] = now end
            if not now then l:call("set_PerRenderOutputShadowCast", true); shadows.resets = shadows.resets + 1 end
        end)
    end
end
-- 0.2.2-dev82 (reported with a picture: no sunlight in player 2's view): a light has a mask of the views it lights (via.render.Light.RenderOutputID). The
-- game's SunLights have 11 = 1 + 2 + 8 (read live); player 2's view draws on 4 and player 4's on 16, so those two had only the sky's light.
-- Every view on the screen joins the mask of a sun that lights player 1's; each gets its own number back as the split ends. Not tied to the
-- shadow setting or the guard. The game's lamps have 31 (all), bar some it keeps out of the world's views (8).
local sunlight = { own = {}, n = 0 }
function sunlight.apply(views)
    if cfg.sun_every_view == false then sunlight.restore() return end
    local bits = 0
    for _, v in pairs(views) do bits = bits | (tonumber(v.out_id) or 0) end
    for _, l in ipairs(shadows.lights) do
        pcall(function()
            local a, has = l:get_address(), l:call("get_RenderOutputID")
            local e = sunlight.own[a]
            if not e or has ~= e.set then e = { l = l, id = has, set = has }; sunlight.own[a] = e end -- new, or written again by the game
            if e.id & 1 == 0 then return end
            local want = e.id | bits
            if has ~= want then l:call("set_RenderOutputID", want); sunlight.n = sunlight.n + 1 end
            e.set = want
        end)
    end
end
function sunlight.restore()
    for a, e in pairs(sunlight.own) do
        pcall(function()
            if sdk.is_managed_object(e.l) and e.set ~= e.id and e.l:call("get_RenderOutputID") == e.set then e.l:call("set_RenderOutputID", e.id) end
        end)
        sunlight.own[a] = nil
    end
end
S.sunlight = sunlight
local function restore_shadows()
    if next(shadows.saved) == nil then return end
    each_sun(function(l, a) local v = shadows.saved[a]; if v ~= nil then pcall(l.call, l, "set_PerRenderOutputShadowCast", v) end end)
    shadows.saved = {}
end


-- ---------------------------------------------------------------------------------------------------------------
-- Extra views: player 2 on the scene's UserEditCamera, players 3 / 4 and the overview on cameras this script makes.
-- Nothing here is ever destroyed while the game runs (switched off and reused): the first test lost the graphics
-- device after a few destroy / create cycles.
-- ---------------------------------------------------------------------------------------------------------------
local api = nil
local OUTPUT_ID = { [2] = 4, [3] = 2, [4] = 16, ov = 16 } -- RenderOutputID mask bits (main = 1)
V.ex = {} -- key (2, 3, 4, "ov") -> view
V.kept = {}

local function ro_setup(v, main, key)
    S.ro_before = S.ro_before or {}
    for _, n in ipairs({ "ImageQuality", "HorizontalScreenScale", "ManualAspectUse", "Interleave", "DistortionType",
        "BackgroundColor", "ForceUseClearBackgroundColor", "UseCustomSceneLayer", "Cutscene" }) do
        local okm, mv = pcall(function() return main.ro:call("get_" .. n) end)
        if v.created_ro and okm then pcall(function() v.ro:call("set_" .. n, mv) end) end
    end
    local id = OUTPUT_ID[key] or 2
    if key == 2 and cfg.p2_output_id > 0 then id = cfg.p2_output_id end
    if v.created_ro or (key == 2 and cfg.p2_output_id > 0) then pcall(function() v.ro:call("set_RenderOutputID", id) end) end
    pcall(function() v.out_id = v.ro:call("get_RenderOutputID") end)
    -- dev6: ImageQuality is a float (a render scale). Remember main's, apply view_scale, log both.
    pcall(function()
        v.iq_base = main.ro:call("get_ImageQuality")
        if cfg.view_scale < 0.999 then v.ro:call("set_ImageQuality", v.iq_base * cfg.view_scale) end -- the guard's step is set each frame (tick)
        S.iq = string.format("main %.2f, view %s %.2f", v.iq_base, tostring(key), v.ro:call("get_ImageQuality"))
        log("image quality: " .. S.iq)
    end)
    if key == 2 then S.ro_after = tostring(v.out_id) end
end

local function make_view(main, key)
    local k = V.kept[key]
    if k and pcall(function() assert(k.go:call("get_Valid")) end) then
        V.kept[key] = nil
        k.cam:call("set_VerticalEnable", main.cam:call("get_VerticalEnable"))
        if cfg.post_effects and (not k.own or cfg.own_pfx or cfg.own_pfx_light) then if #(k.pfx or {}) == 0 then build_pfx(k, main, (k.own and not cfg.own_pfx) and PFX_LIGHT or nil) end; copy_pfx(k) end
        if key == 2 and cfg.listener then pcall(add_listener, k, main) end
        if key == 2 and cfg.see_through then
            if k.see_through_c then pcall(function() k.see_through_c:call("set_Enabled", true) end); k.see_through = k.see_through_c
            else pcall(add_see_through, k, main) end
        end
        return k
    end
    V.kept[key] = nil
    local v = { key = key, created = {} }
    local go
    if key == 2 then
        local sc = scene()
        go = sc and sc:call("findGameObject(System.String)", P2_HOST)
        if go == nil then error("no " .. P2_HOST .. " object in this scene") end
    else
        local name = "DPCSplit_View_" .. tostring(key)
        local sc = scene()
        go = sc and sc:call("findGameObject(System.String)", name) -- left from before a Reset Scripts
        if go == nil then go = GO_CREATE:call(nil, name, main.go:call("get_Folder")) end
        if go == nil then error("could not make a camera for view " .. tostring(key)) end
    end
    v.go = go:add_ref()
    V.leftover[key == 2 and P2_HOST or ("DPCSplit_View_" .. tostring(key))] = nil
    local cam = go:call("getComponent(System.Type)", sdk.typeof("via.Camera"))
    if cam == nil then cam = go:call("createComponent(System.Type)", sdk.typeof("via.Camera")) end
    if cam == nil then error("no camera for view " .. tostring(key)) end
    v.cam = cam:add_ref()
    local ro = go:call("getComponent(System.Type)", sdk.typeof("via.render.RenderOutput"))
    v.created_ro = ro == nil
    v.ro = (ro or go:call("createComponent(System.Type)", sdk.typeof("via.render.RenderOutput"))):add_ref()
    v.t = go:call("get_Transform"):add_ref()
    ro_setup(v, main, key)
    v.cam:call("set_VerticalEnable", main.cam:call("get_VerticalEnable"))
    -- dev7: every four-view crash (GPU hang, DXGI DEVICE_HUNG) came after this script made a camera and built 19
    -- post-effect components on it; player 2's view (the game's own UserEditCamera) never crashed. Cameras this
    -- script makes get no post effects unless own_pfx is on.
    v.own = key ~= 2
    if cfg.post_effects and (not v.own or cfg.own_pfx or cfg.own_pfx_light) then build_pfx(v, main, (v.own and not cfg.own_pfx) and PFX_LIGHT or nil); copy_pfx(v) end
    if key == 2 and cfg.listener then local ok, e = pcall(add_listener, v, main); if not ok then fail("listener", e) end end
    if key == 2 and cfg.see_through then local ok, e = pcall(add_see_through, v, main); if not ok then fail("see-through", e) end end
    v.shown = nil -- show_view sets it
    log(string.format("view %s: %s, output id %s, %d post effects", tostring(key), key == 2 and P2_HOST or "own camera",
        tostring(v.out_id), #(v.pfx or {})))
    if key == 2 then S.pfx_n = #(v.pfx or {}) end
    return v
end

-- dev2: via.render.RenderOutput has no set_Enabled (read live: get_Enabled gives nil), so dev1's "hide" did nothing and
-- player 2's view stayed on the right half after co-op ended. Use a real setter if the type has one, else hide the
-- camera's GameObject (guitarguy1104's fallback). Both are checked once per view.
local function show_view(v, on)
    if not v or v.shown == on then return end
    v.shown = on
    if v.hide_m == nil then
        local td = v.ro:get_type_definition()
        v.hide_m = (td:get_method("set_Enabled") and "set_Enabled") or (td:get_method("set_EnableSelf") and "set_EnableSelf") or false
        S.hide_method = v.hide_m or "GameObject.DrawSelf"
    end
    if v.hide_m then pcall(function() v.ro:call(v.hide_m, on) end) end
    pcall(function() v.go:call("set_DrawSelf", on) end)
end

-- dev50: are the other players' views on this frame? (see where it is called)
S.relay_step = function(menu)
    if menu then S.relay = 4; return true end
    if not S.relay then return true end
    S.relay = S.relay - 1
    if S.relay > 0 then return false end
    S.relay, S.relay_n = nil, (S.relay_n or 0) + 1
    return true
end

local function put_away(key, main)
    local v = V.ex[key]
    if not v then return end
    V.ex[key] = nil
    show_view(v, false)
    if key == 2 then pcall(remove_listener, v, main); pcall(remove_see_through, v) end
    V.kept[key] = v
end

-- ---------------------------------------------------------------------------------------------------------------
-- Cameras: an orbit camera per extra player, turned by their right stick; the overview looks down on the party
-- ---------------------------------------------------------------------------------------------------------------
local cams = {} -- key -> { yaw, elev, pos, rot, need_init }
S.cams = cams
local clock = { last = os.clock(), p1_yaw = 0.0 }
S.cam = clock -- p1_yaw (tests)

local function chara_pos(ch)
    local p = ch and ch:call("get_GameObject"):call("get_Transform"):call("get_Position")
    return p and { p.x, p.y, p.z }
end

local function cam_rot(c)
    local qy = { 0, math.sin(c.yaw / 2), 0, math.cos(c.yaw / 2) }
    local pitch = c.elev * FWD[1]
    local qp = { math.sin(pitch / 2), 0, 0, math.cos(pitch / 2) }
    return qmul(qy, qp)
end

-- 0.2.2-dev18 (reported: looking up while chanting put player 2's camera under the ground): the game's
-- own camera stops at the ground and walls (camera collision); players 2-4's views went straight through. Now a ray
-- from the point the view looks at back to where the camera wants to be: if it meets the ground or a wall (collision
-- layers 1 and 22, the ones DPC's aim ray counts as solid), the camera stops 0.3 m short of it. Switch cam_collide.
local CR = {}
S.cam_ray = CR
-- dev66: only what the game's own camera stops at (its collision filter): layers 1 and 22 also hold props it looks past.
-- dev80 (read live: never taken the whole evening): the shared module it was read from has no camera until a fight, and it was asked for only once. Now the camera in use, until it is there.
local function own_filter()
    if CR.own or (CR.ask or 0) > os.clock() then return end
    CR.ask = os.clock() + 1.0
    pcall(function()
        local own = find_main().mcc:get_field("_CurrentCameraController"):call("get_FilterInfo")
        local l, m = own:call("get_Layer"), own:call("get_MaskBits")
        if type(l) ~= "number" or type(m) ~= "number" or m == 0 then return end
        local fi = CR.q:call("get_FilterInfo")
        fi:call("set_Layer", l); fi:call("set_MaskBits", m)
        CR.q:call("set_FilterInfo", fi)
        CR.own = string.format("layer %d mask %x", l, m)
    end)
end
local function cam_block(a, b)
    if cfg.cam_collide == false or CR.off then return nil end
    local ok, d = pcall(function()
        if not CR.q then
            CR.q = sdk.create_instance("via.physics.CastRayQuery"):add_ref()
            CR.res = sdk.create_instance("via.physics.CastRayResult"):add_ref()
            CR.q:call("clearOptions"); CR.q:call("enableAllHits"); CR.q:call("enableNearSort")
            CR.phys = sdk.find_type_definition("via.physics.System")
            CR.scene = sdk.find_type_definition("via.SceneManager")
        end
        own_filter()
        CR.q:call("setRay(via.vec3, via.vec3)", Vector3f.new(a[1], a[2], a[3]), Vector3f.new(b[1], b[2], b[3]))
        local scene = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"), CR.scene, "get_CurrentScene()")
        sdk.call_native_func(sdk.get_native_singleton("via.physics.System"), CR.phys,
            "castRay(via.Scene, via.physics.CastRayQuery, via.physics.CastRayResult)", scene, CR.q, CR.res)
        local n, found = CR.res:call("get_NumContactPoints") or 0, nil
        for i = 0, n - 1 do
            local layer = CR.res:call("getContactCollidable(System.UInt32)", i):call("get_FilterInfo"):call("get_Layer")
            if CR.own or layer == 1 or layer == 22 then
                local q = CR.res:call("getContactPoint(System.UInt32)", i):get_field("Position")
                found = math.sqrt((q.x - a[1]) ^ 2 + (q.y - a[2]) ^ 2 + (q.z - a[3]) ^ 2)
                break
            end
        end
        CR.res:call("clear")
        return found
    end)
    if not ok then CR.err = (CR.err or 0) + 1; if CR.err >= 20 then CR.off = true end; return nil end
    if d then CR.hits = (CR.hits or 0) + 1 end
    return d
end
-- the game's own easing (app.DampingFloat): this share of the way to the target in that many 1/60 s
local function damp(v, to, share, frames, dt)
    return to + (v - to) * math.exp(dt * 60.0 / frames * math.log(1.0 - share))
end
-- dev66: what stands between a and b: the share of the way that is free (1 = all), and whether it is only something thin (a post, a trunk: clear
-- on both sides of it, 1.2 m apart at most)
local function cam_free(a, b, len)
    local d = cam_block(a, b)
    if not d or d >= len then return 1.0, false end
    local ux, uz = (b[1] - a[1]) / len, (b[3] - a[3]) / len
    local l = math.sqrt(ux * ux + uz * uz)
    local thin = l > 0.2 and d > 0.6
    if thin then
        local function clear(s) -- metres to that side where it is clear at that distance: 0.4, 0.8 or none
            for o = 0.4, 0.81, 0.4 do
                local w = o * len / d * s
                local e = cam_block(a, { b[1] + uz / l * w, b[2], b[3] - ux / l * w })
                if not e or e >= len then return o end
            end
            return 9.0
        end
        local side = clear(-1)
        thin = side < 9.0 and side + clear(1) < 1.3
    end
    return math.max(d * 0.5, d - 0.3) / len, thin -- dev65: never past it (0.3 at least was, with a wall nearer than that)
end
-- 0.2.2-dev66 (reported: player 2's camera jumps while turning; read live: 3.55 -> 2.15 m in one step, a post passing between the
-- camera and the character): the camera's place came in at once, and eased apart from its rotation. Now the point looked at and the
-- distance are eased and the place follows from them, so a turn is a turn. The distance as the game's camera does it (app.camera.module.
-- TerrainCorrection, its numbers read live): back out 0.5 per 30 frames, after 5 clear frames; behind something thin it waits 30 frames and then
-- comes in gently (0.2 per 4). Behind a wall the game comes in at once; here 0.9 per 6 frames (a tenth of a second).
local function cam_ease(st, free, thin, dt)
    if not st.k then st.k, st.wait, st.clear = free, 0.0, 0.0; return free end
    if free < 1.0 then st.clear = 0.0 else st.clear = st.clear + dt * 60.0 end
    if free < 1.0 and thin then st.wait = st.wait + dt * 60.0
    elseif free < 1.0 or st.clear > 5.0 then st.wait = 0.0 end
    if free < st.k then
        if not thin then st.k = damp(st.k, free, 0.9, 6.0, dt)
        elseif st.wait > 30.0 then st.k = damp(st.k, free, 0.2, 4.0, dt) end
    elseif free < 1.0 or st.clear > 5.0 then
        st.k = damp(st.k, free, 0.5, 30.0, dt)
        if st.k > 0.999 then st.k = 1.0 end
    end
    return st.k
end
local function follow(c, target, dist, dt, head)
    local f = cam_forward(c.rot)
    local base = head or target
    local at = c.at
    if at and math.abs(at[1] - base[1]) + math.abs(at[2] - base[2]) + math.abs(at[3] - base[3]) > 10.0 then at = nil end -- put somewhere else
    if not at then at = { base[1], base[2], base[3] }
    else
        local k = math.min(1.0, dt * 12.0)
        for i = 1, 3 do at[i] = at[i] + (base[i] - at[i]) * k end
    end
    c.at = at
    local aim = { at[1], at[2], at[3] }
    if head then -- dev65: the point looked at is beside / ahead of the character (aim, shoulder view): not through a wall
        local v = { target[1] - head[1], target[2] - head[2], target[3] - head[3] }
        local l = math.sqrt(v[1] ^ 2 + v[2] ^ 2 + v[3] ^ 2)
        if l > 0.05 then
            local m = 1 + 0.3 / l
            local d = cam_block(at, { at[1] + v[1] * m, at[2] + v[2] * m, at[3] + v[3] * m })
            c.side_free = c.side_free or {}
            local k = cam_ease(c.side_free, d and math.min(1.0, math.max(0.0, d - 0.3) / l) or 1.0, false, dt)
            for i = 1, 3 do aim[i] = at[i] + v[i] * k end
        end
    end
    if c == cams.ov then
        c.pos = { aim[1] - f[1] * dist, aim[2] - f[2] * dist, aim[3] - f[3] * dist }
        return
    end
    c.free = c.free or {}
    local free, thin = cam_free(aim, { aim[1] - f[1] * dist, aim[2] - f[2] * dist, aim[3] - f[3] * dist }, dist)
    local d = dist * cam_ease(c.free, free, thin, dt)
    -- dev19: the ray above meets the ground at a shallow angle when the view looks up, so 0.3 m short along it left
    -- the camera 0.09 m above the ground (test_split_camfloor.py): the near plane clips the grass. Also kept 0.35 m
    -- above the ground straight below it.
    -- dev65 (reported with a picture: player 2's camera went wrong indoors when tilted): that look down began 1 m
    -- above the camera. Indoors, tilted down, that is above the ceiling: the ceiling's top was taken for the ground and the camera put
    -- on it. It begins at the camera now (the ray above ends on the character's side of everything), and the camera keeps
    -- 0.25 m under a ceiling; between a floor and a ceiling closer than both, the middle.
    -- dev66: eased over the edge of a step; 0.15 m from either at once. Looked at from where the camera may be, not from behind the wall it is
    -- still coming in from.
    local e = dist * math.min(c.free.k, thin and 1.0 or free)
    local x, y, z = aim[1] - f[1] * e, aim[2] - f[2] * e, aim[3] - f[3] * e
    local g = cam_block({ x, y, z }, { x, y - 0.6, z })
    local u = cam_block({ x, y, z }, { x, y + 0.6, z })
    local lo, hi = g and y - g + 0.35, u and y + u - 0.25
    local ny = lo and hi and lo > hi and (y - g + y + u) / 2 or lo and y < lo and lo or hi and y > hi and hi or y
    local lift = c.lift and damp(c.lift, ny - y, 0.9, 10.0, dt) or ny - y
    if g and u and g + u < 0.6 then lift = ny - y
    else
        if g then lift = math.max(lift, 0.15 - g) end
        if u then lift = math.min(lift, u - 0.1) end
    end
    c.lift = lift
    c.pos = { aim[1] - f[1] * d, aim[2] - f[2] * d + lift, aim[3] - f[3] * d }
end

S.cam_follow = follow -- tests
local function init_cam(c, main)
    local r = main.t:call("get_Rotation")
    local f = cam_forward({ r.x, r.y, r.z, r.w })
    c.yaw = yaw_of(f)
    c.elev = math.max(-0.5, math.min(1.2, math.asin(math.max(-1, math.min(1, -f[2])))))
    c.pos, c.at, c.free, c.side_free, c.lift, c.need_init = nil, nil, nil, nil, nil, false
end

-- dev13 (the tester: Camera Distance's presets applied to player 1's view only; each player can have their own): a player's preset adds its distance (combat distance while in a fight: the
-- player's weapon drawn, or Camera Distance's own combat state), height, shoulder offset, downward tilt and forward
-- lead to this mod's base Distance / Height. Field of view stays the split's.

local function preset_of(p)
    local CD = rawget(_G, "CameraDistance_API")
    local i = cfg.pcam and tonumber(cfg.pcam["p" .. p])
    if not (CD and CD.presets and i and i > 0) then return nil end
    local ok, list = pcall(CD.presets)
    return ok and list and list[i] or nil
end
S.preset_of = preset_of
local function cam_shape(p, ch)
    local P = preset_of(p)
    local dist, h, side, tilt, lead = cfg.cam_distance, cfg.cam_height, 0.0, 0.0, 0.0
    if P then
        if P.rts_mode then
            dist = dist + (P.extra_distance or 8.0)
        else
            local fight = false
            if P.use_combat_distance then
                pcall(function() fight = ch:call("get_IsDrawedWeapon") == true end)
                if not fight then local CD = rawget(_G, "CameraDistance_API"); fight = CD and CD.in_combat and CD.in_combat() or false end
            end
            dist = dist + ((fight and P.combat_distance) or P.distance or 0.0) + (P.extra_distance or 0.0)
        end
        h = h + (P.height_y or 0.0)
        side = P.shoulder_x or 0.0
        tilt = math.rad(P.pitch_deg or 0.0)
        lead = P.forward_lead or 0.0
    end
    return math.max(0.8, dist), h, side, tilt, lead
end

-- 0.2.2-dev8 (reported on dev3 with a screenshot of player 2 aiming an Archer pawn: DPC's crosshair sat on the archer's head,
-- the camera at its normal follow distance): while player 2-4 holds a bow aim (DPC API aiming(p), 0.9.180-dev4), their
-- view eases to the game's own bow aim framing. The game's aim camera (app.AimCameraController, the DrawBow AimSetting,
-- read live 2026-11-12, CameraDistance 2.8.0): _PosOffset (0.70, 0, 3.00), _POGOffset (0.70, 0, -1.00), FOV not changed
-- (36 before and during). So: the camera 0.7 m to the right, looking at a point 0.7 m right and 1 m ahead of the
-- character, 4 m behind that point. The view's centre is then off the character's shoulder, where DPC's crosshair and
-- aim point (R.split_bow, the view's centre line) are. Read from the main camera's aim controller when it can be
-- (the setting may differ by version), else those numbers. Eased in fast (10/s) and out slower (5/s).
local AIM_SHAPE = { side = 0.70, up = 0.0, back = 3.00, pog_back = -1.00, src = "built-in" }
S.aim_shape = AIM_SHAPE
-- 0.2.2-dev17 (split = solo for casters; read live 2026-12-11: player 2's Mage chanting Flagration kept the normal follow
-- view, 3.6 m, while player 1's played Mage in solo got the game's spell aim camera, 2.7 -> 3.9 m and over the shoulder):
-- the view of a player 2-4 takes the game's own aim setting for what their character does (DPC API aim_setting(p)):
-- DrawBow for a bow aim, PreparingSpell while a caster chants or holds a skill spell, FireStorm while Flagration burns.
-- Each shape is read from the main camera's aim controller by its condition's name, else these (read live, same day):
-- PreparingSpell _PosOffset (1.00, -0.20, 3.50) _POGOffset (1.00, -0.20, -2.00); FireStorm (1.00, -0.30, 4.00) / (1.00,
-- -0.20, 0.00). AIM_SHAPE stays the DrawBow one (the menu shows it).
local AIM_SHAPES = {
    DrawBow = AIM_SHAPE,
    PreparingSpell = { side = 1.00, up = -0.20, back = 3.50, pog_back = -2.00, src = "built-in" },
    FireStorm = { side = 1.00, up = -0.30, back = 4.00, pog_back = 0.00, src = "built-in" },
    -- the bow skills' own settings (same day): Meteor Shot pulls further right and back, Heavy Rain further back
    Job02FullBend = { side = 0.70, up = 0.00, back = 3.00, pog_back = -1.00, src = "built-in" },
    Job02BodyBinder = { side = 0.70, up = -0.50, back = 3.00, pog_back = -1.00, src = "built-in" },
    Job02MeteorShot = { side = 1.10, up = 0.00, back = 3.50, pog_back = -1.00, src = "built-in" },
    Job02RandomShot = { side = 0.70, up = -0.50, back = 3.00, pog_back = -1.00, src = "built-in" },
    Job02FullBlast = { side = 0.70, up = -0.50, back = 3.00, pog_back = -1.00, src = "built-in" },
    Job02HeavyRain = { side = 0.70, up = -0.30, back = 4.20, pog_back = -1.00, src = "built-in" },
}
S.aim_shapes = AIM_SHAPES
local aim_read_t = nil
local function aim_shape_read(main)
    if aim_read_t then return end
    aim_read_t = true
    pcall(function()
        local ac = main.mcc:get_field("<CameraControllers>k__BackingField"):call("get_Item", 7)
        local arr = ac:get_field("_AimCameraSetting"):get_field("_AimSettings")
        for i = 0, arr:get_size() - 1 do
            local s = arr:get_element(i)
            local okc, n = pcall(function() return s:get_field("_Condition"):get_field("_Conditions"):get_element(0):get_type_definition():get_name() end)
            local A = okc and AIM_SHAPES[n]
            if A and A.src == "built-in" then
                local po, go = s:get_field("_PosOffset"), s:get_field("_POGOffset")
                if po and go and type(po.z) == "number" and po.z - go.z > 0.5 and po.z - go.z < 12.0 then
                    A.side, A.up, A.back, A.pog_back = po.x, po.y or 0.0, po.z, go.z
                    A.src = "game (AimSetting " .. i .. ")"
                    A.yaw, A.pitch, A.opt = s:get_field("_YawRotSpeed"), s:get_field("_PitchRotSpeed"), s:get_field("_UseOptionalSpeedRate") == true -- dev32
                    A.gyro = s:get_field("_GyroOperation") == true and s:get_field("_GyroSensitivity") or 0.0 -- dev29
                end
            end
        end
    end)
end
local function aim_blend(p, dt)
    local c = cams[p]
    local want = nil
    if cfg.aim_frame_on == true and api then
        if api.aim_setting then
            local ok, v = pcall(api.aim_setting, p)
            want = ok and AIM_SHAPES[v] and v or nil
        elseif api.aiming then
            local ok, v = pcall(api.aiming, p)
            want = ok and v == true and "DrawBow" or nil
        end
    end
    if want then c.aim_shape = want end
    local on = want ~= nil
    -- 0.2.2-dev57 (reported: gyro aim felt faster in split screen than solo): the game re-centres the pad as an aim starts
    if on and not c.aim_on and cfg.gyro_own_view ~= false and api.gyro_reset then pcall(api.gyro_reset, p) end
    c.aim_on = on
    local k = math.min(1.0, dt * (on and 10.0 or 5.0))
    c.aim = (c.aim or 0.0) + ((on and 1.0 or 0.0) - (c.aim or 0.0)) * k
    if c.aim < 0.001 then c.aim = 0.0 end
    return c.aim
end
S.aim_blend = aim_blend
-- 0.2.2-dev32 (reported: the camera turned about twice as fast in split screen, most of all while aiming): these views turned at one fixed speed, straight in proportion to the stick, aiming or not. The game (app.
-- RotateCameraControllerBase.updateManualCameraControl, read from DD2.exe; numbers read live): degrees a second = the
-- setting's speed (180 yaw / 90 pitch; while aiming the aim setting's own, DrawBow 100 / 90) x a curve of the stick (about
-- its cube; another for aiming: half tilt gives 0.125 and 0.08, not 0.5) x the player's camera speed option (one for aiming),
-- eased in as DampingFloat does (rate 0.8 over 10 frames going up, at once going down). Same here. cam_speed is now a
-- factor: 2.6, its default, is the game's own speed. Switch stick_game.

S.stick = {
    look = { yaw = 180.0, pitch = 90.0, accel = { 0.8, 10.0 }, ease = { 0.8, 0.0 }, curve = { [0] = 0, 0.001, 0.008, 0.027, 0.064, 0.125, 0.216, 0.343, 0.512, 0.729, 1 } },
    aim = { yaw = 70.0, pitch = 70.0, accel = { 0.8, 10.0 }, ease = { 0.8, 0.0 }, curve = { [0] = 0, 0.005, 0.019, 0.038, 0.059, 0.081, 0.1, 0.185, 0.375, 0.653, 1 } },
    rate = { 1.0, 1.0, 1.0, 1.0 }, t = 0,
}
S.stick.read = function(main, now)
    local K = S.stick
    if now < K.t then return end
    K.t = now + 2.0 -- the option can change in the menu
    pcall(function()
        local cm = sdk.get_managed_singleton("app.CameraManager")
        for i, f in ipairs({ "_YawSpeedRate", "_PitchSpeedRate", "_AimYawSpeedRate", "_AimPitchSpeedRate" }) do
            local v = cm:get_field(f)
            if type(v) == "number" and v > 0.01 and v < 20 then K.rate[i] = v end
        end
    end)
    if K.done or not (main and main.mcc) then return end
    K.done = true
    for key, idx in pairs({ look = 1, aim = 7 }) do -- UsuallyCameraController, AimCameraController
        pcall(function()
            local c = main.mcc:get_field("<CameraControllers>k__BackingField"):call("get_Item", idx)
            local s = c:get_field("_RotationCameraSettings")
            local n = { yaw = s:get_field("_YawRotationSpeed"), pitch = s:get_field("_PitchRotationSpeed"), curve = {} }
            local cv = s:get_field("_InputRotateSpeedCurve")
            for i = 0, 20 do n.curve[i] = cv:call("evaluate", i / 20) end
            for k2, f in pairs({ accel = "_YawRotationAccel", ease = "_YawRotationDamping" }) do
                local d = s:get_field(f)
                n[k2] = { d:get_field("_DampingRate"), d:get_field("_DampingTime") }
            end
            if n.yaw > 1 and n.pitch > 1 and math.abs(n.curve[20] - 1) < 0.5 and n.curve[0] < 0.1 and n.accel[2] and n.ease[2] then n.src = "game"; K[key] = n end
        end)
    end
end
S.stick.eval = function(curve, v)
    local a = math.min(1.0, math.abs(v)) * #curve
    local i = math.min(math.floor(a), #curve - 1)
    local y = curve[i] + (curve[i + 1] - curve[i]) * (a - i)
    return v < 0 and -y or y
end
-- one axis: the turn this frame in radians. q keeps the eased speed and the last input
S.stick.axis = function(q, set, speed, rate, v, dt)
    local x = S.stick.eval(set.curve, v) * rate
    local d = (math.abs(x) > 0 and math.abs(x) >= (q.last or 0)) and set.accel or set.ease
    q.last = x
    local keep = 0.0
    if d[2] > 0 then keep = math.exp(dt * 60.0 / d[2] * math.log(math.max(1e-6, 1.0 - d[1]))) end
    q.v = x * speed + ((q.v or 0.0) - x * speed) * keep
    return math.rad(q.v) * dt
end
S.stick.turn = function(c, rx, ry, dt, main)
    local K = S.stick
    K.read(main, os.clock())
    local A = c.aim_on and AIM_SHAPES[c.aim_shape or "DrawBow"] or nil
    local set = A and K.aim or K.look
    c.sx, c.sy = c.sx or {}, c.sy or {}
    local opt = not A or A.opt ~= false
    local f = cfg.cam_speed / 2.6
    local dx = K.axis(c.sx, set, (A and A.yaw or (A and 100.0) or set.yaw) * f, opt and K.rate[A and 3 or 1] or 1.0, rx, dt)
    local dy = K.axis(c.sy, set, (A and A.pitch or (A and 90.0) or set.pitch) * f, opt and K.rate[A and 4 or 2] or 1.0, ry, dt)
    return dx, dy
end
local function update_player_cam(p, ch, dt, main)
    local c = cams[p]
    if not c then c = { yaw = 0.0, elev = 0.25, need_init = true }; cams[p] = c end
    if c.need_init then init_cam(c, main) end
    local v = api.view_axes and api.view_axes(p)
    if v and not (S.lance and S.lance.q and S.lance.q.p == p) then -- dev74: his stick steers the lance
        local rx, ry = v.rx or 0.0, v.ry or 0.0
        if math.abs(rx) < 0.12 then rx = 0 end
        if math.abs(ry) < 0.12 then ry = 0 end
        local dx, dy = rx * cfg.cam_speed * dt, ry * cfg.cam_speed * 0.7 * dt
        if cfg.stick_game ~= false then
            local ok, a, b = pcall(S.stick.turn, c, rx, ry, dt, main)
            if ok then dx, dy = a, b else S.stick.err = tostring(a) end
        end
        c.yaw = c.yaw - dx * (cfg.invert_x and -1 or 1)
        c.elev = math.max(-0.5, math.min(1.2, c.elev - dy * (cfg.invert_y and -1 or 1)))
    end
    local dist, h, side, tilt, lead = cam_shape(p, ch)
    local am = aim_blend(p, dt)
    if am > 0 then -- 0.2.2-dev8: the bow aim framing (see AIM_SHAPE)
        if main and main.mcc then aim_shape_read(main) end
        local A = AIM_SHAPES[c.aim_shape or "DrawBow"] or AIM_SHAPE
        dist = dist + (A.back - A.pog_back - dist) * am
        side = side + (A.side - side) * am
        lead = lead + (-A.pog_back - lead) * am
        h = h + A.up * am
        tilt = tilt * (1.0 - am)
        -- 0.2.2-dev29 (player 2 had no gyro aim): while he aims, his controller's motion turns his view as the game
        -- turns the Arisen's (DPC API gyro(p), 0.9.180-dev26; the factor is the aim setting's own). Switch gyro_own_view.
        if c.aim_on and cfg.gyro_own_view ~= false and api.gyro then
            local gy, gp = api.gyro(p)
            if gy then
                local k = math.rad(1.0) * (A.gyro or 1.0) * (cfg.gyro_speed or 1.0) * math.min(dt, 0.1) * 60.0
                c.yaw = c.yaw + gy * k
                c.elev = math.max(-0.5, math.min(1.2, c.elev - gp * k))
                S.gyro_n = (S.gyro_n or 0) + 1
            end
        end
    end
    local e0 = c.elev
    c.elev = math.max(-0.5, math.min(1.45, e0 + tilt))
    c.rot = cam_rot(c)
    c.elev = e0
    local t = chara_pos(ch)
    if not t then return false end
    t[2] = t[2] + h
    local head
    if side ~= 0.0 or lead ~= 0.0 then
        head = { t[1], t[2], t[3] }
        local fx, fz = -math.sin(c.yaw), -math.cos(c.yaw) -- yaw's ground forward
        local f = cam_forward(c.rot); local fl = math.sqrt(f[1] * f[1] + f[3] * f[3])
        if fl > 1e-3 then fx, fz = f[1] / fl, f[3] / fl end
        t[1], t[3] = t[1] + fx * lead - fz * side, t[3] + fz * lead + fx * side
    end
    c.dist = (c.dist and (c.aim or 0) == 0) and (c.dist + (dist - c.dist) * math.min(1.0, dt * 4.0)) or dist -- dev8: the aim blend eases it already
    follow(c, t, c.dist, dt, head)
    if S.lance and (S.lance.q or S.lance.back) then
        local okl, el = pcall(S.lance.view, p, c, dt)
        if not okl then S.lance.fail(el); S.lance.q, S.lance.back, c.fov = nil, nil, nil end
    else c.fov = nil end
    return true
end

local function update_overview(charas, dt, main)
    local c = cams.ov
    if not c then c = { yaw = 0.0, elev = 1.05, need_init = true }; cams.ov = c end
    if c.need_init then init_cam(c, main); c.elev = 1.05 end
    -- slowly follow player 1's view direction
    local d = clock.p1_yaw - c.yaw
    d = (d + math.pi) % (2 * math.pi) - math.pi
    c.yaw = c.yaw + d * math.min(1.0, dt * 0.8)
    c.rot = cam_rot(c)
    local n, mid, far = 0, { 0, 0, 0 }, 0
    local ps = {}
    for _, ch in ipairs(charas) do
        local p = chara_pos(ch)
        if p then n = n + 1; ps[#ps + 1] = p; for i = 1, 3 do mid[i] = mid[i] + p[i] end end
    end
    if n == 0 then return false end
    for i = 1, 3 do mid[i] = mid[i] / n end
    for _, p in ipairs(ps) do far = math.max(far, math.sqrt((p[1] - mid[1]) ^ 2 + (p[3] - mid[3]) ^ 2)) end
    follow(c, mid, math.max(12.0, far * 2.2 + 8.0), dt)
    return true
end

-- ---------------------------------------------------------------------------------------------------------------
-- Layouts: cells in screen fractions { l, t, r, b }
-- ---------------------------------------------------------------------------------------------------------------
local function cells_for(n)
    local w, h = V.disp_w or 1920, V.disp_h or 1080
    local wide = w / h >= 2.4
    if n <= 2 then
        local mode = cfg.layout
        if mode == 1 then mode = wide and 2 or 3 end
        if mode == 2 then return { [1] = { 0, 0, .5, 1 }, [2] = { .5, 0, 1, 1 } }, "side" end
        return { [1] = { 0, 0, 1, .5 }, [2] = { 0, .5, 1, 1 } }, "stack"
    end
    local grid = { { 0, 0, .5, .5 }, { .5, 0, 1, .5 }, { 0, .5, .5, 1 }, { .5, .5, 1, 1 } }
    if n == 3 then
        local mode = cfg.layout3
        if mode == 1 then mode = wide and 2 or 3 end
        if mode == 2 then return { [1] = { 0, 0, 1 / 3, 1 }, [2] = { 1 / 3, 0, 2 / 3, 1 }, [3] = { 2 / 3, 0, 1, 1 } }, "row3" end
        local c = { [1] = grid[1], [2] = grid[2], [3] = grid[3] }
        if cfg.spare == 2 then c.ov = grid[4] end
        return c, "grid3"
    end
    if cfg.layout4 == 2 then return { [1] = { 0, 0, .25, 1 }, [2] = { .25, 0, .5, 1 }, [3] = { .5, 0, .75, 1 }, [4] = { .75, 0, 1, 1 } }, "row4" end
    return { [1] = grid[1], [2] = grid[2], [3] = grid[3], [4] = grid[4] }, "grid4"
end

-- the game's FOV is for the whole screen. A cell as tall as the screen keeps the vertical angle; a cell as wide as
-- the screen keeps the horizontal one; a grid cell has the screen's shape and keeps both.
local function view_fov(base, vertical, full, cell, keep_h)
    local r = math.rad(base) / 2
    local tv = vertical and math.tan(r) or math.tan(r) / full
    if keep_h then tv = tv * full / cell end
    local out = vertical and math.atan(tv) or math.atan(tv * cell)
    return math.min(150.0, math.deg(out * 2) * cfg.fov_scale)
end

-- ---------------------------------------------------------------------------------------------------------------
-- When to show one view: talks, cutscenes, special cameras, loading (menus too if menus_keep is off), frame generation
-- ---------------------------------------------------------------------------------------------------------------
local SPLIT_CONTROLLERS = {
    ["app.UsuallyCameraController"] = true, ["app.CombatCameraController"] = true,
    ["app.AimCameraController"] = true, ["app.NarrowCameraController"] = true,
    ["app.ClimbingCameraController"] = true, ["app.FollowCameraController"] = true,
    ["app.BallistaCameraController"] = true, ["app.CinematicActionCameraController"] = true,
    ["app.InsertViewCameraController"] = true,
    -- 0.2.2-dev78 (reported: the split ended while the Arisen was being slammed): a monster's grab, roar or entrance (Notice) and
    -- the Arisen falling into the Brine (Watch) move player 1's camera only, as climbing does. DPC keeps them off player 1 on a pawn.
    ["app.NoticeCameraController"] = true, ["app.WatchCameraController"] = true,
}
local SUSPEND = {
    { "app.GuiManager", { "get_IsPausedGUINoLock", "get_IsPause", "get_IsPaused", "get_IsOpenMainFlowUI", "get_IsOptionMenuOpen" }, menu = true },
    { "app.PauseManager", { "get_IsPaused", "get_IsPause", "get_GameIsPaused" }, menu = true },
    { "app.EventManager", { "get_IsPlayingEvent", "get_IsEvent", "get_IsCutScene", "get_IsPlayingCutScene" } },
    { "app.CutSceneManager", { "get_IsPlaying", "get_IsPlayingCutScene", "get_IsCutSceneOrMovie" } },
    { "app.TalkEventManager", { "get_IsTalking", "get_IsTalkEvent" } },
}
-- 0.2.2-dev26 (reported on the camp question, then checked for all such screens): menus_keep kept the
-- split behind everything that pauses the game, but only the pause menu (GuiType GameMenu) covers the whole screen. The
-- others (shops, guilds, camp, inns, dialogs, save, tutorials) draw over the world, so they were squeezed into player 1's
-- part. Now the split stays behind the pause menu only (and the screens opened from it); every other one gets one view,
-- as in solo. Numbers: app.GuiDefine.GuiType. FULL = the screens that take over the game; asked from the game's own list
-- (GuiManager.IsDispGui: requested or loaded) in case one does not pause. Not in it: the HUD, notices, icons, names.
local MENU = { GAME = 12,
    SUB = { 36, 57, 74, 78, 93, 94, 98, 104, 105 }, -- tutorial pages, brightness, safe area, options, graphics, keys, difficulty, saves
    FULL = { 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 25, 31, 32, 33, 34, 36, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 50, 51,
        52, 56, 57, 60, 61, 64, 65, 66, 67, 68, 69, 70, 71, 72, 73, 74, 75, 77, 78, 80, 81, 82, 87, 88, 90, 93, 94, 96, 97, 98,
        99, 100, 101, 102, 103, 104, 105, 106, 107, 108, 109, 110, 113, 114, 115 } }
S.menu_state = MENU
function MENU.disp(gm, t)
    if MENU.m == nil then local td = sdk.find_type_definition("app.GuiManager"); MENU.m = td and td:get_method("IsDispGui") or false end
    if not MENU.m then return nil end
    local ok, v = pcall(MENU.m.call, MENU.m, gm, t)
    if not ok then return nil end
    return v == true
end
function MENU.any(gm, list)
    for _, t in ipairs(list) do if MENU.disp(gm, t) then return t end end
    return nil
end
-- paused: the game is paused by a screen. Returns: a screen is open, the split may stay behind it
function MENU.read(paused)
    local gm = sdk.get_managed_singleton("app.GuiManager")
    local game = gm and MENU.disp(gm, MENU.GAME)
    if game == nil then return paused, true end -- the game's list cannot be read: as before
    MENU.full = not paused and not game and MENU.any(gm, MENU.FULL) or nil
    local open = paused or game or MENU.full ~= nil
    if not open then MENU.from_game = false; return false, true end
    if game then MENU.from_game, MENU.full = true, nil; return true, true end
    return true, MENU.from_game and MENU.any(gm, MENU.SUB) ~= nil
end
local checks = nil
S.menu_open = false
local function suspend_reason(main)
    if checks == nil then
        checks = {}
        for _, c in ipairs(SUSPEND) do
            local td = sdk.find_type_definition(c[1])
            for _, mn in ipairs(c[2]) do
                local m = td and td:get_method(mn)
                if m and m:get_num_params() == 0 then checks[#checks + 1] = { cls = c[1], name = c[1] .. "." .. mn, m = m, menu = c.menu } end
            end
        end
        S.checks = checks
    end
    local menu = false
    for _, c in ipairs(checks) do
        local obj = sdk.get_managed_singleton(c.cls)
        if obj then
            local ok, v = pcall(c.m.call, c.m, obj)
            if ok and v == true then
                if c.menu and cfg.menus_keep then menu = true else return c.name end
            end
        end
    end
    local keep = true
    if cfg.menus_keep then menu, keep = MENU.read(menu) end
    if menu ~= S.menu_open then S.menu_change_t = os.clock() end -- 0.2.2-dev12: the guard skips frames around it
    S.menu_open = menu
    if S.world_loading then return "loading" end
    if menu and not keep then return "a menu is open: the split comes back once it closes" end
    if main.mcc then
        local cur = main.mcc:get_field("_CurrentCameraController")
        local n = cur and cur:get_type_definition():get_full_name()
        -- dev23 (crash, DEVICE_HUNG, in photo mode while split): photo mode counts as a pause, so the camera check
        -- was skipped and the split stayed on under the photo camera. A photo camera now ends the split even in a menu.
        if n and not SPLIT_CONTROLLERS[n] and (not menu or n:find("Photo")) then return n end
    end
    return nil
end

-- frame generation: via.render.UpscalingInterface.get_UsingFrameGeneration() (static), read once a second
local FG_M = nil
pcall(function() FG_M = sdk.find_type_definition("via.render.UpscalingInterface"):get_method("get_UsingFrameGeneration") end)
local fg = { on = false, t = 0 }
S.fg = fg
local function frame_gen_on(now)
    if now - fg.t < (((fg.held and fg.on) or fg.off_since) and 0.25 or 1.0) then return fg.on end
    fg.t = now
    local ok, v = false, nil
    if FG_M then ok, v = pcall(FG_M.call, FG_M, nil) end
    local was = fg.on
    fg.on = ok and v == true
    if fg.on and not was then log("frame generation is on: split screen waits until it is off") end
    -- 0.2.2-dev7: frame generation seen on in this co-op: the split waits until it has read off for FG_SETTLE s
    if fg.on then fg.seen, fg.off_since = true, nil elseif fg.seen and not fg.off_since then fg.off_since = now end
    return fg.on
end
-- 0.2.2-dev3: frame generation off by itself while co-op is on. RE Engine has a "disable temporarily" switch on each
-- frame generation interface (via.render.FrameGenerationInterface.get_DLSSInterface / get_FSR3Interface /
-- get_XeSSInterface, and the older via.render.UpscalingInterface.get_DLSSInterface): DisableDLSSGTemporary or
-- DisableFGTemporary, a byte the renderer reads (the setters store [this+0x10] / [this+0x18]; nothing in the game calls
-- them). The player's own option is not touched. When co-op starts with frame generation on, all four are set (the old
-- values kept) and put back when co-op ends, the switch is unticked or scripts are reset. The split starts only once
-- UpscalingInterface.get_UsingFrameGeneration reads false; if it still reads true after FG_GRACE s the old warning
-- shows (whether the getter follows the switch is not known offline: it ends in a virtual call into the upscaler).
local FG_GRACE = 3.0
-- 0.2.2-dev7 (crash on the second test PC, a 16 GB card, DLSS frame generation 2x, 2026-12-10, DEVICE_HUNG): the split started the moment
-- get_UsingFrameGeneration read false and stopped again a second later when it read true ; then the
-- player turned frame generation off in the graphics options and the split made player 2's view 0.09 s before the
-- game re-created its swap chain for that change ; the GPU hung 7 s later. Two rules now:
-- after frame generation was on, the split starts only once it has read off for FG_SETTLE s in a row (read every
-- 0.25 s; any "on" starts the wait again), and no split starts while a menu is open or within MENU_SETTLE s of one
-- closing (menus_keep keeps a split that is already up; it never starts one inside the options screen).
local FG_SETTLE = 5.0
local MENU_SETTLE = 2.0
local FG_OBJS = {
    { "via.render.FrameGenerationInterface", "get_DLSSInterface", "via.render.DLSSFrameGenerationInterface", "DisableDLSSGTemporary" },
    { "via.render.FrameGenerationInterface", "get_FSR3Interface", "via.render.FSR3FrameGenerationInterface", "DisableFGTemporary" },
    { "via.render.FrameGenerationInterface", "get_XeSSInterface", "via.render.XeSSFrameGenerationInterface", "DisableFGTemporary" },
    { "via.render.UpscalingInterface", "get_DLSSInterface", "via.render.DLSSUpscalingInterface", "DisableDLSSGTemporary" },
}
fg.n_hold, fg.n_release, fg.n_obj = 0, 0, 0
-- a native interface comes back as an object (method :call) or as a bare address (sdk.call_native_func)
local function fg_get(h) if type(h.obj) == "number" then return sdk.call_native_func(h.obj, h.td, "get_" .. h.prop) end return h.obj:call("get_" .. h.prop) end
local function fg_set(h, v) if type(h.obj) == "number" then sdk.call_native_func(h.obj, h.td, "set_" .. h.prop, v) else h.obj:call("set_" .. h.prop, v) end end
-- 0.2.2-dev11: the interfaces are fetched again from their getters every time they are written (hold, re-hold every
-- 0.25 s while frame generation reads on, put back). dev3-dev10 kept the objects from the first hold and wrote to them
-- later. On the second test PC (DLSS frame generation 2x) frame generation read off and then on again a second later while held:
-- consistent with the renderer making new interface objects (the old ones, if freed, would also have been written to
-- when putting back: a write into freed memory). Now a write goes only to the object the getter returns now; the
-- player's own value ("was") is kept per switch from the first time it was seen. Counts fg.n_new (a new object seen).
local function fg_fetch(i)
    local d = FG_OBJS[i]
    local ok, o = pcall(function() return sdk.find_type_definition(d[1]):get_method(d[2]):call(nil) end)
    if not (ok and o and o ~= 0) then return nil end
    local addr = o
    if type(o) ~= "number" then
        local oka, a = pcall(function() return o:get_address() end)
        addr = oka and a or nil
    end
    return { obj = o, td = sdk.find_type_definition(d[3]), prop = d[4], addr = addr }
end
local function fg_hold(now, fresh)
    if fg.held then -- held: set again on what the getters return now (every 0.25 s); a fresh "on" restarts the wait
        if fresh then fg.hold_t = now end
        if not fresh and fg.rehold_t and now - fg.rehold_t < 0.25 then return end
        fg.rehold_t = now
        for i in pairs(FG_OBJS) do
            local h = fg_fetch(i)
            if h then
                local old = fg.held[i]
                if old and old.addr ~= h.addr then fg.n_new = (fg.n_new or 0) + 1 end
                if not old then
                    local ok2, was = pcall(fg_get, h)
                    h.was = ok2 and type(was) == "boolean" and was or false
                    fg.n_new = (fg.n_new or 0) + 1
                else
                    h.was = old.was
                end
                if pcall(fg_set, h, true) then fg.held[i] = h end
            end
        end
        return
    end
    fg.held, fg.n_obj = {}, 0
    for i in ipairs(FG_OBJS) do
        local h = fg_fetch(i)
        if h then
            local ok2, was = pcall(fg_get, h)
            if ok2 and type(was) == "boolean" and pcall(fg_set, h, true) then
                h.was = was; fg.held[i] = h; fg.n_obj = fg.n_obj + 1
            end
        end
    end
    fg.hold_t, fg.t = now, 0 -- read get_UsingFrameGeneration again next tick
    fg.n_hold = fg.n_hold + 1
    log("frame generation held off for co-op (" .. fg.n_obj .. " of " .. #FG_OBJS .. " switches set)")
end
local function fg_release(why)
    if not fg.held then return end
    for i, old in pairs(fg.held) do
        local h = fg_fetch(i) -- never the kept object: it may have been replaced (and freed) since
        if h then pcall(fg_set, h, old.was) end
    end
    fg.held, fg.t, fg.off_note_t = nil, 0, nil
    fg.n_release = fg.n_release + 1
    log("frame generation put back (" .. tostring(why) .. ")")
end

-- 0.2.2-dev1 (a player reported that split screen did nothing although its options were there; the frame generation note showed only the first time in a session, small, for 10 s): every time co-op
-- starts with frame generation on, a boxed warning for 15 s; the first time ever it adds that lowering the graphics
-- settings is the way to win the frame rate back (cfg.fg_tip_shown). Also when frame generation is turned on mid-co-op.

local function fg_warn(now)
    fg.note_t = now + 15.0
    fg.tip = not cfg.fg_tip_shown
    if fg.tip then cfg.fg_tip_shown = true; save_cfg() end
end

-- ---------------------------------------------------------------------------------------------------------------
-- 0.2.2-dev4: safety guard. Every view is a full scene render; the crashes in testing were DXGI DEVICE_HUNG (the GPU
-- took too long), with ~19 of 24 GB in use, not out-of-memory. Two parts:
--  plan: when the number of views changes, players 2-4's views get the lowest step whose memory estimate fits the
--    headroom (via.render.Renderer.get_VramSize64 - get_UsedVramSize64 - 10 %); if none fits, fewer views (a cap).
--    Estimate per extra view: guard_bpp x screen pixels x its share x (render scale)^2, plus its own shadow maps.
--    The graphics menu's own figure (app.OptionManager:get_GraphicsMemoryCalculator(): get_UsedGraphicsMemory /
--    get_UsableMaxGraphicsMemory, GB) is read and shown; it is used when the renderer's numbers are missing.
--  watchdog: while split, a 2 s average frame time over guard_slow_ms, or 3 frames over 250 ms within 10 s, steps
--    down one more (every 4 s at most, not in the 3 s after views change). Past the last step: one view fewer; at two
--    views: the split pauses for this co-op session.
-- Steps (cumulative): extra views' render scale 0.85, 0.70, then extra views use player 1's shadow maps (the per-view
-- switch is on the sun lights, so it is all extra views or none), then 0.55. The tester's own view_scale still applies.
-- ---------------------------------------------------------------------------------------------------------------
local GUARD_STEPS = {
    { scale = 1.0, name = "as set" },
    { scale = 0.85, name = "players 2-4's render scale 0.85" },
    { scale = 0.70, name = "players 2-4's render scale 0.70" },
    { scale = 0.70, no_shadows = true, name = "players 2-4's render scale 0.70, their shadows from player 1's view" },
    { scale = 0.55, no_shadows = true, name = "players 2-4's render scale 0.55, their shadows from player 1's view" },
}
local GB = 1024 * 1024 * 1024
local SHADOW_BYTES = 192 * 1024 * 1024 -- a view's own shadow maps (cascades): a guess
local guard = { level = 1, cap = nil, planned = nil, steps = 0, hist = {}, long = {}, t_step = -1e9, grace = 0, note_t = nil, why = nil, stopped = false }
S.guard = guard
local function st_get(tn, mn)
    local ok, v = pcall(function() return sdk.find_type_definition(tn):get_method(mn):call(nil) end)
    if ok and type(v) == "number" then return v end
    return nil
end
-- 0.2.2-dev5: the optional native plugin (SplitScreen/native/DESIGN.md; reframework/plugins/DPCSplitNative.dll, not
-- built yet) registers the global table DPC_SPLIT_NATIVE when REFramework makes the Lua state. Everything here works
-- without it; with it the guard uses the operating system's figures (DXGI QueryVideoMemoryInfo: Budget, CurrentUsage
-- in bytes) instead of the engine's.
local function native()
    local n = rawget(_G, "DPC_SPLIT_NATIVE")
    if type(n) == "table" and type(n.version) == "number" then return n end
    return nil
end
local function vram_read()
    local r = { total = st_get("via.render.Renderer", "get_VramSize64"), used = st_get("via.render.Renderer", "get_UsedVramSize64"),
                stream = st_get("via.render.StreamingManager", "get_UsedVRAMSize") }
    pcall(function()
        local om = sdk.get_managed_singleton("app.OptionManager")
        local c = om and om:call("get_GraphicsMemoryCalculator")
        if c then
            r.menu_used = c:call("get_UsedGraphicsMemory")
            r.menu_usable = c:call("get_UsableMaxGraphicsMemory")
            r.menu_level = c:call("get_CurrentUsingLevel")
        end
    end)
    local nv = native()
    if nv and type(nv.vram) == "function" then
        local ok, budget, usage = pcall(nv.vram)
        if ok and type(budget) == "number" and type(usage) == "number" and budget > 0 then r.os_budget, r.os_usage = budget, usage end
    end
    guard.vram = r
    return r
end
-- bytes free for extra views (nil = unknown)
local function vram_headroom(r)
    if r.os_budget and r.os_usage then return r.os_budget * 0.9 - r.os_usage end -- the plugin: the OS budget for this process
    if r.total and r.used and r.total > 0 and r.used > 0 then return r.total * 0.9 - r.used end
    if r.menu_used and r.menu_usable and r.menu_usable > 0 then return (r.menu_usable * 0.9 - r.menu_used) * GB end
    return nil
end
-- memory estimate for the extra views of n players at a step (bytes)
local function guard_need(n, step, W, H, iq)
    local cells = cells_for(n)
    local st_ = GUARD_STEPS[step]
    local sc = (iq or 1.0) * math.min(cfg.view_scale, st_.scale)
    local shadows = cfg.shadows and not st_.no_shadows
    local need = 0
    for k, c in pairs(cells) do
        if k ~= 1 then
            need = need + cfg.guard_bpp * W * H * (c[3] - c[1]) * (c[4] - c[2]) * sc * sc + (shadows and SHADOW_BYTES or 0)
        end
    end
    return need
end
-- the plan: the lowest step that fits, else the most players that fit at the last step
local function guard_plan(n, W, H, iq, room)
    if not room then return 1, nil end
    for m = n, 2, -1 do
        for step = 1, #GUARD_STEPS do
            if guard_need(m, step, W, H, iq) <= room then return step, (m < n) and m or nil end
        end
    end
    return #GUARD_STEPS, 2
end
local function guard_scale() return math.min(cfg.view_scale, GUARD_STEPS[guard.level].scale) end
-- 0.2.2-dev12: while the split is up, the level it started with (guard.live) decides; a later step waits for the next start
local function shadows_on() local lv = (next(V.ex) and guard.live) or guard.level; return cfg.shadows and not GUARD_STEPS[lv].no_shadows end
local function guard_say(msg)
    guard.why = msg
    guard.note_t = os.clock() + 10.0
    log("guard: " .. msg)
end
local function guard_reset()
    guard.level, guard.cap, guard.planned, guard.stopped = 1, nil, nil, false
    guard.hist, guard.long, guard.t_step, guard.grace = {}, {}, -1e9, 0
end
-- the guard's render scale on players 2-4's views: set once, on a view's first frame (see 0.2.2-dev12 at the call)
local function guard_apply_scale(views)
    local sc = guard_scale()
    S.guard_pending = nil
    for _, v in pairs(views) do
        if v.iq_base and v.iq_set == nil then
            if pcall(function() v.ro:call("set_ImageQuality", v.iq_base * sc) end) then v.iq_set = sc end
            guard.live = guard.level
        end
        if v.iq_set and v.iq_set ~= sc then S.guard_pending = sc end
    end
end
-- frame-time watchdog; returns "step" when it wants one step lower. gpu_worst_ms (0.2.2-dev6, from the native
-- plugin when installed): the longest GPU frame of the last 2 s; one over GPU_HANG_MS steps down at once (2.5 s apart at
-- most): a GPU frame near Windows' 2 s limit is what ends in DXGI DEVICE_HUNG.
local GPU_HANG_MS = 600
local function guard_watch(now, frame_dt, gpu_worst_ms)
    local h = guard.hist
    -- 0.2.2-dev12: opening or closing a menu (inventory, map) stalls a frame for up to a second while it loads (crash 4:
    -- one 1052 ms frame stepped the render scale). Frames while a menu is open or within 3 s of it opening or
    -- closing are not counted.
    if S.menu_open or now - (S.menu_change_t or -1e9) < 3.0 then guard.hist, guard.long = {}, {}; return nil end
    h[#h + 1] = { now, frame_dt }
    while #h > 0 and now - h[1][1] > 2.0 do table.remove(h, 1) end
    if frame_dt > 0.25 then guard.long[#guard.long + 1] = now end
    while #guard.long > 0 and now - guard.long[1] > 10.0 do table.remove(guard.long, 1) end
    if now < guard.grace then return nil end
    if gpu_worst_ms and gpu_worst_ms > GPU_HANG_MS and now - guard.t_step >= 2.5 then
        guard.t_step, guard.gpu_trips = now, (guard.gpu_trips or 0) + 1
        guard.hist, guard.long = {}, {}
        guard.avg_ms = gpu_worst_ms
        return "step"
    end
    if now - guard.t_step < 4.0 then return nil end
    local sum = 0
    for _, e in ipairs(h) do sum = sum + e[2] end
    local avg = #h > 0 and sum / #h or 0
    guard.avg_ms = avg * 1000
    local span = #h > 1 and (h[#h][1] - h[1][1]) or 0
    if (span >= 1.5 and avg * 1000 > cfg.guard_slow_ms) or #guard.long >= 3 then
        guard.t_step = now
        guard.hist, guard.long = {}, {}
        -- 0.2.2-dev9 (the second test PC, 2026-12-10: frames of 183 ms, one step to 0.85, DEVICE_HUNG two minutes later):
        -- a 2 s average this slow is the GPU near its limit, so two steps at once
        if span >= 1.5 and avg * 1000 > (cfg.guard_severe_ms or 150) then return "step2" end
        return "step"
    end
    return nil
end

-- ---------------------------------------------------------------------------------------------------------------
-- Start / stop
-- ---------------------------------------------------------------------------------------------------------------
local fov_mem = {}
-- dev9: one view's aspect is the screen's (reported: after a Reset Scripts everything was stretched wide: the aspect
-- saved at load was the split's, 1.78 on a 3.56 screen). The aspect saved at load is only a fallback.
local function full_aspect(m)
    local w, h = V.disp_w, V.disp_h
    if w and h and h > 0 then return w / h end
    return m and m.saved_aspect
end
local function single_view()
    local m = V.main
    if m then
        pcall(function() m.ro:call("set_Region(via.Rect)", rect({ 0, 0, 1, 1 })) end)
        local a = full_aspect(m)
        if a then pcall(function() m.cam:call("set_AspectRatio", a) end) end
        if fov_mem.w1 and fov_mem.b1 then
            pcall(function() if math.abs(m.cam:call("get_FOV") - fov_mem.w1) < 1e-3 then m.cam:call("set_FOV", fov_mem.b1) end end)
        end
    end
    fov_mem = {}
    V.layout_key = nil
    S.view_list_cache = nil
end

-- dev11: app.CharacterFade fades a character (face first, then hair) when the camera is within ~0.4-1.0 m, measured
-- from MainCamera only (read live: get_Camera = MainCamera for every party member). In split screen that is player 1's
-- camera, so when it passed close to a character, that character lost her face in every view. While the split is on,
-- the players' characters get FadeType Disable (1); put back to Default (0) when it ends or they leave.
-- 0.2.2-dev67 (reported with a picture: player 1's character pulsed between solid and see-through): set in every frame. The game's lateUpdate puts Disable back to
-- Default after one frame (DD2.exe), and this set it twice a second: solid for a frame, then the game's 0.25 s fade, again and again.
local FADE_T = sdk.find_type_definition("app.CharacterFade")
local FADE_TYPE = FADE_T and (function() local ok, t = pcall(FADE_T.get_runtime_type, FADE_T); return ok and t or nil end)()
local M_GET_FADE = FADE_T and FADE_T:get_method("get_Fade")
local M_SET_FADE = FADE_T and FADE_T:get_method("set_Fade")
local faded = {} -- address of the character -> its CharacterFade
-- 0.2.2-dev68, a character fades only in the view whose camera is against it: the fade is one number a character, for all views, but a mesh
-- says which views draw it (via.render.Mesh RenderOutputID, a bit a view; MeshRenderer.PerMeshRenderOutputIDEnable is on, read live). So a
-- played character is left out of the view whose camera is against it and stays whole in the others. When: the game's own rule (app.
-- CharacterFadeUniform.apply, numbers read live): the camera within 1 m of the line from its feet to its head; the game is done fading 0.25 s
-- later, here it goes halfway through that. Every mesh gets its own number back when the camera leaves, the split ends or scripts reset.
S.hide = { R = 1.0, OUT = 1.1, WAIT = 0.12, ch = {}, n = 0 }
S.hide.near = function(c, p) -- the camera's distance to the body's line, squared
    local y = math.max(p[2] + 0.5, math.min(p[2] + 1.4, c[2]))
    return (c[1] - p[1]) ^ 2 + (c[2] - y) ^ 2 + (c[3] - p[3]) ^ 2
end
S.hide.apply = function(e, bits)
    for a, m in pairs(e.mesh) do
        local ok = pcall(function()
            local want = m.id & ~bits
            local has = m.c:call("get_RenderOutputID")
            if has ~= want and (has == m.set or has == m.id) then m.c:call("set_RenderOutputID", want) end -- one the game changed since is its own
            m.set = want
        end)
        if not ok then e.mesh[a] = nil end
    end
end
S.hide.collect = function(e, go)
    local types, n = { sdk.typeof("via.render.Mesh"), sdk.typeof("via.render.ShellFurMesh") }, 0 -- dev69 (reported with a picture: the lion's face fur stayed): fur is drawn apart
    local function take(g)
        for i = 1, 2 do
            local m = types[i] and g:call("getComponent(System.Type)", types[i])
            local id = m and not e.mesh[m:get_address()] and m:call("get_RenderOutputID")
            if type(id) == "number" then e.mesh[m:get_address()] = { c = m:add_ref(), id = id, set = id } end
        end
    end
    pcall(take, go) -- the body itself
    local function walk(t, depth)
        local c = t:call("get_Child")
        while c and n < 400 do
            n = n + 1
            pcall(take, c:call("get_GameObject"))
            if depth < 4 then walk(c, depth + 1) end
            c = c:call("get_Next")
        end
    end
    walk(go:call("get_Transform"), 0)
end
S.hide.restore = function(keep)
    for a, e in pairs(S.hide.ch) do
        if not (keep and keep[a]) then S.hide.apply(e, 0); S.hide.ch[a] = nil end
    end
end
-- views: a list of { bit, pos }; chars: a list of { ch, pos }
S.hide.tick = function(views, chars, now)
    local H, keep = S.hide, {}
    for _, c in ipairs(chars) do
        local a = c.ch:get_address()
        local e = H.ch[a] or { since = {}, mesh = {}, bits = 0, next = 0 }
        local bits = 0
        for _, v in ipairs(views) do
            local was = e.bits & v.bit ~= 0
            if H.near(v.pos, c.pos) < (was and H.OUT or H.R) ^ 2 then
                e.since[v.bit] = e.since[v.bit] or now
                if was or now - e.since[v.bit] >= H.WAIT then bits = bits | v.bit end
            else e.since[v.bit] = nil end
        end
        if next(e.since) or e.bits ~= 0 then
            H.ch[a], keep[a] = e, true
            if bits ~= 0 and now >= e.next then e.next = now + 0.5; H.collect(e, c.ch:call("get_GameObject")); e.bits = -1 end -- gear put on meanwhile
            if bits ~= e.bits then H.apply(e, bits); H.n = H.n + 1 end
            e.bits = bits
            if bits == 0 and not next(e.since) then H.ch[a] = nil end
        end
    end
    H.restore(keep)
end
-- dev81 (reported: a pawn nobody played vanished as the camera moved): the same for those of the party nobody plays. The game
-- faded them by player 1's camera, in every view, and never by another player's. The party is read twice a second.
S.hide.who = function(players, now)
    local H, out, seen = S.hide, {}, {}
    local function add(ch)
        local ok, a = pcall(function() return ch:get_address() end)
        if ok and a and not seen[a] then seen[a] = true; out[#out + 1] = ch end
    end
    for i = 1, 4 do if players[i] then add(players[i]) end end
    if now >= (H.party_next or 0) or now < (H.party_at or 0) then
        H.party, H.party_at, H.party_next = {}, now, now + 0.5
        pcall(function() H.party[1] = sdk.get_managed_singleton("app.CharacterManager"):call("get_ManualPlayer") end)
        pcall(function() for _, e in ipairs(api.party()) do H.party[#H.party + 1] = e.chara end end)
    end
    for _, ch in ipairs(H.party or {}) do add(ch) end
    return out
end
S.hide.frame = function(players, main, now)
    if not (cfg.near_hide and cfg.no_near_fade) then S.hide.restore() return end
    local views, chars = {}, {}
    local p = main.t:call("get_Position")
    views[1] = { bit = main.ro:call("get_RenderOutputID"), pos = { p.x, p.y, p.z } }
    for k, v in pairs(V.ex) do
        local c = cams[k]
        if k ~= "ov" and v.out_id and c and c.pos then views[#views + 1] = { bit = v.out_id, pos = c.pos } end
    end
    for _, ch in ipairs(S.hide.who(players, now)) do
        local at = chara_pos(ch)
        if at then chars[#chars + 1] = { ch = ch, pos = at } end
    end
    S.hide.tick(views, chars, now)
end
local function fade_restore(keep)
    if not keep then pcall(S.hide.restore); S.hide.party, S.hide.party_next = nil, nil end
    for a, f in pairs(faded) do
        if not (keep and keep[a]) then
            pcall(function() if sdk.is_managed_object(f) and M_GET_FADE:call(f) == 1 then M_SET_FADE:call(f, 0) end end)
            faded[a] = nil
        end
    end
end
local function fade_update(players, now)
    if not (cfg.no_near_fade and FADE_TYPE and M_SET_FADE) then if next(faded) then fade_restore() end return end
    local keep = {}
    for _, ch in ipairs(S.hide.who(players, now)) do
        local ok, a = pcall(function() return ch:get_address() end)
        if ok and a then
            keep[a] = true
            local f = faded[a]
            if not f then
                pcall(function()
                    local go = ch:call("get_GameObject")
                    f = go and go:call("getComponent(System.Type)", FADE_TYPE)
                end)
                if f then faded[a] = f end
            end
            if f then pcall(function() if M_GET_FADE:call(f) ~= 1 then M_SET_FADE:call(f, 1) end end) end
        end
    end
    fade_restore(keep)
end
S.fade_restore, S.fade_update = fade_restore, fade_update -- tests

-- dev14 (reported: the minimap and other HUD parts in player 1's view came out squeezed): the game lays
-- its HUD out for the whole screen and draws it into player 1's view (via.gui.GUI RenderOutputID bit 1; 69 GUIs, 41 on
-- 1 only, 27 on 1 + 4). Measured live 2026-11-25: scaling a GUI view's ScreenSize width by r makes it r times as wide
-- per unit (width x0.25 on the full screen stretched it 4x). So each GUI on output 1 gets width = its own x (view
-- aspect / screen aspect); 1 (quad on any screen, three across on 48:9) leaves them alone. GUIs come and go with
-- menus: rescanned once a second (the scan is timed; slower than 2 ms moves it to every 5 s). Put back on stop.
local GUIFIT = { orig = {}, next = 0, every = 1.0, r = 1.0, scan_ms = 0, mode = nil }
local GD_B = 16.0 / 9.0 -- the HUD's design shape (app.GuiDefine.BaseAspectRatio; GD below reads the real one)
local SIZE_T = sdk.find_type_definition("via.Size")
local function gui_size(v, w, h)
    local sz = ValueType.new(SIZE_T); sz.w = w; sz.h = h
    v:call("set_ScreenSize", sz)
end
local function gui_move(v, x, y, z)
    local p = v:call("get_Position"); p.x = x; p.y = y; p.z = z
    v:call("set_Position", p)
end
-- 0.2.2-dev15: the stretch fit (side by side, player 1's view 16:9). Why every ScreenSize fit scattered the HUD: nearly
-- every HUD panel has TransformObject.ResolutionAdjust on with ResAdjustScale FitSmallRatioAxis (2), anchor
-- CenterCenter, condition Always, and the engine works that out from the whole (32:9) output before the view squeezes
-- it into player 1's half, so each panel moved by its own rule. With the layout left at its size (1920 x 1080) and those
-- panels set to Stretch (1), the HUD fills player 1's view at its true shape (judged good live).
-- Then each piece (a child of such a panel) is scaled by hud_size, keeping the screen edge it is near (left / right
-- half, top / bottom half; the middle 30 % stays centred): 75 % looked best, with the parts moved outward to the edges. World-tracked layers (getScreenPos callers) are stretched, not scaled.
-- GUIs on output bit 1, also 1 + 4 (the button guide, ui020806, is on 5). STRETCH.done[view] = the GUI was handled.

local STRETCH = { done = {}, tries = {}, ra = {}, pieces = {}, n_ra = 0, n_pieces = 0, size = nil, group = {}, gauge = {} }
-- ui020701 (the weapon-skill rows of the button guide) calls getScreenPos too but sits with the guide: it is sized
-- (reported: the rows overlapped while it was skipped: its rows at full size ran into the guide's 75 % rows)
local STRETCH_SKIP = { ui020601 = true, ui020802 = true, ui020804 = true, ui021301 = true, ui022201 = true,
    ui022502 = true, ui022601 = true, ui022901 = true, ui023600 = true, ui070203 = true }
-- 0.2.2-dev25 (reported: the Ferrystone text came out stretched): the lines with a portrait (ui021101) are copies
-- of the panel PNL_Serifpos. A copy made while the fit is on has the fit's settings, and the fit's end only put back the
-- panel it was copied from (live: pnl_62, scale 1, name at 75 %, not known to it). So every copy (a panel beside it with
-- a PNL_Name of its own) gets what PNL_Serifpos has now: each frame in the fit, and as it ends.
function STRETCH.serif_sync()
    local v = STRETCH.serif
    if not v then return end
    if not sdk.is_managed_object(v) then STRETCH.serif = nil; return end
    local function name_panel(p)
        local ok, c = pcall(p.call, p, "get_Child")
        c = ok and c or nil
        while c do if c:call("get_Name") == "PNL_Name" then return c end; c = c:call("get_Next") end
    end
    local org, copies = nil, {}
    local c = v:call("get_Child")
    while c do
        local n = name_panel(c)
        if n then
            if c:call("get_Name") == "PNL_Serifpos" then org = { c, n } else copies[#copies + 1] = { c, n } end
        end
        c = c:call("get_Next")
    end
    if not org then return end
    local ra, p0, s0 = org[1]:call("get_ResAdjustScale"), org[2]:call("get_Position"), org[2]:call("get_Scale")
    for _, e in ipairs(copies) do
        if e[1]:call("get_ResAdjustScale") ~= ra then e[1]:call("set_ResAdjustScale", ra); STRETCH.serif_fix = (STRETCH.serif_fix or 0) + 1 end
        local s1, p1 = e[2]:call("get_Scale"), e[2]:call("get_Position")
        if math.abs(s1.x - s0.x) > 1e-3 or math.abs(s1.y - s0.y) > 1e-3 then
            s1.x, s1.y = s0.x, s0.y; e[2]:call("set_Scale", s1)
            p1.x, p1.y = p0.x, p0.y; e[2]:call("set_Position", p1)
        end
    end
end
local function stretch_restore()
    for a, e in pairs(STRETCH.pieces) do
        pcall(function()
            if sdk.is_managed_object(e.o) then
                local sc = e.o:call("get_Scale"); sc.x = e.sx; sc.y = e.sy; e.o:call("set_Scale", sc)
                -- dev77: a place that is not the one set here is the game's own newer one: it stays
                local p = e.o:call("get_Position")
                if cfg.hud_hold == false or math.abs(p.x - (e.tx or p.x)) < 0.05 then p.x = e.px end
                if cfg.hud_hold == false or math.abs(p.y - (e.ty or p.y)) < 0.05 then p.y = e.py end
                e.o:call("set_Position", p)
            end
        end)
        STRETCH.pieces[a] = nil
    end
    for a, o in pairs(STRETCH.ra) do
        pcall(function() if sdk.is_managed_object(o) then o:call("set_ResAdjustScale", 2) end end)
        STRETCH.ra[a] = nil
    end
    pcall(STRETCH.serif_sync) -- the copies, now that PNL_Serifpos is the game's own again
    STRETCH.serif = nil
    STRETCH.done, STRETCH.tries, STRETCH.n_ra, STRETCH.n_pieces, STRETCH.size, STRETCH.yr = {}, {}, 0, 0, nil, nil
    STRETCH.ring = nil
    STRETCH.group, STRETCH.gauge = {}, {}
end
S.stretch_state = STRETCH
-- the piece's content: the box of its descendants' global positions (those placed off their parent's origin)
local function stretch_box(o, d, acc)
    if not o or d > 8 or acc.n > 400 then return end
    if d > 0 then
        local ok, p = pcall(o.call, o, "get_Position")
        if ok and p and (math.abs(p.x) > 0.5 or math.abs(p.y) > 0.5) then
            local g = o:call("get_GlobalPosition")
            if g then
                if g.x < acc.x0 then acc.x0 = g.x end; if g.x > acc.x1 then acc.x1 = g.x end
                if g.y < acc.y0 then acc.y0 = g.y end; if g.y > acc.y1 then acc.y1 = g.y end
                acc.n = acc.n + 1
            end
        end
    end
    local c = o:call("get_Child")
    while c do stretch_box(c, d + 1, acc); c = c:call("get_Next") end
end
-- anchor (ax, ay) kept in place when a piece whose content centre is (cx, cy) is scaled; W x H the layout
local function stretch_anchor(cx, cy, W, H)
    local ax = math.abs(cx - W / 2) < W * 0.15 and cx or (cx < W / 2 and 0 or W)
    local ay = cy < H / 2 and 0 or H
    return ax, ay
end
local function stretch_piece(c, k, ax, ay)
    local ky = k * (STRETCH.yr or 1.0) -- dev55
    local a = c:get_address()
    local ok, sc = pcall(c.call, c, "get_Scale")
    if not (ok and sc) then return end
    local og = c:call("get_GlobalPosition"); local p = c:call("get_Position")
    local e = { o = c:add_ref(), sx = sc.x, sy = sc.y, px = p.x, py = p.y, k = k, ky = ky, bx = ax - og.x + p.x, by = ay - og.y + p.y }
    STRETCH.pieces[a] = e
    sc.x = sc.x * k; sc.y = sc.y * ky; c:call("set_Scale", sc)
    p.x = p.x + (1 - k) * (ax - og.x); p.y = p.y + (1 - ky) * (ay - og.y); c:call("set_Position", p)
    e.tx, e.ty = p.x, p.y
    STRETCH.n_pieces = STRETCH.n_pieces + 1
    if STRETCH.now == "ui020901" or STRETCH.now == "ui010201" then STRETCH.gauge[#STRETCH.gauge + 1] = a end
end
-- 0.2.2-dev22 (reported: player 1's health and stamina bar out of place, after player 1 switched to another pawn):
-- the game centres the health / stamina gauge (ui020901) by writing its panel's position for the character's maximum
-- health (-375, 0 for the Arisen; -336, 0 for that pawn, read live). That dropped the offset that keeps the scaled
-- gauge at the bottom, so it went a quarter of the way to the top left. A position that is not the one set here is the
-- game's new one: the same anchor is applied to it. Every frame, two panels.
-- dev77 (reported with a picture: player 1's skill palette overlapped with two players, not with three): the button guide (ui010201) has a state for the
-- controller and one for the keyboard, and changing over writes its rows' places anew: the same fault, so its rows are held the same way
-- (ten panels). Any layout with the fit can have it, three across too; it shows once the guide changed over during the split. Every other piece is looked at with
-- each scan, and put right once the game has left it in its new place from one scan to the next (one still sliding is the game's).
local function piece_hold(e, settled)
    if not (e and sdk.is_managed_object(e.o)) then return end
    local p = e.o:call("get_Position")
    local nx, ny = math.abs(p.x - e.tx) > 0.05, math.abs(p.y - e.ty) > 0.05
    if not (nx or ny) then e.nx = nil; return end
    if settled and not (e.nx and math.abs(e.nx - p.x) < 0.05 and math.abs(e.ny - p.y) < 0.05) then e.nx, e.ny = p.x, p.y; return end
    if nx then e.px = p.x; e.tx = e.k * p.x + (1 - e.k) * e.bx end
    if ny then e.py = p.y; e.ty = e.ky * p.y + (1 - e.ky) * e.by end
    p.x, p.y, e.nx = e.tx, e.ty, nil
    e.o:call("set_Position", p)
    STRETCH.gauge_fix = (STRETCH.gauge_fix or 0) + 1
end
local function gauge_hold()
    if cfg.hud_hold == false then return end
    for _, a in ipairs(STRETCH.gauge or {}) do piece_hold(STRETCH.pieces[a]) end
end
function STRETCH.hold_all()
    if cfg.hud_hold == false then return end
    local edge = S.edge_state and S.edge_state.orig or {}
    for a, e in pairs(STRETCH.pieces) do
        if not edge[a] then local ok, er = pcall(piece_hold, e, true); if not ok then GUIFIT.err = tostring(er) end end
    end
end
-- the pieces of one panel: one group (all in one part of the screen: the minimap's parts, the button guide's rows)
-- keeps one anchor so the pieces stay together (reported: one row of the guide ran into the next); spread out
-- (the status icons and the player gauge) each piece keeps its own edge. Returns false while one had no content.
local function stretch_pieces(o, k, W, H)
    local list, U = {}, { x0 = 1e9, x1 = -1e9, y0 = 1e9, y1 = -1e9, n = 0 }
    local all = true
    local c = o:call("get_Child")
    while c do
        if not STRETCH.pieces[c:get_address()] then
            local acc = { x0 = 1e9, x1 = -1e9, y0 = 1e9, y1 = -1e9, n = 0 }
            stretch_box(c, 0, acc)
            if acc.n == 0 then all = false -- nothing laid out yet: try again at the next scan
            else
                -- dev22: the minimap's road layer reaches far past the minimap: such a piece goes by its own origin
                if (acc.x1 - acc.x0) >= W * 0.5 or (acc.y1 - acc.y0) >= H * 0.6 then
                    local g = c:call("get_GlobalPosition")
                    if g and g.x > 1 and g.x < W - 1 and g.y > 1 and g.y < H - 1 then acc = { x0 = g.x, x1 = g.x, y0 = g.y, y1 = g.y, n = 1 } end
                end
                list[#list + 1] = { c = c, acc = acc }
                U.x0 = math.min(U.x0, acc.x0); U.x1 = math.max(U.x1, acc.x1)
                U.y0 = math.min(U.y0, acc.y0); U.y1 = math.max(U.y1, acc.y1); U.n = U.n + 1
            end
        end
        c = c:call("get_Next")
    end
    local one = U.n > 0 and (U.x1 - U.x0) < W * 0.5 and (U.y1 - U.y0) < H * 0.6
    local gx, gy = 0, 0
    if one then gx, gy = stretch_anchor((U.x0 + U.x1) / 2, (U.y0 + U.y1) / 2, W, H) end
    -- dev22: a piece laid out later than the rest of its group (the minimap's roads) joins the group's anchor; on its
    -- own it took another one (the roads were drawn above the minimap)
    STRETCH.group = STRETCH.group or {}
    local oa = o:get_address()
    local grp = STRETCH.group[oa]
    if grp then one, gx, gy = true, grp[1], grp[2]
    elseif one and U.n > 1 then STRETCH.group[oa] = { gx, gy } end
    for _, e in ipairs(list) do
        local ax, ay = gx, gy
        if not one then ax, ay = stretch_anchor((e.acc.x0 + e.acc.x1) / 2, (e.acc.y0 + e.acc.y1) / 2, W, H) end
        stretch_piece(e.c, k, ax, ay)
    end
    return all
end
-- returns false while some piece had no content yet (the GUI is scanned again)
local function stretch_walk(o, d, k, W, H, scale_pieces, under_ra)
    if not o or d > 14 then return true end
    local all = true
    local ok, ra = pcall(o.call, o, "get_ResolutionAdjust")
    if ok and ra then
        if o:call("get_ResAdjustScale") == 2 then
            local a = o:get_address()
            if not STRETCH.ra[a] then STRETCH.ra[a] = o:add_ref(); STRETCH.n_ra = STRETCH.n_ra + 1 end
            o:call("set_ResAdjustScale", 1)
        end
        if scale_pieces and not under_ra and (k < 0.999 or (STRETCH.yr or 1.0) < 0.999) then
            if not stretch_pieces(o, k, W, H) then all = false end
        end
        under_ra = true
    end
    local c = o:call("get_Child")
    while c do if not stretch_walk(c, d + 1, k, W, H, scale_pieces, under_ra) then all = false end; c = c:call("get_Next") end
    return all
end
local function gui_restore()
    for a, o in pairs(GUIFIT.orig) do
        pcall(function() if sdk.is_managed_object(o.v) then gui_size(o.v, o.w, o.h); gui_move(o.v, o.px, o.py, o.pz) end end)
        GUIFIT.orig[a] = nil
    end
    GUIFIT.r = 1.0
    if S.edge_state then pcall(S.edge_state.restore) end -- dev28: before the pieces get their own places back
    pcall(stretch_restore)
    GUIFIT.mode = nil
    if S.talk_fix and S.talk_fix.restore then pcall(S.talk_fix.restore) end -- 0.2.2-dev23
end
-- dev16 (after the height x3 try: the shape was right, the place wrong and the size too small): ScreenSize (w k, h k / r)
-- keeps the shape (k / (k / r) = r undoes the squeeze); the view's Position (a via.gui.TransformObject) moves it:
-- down by the extra height (the HUD's bottom edge on the view's bottom edge) and left so the game's HUD band (its
-- middle 16:9 part on a wider screen) is centred. k = the smallest that still fits the band in 96 % of the view:
-- k = band / 0.96, at least r (full size), at most 1. Three across on 32:9: k 0.52, the HUD at ~0.64 of full size.
-- Views wider than the screen (r > 1) are left alone.
-- dev18: the mapping, fitted to four results in game (view 2560x2160 on 7680x2160, r 1/3) and checked against each:
-- the HUD's design units (1920 x 1080) are drawn at view height / ScreenSize.h pixels per unit, both ways (so the
-- height sets the size); the layout is ScreenSize.w x (screen aspect / 16:9) units wide, stretched over the view's
-- width, with the 16:9 design band centred in it by the game; Position moves it in design units. So width w k and
-- height h k / r give one scale both ways (round), at r / k of full size, the band centred; Position y + (h k / r - h)
-- puts its bottom edge on the view's bottom. dev16 also moved it left by (w k - w) / 2, which pushed the minimap
-- off the left edge, and reshaped the GUIs on outputs 1 + 4, which drew lines across player 2's view.
-- 0.2.2-dev21: the layers the game places over things in the world (speech, prompts, pawn icons, spell rings, the
-- wrestle guide; all from app.GUIBase.getScreenPos). getScreenPos works in a layout of player 1's CAMERA's shape: 1920 x
-- 1080 units, wider (a >= 16:9) or taller (a < 16:9) about the middle; the GUI is laid out for the whole screen's shape.
-- The earlier fix wrote the corrected place into the returned vec2, but sdk.to_valuetype copies it, so the game never
-- saw it: speech in four across sat at the Arisen's legs (bal9 / nat / view2 tests). Now the layer's View gets the size
-- of that camera layout: as in a game on a screen of player 1's shape, and round letters in every layout. Measured on
-- 32:9 in four across; the place of a wider View is (w - 1920) / 2 x the screen's extra width. Enemy bars (ui020601)
-- are placed by DPC (R.ebp) and stay with the HUD fit.
local WORLD = { ui020802 = true, ui020804 = true, ui021301 = true, ui022201 = true, ui022502 = true, ui022601 = true,
    ui022901 = true, ui023600 = true, ui070203 = true }
local WF = { orig = {}, next = 0, key = nil, half = nil, n = 0, scan_ms = 0 }
S.world_fit_state = WF
local function world_layout(a, full) -- the View's size and place, and half the visible width, for player 1's aspect
    local B = GD_B
    local wv, hv = 1920.0 * math.max(1.0, a / B), 1080.0 * math.max(1.0, B / a)
    local kx, ky = math.max(1.0, full / B), math.max(1.0, B / full)
    local w, h = wv / kx, hv / ky
    return w, h, (w - 1920.0) * 0.5 * kx, (h - 1080.0) * 0.5 * ky, wv * 0.5
end
local function world_restore()
    for a, o in pairs(WF.orig) do
        pcall(function() if sdk.is_managed_object(o.v) then gui_size(o.v, o.w, o.h); gui_move(o.v, o.px, o.py, o.pz) end end)
        WF.orig[a] = nil
    end
    WF.key, WF.half, WF.n = nil, nil, 0
end
local function world_fit(a, full, now)
    local on = cfg.hud_pos_fix ~= false and not S.menu_open and GUIFIT.mode ~= "stretch" and math.abs(a / full - 1.0) >= 0.02
    if not on then if WF.key then world_restore() end return end
    local key = string.format("%.4f %.4f", a, full)
    if key == WF.key and now < WF.next then return end
    if key ~= WF.key then world_restore(); WF.key = key end
    local w, h, px, py, half = world_layout(a, full)
    WF.half = half
    local t0 = os.clock()
    local scene = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"), sdk.find_type_definition("via.SceneManager"), "get_CurrentScene()")
    local arr = scene and scene:call("findComponents(System.Type)", sdk.typeof("via.gui.GUI"))
    if arr then
        for _, g in ipairs(elems(arr)) do
            if g and ((g:call("get_RenderOutputID") or 0) & 1) == 1 and WORLD[g:call("get_GameObject"):call("get_Name")] then
                local v = g:call("get_View")
                local ad = v and v:get_address()
                if ad and not WF.orig[ad] then
                    local z, q = v:call("get_ScreenSize"), v:call("get_Position")
                    WF.orig[ad] = { v = v:add_ref(), w = z.w, h = z.h, px = q.x, py = q.y, pz = q.z }
                    gui_size(v, w, h); gui_move(v, q.x + px, q.y + py, q.z)
                    WF.n = WF.n + 1
                end
            end
        end
    end
    WF.scan_ms = (os.clock() - t0) * 1000.0
    WF.next = now + (WF.scan_ms > 2.0 and 5.0 or 1.0)
end
-- 0.2.2-dev27 (reported with a screenshot: player 1's targeting ring wandered off the target): the two spell-ring layers (Mage /
-- Sorcerer ui020802, Magick Archer ui020804) are the only HUD layers whose View has GUIBuffer off (read live: 101 on, these
-- two, a 4096 mask and "Dummy" off). A buffered layer is drawn to the GUI buffer and fitted into player 1's part; these were
-- drawn straight over the whole screen: the ring stood at x 970 of 1920 (right, on the enemy) but was drawn at twice that
-- and twice as wide (picture of the same moment). So they go through the buffer too while the split is up.
local RING = { orig = {}, next = 0, n = 0, types = { "app.ui020802", "app.ui020804" } }
S.ring_state = RING
function RING.restore()
    for a, v in pairs(RING.orig) do
        pcall(function() if sdk.is_managed_object(v) then v:call("set_GUIBuffer", false) end end)
        RING.orig[a] = nil
    end
    RING.next = 0
end
function RING.fit(now)
    if cfg.ring_fit == false then if next(RING.orig) then RING.restore() end return end
    if now < RING.next then return end
    RING.next = now + 1.0
    local scene = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"), sdk.find_type_definition("via.SceneManager"), "get_CurrentScene()")
    if not scene then return end
    for _, tn in ipairs(RING.types) do
        local arr = scene:call("findComponents(System.Type)", sdk.typeof(tn))
        for _, c in ipairs(arr and elems(arr) or {}) do
            local g = c:call("get_GameObject"):call("getComponent(System.Type)", sdk.typeof("via.gui.GUI"))
            local v = g and g:call("get_View")
            if v and not v:call("get_GUIBuffer") and not (S.bowrings.e and S.bowrings.e.va == v:get_address()) then -- dev72: that player's now
                RING.orig[v:get_address()] = v:add_ref()
                v:call("set_GUIBuffer", true)
                RING.n = RING.n + 1
            end
        end
    end
end
-- 0.2.2-dev72 (reported: a Magick Archer played by player 2 had no target rings in their view): the Magick Archer's layer (app.ui020804: the aim ring, its charge, the marks on the targets, the rings and the
-- gauge of the great skill) follows the Arisen but is drawn in player 1's view. While player 2+ plays him it goes to their view:
--   drawn by it: RenderOutputID = that view's bit, not through the GUI buffer. Such a pass lays the layer over the whole screen
--     (seen with the minimap), so its root panel is scaled and moved until the layout's middle is the middle of their view;
--   fed by him: app.Player.drawReticle hands the layer the Player's lock-on and the main controller's camera (the marks keep that
--     camera to find their place: GUIBase.getScreenPos, 1080 units = the view's height, or 1920 = its width if narrower than
--     16:9). For that one call the Player has the lock-on his input processor uses, and the controller that view's camera.
-- A mark past the edge of their view is put out of sight (it would lie on another player's part). Afterwards the layer gets the
-- game's own values back (read live in solo: bit 1, no buffer, 1920 x 1080 at 0, 0, ResAdjustScale 2, root at 0, 0 scale 1), and
-- the fits for player 1's view find it as new. Switch bow_rings_own_view.

S.bowrings = { n = 0, err = 0, calls = 0 }
S.bowrings.native = function(e, id, sx, sy, px, py)
    if e.gui:call("get_RenderOutputID") ~= id then e.gui:call("set_RenderOutputID", id) end
    if e.view:call("get_GUIBuffer") then e.view:call("set_GUIBuffer", false) end
    if e.root:call("get_ResAdjustScale") ~= 2 then e.root:call("set_ResAdjustScale", 2) end
    local s, p = e.root:call("get_Scale"), e.root:call("get_Position")
    if math.abs(s.x - sx) + math.abs(s.y - sy) > 1e-4 then s.x, s.y = sx, sy; e.root:call("set_Scale", s) end
    if math.abs(p.x - px) + math.abs(p.y - py) > 1e-2 then p.x, p.y = px, py; e.root:call("set_Position", p) end
end
S.bowrings.disown = function(e) -- whatever player 1's fits did to the layer: undone, and forgotten by them
    local a = e.va
    gui_size(e.view, 1920.0, 1080.0); gui_move(e.view, 0.0, 0.0, 0.0)
    WF.orig[a], RING.orig[a], GUIFIT.orig[a] = nil, nil, nil
    STRETCH.done[a], STRETCH.tries[a], STRETCH.ra[e.root:get_address()] = nil, nil, nil
end
S.bowrings.restore = function()
    local B = S.bowrings
    local e = B.e
    if not e then return end
    B.e, B.who = nil, nil
    pcall(function()
        if not sdk.is_managed_object(e.ui) then return end
        B.native(e, 1, 1.0, 1.0, 0.0, 0.0)
        B.disown(e)
    end)
    WF.next, RING.next, GUIFIT.next = 0, 0, 0
end
S.bowrings.fit = function(cells, W, H)
    local B = S.bowrings
    local p, v, a
    if cfg.bow_rings_own_view ~= false and B.err < 20 and not S.menu_open and api and api.player_of then
        local cm = sdk.get_managed_singleton("app.CharacterManager")
        a = cm and cm:call("get_ManualPlayer")
        p = a and api.player_of(a)
        v = p and p >= 2 and V.ex[p] or nil
        if v and not (v.cam and cells[p] and tonumber(v.out_id) and v.out_id ~= 0 and v.out_id & 1 == 0) then v = nil end
        if v and a:call("get_Human"):call("get_JobContext"):get_field("CurrentJob") ~= 8 then v = nil end
    end
    if not v then B.restore(); return end
    local e = B.e
    if e and not sdk.is_managed_object(e.ui) then B.e, e = nil, nil end
    if not e then
        local ui = sdk.get_managed_singleton("app.GuiManager"):get_field("MagicBowReticle")
        local ring = ui and ui:get_field("PnlReticle")
        local root = ring and ring:call("get_Parent")
        if not root then return end
        local g = ui:call("get_GameObject"):call("getComponent(System.Type)", sdk.typeof("via.gui.GUI"))
        local vw = g:call("get_View")
        e = { ui = ui:add_ref(), ring = ring:add_ref(), root = root:add_ref(), gui = g:add_ref(), view = vw:add_ref(), va = vw:get_address(), marks = {} }
        local c = root:call("get_Child")
        for _ = 1, 64 do
            if not c then break end
            local nm = tostring(c:call("get_Name"))
            if nm:find("^Marker") or nm == "PNL_Maker" or nm == "PNL_SkillMarker" then e.marks[#e.marks + 1] = c:add_ref() end
            c = c:call("get_Next")
        end
        B.disown(e)
        B.e = e
        B.n = B.n + 1
    end
    local c = cells[p]
    local w, h = (c[3] - c[1]) * W, (c[4] - c[2]) * H
    local asp = w / h
    local k0 = math.min(W / 1920.0, H / 1080.0)            -- pixels a unit of the layout covers on the whole screen
    local k = asp >= GD_B and h / 1080.0 or w / 1920.0     -- and in that view
    e.hw, e.hh = w / k * 0.5, h / k * 0.5                  -- half the view, in units
    local s = k / k0
    local px = 960.0 + ((c[1] + c[3]) * 0.5 - 0.5) * W / k0 - 960.0 * s
    local py = 540.0 + ((c[2] + c[4]) * 0.5 - 0.5) * H / k0 - 540.0 * s
    -- checked by looking, as the minimap is: the widescreen adjustment sits between this position and the screen
    local key = string.format("%.4f %.1f %.1f", s, px, py)
    if e.key ~= key then e.key, e.ox, e.oy, e.tries, e.last, e.wait = key, 0.0, 0.0, 0, nil, 2 end
    B.native(e, v.out_id, s, s, px + e.ox, py + e.oy)
    if e.wait > 0 then e.wait = e.wait - 1
    elseif e.tries < 8 then
        local l = e.ring:call("get_Position")
        if math.abs(l.x - 960.0) < 0.5 and math.abs(l.y - 540.0) < 0.5 then
            local g = e.ring:call("get_GlobalPosition")
            local dx, dy = (c[1] + c[3]) * 960.0 - g.x, (c[2] + c[4]) * 540.0 - g.y
            e.off = math.max(math.abs(dx), math.abs(dy))
            if e.off > 0.5 then
                local rx, ry = 1920.0 * k0 / W, 1080.0 * k0 / H -- layout to screen, if the adjustment is about the middle
                local L = e.last
                if L then
                    if math.abs(L.sx) > 1 then local r = (g.x - L.gx) / L.sx; if r > 0.1 and r < 10 then rx = r end end
                    if math.abs(L.sy) > 1 then local r = (g.y - L.gy) / L.sy; if r > 0.1 and r < 10 then ry = r end end
                end
                e.last = { gx = g.x, gy = g.y, sx = dx / rx, sy = dy / ry }
                e.ox, e.oy, e.tries, e.wait = e.ox + dx / rx, e.oy + dy / ry, e.tries + 1, 2
            end
        end
    end
    B.who = { cam = v.cam, player = p, a = a }
end
-- the one call: his lock-on and that player's camera
S.bowrings.back = function()
    local B = S.bowrings
    local l = B.lent
    if not l then return end
    B.lent = nil
    pcall(function() l.mc:set_field("<Camera>k__BackingField", l.c0) end)
    if l.lk0 then pcall(function() l.pl:set_field("<LockOnCtrl>k__BackingField", l.lk0) end) end
end
S.bowrings.hook = function()
    local B = S.bowrings
    local function fail(e) B.err = B.err + 1; B.last_err = tostring(e) end
    local td = sdk.find_type_definition("app.Player")
    local m = td and td:get_method("drawReticle")
    if m then
        sdk.hook(m, function(args)
            if not (S.active and B.e and B.who) then return end
            B.back()
            local ok, err = pcall(function()
                local pl = sdk.to_managed_object(args[2])
                local cm = sdk.get_managed_singleton("app.CameraManager")
                local mc = cm and cm:get_field("_MainCameraControllers"):get_element(0)
                local c0, lk0 = mc and mc:get_field("<Camera>k__BackingField"), pl and pl:get_field("<LockOnCtrl>k__BackingField")
                if not (c0 and lk0) then return end
                local lk = B.who.a:call("get_InputProcessor"):get_field("Param"):get_field("LockOnCtrl")
                B.lent = { mc = mc, c0 = c0, pl = pl }
                mc:set_field("<Camera>k__BackingField", B.who.cam)
                if lk and lk:get_address() ~= lk0:get_address() then B.lent.lk0 = lk0; pl:set_field("<LockOnCtrl>k__BackingField", lk) end
                B.calls = B.calls + 1
            end)
            if not ok then B.back(); fail(err) end
        end, function(rv) B.back(); return rv end)
    end
    td = sdk.find_type_definition("app.ui020804")
    m = td and td:get_method("update")
    if m then
        sdk.hook(m, function() end, function(rv)
            local e = S.active and B.e
            if e and e.hw then
                local ok, err = pcall(function()
                    for _, q in ipairs(e.marks) do
                        if q:call("get_Visible") then
                            local p = q:call("get_Position")
                            if math.abs(p.x - 960.0) > e.hw or math.abs(p.y - 540.0) > e.hh then
                                p.x, p.y = -100000.0, -100000.0 -- the game writes it again every frame
                                q:call("set_Position", p)
                            end
                        end
                    end
                end)
                if not ok then fail(err) end
            end
            return rv
        end)
    end
end
S.bowrings.hook()
-- 0.2.2-dev31 (asked for: one minimap between views 1 and 2, in the middle in a grid, with the players' arrows in their colours): the minimap (app.ui020301) leaves player 1's part: its View is not drawn through the GUI buffer while split (so it
-- lies over the whole screen, as RING found for the spell rings), the fit above leaves it alone, and its root panel (PNL_All,
-- which the game finds once and never moves) is scaled and placed as one piece, so the arrow and the roads stay together. (The
-- fit moved each part and missed PNL_Arisen, player 1's arrow: nothing in it is off its origin. Read live: the map at 189,906,
-- the arrow still at 252,848.) Place: on the line between player 1's view and the next, at the bottom; in a grid or a top /
-- bottom split, the middle of the screen. The players' arrows take their colours (PNL_Arisen is player 1; the pawn icons by
-- CharaId); a player with no icon (player 2 on the Arisen) gets an arrow drawn here. Switch map_shared.


S.map = { n = 0, next = 0, tint = {}, masks = {}, center = 138 } -- center: the rim's radius in map units (MapOutRange)
S.map.restore = function()
    local M = S.map
    M.roads_off()
    for a, e in pairs(M.tint) do
        pcall(function() if sdk.is_managed_object(e.o) then local c = e.o:call("get_ColorScale"); c.x, c.y, c.z = e.x, e.y, e.z; e.o:call("set_ColorScale", c) end end)
        M.tint[a] = nil
    end
    for a, e in pairs(M.masks) do
        pcall(function() if sdk.is_managed_object(e.o) then e.o:call("set_MaskMode", e.was) end end)
        M.masks[a] = nil
    end
    local e = M.e
    M.e, M.next, M.place = nil, 0, nil
    if e then pcall(function()
        if not sdk.is_managed_object(e.root) then return end
        local p, s = e.root:call("get_Position"), e.root:call("get_Scale")
        p.x, p.y, s.x, s.y = e.px, e.py, e.sx, e.sy
        e.root:call("set_Position", p); e.root:call("set_Scale", s)
        if e.blur then e.blur:call("set_Visible", true) end
        if e.buf then e.view:call("set_GUIBuffer", true) end
        if e.id then e.gui:call("set_RenderOutputID", e.id) end
    end) end
end
-- 0.2.2-dev33 (reported with a screenshot: only the half of the minimap in player 1's view was drawn, cut at the line): a layer is
-- drawn by the views whose RenderOutputID bit it has (the minimap: 1, player 1's). It gets every shown view's bit, so each
-- draws the part that lies in it. Switch map_views; off: the whole map at the bottom left of player 1's view.
-- dev45 (reported: player 1's half of the minimap was darker): a view's pass lays the layer over the whole screen, and the views
-- drawn after it cover their own part. So with 1 + 4 player 1's half had it twice. Tried live: on 4 alone the whole map is there,
-- once, both halves alike. Player 1's bit is left out while another view has one.
S.views_for_test = V.ex
S.map.views = function(e)
    local want = e.id
    if cfg.map_views ~= false then
        local ex = 0
        for _, v in pairs(V.ex) do ex = ex | (tonumber(v.out_id) or 0) end
        if ex & ~1 ~= 0 then want = ex & ~1 end
    end
    if e.id_set ~= want then e.gui:call("set_RenderOutputID", want); e.id_set = want end
end
-- where it goes: the middle of the map as a share of the screen, and its size
S.map.spot = function(cells, name, W, H)
    local k = math.max(0.5, math.min(1.0, cfg.hud_size or 0.75))
    if cfg.map_views == false then -- the game's own place, in player 1's view (its size goes by the view's height)
        local c = cells[1]
        local f = k * (c[4] - c[2])
        local u = f * H / 1080
        return c[1] + 252 * u / W, c[4] - 232 * u / H, f
    end
    if name == "side" or name == "row3" or name == "row4" then
        local x = cells[1][3]
        if name == "row4" then x = 0.5 end
        return x, 1.0 - (1080 - 848) * k / 1080, k
    end
    return 0.5, 0.5, name == "stack" and k or k * 0.7
end
-- dev44 (asked for: the players' arrows easier to tell apart): the arrows have their
-- player's colour, but the game's arrow for a pawn is white, and so is player 2's colour by default. On the map a white player
-- gets gold, or the next colour here that no player has. Any other colour chosen for them is used as it is.
S.map.color = function(p)
    local function white(c) return (c & 0xFF) >= 0xE0 and ((c >> 8) & 0xFF) >= 0xE0 and ((c >> 16) & 0xFF) >= 0xE0 end
    local c = api.player_color(p)
    if not white(c) then return c end
    local used = {}
    for _, q in ipairs(api.players()) do
        if q.player ~= p then
            local o = api.player_color(q.player)
            if white(o) and q.player < p then o = S.map.color(q.player) end
            used[o & 0xFFFFFF] = true
        end
    end
    for _, k in ipairs({ 0x20B0FF, 0x50E050, 0xF050E0, 0x4040FF, 0xFFD040 }) do if not used[k] then return 0xFF000000 | k end end
    return c
end
S.map.tint_to = function(o, abgr)
    local M = S.map
    local a = o:get_address()
    local c = o:call("get_ColorScale")
    local e = M.tint[a]
    if not e then e = { o = o:add_ref(), x = c.x, y = c.y, z = c.z }; M.tint[a] = e end
    e.seen = M.frame
    local r, g, b = (abgr & 0xFF) / 255, ((abgr >> 8) & 0xFF) / 255, ((abgr >> 16) & 0xFF) / 255
    if math.abs(c.x - r) + math.abs(c.y - g) + math.abs(c.z - b) > 0.01 then c.x, c.y, c.z = r, g, b; o:call("set_ColorScale", c) end
end
-- 0.2.2-dev38: the blur behind the map (PNL_Bg / blr_Bg) samples the HUD picture. With the map out of that picture it drew a
-- solid black disc, and a blue bar right of player 1's arrow (seen live; with the blur hidden both are gone, icons stay).
S.map.part = function(n, ...)
    for _, nm in ipairs({ ... }) do
        n = n and n:call("get_Child")
        for _ = 1, 64 do
            if not n or n:call("get_Name") == nm then break end
            n = n:call("get_Next")
        end
    end
    return n
end
-- 0.2.2-dev39 (asked for: the other pawns on the minimap, played ones above all): a pawn's arrow is a via.gui.Material
-- under the round mask, and out of the HUD picture a masked Material is not drawn at all (the roads are lost the same way). So
-- the arrow's panel ignores the mask (MaskMode 3) while it lies inside the rim. The game does not hold it at the rim
-- (updatePawnIcon: only the mask hides a far pawn), so further out the mask is left on: the arrow is gone as in the base game,
-- and a player's is drawn by us at the rim. True when the game's arrow shows. Switch map_pawns.
S.map.unmask = function(pnl)
    local M = S.map
    local a, p = pnl:get_address(), pnl:call("get_Position")
    local e = M.masks[a]
    if not (M.e and M.e.buf) then return true end -- drawn through the HUD picture: the mask works
    local on = cfg.map_pawns ~= false and p.x * p.x + p.y * p.y <= M.center * M.center
    if on and not e then e = { o = pnl:add_ref(), was = pnl:call("get_MaskMode") }; M.masks[a] = e end
    if e then
        local want = on and 3 or e.was
        if pnl:call("get_MaskMode") ~= want then pnl:call("set_MaskMode", want) end
    end
    return on
end
-- 0.2.2-dev41: the roads. The game's tiles (GUIMapLoader.TexList, 3 x 3) are masked Materials, lost out of the HUD picture
-- like the arrows; with the mask off they cover half the screen. A masked Texture does draw, so the (up to 4) tiles that reach
-- inside the rim are shown in four pieces of the same layer that the game keeps as patterns and never shows: the tile's own
-- picture, its red channel as the alpha (seen live: the roads, cut to the round rim). Put under the icons. The game's
-- veil over unexplored land (tex_TraceMask) does not reach them. Switch map_roads.
S.map.slots = { { "PNL_CenterMask", "PNL_Map", "tex_mapIconBG" }, { "PNL_CenterMask", "PNL_Area", "tex_Area_00" },
    { "PNL_CenterMask", "PNL_Area", "tex_map01" }, { "PNL_CenterMask", "PNL_Npc", "tex_mapIconBG" } }
S.map.roads_off = function()
    local R = S.map.road
    S.map.road = nil
    if not R then return end
    for _, t in ipairs(R.t) do
        pcall(function() if sdk.is_managed_object(t.o) then
            t.o:call("set_Visible", t.vis); t.o:call("set_AssetType", t.at); t.o:call("set_AlphaChannelType", t.ac)
            t.o:call("set_ControlPoint", t.cp); t.o:call("set_UVType", t.uv)
            local r = t.o:call("get_Rotation"); r.z = t.rz; t.o:call("set_Rotation", r)
            local z, p = t.o:call("get_Size"), t.o:call("get_Position")
            z.w, z.h, p.x, p.y = t.w, t.h, t.x, t.y
            t.o:call("set_Size", z); t.o:call("set_Position", p)
        end end)
    end
    for _, t in ipairs(R.p) do pcall(function() if sdk.is_managed_object(t.o) then t.o:call("set_Priority", t.was) end end) end
    pcall(function() if R.area and sdk.is_managed_object(R.area) then R.area:call("set_Visible", false) end end)
end
S.map.roads = function(e)
    local M = S.map
    if cfg.map_roads == false or not e.buf then if M.road then M.roads_off() end return end
    local R = M.road
    if not R then
        local sp = M.part(e.root, "PNL_Map", "PNL_Main", "PNL_Split")
        local ar = M.part(e.root, "PNL_CenterMask", "PNL_Area")
        if not (sp and ar) then return end
        R = { t = {}, p = {}, split = sp:add_ref(), area = ar:add_ref(), n = 0 }
        for _, path in ipairs(M.slots) do
            local o = M.part(e.root, table.unpack(path))
            if o then
                local z, p = o:call("get_Size"), o:call("get_Position")
                R.t[#R.t + 1] = { o = o:add_ref(), vis = o:call("get_Visible"), at = o:call("get_AssetType"), ac = o:call("get_AlphaChannelType"),
                    cp = o:call("get_ControlPoint"), uv = o:call("get_UVType"), w = z.w, h = z.h, x = p.x, y = p.y, rz = o:call("get_Rotation").z }
                o:call("set_Visible", false)
            end
        end
        for nm, pr in pairs({ PNL_Map = 1, PNL_Map1 = 2 }) do
            local o = M.part(e.root, "PNL_CenterMask", nm)
            if o then R.p[#R.p + 1] = { o = o:add_ref(), was = o:call("get_Priority") }; o:call("set_Priority", pr) end
        end
        ar:call("set_Visible", true)
        M.road = R
    end
    local sp, sc = R.split:call("get_Position"), R.split:call("get_Scale")
    -- 0.2.4-dev2 (a report: turning the camera turned the minimap, which then showed only the icons, no land or roads): with the game's option to turn the
    -- map with the camera, PNL_Split is turned (read live: -65.4 degrees). A tile's corner is PNL_Split's place plus its turn of the
    -- scaled place, and the piece is turned the same (about its corner, ControlPoint 0). Unturned, every tile landed outside the rim.
    local rz = R.split:call("get_Rotation").z
    local ca, sa = math.cos(math.rad(rz)), math.sin(math.rad(rz))
    local lim, k = M.center * 1.15, 0
    local shown = R.split:call("get_Visible")
    local tl = shown and e.ui:get_field("MapLoader"):get_field("TexList") -- a List: not for elems()
    for i = 0, tl and tl:call("get_Count") - 1 or -1 do
        local ti = tl:call("get_Item", i)
        local m = ti and ti:call("get_Mat")
        if m and k < #R.t and ti:call("get_Visible") then
            local q, z = m:call("get_Position"), m:call("get_Size")
            local lx, ly, w, h = sc.x * q.x, sc.y * q.y, sc.x * z.w, sc.y * z.h
            local x, y = sp.x + lx * ca - ly * sa, sp.y + lx * sa + ly * ca
            -- the map's middle (0, 0) in the tile's own frame, then the nearest point of the tile to it: within the rim
            local u, v = -x * ca - y * sa, x * sa - y * ca
            local du, dv = u - math.max(0.0, math.min(w, u)), v - math.max(0.0, math.min(h, v))
            local tex = du * du + dv * dv < lim * lim and m:call("get_VariableTexture0")
            -- a tile with an explored-land mask of its own (caves) is left out: its hidden part would be given away
            if tex and not m:call("get_VariableTexture1") then
                k = k + 1
                local t = R.t[k]
                local o, path = t.o, tex:call("get_ResourcePath")
                if t.path ~= path then
                    t.path, R.n = path, R.n + 1
                    o:call("set_AssetType", 1); o:call("setTexture(via.render.TextureResourceHolder)", tex)
                    o:call("set_AlphaChannelType", 8); o:call("set_ControlPoint", 0); o:call("set_UVType", 1)
                    o:call("set_UVU", 0.0); o:call("set_UVV", 0.0); o:call("set_UVW", 1.0); o:call("set_UVH", 1.0)
                    local c = o:call("get_Color"); c:set_field("rgba", 0xE6FFFFFF); o:call("set_Color", c)
                end
                local s, p, r = o:call("get_Size"), o:call("get_Position"), o:call("get_Rotation")
                s.w, s.h, p.x, p.y, r.z = w, h, x, y, rz
                o:call("set_Size", s); o:call("set_Position", p); o:call("set_Rotation", r); o:call("set_Visible", true)
            end
        end
    end
    for i = k + 1, #R.t do R.t[i].o:call("set_Visible", false) end
    R.shown = k
end
S.map.fit = function(now, cells, name, W, H)
    local M = S.map
    if cfg.map_shared == false or not cfg.fit_hud or S.menu_open then if M.e then M.restore() end return end
    local e = M.e
    if e and not sdk.is_managed_object(e.ui) then M.e, M.tint, M.masks, M.road, e = nil, {}, {}, nil, nil end
    if not e then
        if now < M.next then return end
        M.next = now + 1.0
        local scene = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"), sdk.find_type_definition("via.SceneManager"), "get_CurrentScene()")
        local arr = scene and scene:call("findComponents(System.Type)", sdk.typeof("app.ui020301"))
        local u = arr and elems(arr)[1]
        local root, map = u and u:get_field("MapRoot"), u and u:get_field("Map")
        if not (root and map) then return end
        local g = u:call("get_GameObject"):call("getComponent(System.Type)", sdk.typeof("via.gui.GUI"))
        local v = g:call("get_View")
        local p, s = root:call("get_Position"), root:call("get_Scale")
        e = { ui = u:add_ref(), root = root:add_ref(), map = map:add_ref(), view = v:add_ref(), buf = v:call("get_GUIBuffer") == true,
            gui = g:add_ref(), id = 1, -- the game's own (read live); what is on it now may be ours
            px = p.x, py = p.y, sx = s.x, sy = s.y }
        M.e, M.place = e, nil
        if e.buf then
            v:call("set_GUIBuffer", false)
            pcall(function()
                local b = M.part(root, "PNL_Bg", "blr_Bg")
                if b and b:call("get_Visible") then e.blur = b:add_ref(); b:call("set_Visible", false) end
            end)
        end
        M.n = M.n + 1
    end
    local fx, fy, k = M.spot(cells, name, W, H)
    M.views(e)
    local key = string.format("%s %.3f %.3f %.3f %dx%d", name, fx, fy, k, W, H)
    if M.place ~= key then
        local s = e.root:call("get_Scale")
        s.x, s.y = e.sx * k, e.sy * k
        e.root:call("set_Scale", s)
        M.place, M.tries = key, 0
    end
    -- placed by looking: the game's own widescreen adjustment sits between this position and the screen, so the step is measured
    M.x, M.y, M.k, M.W, M.H = fx * W, fy * H, k, W, H
    if M.tries < 8 then
        local z = e.view:call("get_ScreenSize")
        local g = e.map:call("get_GlobalPosition")
        local dx, dy = fx * z.w - g.x, fy * z.h - g.y
        if math.abs(dx) > 0.3 or math.abs(dy) > 0.3 then
            M.tries = M.tries + 1
            local p = e.root:call("get_Position")
            local L = M.last
            if M.tries > 1 and L then
                if math.abs(L.sx) > 1 then local r = (g.x - L.gx) / L.sx; if r > 0.1 and r < 10 then M.rx = r end end
                if math.abs(L.sy) > 1 then local r = (g.y - L.gy) / L.sy; if r > 0.1 and r < 10 then M.ry = r end end
            end
            local sx, sy = dx / (M.rx or 1.0), dy / (M.ry or 1.0)
            M.last = { gx = g.x, gy = g.y, sx = sx, sy = sy }
            p.x, p.y = p.x + sx, p.y + sy
            e.root:call("set_Position", p)
        end
    end
    local okr, er = pcall(M.roads, e)
    if not okr then M.road_err = tostring(er) end
    -- the players' arrows
    M.frame = (M.frame or 0) + 1
    M.extra = nil
    if api and api.players and api.player_color then
        local by, done, pl = {}, {}, api.players()
        for _, q in ipairs(pl) do
            if q.chara then by[(q.chara:call("get_CharaID") or 0) & 0xFFFFFFFF] = q end
        end
        local me = e.ui:get_field("PlChara")
        local mine = me and by[(me:call("get_CharaID") or 0) & 0xFFFFFFFF]
        if mine then M.tint_to(e.ui:get_field("Arisen"), M.color(mine.player)); done[mine] = true end
        for _, ic in ipairs(elems(e.ui:get_field("PawnIconList"))) do
            local q = ic and by[(ic:get_field("CharaId") or 0) & 0xFFFFFFFF]
            local pnl = ic and ic:get_field("Pnl")
            local on = pnl and M.unmask(pnl) and pnl:call("get_Visible")
            if on and q and not done[q] then M.tint_to(pnl, M.color(q.player)); done[q] = true end
        end
        for _, q in pairs(by) do if not done[q] then M.extra = M.extra or {}; M.extra[#M.extra + 1] = q end end
    end
    for a, t in pairs(M.tint) do -- an icon no player has any more
        if t.seen ~= M.frame then
            pcall(function() if sdk.is_managed_object(t.o) then local c = t.o:call("get_ColorScale"); c.x, c.y, c.z = t.x, t.y, t.z; t.o:call("set_ColorScale", c) end end)
            M.tint[a] = nil
        end
    end
end
-- 0.2.4-dev1 (asked for 2026-12-17: the pawns' lines in the middle of the screen, not only in the Arisen's view): the layer of spoken lines
-- (app.ui021101: face, name and text) leaves player 1's part the way the minimap does: not through the GUI buffer, and on the other views'
-- output bits, so it lies once over the whole screen, laid out as the game does it in solo (bottom, centred). Runs before player 1's fits, which
-- leave a layer without bit 1 alone. Where the shared minimap sits on the bottom edge the lines go above it. Switch subs_shared.
S.subs = { n = 0, next = 0 }
S.subs.restore = function()
    local e = S.subs.e
    S.subs.e, S.subs.next = nil, 0
    if e then pcall(function()
        if not sdk.is_managed_object(e.ui) then return end
        if e.buf then e.view:call("set_GUIBuffer", true) end
        gui_move(e.view, e.px, e.py, e.pz)
        e.gui:call("set_RenderOutputID", e.id)
    end) end
end
S.subs.lift = function(name, W, H) -- how far up, in the layout's units (1080 = the screen's height, or 1920 = its width if narrower)
    if cfg.map_shared == false or cfg.map_views == false or not (name == "side" or name == "row3" or name == "row4") then return 0.0 end
    local m = S.map.e -- seen live: the game hides the minimap at times (DrawSelf false); then the lines stay where the game has them
    local okd, drawn = pcall(function() return sdk.is_managed_object(m.ui) and m.ui:call("get_GameObject"):call("get_DrawSelf") end)
    if not (okd and drawn) then return 0.0 end
    local k = math.max(0.5, math.min(1.0, cfg.hud_size or 0.75))
    local top, foot = 1.0 - 384 * k / 1080, 0.935 -- the map's rim with its N; the foot of a line of two rows (pictures, solo)
    return math.max(0.0, foot - top) * 1080.0 * math.max(1.0, (16.0 / 9.0) / (W / H))
end
S.subs.fit = function(now, name, W, H)
    local M = S.subs
    if cfg.subs_shared == false or not cfg.fit_hud or S.menu_open then if M.e then M.restore() end return end
    local e = M.e
    if e and not sdk.is_managed_object(e.ui) then M.e, e = nil, nil end
    if not e then
        if now < M.next then return end
        M.next = now + 1.0
        local scene = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"), sdk.find_type_definition("via.SceneManager"), "get_CurrentScene()")
        local arr = scene and scene:call("findComponents(System.Type)", sdk.typeof("app.ui021101"))
        local u = arr and elems(arr)[1]
        local g = u and u:call("get_GameObject"):call("getComponent(System.Type)", sdk.typeof("via.gui.GUI"))
        local v = g and g:call("get_View")
        if not v then return end
        local a = v:get_address()
        if STRETCH.done[a] or GUIFIT.orig[a] then gui_restore() end -- player 1's fit had it first: all of it back, and done again without this one
        local p = v:call("get_Position")
        e = { ui = u:add_ref(), gui = g:add_ref(), view = v:add_ref(), id = 1, buf = v:call("get_GUIBuffer") == true, px = p.x, py = p.y, pz = p.z }
        M.e, M.n = e, M.n + 1
    end
    local ex = 0
    for _, v in pairs(V.ex) do ex = ex | (tonumber(v.out_id) or 0) end
    ex = ex & ~1
    if ex == 0 then M.restore(); return end
    if e.gui:call("get_RenderOutputID") ~= ex then e.gui:call("set_RenderOutputID", ex) end
    if e.view:call("get_GUIBuffer") then e.view:call("set_GUIBuffer", false) end
    local y = e.py - M.lift(name, W, H)
    if math.abs(e.view:call("get_Position").y - y) > 0.05 then gui_move(e.view, e.px, y, e.pz) end
end
-- 0.2.2-dev35 (reported: the line between the views ran across the minimap): the part of a
-- line between the views that the shown minimap covers, as from, to in pixels (its rim, and the N and icons that sit on it).
-- vertical: a line at x = at; otherwise at y = at. Nil when the map is not on that line.
S.map.gap = function(vertical, at)
    local M = S.map
    local e = M.e
    if not (e and M.x) or cfg.map_views == false or not sdk.is_managed_object(e.ui) then return nil end
    if e.ui:call("get_GameObject"):call("get_DrawSelf") == false then return nil end
    local rad = M.center * 1.2 * M.k * math.min(M.W / 1920, M.H / 1080)
    local off, mid = at - (vertical and M.x or M.y), vertical and M.y or M.x
    if math.abs(off) >= rad then return nil end
    local half = math.sqrt(rad * rad - off * off)
    return mid - half, mid + half
end
-- dev47 (reported: a player's arrow turned a brighter gold far away): our arrow was the bare colour, solid
-- and thinner. The game's arrow has the same colour as a linear tint and is see-through. Measured on a picture of it: gold
-- 178,155,85 over the dark ground. So the colour goes from linear to sRGB, at 65%, and the shape is the game's.
S.map.ink = function(abgr)
    local out = 0xA6000000
    for i = 0, 16, 8 do
        local v = ((abgr >> i) & 0xFF) / 255
        v = v <= 0.0031308 and v * 12.92 or 1.055 * v ^ (1 / 2.4) - 0.055
        out = out | (math.floor(v * 255 + 0.5) << i)
    end
    return out
end
-- dev48 (asked for: a player off the map should clearly read as a bookmark):
-- past the rim a player is a pin with their name in it. dev51 (asked for: it should show which way they are, to find the way back): the pin sits at the rim on their side, and its point turns with them, as an arrow inside does:
-- pointing to the middle of the map = walking back to player 1. dev64 (asked for: the bookmark at the very edge of the minimap): it hangs on the outside of the rim, a tab, past the quest marks (they are centred
-- on the rim); dev48 had it 16 units inside, where it read as a place on the map. x, y: the rim; ox, oy: from the middle to it; dx, dy: their facing.


S.map.pin = function(x, y, ox, oy, dx, dy, u, player)
    local r, reach = 9 * u, 17 * u
    local cx, cy = x + ox * 10 * u, y + oy * 10 * u
    local rim, ink = math.max(1.0, 1.3 * u), 0xFF000000 | (S.map.ink(S.map.color(player)) & 0xFFFFFF)
    for i = 1, 2 do
        local g, c = i == 1 and rim or 0, i == 1 and 0xFF0A0908 or ink
        local w, tip = (r + g) * 0.86, reach + g * 1.6
        draw.filled_circle(cx, cy, r + g, c, 24)
        draw.filled_quad(cx + dx * tip, cy + dy * tip, cx + dx * r * 0.5 - dy * w, cy + dy * r * 0.5 + dx * w, cx, cy, cx + dx * r * 0.5 + dy * w, cy + dy * r * 0.5 - dx * w, c)
    end
    if api.text then local px = 10.5 * u; api.text("P" .. player, cx, cy - px * 0.55, px, 0.5, 0xFF0A0908) end
end
-- an arrow for a player the minimap has no icon for, at their place on it (a pin at the rim when further off)
S.map.draw = function()
    local M = S.map
    local e = M.e
    if not (S.active and e and M.extra and sdk.is_managed_object(e.ui)) or S.menu_open then return end
    if e.ui:call("get_GameObject"):call("get_DrawSelf") == false then return end
    local u = M.k * math.min(M.W / 1920, M.H / 1080) -- screen pixels per map unit
    for _, q in ipairs(M.extra) do
        local t = q.chara:call("get_GameObject"):call("get_Transform")
        -- dev43: get_UniversalPosition is a via.Position (doubles). Handed over as it is, getIconPos read its bytes as floats
        -- and gave a wild place, another one every frame. Copied into a vec3 it gives the game's own icon place (seen live).
        local p2 = t:call("get_UniversalPosition")
        local at = ValueType.new(sdk.find_type_definition("via.vec3"))
        at.x, at.y, at.z = p2.x, p2.y, p2.z
        local ip = e.ui:call("getIconPos(via.vec3)", at)
        local d = math.sqrt(ip.x * ip.x + ip.y * ip.y)
        local lim = d > M.center and M.center / d or 1.0
        local x, y = M.x + ip.x * lim * u, M.y + ip.y * lim * u
        local f = t:call("get_AxisZ")
        local to = ValueType.new(sdk.find_type_definition("via.vec3"))
        to.x, to.y, to.z = p2.x + f.x * 10, p2.y, p2.z + f.z * 10
        local i2 = e.ui:call("getIconPos(via.vec3)", to) -- ten metres ahead on the map: the way they face
        local fx, fy = i2.x - ip.x, i2.y - ip.y
        local fl = math.sqrt(fx * fx + fy * fy)
        if fl < 1e-3 then fx, fy = 0, 1 else fx, fy = fx / fl, fy / fl end
        if d > M.center then M.pin(x, y, ip.x / d, ip.y / d, fx, fy, u, q.player); goto next_player end
        local tip, back, side, notch = 9 * u, 8 * u, 10 * u, 5 * u
        draw.filled_quad(x + fx * tip, y + fy * tip, x - fx * back - fy * side, y - fy * back + fx * side, x - fx * notch, y - fy * notch,
            x - fx * back + fy * side, y - fy * back - fx * side, M.ink(M.color(q.player)))
        ::next_player::
    end
end
re.on_frame(function() local ok, er = pcall(S.map.draw); if not ok then S.map.err = "draw: " .. tostring(er) end end)
-- 0.2.2-dev53 (asked for: other players and pawns on the big map): the game's big map (app.ui040205) has an arrow for the
-- Arisen only. updateArisen puts it at getIconPos of their universal place, so the others go through the same call and are drawn
-- here: players as an arrow in their colour with "P2", pawns nobody plays as a smaller pale one with their name. Panel units to the
-- screen: read live on 32:9, x is halved and starts at 480 of 1920, so the step is measured on two of the game's own panels.
S.big = { next = 0, n = 0 }
-- 0.2.2-dev59 (asked for: see-through arrows, so they can overlap and still be seen):
-- every arrow is at its own exact place (dev56 moved one aside where another stood), see-through as on the minimap. The
-- map is pale, so the colour stays full (the minimap's lighter tone washes out on it), and every arrow has a thin solid rim, drawn
-- after all the colours, so each shape can be told in a heap. rim: draw that instead.
S.big.arrow = function(x, y, dx, dy, u, col, rim)
    local tip, back, side, notch = 13 * u, 10 * u, 10 * u, 5 * u
    local q = { x + dx * tip, y + dy * tip, x - dx * back - dy * side, y - dy * back + dx * side, x - dx * notch, y - dy * notch,
        x - dx * back + dy * side, y - dy * back - dx * side }
    if not rim then draw.filled_quad(q[1], q[2], q[3], q[4], q[5], q[6], q[7], q[8], 0xA6000000 | (col & 0xFFFFFF)); return end
    for w = 0, math.max(1, math.floor(1.4 * u + 0.5)) - 1 do -- lines are a pixel wide: a few, each a little further in
        local k = 1 - w / tip
        local function at(n) return x + (q[n] - x) * k, y + (q[n + 1] - y) * k end
        for n = 1, 7, 2 do
            local ax, ay = at(n)
            local bx, by = at(n == 7 and 1 or n + 2)
            draw.line(ax, ay, bx, by, 0xFF0A0908)
        end
    end
end
S.big.draw = function(now)
    local B = S.big
    B.n = 0
    if not (cfg.enabled and cfg.map_big ~= false and S.menu_open and api and api.party and api.player_color) then B.ui = nil; return end
    if #api.players() < 2 then B.ui = nil; return end -- dev62: co-op only, solo keeps the game's own map
    if B.ui and not sdk.is_managed_object(B.ui) then B.ui = nil end
    if not B.ui then
        if now < B.next then return end
        B.next = now + 0.25
        local scene = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"), sdk.find_type_definition("via.SceneManager"), "get_CurrentScene()")
        local arr = scene and scene:call("findComponents(System.Type)", sdk.typeof("app.ui040205"))
        local u = arr and elems(arr)[1]
        if not u then return end
        B.ui = u:add_ref()
    end
    local ui = B.ui
    local flow = ui:get_field("FlowNow") -- 3 the world, 5 a town or dungeon, 6 to 19 the lists and questions over them; the rest fades
    if flow < 3 or flow == 4 or flow > 19 or ui:call("get_GameObject"):call("get_DrawSelf") == false then return end
    local me, tex, map = ui:get_field("PnlArisen"), ui:get_field("TexArisen"), ui:get_field("PnlMapTex")
    if not (me and tex and map) or not tex:call("get_Visible") then return end -- hidden as the game hides the Arisen's (weather)
    local all = me:call("get_Parent")
    local o, kx, ky = all:call("get_GlobalPosition"), nil, nil
    local ap = me:call("get_Position")
    for _, p in ipairs({ map, me }) do
        local at, g = p:call("get_Position"), p:call("get_GlobalPosition")
        if not kx and math.abs(at.x) > 50 then kx = (g.x - o.x) / at.x end
        if not ky and math.abs(at.y) > 50 then ky = (g.y - o.y) / at.y end
    end
    if not (kx and ky) then return end
    if not B.view then B.view = ui:call("get_GameObject"):call("getComponent(System.Type)", sdk.typeof("via.gui.GUI")):call("get_View"):call("get_ScreenSize") end
    local ds = imgui.get_display_size()
    local sx, sy = ds.x / B.view.w, ds.y / B.view.h
    local u = ds.y / 1080
    local detail, list = ui:get_field("IsDetailMap") == true, ui:get_field("PnlList")
    list = list and list:call("get_Visible")
    local vt = sdk.find_type_definition("via.vec3")
    local function place(p) -- panel units, and where that is on the screen
        local q = ui:call("getIconPos(via.vec3)", p)
        return (o.x + q.x * kx) * sx, (o.y + q.y * ky) * sy, q.x
    end
    local cm = sdk.get_managed_singleton("app.CharacterManager")
    local ar = cm and cm:call("get_ManualPlayer")
    local seen, marks = { [ar and ar:get_address() or 0] = true }, {}
    local here = { { (o.x + ap.x * kx) * sx, (o.y + ap.y * ky) * sy } } -- the Arisen's own arrow
    local function add(ch, name, col)
        if not ch or not sdk.is_managed_object(ch) or seen[ch:get_address()] then return end
        seen[ch:get_address()] = true
        local t = ch:call("get_GameObject"):call("get_Transform")
        local w, f = t:call("get_UniversalPosition"), t:call("get_AxisZ")
        local at, to = ValueType.new(vt), ValueType.new(vt)
        at.x, at.y, at.z = w.x, w.y, w.z
        to.x, to.y, to.z = w.x + f.x * 100, w.y, w.z + f.z * 100
        if detail and not ui:call("isInDispRange(via.vec3)", at) then return end -- not on this town's or dungeon's map
        local x, y, lx = place(at)
        if x < 0 or y < 0 or x > ds.x or y > ds.y or (list and lx > 0 and lx < 700) then return end
        local tx, ty = place(to)
        local dx, dy = tx - x, ty - y
        local l = math.sqrt(dx * dx + dy * dy)
        if l < 1e-3 then dx, dy = 0, -1 else dx, dy = dx / l, dy / l end
        marks[#marks + 1] = { x = x, y = y, dx = dx, dy = dy, name = name, col = col }
    end
    local pl = api.players()
    for _, q in ipairs(pl) do add(q.chara, "P" .. q.player, 0xFF000000 | (S.map.color(q.player) & 0xFFFFFF)) end
    for _, e in ipairs(api.party()) do add(e.chara, e.name, nil) end
    local drawn = {}
    for _, k in ipairs(marks) do -- players first; a pawn beside somebody gets nothing, on a map of the whole land they are all in one place
        local free = true
        if not k.col then
            for _, h in ipairs(here) do if (h[1] - k.x) ^ 2 + (h[2] - k.y) ^ 2 < (20 * u) ^ 2 then free = nil end end
        end
        if free then
            S.big.arrow(k.x, k.y, k.dx, k.dy, (k.col and 1.0 or 0.75) * u, k.col or 0xFFD8DCE0)
            here[#here + 1] = { k.x, k.y }
            drawn[#drawn + 1] = k
            B.n = B.n + 1
        end
    end
    for _, k in ipairs(drawn) do S.big.arrow(k.x, k.y, k.dx, k.dy, (k.col and 1.0 or 0.75) * u, k.col or 0xFFD8DCE0, true) end
    local took = {}
    for _, k in ipairs(drawn) do -- the names once every arrow has its place: right of it, or around it where that is free
        local px = (k.col and 20 or 15) * u
        if api.text and k.name then
            local w, best, bx, by = #k.name * 0.58 * px, 1e9, nil, nil
            for _, c in ipairs({ { 16 * u, -px * 0.5 }, { -16 * u - w, -px * 0.5 }, { -w * 0.5, -16 * u - px }, { -w * 0.5, 16 * u }, { 14 * u, -px * 1.4 }, { 14 * u, px * 0.4 }, { -14 * u - w, -px * 1.4 }, { -14 * u - w, px * 0.4 } }) do
                local x, y, hits = k.x + c[1], k.y + c[2], 0
                for _, h in ipairs(here) do
                    if (h[1] ~= k.x or h[2] ~= k.y) and h[1] > x - 11 * u and h[1] < x + w + 11 * u and h[2] > y - 11 * u and h[2] < y + px + 11 * u then hits = hits + 1 end
                end
                for _, t in ipairs(took) do if x < t[1] + t[3] and t[1] < x + w and y < t[2] + t[4] and t[2] < y + px then hits = hits + 1 end end
                if hits < best then best, bx, by = hits, x, y end
            end
            took[#took + 1] = { bx, by, w, px }
            api.text(k.name, bx, by, px, 0, k.col or 0xFFE8ECF0)
        end
    end
end
re.on_frame(function() local ok, er = pcall(S.big.draw, os.clock()); if not ok then S.big.err = tostring(er) end end)
-- 0.2.2-dev28 (reported: player 2's pickup message lay across the whole screen): the message's dark band
-- is made to run off the right edge of the screen. In player 1's part that edge is the edge of the GUI buffer, and its
-- last column is repeated over the rest of the screen (measured: the same half darkness over all of player 2's view). Read
-- live, two layers reach past x 1920: the item messages (ui023301) and the experience line (ui021501). While the split is
-- up their backgrounds end just inside. Looked at only while such a layer is drawn. Switch hud_edge.
-- dev42 (reported: player 1's pickups still ran over the split line): dev28 took the pieces as centred on their position.
local EDGE = { orig = {}, gui = {}, next = 0, n = 0, limit = 1916.0, types = { "app.ui023301", "app.ui021501" },
    kinds = { Scale9Grid = true, Texture = true, Circle = true, Rect = true } }
S.edge_state = EDGE
function EDGE.put(o, w, h, x)
    local z = ValueType.new(SIZE_T); z.w = w; z.h = h
    o:call("set_Size", z)
    local p = o:call("get_Position"); p.x = x; o:call("set_Position", p)
end
function EDGE.restore()
    for a, e in pairs(EDGE.orig) do
        pcall(function() if sdk.is_managed_object(e.o) then EDGE.put(e.o, e.w, e.h, e.x) end end)
        EDGE.orig[a] = nil
    end
    EDGE.gui, EDGE.next = {}, 0
end
function EDGE.walk(c, d, k)
    local ch = c:call("get_Child")
    while ch do
        local tn = ch:get_type_definition():get_name()
        if tn == "Panel" then
            if d < 8 and ch:call("get_Visible") == true then EDGE.walk(ch, d + 1, k * ch:call("get_Scale").x) end
        elseif EDGE.kinds[tn] then
            -- from the game's own size and place every time (the messages slide), so a piece grows back as it moves in
            local a, z, px = ch:get_address(), ch:call("get_Size"), ch:call("get_Position").x
            local e = EDGE.orig[a]
            if e and (math.abs(z.w - e.sw) > 0.5 or math.abs(px - e.sx) > 0.5) then e.w, e.h, e.x = z.w, z.h, px end -- the game's
            local w0, x0 = e and e.w or z.w, e and e.x or px
            local gx = ch:call("get_GlobalPosition").x + (x0 - px) * k
            local nw, nx = w0, x0
            -- dev42: where it lies goes by its control point (0 left, 1 middle, 2 right): these pieces hang on their RIGHT
            -- edge. A negative width is the mirrored piece: the soft end that runs on past that edge, off the screen.
            local col = (tonumber(ch:call("get_ControlPoint")) or 5) & 3
            local a1 = gx - col * 0.5 * w0 * k
            local lo, hi = math.min(a1, a1 + w0 * k), math.max(a1, a1 + w0 * k)
            if k > 0.01 and hi > EDGE.limit + 0.5 then
                if w0 < 0 or EDGE.limit - lo < 0.25 * (hi - lo) then -- little or none of it is in view: clear of the edge
                    if lo < 1960 then nx = x0 + (1960 + (hi - lo) - lo) / k end
                else
                    nw = (EDGE.limit - lo) / k
                    nx = x0 + (lo + col * 0.5 * nw * k - gx) / k
                end
            end
            if math.abs(nw - z.w) > 0.5 or math.abs(nx - px) > 0.5 then
                if not e then e = { o = ch:add_ref(), w = w0, h = z.h, x = x0 }; EDGE.orig[a] = e end
                e.sw, e.sx = nw, nx
                EDGE.put(ch, e.sw, z.h, nx)
                EDGE.n = EDGE.n + 1
            end
        end
        ch = ch:call("get_Next")
    end
end
function EDGE.fit(now)
    if cfg.hud_edge == false or (GUIFIT.mode ~= "stretch" and GUIFIT.mode ~= "narrow") then if next(EDGE.orig) then EDGE.restore() end return end
    if now >= EDGE.next then
        EDGE.next = now + 2.0
        EDGE.gui = {}
        local scene = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"), sdk.find_type_definition("via.SceneManager"), "get_CurrentScene()")
        for _, tn in ipairs(scene and EDGE.types or {}) do
            local arr = scene:call("findComponents(System.Type)", sdk.typeof(tn))
            for _, c in ipairs(arr and elems(arr) or {}) do
                local go = c:call("get_GameObject")
                local g = go:call("getComponent(System.Type)", sdk.typeof("via.gui.GUI"))
                if g then EDGE.gui[#EDGE.gui + 1] = { go = go:add_ref(), g = g:add_ref() } end
            end
        end
    end
    for _, e in ipairs(EDGE.gui) do
        if sdk.is_managed_object(e.g) and e.go:call("get_DrawSelf") == true then EDGE.walk(e.g:call("get_View"), 1, 1.0) end
    end
end
-- 0.2.2-dev55 (reported: player 1's HUD shrank too much with three views side by side): three across on 32:9 his view is
-- narrower than 16:9, so it had dev21's height fit: the HUD at the view's share of the screen's width, a third, half the size of
-- players 2 and 3's own. Now such a view has the stretch fit too ("narrow"). The 1920 x 1080 layout filled over it is drawn narrow,
-- so a piece is scaled less across than down, which makes it round again: a = the view's aspect, sy = sx x a / (16 / 9).
-- The size is hud_size of the view's height as in the 16:9 view, but never wider than fits: sx 0.975 at most, where the game's own
-- layout still has room beside itself (1.3 pixels a unit three across on 7680 x 2160, the size of players 2 and 3's palettes there).
-- What the game places over things in the world keeps world_fit, as with the height fit, and the enemy bars (ui020601) the
-- canvas DPC places them on (R.ebp works with any height), at this same size.
function STRETCH.scales(a, k) -- across, and down / across
    if a >= GD_B - 0.03 then return k, 1.0 end
    return math.min(k * GD_B / a, math.max(k, 0.975)), a / GD_B
end
local function gui_fit(r, now, screen_aspect)
    -- dev22 (reported: it changed the pause menu too): menus draw full screen, so nothing is fitted while one is open
    if not cfg.fit_hud or S.menu_open or math.abs(r - 1.0) < 0.02 or r > 1.0 then if next(GUIFIT.orig) or GUIFIT.mode then gui_restore() end return end
    -- 0.2.2-dev15: player 1's view has the HUD's own shape (16:9): the stretch fit, sized by hud_size
    local pa = S.p1_aspect or 0
    local want = (cfg.hud_stretch ~= false and math.abs(pa - GD_B) < 0.03) and "stretch"
        or (cfg.hud_stretch ~= false and cfg.hud_narrow ~= false and pa > 0.1 and pa < GD_B) and "narrow" or "height"
    if want ~= GUIFIT.mode then gui_restore(); GUIFIT.mode = want; GUIFIT.next = 0 end
    if want ~= "height" then
        local k, yr = STRETCH.scales(want == "narrow" and pa or GD_B, math.max(0.5, math.min(1.0, cfg.hud_size or 0.75)))
        if STRETCH.size and (math.abs(STRETCH.size - k) > 1e-3 or math.abs((STRETCH.yr or 1.0) - yr) > 1e-3) then gui_restore(); GUIFIT.mode = want; GUIFIT.next = 0 end
        STRETCH.size, STRETCH.yr = k, yr
        -- 0.2.2-dev16 (reported: player 1's spell ring as a Mage crossed into the other view; its x came out
        -- twice what it should, as if laid out over the whole output): the spell-ring layer (ui020802) adds a panel per
        -- target as he chants, after the scan below handled the layer, so those panels kept FitSmallRatioAxis. Its few
        -- panels are walked again every frame (only ResAdjustScale 2 -> 1; nothing scaled); new ones counted in ring_fix.
        local rv = STRETCH.ring
        if rv then
            local okv = pcall(function()
                if not sdk.is_managed_object(rv.v) then STRETCH.ring = nil; return end
                local n0 = STRETCH.n_ra
                stretch_walk(rv.v, 0, k, rv.w, rv.h, false, false)
                if STRETCH.n_ra > n0 then STRETCH.ring_fix = (STRETCH.ring_fix or 0) + (STRETCH.n_ra - n0) end
            end)
            if not okv then STRETCH.ring = nil end
        end
        do local oks, es = pcall(STRETCH.serif_sync); if not oks then GUIFIT.err = tostring(es) end end
        do local okg, eg = pcall(gauge_hold); if not okg then GUIFIT.err = tostring(eg) end end
        if now < GUIFIT.next then return end
        local t0 = os.clock()
        STRETCH.hold_all()
        local scene = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"), sdk.find_type_definition("via.SceneManager"), "get_CurrentScene()")
        local arr = scene and scene:call("findComponents(System.Type)", sdk.typeof("via.gui.GUI"))
        if arr then
            for _, g in ipairs(elems(arr)) do
                if g and ((g:call("get_RenderOutputID") or 0) & 1) == 1 then
                    local v = g:call("get_View")
                    local a = v and v:get_address()
                    if a and not STRETCH.done[a] then
                        local z = v:call("get_ScreenSize")
                        if z and z.w > 0 and z.h > 0 and z.w < 4000 then -- not the 4096 mask
                            local nm = g:call("get_GameObject"):call("get_Name")
                            if nm == "ui020802" then STRETCH.ring = { v = v:add_ref(), w = z.w, h = z.h } end
                            if nm == "ui021101" then STRETCH.serif = v:add_ref() end
                            STRETCH.now = nm
                            if nm == "ui020301" and cfg.map_shared ~= false then nm = nil; STRETCH.done[a] = true end -- dev31: S.map's
                            if want == "narrow" and nm then
                                if WORLD[nm] then -- world_fit's (with its switch off: left as the game has them)
                                    STRETCH.ring = nm ~= "ui020802" and STRETCH.ring or nil
                                    nm = nil; STRETCH.done[a] = true
                                elseif nm == "ui020601" then
                                    local q, hh = v:call("get_Position"), z.h / (k * yr)
                                    GUIFIT.orig[a] = { v = v:add_ref(), w = z.w, h = z.h, px = q.x, py = q.y, pz = q.z }
                                    gui_size(v, z.w, hh); gui_move(v, q.x, q.y + (hh - z.h), q.z)
                                    nm = nil; STRETCH.done[a] = true
                                end
                            end
                            local ok, all = true, true
                            if nm then ok, all = pcall(stretch_walk, v, 0, k, z.w, z.h, not STRETCH_SKIP[nm], false) end
                            STRETCH.now = nil
                            -- a piece with nothing laid out yet is tried again, three scans at most (each walk costs)
                            STRETCH.tries[a] = (STRETCH.tries[a] or 0) + 1
                            if (ok and all) or STRETCH.tries[a] >= 3 then STRETCH.done[a] = true end
                        else
                            STRETCH.done[a] = true
                        end
                    end
                end
            end
        end
        GUIFIT.scan_ms = (os.clock() - t0) * 1000.0
        GUIFIT.next = now + (GUIFIT.scan_ms > 2.0 and 5.0 or 1.0)
        return
    end
    local changed = math.abs(r - GUIFIT.r) > 1e-3
    if not changed and now < GUIFIT.next then return end
    GUIFIT.r = r
    local t0 = os.clock()
    local scene = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"), sdk.find_type_definition("via.SceneManager"), "get_CurrentScene()")
    local arr = scene and scene:call("findComponents(System.Type)", sdk.typeof("via.gui.GUI"))
    if arr then
        for _, g in ipairs(elems(arr)) do
            if g and ((g:call("get_RenderOutputID") or 0) & 1) == 1 then -- dev21: as in the try that looked right (1 and 1 + 4)
                local nm = g:call("get_GameObject"):call("get_Name")
                local v = not (cfg.hud_pos_fix ~= false and WORLD[nm]) and not (nm == "ui020301" and cfg.map_shared ~= false) and g:call("get_View") or nil
                if v then
                    local a = v:get_address()
                    local o = GUIFIT.orig[a]
                    if not o then
                        local z = v:call("get_ScreenSize")
                        local q = v:call("get_Position")
                        o = { v = v:add_ref(), w = z.w, h = z.h, px = q.x, py = q.y, pz = q.z, set = nil }
                        GUIFIT.orig[a] = o
                    end
                    -- dev21 (the try that came close: the shape right, then the place right, only small): width as is, height / r, moved down by the extra height. Changing the width too
                    -- (dev14 / 16 / 18) scattered the parts, so it stays.

                    local key = string.format("%.4f", r)
                    if o.set ~= key then
                        local hh = o.h / r
                        gui_size(v, o.w, hh)
                        gui_move(v, o.px, o.py + (hh - o.h), o.pz)
                        o.set = key
                    end
                end
            end
        end
    end
    GUIFIT.scan_ms = (os.clock() - t0) * 1000.0
    if GUIFIT.scan_ms > 2.0 then GUIFIT.every = 5.0 end
    GUIFIT.next = now + GUIFIT.every
end
S.gui_fit_state = GUIFIT

-- 0.2.2-dev37 (reported: the shadows on rocks in player 2's view still changed as player 1 turned). The game
-- keeps one grid of outdoor light probes (bounced sunlight, via.render.LightRenderer, 4 clip levels) for the main camera.
-- After a few seconds with one view on screen, the split coming back leaves part of it wrong: the rock beside player 2 went
-- up to a quarter darker when player 1 turned round. Measured live 2026-12-12: split off 3 s and on brought it back 3 of 3
-- times; changing the number of levels (or the resolution) for a moment makes the engine build the grid again, and then it
-- stays the same at every angle. So: once, half a second after the split comes up, and put back 3 frames later.
local LIGHT = { was = false, due = nil, old = nil, left = 0, n = 0 }
LIGHT.get = function() return sdk.find_type_definition("via.render.LightRenderer"):get_method("get_OutdoorLightProbeClipmapNum"):call(nil) end
LIGHT.set = function(v) sdk.find_type_definition("via.render.LightRenderer"):get_method("set_OutdoorLightProbeClipmapNum"):call(nil, v) end
-- 0.2.2-dev40 (reported with two pictures: player 1's rocks still changed brightness as player 2 turned; the rock went 94 -> 60, the
-- grass and the character stayed): building the grid again once is not enough. Measured 2026-12-12 with the fault present: with
-- the point clouds (via.render.GIPointCloud, the bounced sunlight) kept out of the grid the rock stays at 88 to 90 whichever way
-- player 1 looks (71 -> 53 with them in). So they stay out while the split is up, and each gets its own values back after. The
-- map streams them in and out, so they are looked up again all the time. Switch light_steady; off: the rebuild above.
LIGHT.clouds, LIGHT.look = {}, 0
LIGHT.find = function()
    local scene = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"), sdk.find_type_definition("via.SceneManager"), "get_CurrentScene()")
    local arr = scene and scene:call("findComponents(System.Type)", sdk.typeof("via.render.GIPointCloud"))
    return arr and elems(arr) or {}
end
LIGHT.keep_out = function(t)
    -- dev49: every frame (0.05 ms measured), not every 3 s: a cloud that streamed in lit the grid until the next look, and
    -- both views went bright, then dark
    LIGHT.look = t
    for _, c in ipairs(LIGHT.find()) do
        local a = c:get_address()
        local e = LIGHT.clouds[a]
        -- in the grid although known: a new one at an old one's address
        if not e or c:call("get_ContributeOutdoorLightProbe") then
            LIGHT.clouds[a] = { o = c:add_ref(), own = c:call("get_OverwriteContributeOutdoorLightProbe"), on = c:call("get_ContributeOutdoorLightProbe") }
            c:call("set_OverwriteContributeOutdoorLightProbe", true)
            c:call("set_ContributeOutdoorLightProbe", false)
        end
        LIGHT.clouds[a].seen = t
    end
    -- streamed out. Not at the first miss: the search comes back empty now and then (seen live), and a cloud forgotten and
    -- found again would have our "off" written down as its own value
    for a, e in pairs(LIGHT.clouds) do if t - e.seen > 2.0 then LIGHT.clouds[a] = nil end end
end
LIGHT.let_in = function()
    for a, e in pairs(LIGHT.clouds) do
        pcall(function()
            if not sdk.is_managed_object(e.o) then return end
            e.o:call("set_ContributeOutdoorLightProbe", e.on)
            e.o:call("set_OverwriteContributeOutdoorLightProbe", e.own)
        end)
        LIGHT.clouds[a] = nil
    end
    LIGHT.look = 0
end
LIGHT.restore = function()
    LIGHT.let_in()
    if LIGHT.old then local v = LIGHT.old; LIGHT.old = nil; LIGHT.set(v) end
    LIGHT.was, LIGHT.due = false, nil
end
LIGHT.step = function(t)
    if LIGHT.old then
        LIGHT.left = LIGHT.left - 1
        if LIGHT.left <= 0 then local v = LIGHT.old; LIGHT.old = nil; LIGHT.set(v) end
        return
    end
    if cfg.light_steady ~= false then LIGHT.was, LIGHT.due = false, nil; LIGHT.keep_out(t); return end
    if next(LIGHT.clouds) then LIGHT.let_in() end
    if cfg.light_grid == false then LIGHT.was = false; return end
    if not LIGHT.was then LIGHT.was, LIGHT.due = true, t + 0.5 end
    if LIGHT.due and t >= LIGHT.due then
        LIGHT.due = nil
        local v = LIGHT.get()
        if type(v) ~= "number" or v < 1 then return end
        LIGHT.old, LIGHT.left, LIGHT.n = v, 3, LIGHT.n + 1
        LIGHT.set(v > 1 and v - 1 or 2)
    end
end
S.light = LIGHT

local function stop(why)
    S.relay = nil
    pcall(LIGHT.restore)
    S.bowrings.restore()
    pcall(gui_restore); pcall(world_restore); pcall(RING.restore); pcall(S.map.restore); pcall(S.subs.restore)
    pcall(fade_restore)
    local was = S.active or next(V.ex) ~= nil
    S.active = false
    st.why_off = why
    for key in pairs(V.ex) do put_away(key, V.main) end
    guard.live = nil
    pcall(restore_shadows)
    pcall(sunlight.restore)
    single_view()
    for _, c in pairs(cams) do c.need_init = true end
    if was then st.stops = st.stops + 1; log("one view again (" .. tostring(why) .. ")") end
end
S.stop = stop

local function suspend(why)
    S.relay = nil
    pcall(LIGHT.restore)
    pcall(fade_restore)
    S.bowrings.restore()
    pcall(gui_restore); pcall(world_restore); pcall(RING.restore); pcall(S.map.restore); pcall(S.subs.restore)
    if S.active then
        S.active = false
        for _, v in pairs(V.ex) do show_view(v, false) end
        single_view()
        for _, c in pairs(cams) do c.need_init = true end
    end
    st.suspended_by = why
    S.resync_why = why
end

-- ---------------------------------------------------------------------------------------------------------------
-- DPC
-- ---------------------------------------------------------------------------------------------------------------
local function chara_addr(ch) local ok, a = pcall(ch.get_address, ch); return ok and a or nil end

local function turn_for(ch)
    if not (S.active and api) then return nil end
    local p = api.player_of and api.player_of(ch)
    if not p or p < 2 then return nil end
    local c = cams[p]
    if not (c and V.ex[p]) then return nil end
    st.turns = st.turns + 1
    -- 0.2.3: the turn stays within half a circle, however often this player went round (a facing far past 360 spins the body for good)
    local t = (c.yaw - clock.p1_yaw) * (cfg.turn_flip and -1 or 1)
    return (t + math.pi) % (2 * math.pi) - math.pi
end
-- player 2+'s view (V.ex[p]: its camera and transform) for a character, or nil
local function view_for(ch)
    if not (S.active and api and ch) then return nil end
    local p = api.player_of and api.player_of(ch)
    if not p or p < 2 then return nil end
    return V.ex[p]
end

-- every player's view, for DPC's bars and cards: pixels, pose, field of view
local function view_list()
    return S.active and S.view_list_cache or nil
end

local function setup(a)
    if not (a.has and a.has("views")) then
        st.why_off = "needs Direct Pawn Control 0.9.177-dev37 or later (API 1.3)"
        log(st.why_off)
        return
    end
    api = a
    S.api = a
    -- 0.2.1-dev2: with DPC 0.9.179-dev27+ the camera angle every input processor reads is turned for that
    -- character's player (below), so DPC leaves sticks going into a processor unturned
    S.proc_on = (a.has and a.has("proc_angles")) and true or false
    a.set_view_turn(turn_for, { mod = "DPC Split Screen", active = function() return S.active end,
        processor_angles = S.proc_on })
    if a.set_view_list then a.set_view_list(view_list, { mod = "DPC Split Screen" }) end
    if a.set_regroup then a.set_regroup(S.keep.ask) end -- 0.2.2-dev58
    a.on("world_loading", function() S.world_loading = true end, { mod = "DPC Split Screen" })
    a.on("world_back", function() S.world_loading = false end, { mod = "DPC Split Screen" })
    a.on("coop_stop", function() for _, c in pairs(cams) do c.need_init = true end end, { mod = "DPC Split Screen" })
    log("connected to Direct Pawn Control " .. tostring(a.dpc_version))
end

-- player 1's movement keeps reading the main camera's angle (guitarguy1104: a second camera can take it over)
-- 0.2.1-dev2 (reported 2026-12-01: in split screen player 1's sticks turned player 2's chants): every input processor
-- reads its character's camera angle through app.PlayerInputProcessorDetail.getCameraAngleRad (stick heading in
-- calcInputAngleRad, the chant facing in updateInputAngle, processAimAction, processJump; decompile, 6 callers, all
-- inside app.PlayerInputProcessor.update, which runs from Character.update / DPC's own calls on the main thread). While
-- a processor of player 2+'s character runs, the angle is that player's view: the main angle plus turn_for (the same
-- turn DPC used to put on their sticks).
local proc = { ch = nil, n = 0, skips = 0 }
S.proc = proc
local function wrap_rad(a) return (a + math.pi) % (2 * math.pi) - math.pi end
-- 0.2.1-dev3 (found in a release check: player 2's chant still turned with player 1's right stick, his body
-- snapped toward player 1's camera when the chant started, a gold ring sometimes lay on the ground): the angle above
-- was not all a processor takes from the camera. Decompile: the lock-on that picks a spell's target and aim point
-- (LockOnController.findTargetBasedOnCamera / checkTargetBasedOnCamera / isInRangeBasedOnCameraAxis / isInView,
-- reached from PlayerInputProcessorDetail.updateLockOn, requestLocomotion, processCustomSkill and processNormalAttack,
-- all inside app.PlayerInputProcessor.update) uses app.CameraManager._MainCameraControllers[0], whose get_Position /
-- get_Rotation / get_AxisZ read its _Transform (+0x1b0) and whose screen checks use its <Camera> (+0x120): player 1's
-- view. While a processor of player 2+'s character runs, those two fields point at that player's view camera and its
-- transform, and are put back in the post-hook (and at the start of the next split update if a post-hook was missed).
-- Checked live while paused: swapped, the controller's yaw read player 2's view (152.2, the same as main + turn);
-- restored, 62.7 again.
local swap = { n = 0, restores = 0, on = false, mc = nil, t0 = nil, c0 = nil }
local view_of_player = view_for
S.swap = swap
local function main_ctrl()
    local cm = sdk.get_managed_singleton("app.CameraManager")
    local arr = cm and cm:get_field("_MainCameraControllers")
    if not arr or arr:get_size() < 1 then return nil end
    return arr:get_element(0)
end
local function swap_restore()
    if not swap.on then return end
    swap.on = false
    pcall(function()
        swap.mc:set_field("_Transform", swap.t0)
        swap.mc:set_field("<Camera>k__BackingField", swap.c0)
    end)
    swap.restores = swap.restores + 1
    swap.mc, swap.t0, swap.c0 = nil, nil, nil
end
S.swap_restore = swap_restore
local function swap_to(ch)
    if swap.on or not cfg.proc_view_swap then return false end
    local v = view_of_player and view_of_player(ch)
    if not (v and v.t and v.cam) then return false end
    local mc = main_ctrl()
    if not mc then return false end
    local t0, c0 = mc:get_field("_Transform"), mc:get_field("<Camera>k__BackingField")
    if not (t0 and c0) then return false end
    swap.mc, swap.t0, swap.c0, swap.on = mc, t0, c0, true
    mc:set_field("_Transform", v.t)
    mc:set_field("<Camera>k__BackingField", v.cam)
    swap.n = swap.n + 1
    return true
end
local function bow_now() return S.bowswap ~= nil and S.bowswap.on == true end
S.swap_to = swap_to -- DPC 0.9.180-dev18: its lock-on rebuild for players 2-4 casting (R.lkv)
-- 0.2.1-dev4 (live test 2026-12-01, split_chant_ab / split_chant_bisect_b / split_chant_aimfix_b): with the swap above,
-- player 2's pawns chanted along player 2's view (A, C: 0 degrees off while player 1's camera turned), but the Arisen
-- played by player 2 (B) still turned with player 1's camera. Bisected live: his facing changes inside app.Player.update.
-- Decompile (0x4b0fd6f..0x4b10226): while he prepares a spell, Player.update takes CameraManager.getCameraForAim (the
-- main camera's current controller's joint, not the controller's _Transform, so the swap does not reach it), puts an
-- aim point 5 m past him along that camera's ray into <AimTargetUniversalPosition> (+0x7e0 has-value byte, +0x7e8 x/y/z
-- doubles, universal coordinates) and sets TargetAngleCtrl.Front.AngleDeg to atan2 toward it. Measured live: his
-- facing equalled that angle every frame; the distance past him was 5.0.
-- Now, after Player.update, when the game aimed him this frame (his facing equals the angle to its point) and he is
-- player 2+'s: the same point is rebuilt on that player's view (the distance past him taken from the game's own point)
-- and written into the aim point and the facing. Live A/B: off, he followed player 1's camera through a 180 degree turn;
-- on, he stayed on player 2's view (4 = 4) all the way.
local aimfix = { n = 0, skips = 0, err = 0 }
S.aimfix = aimfix
local function hyaw(x, z) return math.deg(math.atan(x, z)) end
local function wrapd(a) return (a + 180.0) % 360.0 - 180.0 end
local function arisen_aim_fix()
    if not (S.active and cfg.arisen_aim_own_view ~= false) or swap.on then return end
    if S.bowswap and S.bowswap.on then aimfix.bow = (aimfix.bow or 0) + 1; return end -- dev71: the game aimed by his own view already
    local cm = sdk.get_managed_singleton("app.CharacterManager")
    local a = cm and cm:call("get_ManualPlayer")
    local v = a and view_of_player(a)
    if not (v and v.t) then return end
    if a:read_byte(0x7e0) == 0 then return end
    local tac = a:get_field("<TargetAngleCtrl>k__BackingField")
    local front = tac and tac:get_field("Front")
    if not front then return end
    local fdeg = front:get_field("<AngleDeg>k__BackingField")
    local tr = a:call("get_Transform")
    local cl, cu = tr:call("get_Position"), tr:call("get_UniversalPosition")
    if not (fdeg and cl and cu) then return end
    local ox, oy, oz = cu.x - cl.x, cu.y - cl.y, cu.z - cl.z
    local ax, ay, az = a:read_double(0x7e8) - ox, a:read_double(0x7f0) - oy, a:read_double(0x7f8) - oz
    if math.abs(wrapd(hyaw(ax - cl.x, az - cl.z) - fdeg)) > 1.0 then aimfix.skips = aimfix.skips + 1; return end
    local mc = main_ctrl()
    if not mc then return end
    local t0 = mc:get_field("_Transform")
    -- the game's ray (the main camera) and the player's view, both through the controller's own getters
    local mp, mf = mc:call("get_Position"), mc:call("get_AxisZ")
    mc:set_field("_Transform", v.t)
    local okv, vp, vf = pcall(function() return mc:call("get_Position"), mc:call("get_AxisZ") end)
    mc:set_field("_Transform", t0)
    if not (okv and vp and vf and mp and mf) then return end
    local K = ((ax - mp.x) * mf.x + (ay - mp.y) * mf.y + (az - mp.z) * mf.z) - ((cl.x - mp.x) * mf.x + (cl.y - mp.y) * mf.y + (cl.z - mp.z) * mf.z)
    local d2 = (cl.x - vp.x) * vf.x + (cl.y - vp.y) * vf.y + (cl.z - vp.z) * vf.z + K
    local nx, ny, nz = vp.x + vf.x * d2, vp.y + vf.y * d2, vp.z + vf.z * d2
    a:write_double(0x7e8, nx + ox); a:write_double(0x7f0, ny + oy); a:write_double(0x7f8, nz + oz)
    front:set_field("<AngleDeg>k__BackingField", hyaw(nx - cl.x, nz - cl.z))
    aimfix.n = aimfix.n + 1
end
do
    local td = sdk.find_type_definition("app.Player")
    local m = td and td:get_method("update")
    if m then
        sdk.hook(m, function(args) end, function(rv)
            if S.active then
                local ok = pcall(arisen_aim_fix)
                if not ok then aimfix.err = aimfix.err + 1 end
            end
            return rv
        end)
    end
end
do
    local td = sdk.find_type_definition("app.PlayerInputProcessor")
    local m = td and td:get_method("update")
    if m then
        sdk.hook(m, function(args)
            local stg = thread.get_hook_storage()
            stg.ss_prev, stg.ss_set = proc.ch, true
            proc.ch = nil
            if S.fxswap and S.fxswap.on then -- 0.2.1-dev5: player 1's processor sees player 1's camera
                pcall(function()
                    local pip = sdk.to_managed_object(args[2])
                    local ch = pip and (pip:get_field("<Chara>k__BackingField") or pip:call("get_Chara"))
                    local p = ch and api and api.player_of and api.player_of(ch)
                    if p == nil or p < 2 then
                        S.fxswap.mc:set_field("<Camera>k__BackingField", S.fxswap.c0)
                        stg.ss_fx_p1 = true
                        S.fxswap.p1 = S.fxswap.p1 + 1
                    end
                end)
            end
            if bow_now() then -- 0.2.2-dev73: every other processor sees the game's own camera
                S.bowswap.restore(); stg.ss_bow = true
            end
            if S.active and S.proc_on then
                local ok, ch = pcall(function()
                    local pip = sdk.to_managed_object(args[2])
                    return pip and (pip:get_field("<Chara>k__BackingField") or pip:call("get_Chara"))
                end)
                if ok then proc.ch = ch end
                if ok and ch then
                    local oks, did = pcall(swap_to, ch)
                    if oks and did then stg.ss_swap = true elseif not oks then swap_restore(); st.errors = st.errors + 1 end
                end
            end
        end, function(rv)
            local stg = thread.get_hook_storage()
            if stg.ss_swap then stg.ss_swap = nil; swap_restore() end
            if stg.ss_bow then
                stg.ss_bow = nil
                pcall(function() local v = S.bowswap.view(); if v then S.bowswap.put(v) end end)
            end
            if stg.ss_fx_p1 then
                stg.ss_fx_p1 = nil
                if S.fxswap.on then pcall(function() S.fxswap.mc:set_field("<Camera>k__BackingField", S.fxswap.cam) end) end
            end
            if stg.ss_set then proc.ch, stg.ss_prev, stg.ss_set = stg.ss_prev, nil, nil end
            return rv
        end)
    end
end
-- 0.2.1-dev5 (reported: in split screen the glow around an Arisen played by player 2 was turned by player 1's right stick). Decompile: the chant effect (HumanPrepareSpell.generateEffect / updateEffect, placed by
-- getSpellEffectOffset, 0x987a30) takes its axes, for the manual player, from CameraManager._MainCameraControllers[0]
-- .<Camera> (+0x120): player 1's view. That runs in the spell's behaviour-tree action, which must not be hooked from Lua.
-- So, while the Arisen played by player 2+ is in a spell (EachTempStatus bit 36 or 37, now or last frame), the
-- controller's <Camera> points at that player's view camera from before the behaviour update (UpdateBehavior) until
-- before LateUpdateBehavior, where it is put back. Player 1's character's processor runs with the original camera.
-- Switch: arisen_effect_own_view.

local fx = { n = 0, restores = 0, p1 = 0, on = false, mc = nil, c0 = nil, cam = nil }
S.fxswap = fx
local function fx_restore()
    if not fx.on then return end
    fx.on = false
    pcall(function() fx.mc:set_field("<Camera>k__BackingField", fx.c0) end)
    fx.restores = fx.restores + 1
    fx.mc, fx.c0, fx.cam = nil, nil, nil
end
local function in_spell(ch)
    local ts = ch:get_field("<EachTempStatus>k__BackingField")
    if not ts then return false end
    local d, pd = ts:get_field("Data") or 0, ts:get_field("PrevData") or 0
    local m = (1 << 36) | (1 << 37)
    return ((d | pd) & m) ~= 0
end
re.on_pre_application_entry("UpdateBehavior", function()
    fx_restore()
    if not (S.active and cfg.arisen_effect_own_view ~= false) then return end
    local ok, err = pcall(function()
        local cm = sdk.get_managed_singleton("app.CharacterManager")
        local a = cm and cm:call("get_ManualPlayer")
        local v = a and view_of_player(a)
        if not (v and v.cam) or not in_spell(a) then return end
        local mc = main_ctrl()
        local c0 = mc and mc:get_field("<Camera>k__BackingField")
        if not c0 then return end
        fx.mc, fx.c0, fx.cam, fx.on = mc, c0, v.cam, true
        mc:set_field("<Camera>k__BackingField", v.cam)
        fx.n = fx.n + 1
    end)
    if not ok then fx_restore(); st.errors = st.errors + 1 end
end)
re.on_pre_application_entry("LateUpdateBehavior", fx_restore)
-- 0.2.2-dev71 (reported: the Magick Archer Arisen's shots went sideways when player 2 played him). DD2.exe: JobArcherArrowShooter.calcTarget (every bow
-- shot, Archer and Magick Archer, and the Spearhand's throw) aims the manual player's shot along CameraManager
-- .getCurrentCameraForAim: the main controller's current camera controller, its <Camera> and its _Position. Two Magick Archer
-- spells take getCameraForAim, the same <Camera>. All of it is player 1's view, so player 2's Arisen shot along that. The
-- shots are made in behaviour-tree actions (worker threads: no Lua there), so, as for the chant effect above, those two
-- fields are player 2+'s view from before UpdateBehavior until before LateUpdateBehavior, only while he is in a bow action
-- (or was in the last second). The camera controllers move in lateUpdate, after they are put back. Switch: arisen_bow_own_view.
-- 0.2.2-dev73: DD2.exe searched for every reader of CameraManager (517 methods). His other
-- skills aim the same way, some through other fields: the controller's _Transform (MainCameraController.get_AxisZ: Meteor Shot's
-- arrows, the thrown hookshot, throw and Heavy Rain aim lines) and <Camera> (is the target on screen: the Spearhand's and the
-- Thief's pulls, the Mage's Spell Break area), and the current controller's <Transform> (the Spearhand's far throw). So the whole
-- set is swapped, and for more of his actions; the parts that run in the late update are hooked one by one (bow.around).
local bow = { n = 0, restores = 0, err = 0, on = false, t = -100, late = {} }
S.bowswap = bow
bow.restore = function()
    if not bow.on then return end
    bow.on = false
    pcall(function() bow.cc:set_field("<Camera>k__BackingField", bow.c0) end)
    pcall(function() bow.cc:set_field("_Position", bow.p0) end)
    pcall(function() bow.cc:set_field("<Transform>k__BackingField", bow.ct0) end)
    pcall(function() bow.mc:set_field("_Transform", bow.mt0) end)
    pcall(function() bow.mc:set_field("<Camera>k__BackingField", bow.mc0) end)
    bow.restores = bow.restores + 1
    bow.cc, bow.c0, bow.p0, bow.ct0, bow.mc, bow.mt0, bow.mc0 = nil, nil, nil, nil, nil, nil, nil
end
bow.put = function(v)
    if bow.on or swap.on then return false end
    local mc = main_ctrl()
    local cc = mc and mc:get_field("_CurrentCameraController")
    local c0, p0 = cc and cc:get_field("<Camera>k__BackingField"), cc and cc:get_field("_Position")
    local mt0, mc0 = mc and mc:get_field("_Transform"), mc and mc:get_field("<Camera>k__BackingField")
    local ct0 = cc and cc:get_field("<Transform>k__BackingField")
    local p = v.t:call("get_Position")
    if not (c0 and p0 and p and mt0 and mc0) then return false end
    if S.fxswap and S.fxswap.on then mc0 = S.fxswap.c0 end -- the chant effect's swap has it already: the game's own is what goes back
    bow.cc, bow.c0, bow.p0, bow.ct0, bow.mc, bow.mt0, bow.mc0 = cc, c0, Vector3f.new(p0.x, p0.y, p0.z), ct0, mc, mt0, mc0
    bow.on = true
    cc:set_field("<Camera>k__BackingField", v.cam)
    cc:set_field("_Position", Vector3f.new(p.x, p.y, p.z))
    if ct0 then cc:set_field("<Transform>k__BackingField", v.t) end
    mc:set_field("_Transform", v.t)
    mc:set_field("<Camera>k__BackingField", v.cam)
    return true
end
bow.view = function(any) -- player 2+'s view while they play the Arisen (any: whatever the arrows' switch says)
    if not (S.active and (any or cfg.arisen_bow_own_view ~= false)) or bow.err >= 50 then return nil end
    local cm = sdk.get_managed_singleton("app.CharacterManager")
    local a = cm and cm:call("get_ManualPlayer")
    local v = a and view_of_player(a)
    if v and v.cam and v.t then return v, a end
end
bow.fail = function(e) bow.err = bow.err + 1; bow.last_err = tostring(e) end
bow.busy = function(ch) -- in a bow action, on either layer
    local am = ch:call("get_ActionManager")
    local fsm = am and am:get_field("Fsm")
    if not fsm then return false end
    for l = 0, 1 do
        local n = tostring(fsm:call("getCurrentNodeName(System.UInt32)", l) or "")
        if n:find("Job08", 1, true) or n:find("Job02", 1, true) or n:find("Gungnir", 1, true)
            or n:find("Job07", 1, true) or n:find("Job04", 1, true) or n:find("HookShot", 1, true) then return true end
    end
    return false
end
re.on_pre_application_entry("UpdateBehavior", function()
    bow.restore()
    bow.tid = thread.get_id and thread.get_id() or nil
    local ok, err = pcall(function()
        local v, a = bow.view()
        if not v then return end
        local now = os.clock()
        if bow.busy(a) then bow.t = now elseif now - bow.t > 1.0 then return end
        if bow.put(v) then bow.n = bow.n + 1 end
    end)
    if not ok then bow.restore(); bow.fail(err) end
end)
re.on_pre_application_entry("LateUpdateBehavior", bow.restore)
-- one method of his that runs in the late update, with that player's view around it (main thread only). mine(this, view, him):
-- false when the call is not his.
bow.around = function(tn, mn, mine, any)
    local td = sdk.find_type_definition(tn)
    local m = td and td:get_method(mn)
    local k = mn
    bow.late[k] = m and 0 or -1
    if not m then return end
    sdk.hook(m, function(args)
        if not S.active or bow.on then return end
        if bow.tid and thread.get_id() ~= bow.tid then bow.off_thread = (bow.off_thread or 0) + 1; return end
        local ok, err = pcall(function()
            local v, a = bow.view(any)
            if not v or (mine and not mine(sdk.to_managed_object(args[2]), v, a)) then return end
            if bow.put(v) then thread.get_hook_storage().ss_bow = true; bow.late[k] = bow.late[k] + 1 end
        end)
        if not ok then bow.restore(); bow.fail(err) end
    end, function(rv)
        local stg = thread.get_hook_storage()
        if stg.ss_bow then stg.ss_bow = nil; bow.restore() end
        return rv
    end)
end
-- 0.2.2-dev74: the aimed guided lance (Job08 FlameLance).
-- DD2.exe: FlameLanceController.setupCamera -> FollowCameraController.startRequest puts the MAIN camera behind the lance (request 1,
-- then 2 behind the burst) and Job08ShellAdditionalFlameLance.updateMoveVector steers it by the main controller's UserInput: all
-- player 1's. With the Arisen played by player 2+ that request is kept from the main camera, and that player's own view does what
-- the follow camera does, from the same request data (read live): behind the lance by _PosOffset, turned with it and banked into the
-- turn through the game's dampers, in over 50 frames and back over 20. The steering is the game's own method, called here on the main
-- thread with that player's stick and gyro in UserInput for just that call (the shell's own update runs on worker threads: no Lua
-- there); IsControllFinish keeps the game's call off. As in solo it steers once the view has arrived. Switch: arisen_lance_own_view.
local lance = { n = 0, steers = 0, err = 0 }
S.lance = lance
lance.fail = function(e) lance.err = lance.err + 1; lance.last_err = tostring(e) end
lance.lerp = function(a, b, k) -- poses: { pos, rot }
    local p, q, d = {}, {}, 0.0
    for i = 1, 3 do p[i] = a.pos[i] + (b.pos[i] - a.pos[i]) * k end
    for i = 1, 4 do d = d + a.rot[i] * b.rot[i] end
    local l = 0.0
    for i = 1, 4 do q[i] = a.rot[i] * (1.0 - k) + (d < 0 and -b.rot[i] or b.rot[i]) * k; l = l + q[i] * q[i] end
    l = math.sqrt(l)
    for i = 1, 4 do q[i] = q[i] / l end
    return { pos = p, rot = q }
end
lance.data = function(fc, id)
    local D = fc:get_field("_Setting"):get_field("_Datas")
    for i = 0, D:get_size() - 1 do
        local d = D:get_element(i)
        if d and d:get_field("_RequestID") == id then
            local function frames(n) local x = d:get_field(n); return x and x:get_field("_SwitchInterpFrame") or 0.0 end
            local function dp(n) local x = d:get_field(n); return x and x:get_field("_DampingRate") or 0.8875, x and x:get_field("_DampingTime") or 30.0 end
            local pog, off = d:get_field("_PogOffset"), d:get_field("_PosOffset")
            local r = { id = id, pog = { pog.x, pog.y, pog.z }, off = { off.x, off.y, off.z }, fov = d:get_field("_Fov"),
                first = frames("_StartSwitchInterpParam"), last = frames("_EndSwitchInterpParam"),
                turn = d:get_field("_DampingRotation") == true, bank = d:get_field("_DampingRoll") == true }
            r.rot_k, r.rot_f = dp("_DampingRotationParam")
            r.roll_k, r.roll_f = dp("_DampingRollParam")
            return r
        end
    end
end
lance.let = function(o) if o and o.go then pcall(function() o.go:release() end); o.go = nil end end -- the hook's add_ref
lance.stop = function() -- back to that player's own view
    local q = lance.q
    if not q then return end
    lance.q = nil
    lance.let(q)
    if q.pose then lance.back = { p = q.p, from = q.pose, fov = q.fov_now, t = 0.0, dur = math.max(1.0, q.D.last) / 60.0 } end
end
-- main thread, before the behaviours: what the request hook left, whose view it is, and the steering
re.on_pre_application_entry("UpdateBehavior", function()
    lance.p = nil
    local function off() lance.take = false; lance.let(lance.req); lance.let(lance.q); lance.req, lance.q, lance.back = nil, nil, nil end
    if not (S.active and cfg.arisen_lance_own_view ~= false) or lance.err >= 50 then off(); return end
    local ok, err = pcall(function()
        local v, a = bow.view()
        if not v then off(); return end
        for p = 2, 4 do if V.ex[p] == v then lance.p = p end end
        lance.take = lance.p ~= nil -- read by the hook
        local mc = main_ctrl()
        local r = lance.req
        if r then
            lance.req = nil
            local fc = mc:get_field("<CameraControllers>k__BackingField"):call("get_Item", 9)
            local D = lance.p and sdk.is_managed_object(r.go) and lance.data(fc, r.id)
            if D then
                local old = lance.q
                local q = { p = lance.p, D = D, go = r.go, tr = r.go:call("get_Transform"), t = 0.0, fc = fc, from = old and old.pose, fov_from = old and old.fov_now }
                if r.id == 1 then
                    lance.shell_t = lance.shell_t or sdk.typeof("app.Job08ShellAdditionalFlameLance")
                    q.shell = r.go:call("getComponent(System.Type)", lance.shell_t)
                end
                if old then q.yaw, q.pitch, q.roll = old.yaw, old.pitch, old.roll end
                lance.let(old)
                lance.q, lance.back = q, nil
                lance.n = lance.n + 1
            else lance.let(r) end
        end
        local q = lance.q
        if not q then return end
        local fl = a:call("get_Human"):call("get_Job08ActionCtrl"):call("get_FlameLanceController")
        if not fl:get_field("IsSetCamera") or q.t > 20.0 then lance.stop(); return end
        local sh = q.shell
        if not sh then return end
        if not sdk.is_managed_object(sh) or not sh:call("get_Valid") then q.shell = nil; return end
        sh:set_field("IsControllFinish", true)
        if not q.arrived or not sh:get_field("MainCamera") or not sh:get_field("FollowCamera") then return end
        if sh:get_field("<DetailParam>k__BackingField"):get_field("IsAim") ~= true then return end
        local ui = mc:get_field("<UserInput>k__BackingField")
        if not ui then return end
        local x = api.view_axes and api.view_axes(q.p) or {}
        local rx, ry = x.rx or 0.0, x.ry or 0.0
        if math.abs(rx) < 0.12 then rx = 0.0 end
        if math.abs(ry) < 0.12 then ry = 0.0 end
        local gy, gp
        if cfg.gyro_own_view ~= false and api.gyro then gy, gp = api.gyro(q.p) end
        -- the follow camera's limits (its onStart sets them; it never starts here)
        q.fc:get_field("_PitchMin"):write_float(0x14, -82.5); q.fc:get_field("_PitchMax"):write_float(0x14, 82.5)
        q.fc:set_field("_YawMin", -3.1414185); q.fc:set_field("_YawMax", 3.1414185)
        -- UserInput: <AxisR> +0x10, gyro +0x40, IsMouseMovedInFrame +0xdd (the mouse is player 1's)
        local keep = { ui:read_float(0x10), ui:read_float(0x14), ui:read_float(0x40), ui:read_float(0x44), ui:read_byte(0xdd) }
        ui:write_float(0x10, rx); ui:write_float(0x14, ry)
        ui:write_float(0x40, gy or 0.0); ui:write_float(0x44, -(gp or 0.0))
        ui:write_byte(0xdd, 0)
        local oks, es = pcall(sh.call, sh, "updateMoveVector")
        ui:write_float(0x10, keep[1]); ui:write_float(0x14, keep[2]); ui:write_float(0x40, keep[3]); ui:write_float(0x44, keep[4])
        ui:write_byte(0xdd, keep[5])
        if not oks then error(es, 0) end
        lance.steers = lance.steers + 1
    end)
    if not ok then lance.fail(err); off() end
end)
do
    local td = sdk.find_type_definition("app.FollowCameraController")
    local m = td and td:get_method("startRequest")
    if m then
        sdk.hook(m, function(args)
            if not lance.take then return end
            local id = sdk.to_int64(args[4]) & 0xFFFFFFFF
            if id ~= 1 and id ~= 2 then return end
            local go = sdk.to_managed_object(args[5]) -- (requester, id, target)
            if not go then return end
            lance.let(lance.req)
            lance.req = { id = id, go = go:add_ref() }
            return sdk.PreHookResult.SKIP_ORIGINAL
        end, function(rv) return rv end)
    else lance.missing = true end
end
-- that player's camera for the frame: c.pos / c.rot are his own view already. Returns nothing; c.fov: the follow camera's, or nil
lance.view = function(p, c, dt)
    c.fov = nil
    local q, b = lance.q, lance.back
    if q and q.p == p then
        local D = q.D
        q.from = q.from or { pos = { c.pos[1], c.pos[2], c.pos[3] }, rot = { c.rot[1], c.rot[2], c.rot[3], c.rot[4] } }
        q.t = q.t + dt
        if sdk.is_managed_object(q.go) and q.go:call("get_Valid") then
            local tp, z = q.tr:call("get_Position"), q.tr:call("get_AxisZ")
            local f = { z.x, z.y, z.z }
            local yaw, pitch = yaw_of(f), math.asin(math.max(-1.0, math.min(1.0, -f[2])))
            if not q.yaw then
                local f0 = cam_forward(c.rot)
                q.yaw, q.pitch, q.roll = yaw_of(f0), math.asin(math.max(-1.0, math.min(1.0, -f0[2]))), 0.0
            end
            local d = (yaw - q.yaw + math.pi) % (2 * math.pi) - math.pi
            if D.turn then
                q.yaw, q.pitch = q.yaw + damp(0.0, d, D.rot_k, D.rot_f, dt), damp(q.pitch, pitch, D.rot_k, D.rot_f, dt)
            end
            q.roll = damp(q.roll, D.bank and d or 0.0, D.roll_k, D.roll_f, dt)
            local at = { tp.x, tp.y, tp.z }
            if q.at then for i = 1, 3 do at[i] = damp(q.at[i], at[i], 0.8, 10.0, dt) end end -- _PogDamper
            q.at = at
            local rot = cam_rot({ yaw = q.yaw, elev = q.pitch })
            local pog = { at[1] + D.pog[1], at[2] + D.pog[2], at[3] + D.pog[3] }
            local o = qrotate(rot, { D.off[1], D.off[2], -D.off[3] * FWD[1] })
            local len = math.sqrt(o[1] ^ 2 + o[2] ^ 2 + o[3] ^ 2)
            q.free = q.free or {}
            local free, thin = cam_free(pog, { pog[1] + o[1], pog[2] + o[2], pog[3] + o[3] }, len)
            local k = cam_ease(q.free, free, thin, dt)
            -- looking from there at the point: the camera sits _PosOffset.y above the line
            local up = math.atan(D.off[2], math.max(0.01, D.off[3]))
            local look = cam_rot({ yaw = q.yaw, elev = q.pitch + up })
            q.want = { pos = { pog[1] + o[1] * k, pog[2] + o[2] * k, pog[3] + o[3] * k },
                rot = qmul(look, { 0, 0, math.sin(q.roll / 2), math.cos(q.roll / 2) }) }
        end -- it is gone: the game's camera stays where it is too
        local k = math.min(1.0, q.t * 60.0 / math.max(1.0, D.first))
        if k >= 1.0 then q.arrived = true end
        if q.want then q.pose = lance.lerp(q.from, q.want, k * k * (3.0 - 2.0 * k)) end
        if q.pose then
            c.pos, c.rot = q.pose.pos, q.pose.rot
            q.fov_now = { D.fov, k, q.fov_from }
            c.fov = q.fov_now
        end
    elseif b and b.p == p then
        b.t = b.t + dt
        local k = math.min(1.0, b.t / b.dur)
        local pose = lance.lerp(b.from, { pos = c.pos, rot = c.rot }, k * k * (3.0 - 2.0 * k))
        c.pos, c.rot = pose.pos, pose.rot
        c.fov = b.fov and { b.fov[1], 1.0 - k }
        if k >= 1.0 then lance.back, c.fov = nil, nil end
    end
end
lance.fov = function(c, base) -- the game's field of view for this view: the follow camera's, blended
    local f = c and c.fov
    if not f then return base end
    local from = f[3] and (base + (f[3][1] - base) * f[3][2]) or base
    return from + (f[1] - from) * f[2]
end
bow.same = function(x, y) return x ~= nil and y ~= nil and x:get_address() == y:get_address() end
-- 0.2.2-dev76 (reported: player 3 on the Arisen got no loot prompt): what the Arisen can loot, open or talk to has to be in the main camera's picture
-- (InteractiveObject.Work.isInCamera -> MainCameraController.isInside, its <Camera>): player 1's. The whole pick is made in this one
-- call, on the main thread. DPC shows the prompt in that player's view (R.ar_int). Switch: arisen_prompt_own_view.
bow.around("app.InteractManager", "onUpdate", function() return cfg.arisen_prompt_own_view ~= false end, true)
bow.around("app.PlayerAimPathDrawer", "drawAimPath", function(o, v, a) return bow.same(o:get_field("Chara"), a) end)
bow.around("app.Job03ActionController", "updateSpellBreakPos", function(o, v, a) return bow.same(o:get_field("Chara") or o:get_field("<Chara>k__BackingField"), a) end)
-- the Magick Archer's loop of arrows out of the camera: the shell keeps a camera object (the game's main one), sits on it and
-- turns with get_AxisZ. His gets that player's camera object.
bow.around("app.Job08ShellAdditionalSpiritArrowLoop", "lateUpdate", function(o, v, a)
    local sh = o:get_field("<Shell>k__BackingField")
    if not (sh and bow.same(sh:get_field("<OwnerCharacter>k__BackingField"), a)) then return false end
    local go = v.cam:call("get_GameObject")
    if go and not bow.same(o:get_field("Camera"), go) then o:set_field("Camera", go) end
    return true
end)
do
    local td = sdk.find_type_definition("app.PlayerInputProcessorDetail")
    local m = td and td:get_method("getCameraAngleRad")
    if m then
        sdk.hook(m, nil, function(rv)
            if S.active and S.main_angle then
                st.angle_fix = st.angle_fix + 1
                local a = S.main_angle
                if proc.ch then
                    local t = turn_for(proc.ch)
                    if t then a = wrap_rad(a + t); proc.n = proc.n + 1 end
                end
                return sdk.float_to_ptr(a)
            end
            return rv
        end)
    end
end

-- the HUD's design size and shape, from the game
local GD = { W = 1920.0, H = 1080.0, B = 16.0 / 9.0 }
pcall(function()
    local td = sdk.find_type_definition("app.GuiDefine")
    local sz = td:get_field("ScreenSize"):get_data(nil)
    if sz and sz.w and sz.w > 0 and sz.h > 0 then GD.W, GD.H = sz.w, sz.h end
    local b = td:get_field("BaseAspectRatio"):get_data(nil)
    if type(b) == "number" and b > 0.5 and b < 5 then GD.B = b end
end)
S.gd = GD
-- 0.2.2-dev21 (reported: gold speech text at the edge of a view ran over into the next as a long stripe): app.ui022901 clones a panel per speaker from PanelOriginal. A clone made while the stretch fit is on
-- keeps ResAdjustScale 1 after the fit ends (gui_restore only knows the panels it scanned), and one made before it
-- keeps 2, so the text came out flat and twice as wide, or narrow. After the game's own lateUpdate every panel gets
-- the setting of the fit in use, and while split the text is kept whole inside player 1's view.

local talk = { n = 0, set = 0, moved = 0, err = nil }
S.talk_fix = talk
-- 0.2.2-dev23 (reported at the vocation guild: the greeting text was stretched, split paused for the talk): the game stops this
-- layer's lateUpdate in a talk, so a line already on screen kept the split's setting. gui_restore now also puts the
-- speakers' panels right, at once (talk.restore).
local function talk_scale(p, want)
    if p and p:call("get_ResAdjustScale") ~= want then p:call("set_ResAdjustScale", want); talk.set = talk.set + 1 end
end
function talk.restore()
    local b = talk.ui
    if not b then return end
    if not sdk.is_managed_object(b) then talk.ui, talk.ui_addr = nil, nil; return end
    talk_scale(b:get_field("PanelOriginal"), 2)
    local l = b:get_field("ItemList")
    for i = 0, (l and l:call("get_Count") or 0) - 1 do
        local it = l:call("get_Item", i)
        talk_scale(it and it:get_field("Pnl"), 2)
    end
    talk.restores = (talk.restores or 0) + 1
end
local function talk_tick(b)
    local fit = S.gui_fit_state
    local stretch = fit and fit.mode == "stretch"
    local want = stretch and 1 or 2
    if not S.active and talk.n == 0 then return end -- never split so far: nothing to put right
    talk.n = talk.n + 1
    if talk.ui_addr ~= b:get_address() then talk.ui, talk.ui_addr = b:add_ref(), b:get_address() end
    local function scale(p) talk_scale(p, want) end
    scale(b:get_field("PanelOriginal"))
    local l = b:get_field("ItemList")
    local n = l and l:call("get_Count") or 0
    -- the layout's visible width: player 1's view in the stretch fit, else the whole screen's shape about the middle
    local half = not stretch and WF.half or GD.W * 0.5 * (stretch and 1.0 or math.max(1.0, (S.full_aspect or GD.B) / GD.B))
    for i = 0, n - 1 do
        local it = l:call("get_Item", i)
        local p = it and it:get_field("Pnl")
        if p then
            scale(p)
            local t = S.active and p:call("get_Visible") and it:get_field("Txt")
            local z = t and t:call("get_DisplaySize")
            if z and z.w > 0 and z.w < half * 2 then
                local q = p:call("get_Position")
                local m = half - z.w * 0.5 - 12.0
                local x = math.max(GD.W * 0.5 - m, math.min(GD.W * 0.5 + m, q.x))
                if m > 0 and math.abs(x - q.x) > 0.5 then q.x = x; p:call("set_Position", q); talk.moved = talk.moved + 1 end
            end
        end
    end
end
talk.tick = talk_tick -- for the tests
do
    local td = sdk.find_type_definition("app.ui022901")
    local m = td and td:get_method("lateUpdate")
    if m then
        sdk.hook(m, function(args) thread.get_hook_storage().talk = args[2] end, function(rv)
            local a = thread.get_hook_storage().talk
            local ok, e = pcall(function() if a then talk_tick(sdk.to_managed_object(a)) end end)
            if not ok then talk.err = tostring(e) end
            return rv
        end)
    end
end

-- characters player 1's camera would cull stay drawn while another view looks at them (guitarguy1104's DD2CoopCulling)
local cull = { n = 0, v = {} }
S.cull_view = cull
do
    local td = sdk.find_type_definition("app.InCameraChecker")
    local m = td and td:get_method("isInCamera")
    if m then
        sdk.hook(m, function(args)
            if cull.n > 0 then thread.get_hook_storage().chk = args[2] end
        end, function(rv)
            if cull.n == 0 or (sdk.to_int64(rv) & 1) == 1 then return rv end
            local stg = thread.get_hook_storage()
            local c = stg.chk
            stg.chk = nil
            if not c then return rv end
            local ok, seen = pcall(function()
                local box = sdk.to_managed_object(c):call("calcBox")
                local a, b = box.minpos, box.maxpos
                local cx, cy, cz = (a.x + b.x) / 2, (a.y + b.y) / 2, (a.z + b.z) / 2
                local rad = math.sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2 + (b.z - a.z) ^ 2) / 2
                for i = 1, cull.n do
                    local view = cull.v[i]
                    local dx, dy, dz = cx - view.x, cy - view.y, cz - view.z
                    local d = math.sqrt(dx * dx + dy * dy + dz * dz)
                    if d < 12.0 then return true end
                    local f = (view.fx * dx + view.fy * dy + view.fz * dz) / d
                    if math.acos(math.max(-1, math.min(1, f))) < view.half + math.asin(math.min(1, rad / d)) + math.rad(8) then return true end
                end
                return false
            end)
            if ok and seen then st.kept = st.kept + 1; return sdk.to_ptr(1) end
            return rv
        end)
    end
end

-- 0.2.2-dev14 (reported on the main test PC: grass was missing in player 2's view until player 1 turned that way, player 2 ~25 m off): the game loads grass in
-- grid areas, and app.GridSceneDrawController.getDrawAreaListByRot(grid, position, yaw, distance) picks which from the
-- main camera (CachedMainCamera; read live: one controller, Dist 320, CameraCheckAngle 10). As in guitarguy1104's
-- DD2CoopCulling, its answer gets the areas every other view needs added (the same call from that view's camera, with
-- the offset and yaw difference the game used for player 1's), and its PreAngle is poked so it asks again when another
-- view moves 8 m or turns 10 degrees. Lab on the main test PC with player 1 turned away: player 2's pane went from bare ground
-- to grass (31 areas added, 0 errors). Rendering settings were ruled out first: the CPU / GPU LOD setting of all 556
-- via.landscape.Foliage, live and rebuilt, changed nothing there.

local GRASS = { busy = {}, ctl = {}, last = {}, find_t = 0, calls = 0, added = 0, pokes = 0, err = 0, last_err = nil }
S.grass = GRASS
local function yaw_of_q(q) -- yaw (degrees) of a rotation's Z axis; q = { x, y, z, w }
    local x, y, z, w = q[1], q[2], q[3], q[4]
    return math.deg(math.atan(2 * (x * z + w * y), 1 - 2 * (x * x + y * y)))
end
GRASS.yaw_of_q = yaw_of_q
local function grass_views()
    if not (cfg.grass_views and S.active) then return nil end
    local L = S.view_list_cache
    if not L or #L < 2 or not (L[1].pos and L[1].rot) then return nil end
    return L
end
-- 0.2.2-dev30 (reported: light and grass shadows in player 1's view changed at certain angles as player 2 turned): an area is 64 m square and the game draws the one a camera
-- stands in and those it faces (read live: at yaw 0 none of the squares behind or beside). With the extra areas, player 2
-- turning switched the squares right beside player 1 on and off, and their trees and grass light and shade his view. So every
-- area within near_m of any player stays drawn, whoever faces where; turning only changes areas further off. calcGridNum gives
-- the area at a point and puts its 32 m grass square on the controller's DrawList, as the game's own pick does (so 32 m steps).

GRASS.near_m = 64
GRASS.near = function(c, x, y, z, into)
    local n = math.floor(GRASS.near_m / 32 + 0.5)
    local here = Vector3f.new(x, y, z)
    for i = -n, n do
        for k = -n, n do
            local id = c:call("calcGridNum", here, Vector3f.new(x + i * 32, y, z + k * 32))
            if id and id >= 0 then into:call("Add", id) end
        end
    end
end
-- 0.2.2-dev34 (reported: the light on grass still changed as either player turned): the
-- areas further off still came and went, 11 of the 49 loaded ones (read live), and a tall tree there throws its shadow over
-- 64 m when the sun is low. So in split every loaded area (GridSceneList, 7 x 7 of them) stays drawn and turning changes none.
-- 0.2.2-dev36 (seen live: turning player 1 away took every blade off a hill in player 2's view, 98 of 411 foliage objects off):
-- an area's grass is four 32 m squares, and checkGridSceneDraw hides each square whose name is not in DrawList, whatever the
-- area set says. Only calcGridNum puts names there, so each loaded area's four squares go through it.
GRASS.loaded = function(c, into)
    local g = c:get_field("GridSceneList")
    local n = g and g:call("get_Count") or 0
    local added = 0
    for i = 0, n - 1 do
        local it = g:call("get_Item", i)
        local id = it and it:get_field("<GridId>k__BackingField")
        if id and id >= 0 then
            into:call("Add", id); added = added + 1
            local x, z = (id % 128) * 64 - 4096, (id // 128) * 64 - 4096 -- the area's corner, in the game's own coordinates
            for sx = 16, 48, 32 do for sz = 16, 48, 32 do c:call("calcGridNum", Vector3f.new(0, 0, 0), Vector3f.new(x + sx, 0, z + sz)) end end
        end
    end
    GRASS.n_loaded = added
    return added > 0
end
-- the extra areas for views 2+: the game asked for player 1's at a (its position, yaw, distance) on grid; v1 = his view
GRASS.extra = function(c, grid, a, yaw, dist, L, into)
    local off = { a.x - L[1].pos[1], a.y - L[1].pos[2], a.z - L[1].pos[3] }
    local dyaw = yaw - yaw_of_q(L[1].rot)
    if cfg.grass_near ~= false and cfg.grass_all ~= false then
        local ok, done = pcall(GRASS.loaded, c, into)
        if ok and done then return end -- (the near areas below if the list cannot be read)
    end
    if cfg.grass_near ~= false then GRASS.near(c, a.x, a.y, a.z, into) end
    for k = 2, #L do
        local v = L[k]
        if v.pos and v.rot then
            local p = Vector3f.new(v.pos[1] + off[1], v.pos[2] + off[2], v.pos[3] + off[3])
            local set2 = c:call("getDrawAreaListByRot", grid, p, yaw_of_q(v.rot) + dyaw, dist)
            if set2 then into:call("UnionWith", set2) end
            if cfg.grass_near ~= false then GRASS.near(c, p.x, p.y, p.z, into) end
        end
    end
end
do
    local td = sdk.find_type_definition("app.GridSceneDrawController")
    local m = td and td:get_method("getDrawAreaListByRot")
    if m then
        sdk.hook(m, function(args)
            local hs = thread.get_hook_storage()
            hs.grass = nil
            if GRASS.busy[thread.get_id()] or not grass_views() then return end
            local okv, a = pcall(sdk.to_valuetype, args[4], "via.vec3")
            if not okv or not a then return end
            hs.grass = { c = args[2], grid = sdk.to_int64(args[3]) & 0xFFFFFFFF, yaw = sdk.to_float(args[5]),
                d = sdk.to_float(args[6]), a = { x = a.x, y = a.y, z = a.z } }
        end, function(rv)
            local g = thread.get_hook_storage().grass
            if not g then return rv end
            thread.get_hook_storage().grass = nil
            local L = grass_views()
            if not L then return rv end
            local tid = thread.get_id()
            local ok, err = pcall(function()
                local c = sdk.to_managed_object(g.c)
                local set1 = sdk.to_managed_object(rv)
                if not (c and set1) then return end
                GRASS.calls = GRASS.calls + 1
                local n0 = set1:call("get_Count")
                GRASS.busy[tid] = true
                GRASS.extra(c, g.grid, g.a, g.yaw, g.d, L, set1)
                GRASS.busy[tid] = nil
                GRASS.added = GRASS.added + set1:call("get_Count") - n0
            end)
            GRASS.busy[tid] = nil
            if not ok then GRASS.err = GRASS.err + 1; GRASS.last_err = tostring(err) end
            return rv
        end)
    end
end
-- every frame: find the controllers (every 2 s) and make them ask again when another view has moved or turned
GRASS.tick = function(now)
    local L = grass_views()
    if not L then
        if next(GRASS.last) then -- the split ended: the game picks player 1's areas only again
            for _, c in pairs(GRASS.ctl) do pcall(c.set_field, c, "PreAngle", 1.0e6) end
            GRASS.last = {}
        end
        return
    end
    if now >= GRASS.find_t then
        GRASS.find_t = now + 2.0
        local scene = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"), sdk.find_type_definition("via.SceneManager"), "get_CurrentScene()")
        local arr = scene and scene:call("findComponents(System.Type)", sdk.typeof("app.GridSceneDrawController"))
        local seen = {}
        for _, c in ipairs(elems(arr)) do -- (the array has no get_size on some asks, seen while menus opened and closed)
            local a = c:get_address()
            seen[a] = true
            if not GRASS.ctl[a] then GRASS.ctl[a] = c:add_ref(); GRASS.last = {} end
        end
        for a in pairs(GRASS.ctl) do if not seen[a] then GRASS.ctl[a] = nil end end
    end
    local poke = false
    for k = 2, #L do
        local v = L[k]
        if v.pos and v.rot then
            local y = yaw_of_q(v.rot)
            local l = GRASS.last[k]
            local dy = l and math.abs(((y - l.yaw) + 180) % 360 - 180) or 999
            if not l or (v.pos[1] - l.x) ^ 2 + (v.pos[3] - l.z) ^ 2 > 64 or dy > 10 then
                GRASS.last[k] = { x = v.pos[1], z = v.pos[3], yaw = y }
                poke = true
            end
        end
    end
    if poke then
        for _, c in pairs(GRASS.ctl) do pcall(c.set_field, c, "PreAngle", 1.0e6); GRASS.pokes = GRASS.pokes + 1 end
    end
end
re.on_frame(function()
    local ok, err = pcall(GRASS.tick, os.clock())
    if not ok then GRASS.err = GRASS.err + 1; GRASS.last_err = "tick: " .. tostring(err) end
end)

-- ---------------------------------------------------------------------------------------------------------------
-- Every frame, before the frame is drawn
-- ---------------------------------------------------------------------------------------------------------------
-- dev5: while the split is off, the game's primary camera can still be one of the hidden extra cameras (read live:
-- UserEditCamera, BgCamera; there is no setter for it). The game's nameplates and anything using
-- draw.world_to_screen then follow a camera somewhere else (reported: nameplates far from their owners). So every
-- hidden extra camera is kept on the main camera's pose and lens while one view is shown.
V.leftover = {}
local function mirror_main()
    local main = find_main()
    if not main then return end
    if V.matrix_ok == nil then V.matrix_ok = check_matrix(main.t) end
    if not V.matrix_ok then return end
    local p, r = main.t:call("get_Position"), main.t:call("get_Rotation")
    local pos, q = { p.x, p.y, p.z }, { r.x, r.y, r.z, r.w }
    local fov, asp, vert = main.cam:call("get_FOV"), main.cam:call("get_AspectRatio"), main.cam:call("get_VerticalEnable")
    -- dev10 (reported: a stutter every half second turning the camera solo): lens settings only when they changed
    local function one(v)
        if not (v and v.t and v.cam) then return end
        pcall(function()
            if v.m_vert ~= vert then v.cam:call("set_VerticalEnable", vert); v.m_vert = vert end
            if v.m_fov ~= fov then v.cam:call("set_FOV", fov); v.m_fov = fov end
            if v.m_asp ~= asp then v.cam:call("set_AspectRatio", asp); v.m_asp = asp end
            write_pose(v.t, pos, q)
        end)
    end
    for _, v in pairs(V.kept) do one(v) end
    for _, v in pairs(V.leftover) do one(v) end
    for _, v in pairs(V.ex) do if not v.shown then one(v) end end
    st.mirrored = (st.mirrored or 0) + 1
end

-- dev2: views left drawing by an earlier load (a Reset Scripts keeps the game objects): hide them once, and put the
-- main view back on the whole screen
local function cleanup_once()
    if S.cleaned then return end
    if not V.disp_w then return end -- dev9: wait for the screen size (the aspect comes from it)
    local sc = scene()
    if not sc then return end
    S.cleaned = true
    local n = 0
    for _, name in ipairs({ P2_HOST, "DPCSplit_View_3", "DPCSplit_View_4", "DPCSplit_View_ov" }) do
        local go = sc:call("findGameObject(System.String)", name)
        local ro = go and go:call("getComponent(System.Type)", sdk.typeof("via.render.RenderOutput"))
        if ro then
            pcall(function() go:call("set_DrawSelf", false) end)
            n = n + 1
        end
        if go then
            local cam = go:call("getComponent(System.Type)", sdk.typeof("via.Camera"))
            if cam then V.leftover[name] = { go = go:add_ref(), cam = cam:add_ref(), t = go:call("get_Transform"):add_ref() } end
        end
    end
    local m = find_main()
    if m then
        pcall(function() m.ro:call("set_Region(via.Rect)", rect({ 0, 0, 1, 1 })) end)
        local a = full_aspect(m)
        if a then pcall(function() m.cam:call("set_AspectRatio", a) end) end
    end
    if n > 0 then log("hid " .. n .. " view(s) left from an earlier load") end
end

-- 0.2.2-dev46: the world around every player. The game keeps a 3 x 3 square of 128 m cells loaded around the Arisen
-- (app.EnvironmentLoadManager.LoadList, BlockInfo.LoadAreaList). A party pawn outside the loaded cells is removed
-- (InstanceInfoController.autoDestroyCharaInstance, LoadArea 5 = LoadedArea) and a new one made near the Arisen
-- (PawnManager.onUpdate): player 2 lost the pawn, co-op ended for 3.5 s and the split with it.
-- app.WorldEnvironmentController.update compares EnvironmentLoadList (the same object) with LoadedList every frame while
-- no load runs, and loads and unloads the difference. So the other players' cells go into that list, just before it is
-- read, and the game's own loader does the rest. A new list is made whenever the Arisen enters another cell.
-- Towns, dungeons and other named areas (app.ContentsArea) load in a second, smaller square: 3 x 3 of 64 m around the
-- Arisen (app.ContentsEnvironmentController, one per area). A pawn in a cell with such a part not loaded is removed too
-- (isCheckLoadedContentsBlockAll): seen in a recording: player 2 removed 74 m from player 1, on the line of that square.
-- There updateMain asks getBlockList for the cells when the Arisen enters another one or isRequestReLoad is set, and
-- loads and unloads the difference: the other players' cells are added to its answer, and the flag set when they change.
S.world = { own = {}, n_own = 0, adds = 0, removes = 0, err = 0, areas = {}, n_areas = 0 }
-- 0.2.2-dev49 (reported: the light still jumped): player 2 pacing over a cell line loaded and unloaded three cells with their light
-- at every step across (358 reloads in 8 minutes), and the light of both views jumped with each. A cell once loaded now stays until every
-- player is well past its line. size = a cell's side, per = cells in a row, qs = the players' places, had = the last answer.
function S.world.cells(qs, size, per, slack, had)
    local set, ids = {}, {}
    local function put(c) if not set[c] then set[c] = true; ids[#ids + 1] = c end end
    for _, q in ipairs(qs) do
        local x, z = math.floor((q.x + 4096) / size), math.floor((q.z + 4096) / size)
        for dz = -1, 1 do
            for dx = -1, 1 do
                if x + dx >= 0 and x + dx < per and z + dz >= 0 and z + dz < per then put((z + dz) * per + x + dx) end
            end
        end
    end
    for c in pairs(had or {}) do
        if not set[c] then
            local x0, z0 = (c % per) * size - 4096, (c // per) * size - 4096
            for _, q in ipairs(qs) do
                if math.max(x0 - q.x, q.x - x0 - size, z0 - q.z, q.z - z0 - size) < size + slack then put(c); break end
            end
        end
    end
    table.sort(ids)
    return set, table.concat(ids, ",")
end
-- the cells wanted besides the Arisen's, from the players' places (nil = none)
function S.world.tick(players)
    local M = S.world
    local had, had2 = M.want, M.want2
    M.want, M.key, M.want2, M.key2 = nil, nil, nil, nil
    if not (cfg.enabled and cfg.world_views ~= false) or M.err > 5 then return end
    local n = 0
    for _ in pairs(players) do n = n + 1 end
    if n < 2 then return end
    local ok, e = pcall(function()
        local em = sdk.get_managed_singleton("app.EnvironmentLoadManager")
        -- a teleport or a reload of the world is under way, or the Unmoored World: the game's own list only
        if not em or em:get_field("IsStopLoad") or em:get_field("IsSetPosition") or em:get_field("IsRequestResetEnv")
            or em:call("get_IsInNRDArea") then return end
        local qs = {}
        for p = 1, 4 do
            local c = players[p]
            if c and sdk.is_managed_object(c) then
                local q = c:call("get_Transform"):call("get_UniversalPosition")
                local b = em:call("getBlockNum(via.Position)", q)
                if type(b) == "number" and b >= 0 then qs[#qs + 1] = { x = q.x, z = q.z } end
            end
        end
        if #qs == 0 then return end
        M.want, M.key = M.cells(qs, 128, 64, 48, had)
        M.want2, M.key2 = M.cells(qs, 64, 128, 24, had2)
    end)
    if not ok then M.err = M.err + 1; M.last_err = tostring(e) end
end
-- list: the game's HashSet of wanted cells. Only cells this put in are ever taken out again.
function S.world.apply(list)
    local M = S.world
    local at = list:get_address()
    if at ~= M.at then M.at, M.own, M.n_own, M.done = at, {}, 0, nil end
    if M.done == (M.key or "") or (not M.want and M.n_own == 0) then return end
    local want = M.want or {}
    for c in pairs(want) do
        if not list:call("Contains", c) then
            list:call("Add", c)
            M.own[c] = true; M.n_own = M.n_own + 1; M.adds = M.adds + 1
        end
    end
    for c in pairs(M.own) do
        if not want[c] then
            list:call("Remove", c)
            M.own[c] = nil; M.n_own = M.n_own - 1; M.removes = M.removes + 1
        end
    end
    M.done = M.key or ""
end
do
    local td = sdk.find_type_definition("app.WorldEnvironmentController")
    local m = td and td:get_method("update")
    if m then
        sdk.hook(m, function(args)
            local M = S.world
            if M.err > 5 or not (M.want or M.n_own > 0) then return end
            local ok, e = pcall(function()
                local wc = sdk.to_managed_object(args[2])
                if wc:get_field("<LoadPhase>k__BackingField") ~= 0 then return end -- a load is running: it works from its own copies
                local list = wc:get_field("EnvironmentLoadList")
                if list then M.apply(list) end
            end)
            if not ok then M.err = M.err + 1; M.last_err = tostring(e) end
        end, function(rv) return rv end)
    end
end
do -- the named areas' own square
    local td = sdk.find_type_definition("app.ContentsEnvironmentController")
    local m1, m2 = td and td:get_method("updateMain"), td and td:get_method("getBlockList")
    if m1 and m2 then
        sdk.hook(m1, function(args)
            local M = S.world
            if M.err > 5 or not (M.key2 or M.n_areas > 0) then return end
            local ok, e = pcall(function()
                local c = sdk.to_managed_object(args[2])
                local at = c:get_address()
                local a = M.areas[at]
                if (a and a.key) == M.key2 or c:get_field("<LoadPhase>k__BackingField") ~= 0 then return end
                if not a then M.n_areas = M.n_areas + 1 end
                M.areas[at] = M.key2 and { key = M.key2, c = c } or nil
                if not M.key2 then M.n_areas = M.n_areas - 1 end
                c:set_field("isRequestReLoad", true)
                M.reloads = (M.reloads or 0) + 1
            end)
            if not ok then M.err = M.err + 1; M.last_err = tostring(e) end
        end, function(rv) return rv end)
        sdk.hook(m2, function(args) end, function(rv)
            local M = S.world
            if not M.want2 or M.err > 5 then return rv end
            local ok, e = pcall(function()
                local list = sdk.to_managed_object(rv)
                if list then for c in pairs(M.want2) do list:call("Add", c) end end
            end)
            if not ok then M.err = M.err + 1; M.last_err = tostring(e) end
            return rv
        end)
    end
end
re.on_script_reset(function() -- the cells this added go out of the game's list again
    local M = S.world
    M.want, M.key, M.want2, M.key2 = nil, nil, nil, nil
    for _, a in pairs(M.areas) do pcall(function() if sdk.is_managed_object(a.c) then a.c:set_field("isRequestReLoad", true) end end) end
    if M.n_own == 0 then return end
    pcall(function()
        local list = sdk.get_managed_singleton("app.EnvironmentLoadManager"):call("get_envController"):get_field("EnvironmentLoadList")
        if list and list:get_address() == M.at then M.apply(list) end
    end)
end)

-- 0.2.2-dev52 (reported: with player 2 very far away the levels load but nothing else appears): enemies, people, animals, chests, things
-- to gather. The requests for them are there as soon as their cell is loaded (read live: hundreds past 300 m), but
-- app.GenerateManager.isInGenerateRange makes one only within a distance of the Arisen (enemies 40 to 180 m, people 70, objects 32
-- to 100, by its LoadArea), and autoDestroyCharaInstance / autoDestroyGimmickInstance remove it 10 m further out. Both run on job
-- threads. LoadArea 5 (LoadedArea) is the game's own rule for a thing that is there while its cell is loaded (party pawns have it):
-- no distance in either place. So a request or live thing inside the game's own distance of another player gets LoadArea 5, and its
-- own value back once every such player is past the game's own removal distance, or the players are together again. The number of
-- enemies, people and objects at once stays the game's, and at that limit the ones near the Arisen go first. LoadArea is not saved.
-- dev60, after the crash of 2026-12-13 (cause not proven): REFramework builds before its fix of 2026-11-20 (b41a1b22f) can let go of an object a script still keeps in a table, when the script got it twice in a frame, which
-- list:add_ref() is. The game's own things live on without us, but the lists asked for here have no other owner: kept over frames they
-- could be freed, and reading on in one then wrote a LoadArea into whatever was there. So nothing is kept from one frame to the next
-- but plain numbers: every frame asks for its list and drops it, a marked record is found again by its address and checked (type,
-- kind, RequestID). And far fewer lists: everything when a player has moved 8 m or 6 s are over, else only the living, every 1.5 s.

S.life = { marks = {}, n = 0, set = 0, back = 0, err = 0, passes = 0, seen = {}, qs = {}, rng = {}, next_t = 0 }
S.life.steps = { { 3, "live" }, { 3 }, { 4, "live" }, { 4 }, { 2, "live" }, { 2 }, { 5, "live" }, { 5 } } -- app.GeneratorCategory
-- app.GenerateInfo.CommonInfoData: category, LoadArea, its place (universal x, z), in a dungeon, its RequestID (an address)
function S.life.read(m)
    local o = S.life.off
    if not o then
        local info = sdk.find_type_definition("app.GenerateInfo.CommonInfoData")
        local function at(n) return info:get_field(n):get_offset_from_base() end
        o = { cat = at("_Category"), la = at("_LoadArea"), pos = at("_InitialPosition"), dun = at("<IsDungeonSet>k__BackingField"), id = at("_RequestID") }
        S.life.off = o
    end
    return m:read_dword(o.cat), m:read_dword(o.la), m:read_double(o.pos), m:read_double(o.pos + 16), m:read_byte(o.dun) ~= 0, m:read_qword(o.id)
end
-- the game's own distances for a kind of thing, squared: made within the first, removed past the second
function S.life.range(gm, cat, la, dun)
    local k = cat * 100 + la * 2 + (dun and 1 or 0)
    local r = S.life.rng[k]
    if not r then
        r = { gm:call("getGeneratableRangeXZSq", cat, la, false, dun), gm:call("getDestroyRangeXZSq", cat, la, false, dun) }
        S.life.rng[k] = r
    end
    return r[1], r[2]
end
function S.life.near(x, z, sq)
    for _, q in ipairs(S.life.qs) do if (x - q.x) ^ 2 + (z - q.z) ^ 2 <= sq then return true end end
    return false
end
function S.life.at(at) -- the record at an address, or nil when it is gone
    if not sdk.is_managed_object(at) then return nil end
    local m = sdk.to_managed_object(at)
    local td = m and m:get_type_definition()
    return td and td:get_full_name() == "app.GenerateInfo.CommonInfoData" and m or nil
end
function S.life.give_back(at, k)
    local M = S.life
    M.marks[at] = nil; M.n = M.n - 1
    local m = M.at(at)
    if not m then return end
    local cat, la, _, _, _, id = M.read(m)
    if cat == k.cat and la == 5 and id == k.id then -- still the same thing, and nobody else changed it
        m:call("set_LoadArea(app.LoadAreaEnum)", k.la)
        M.back = M.back + 1
    end
end
function S.life.release()
    local M = S.life
    M.i, M.seen, M.was = nil, {}, nil
    if M.n > 0 then for at, k in pairs(M.marks) do local ok, e = pcall(M.give_back, at, k); if not ok then M.err = M.err + 1; M.last_err = tostring(e) end end end
end
function S.life.look(gm, m, px, pz)
    local M = S.life
    local cat, la, x, z, dun, id = M.read(m)
    local at = m:get_address()
    if px then x, z = px, pz; M.seen[at] = { px, pz } end -- alive: where it is now
    if M.marks[at] or cat < 2 or cat > 5 or la > 4 then return end
    local r = M.range(gm, cat, la, dun)
    if not M.near(x, z, r) or (x - M.home.x) ^ 2 + (z - M.home.z) ^ 2 <= r then return end
    m:call("set_LoadArea(app.LoadAreaEnum)", 5)
    M.marks[at] = { la = la, cat = cat, id = id }
    M.n = M.n + 1; M.set = M.set + 1
end
-- the list of one step, for this frame only. Waiting things are in up to eleven lists: n, from 0. nil = no such list (more)
function S.life.list(gm, s, n)
    S.life.asked = (S.life.asked or 0) + 1
    if s[2] then return n == 0 and gm:get_field("_InstanceInfoManager"):call("getInstanceInfoList(app.GeneratorCategory)", s[1]) or nil, 1 end
    local u = gm:get_field("_DistributorUnits"):get_element(s[1])
    local qs = u and u:get_field("_ReserveDistributor"):get_field("_ReserveQueues")
    local q = qs and n < qs:get_size() and qs:get_element(n) or nil
    return q and q:call("values", false), qs and qs:get_size() or 0
end
S.life.moved = function(qs) -- since the last full round
    local w = S.life.was
    if not w or #w ~= #qs then return true end
    for i, q in ipairs(qs) do if (q.x - w[i].x) ^ 2 + (q.z - w[i].z) ^ 2 > 64 then return true end end
    return false
end
-- one round over everything takes about a quarter of a second: 200 a frame (287 took under a millisecond, live)
function S.life.tick(players, now)
    local M = S.life
    if not (S.world.want and cfg.world_life and M.err <= 5) then if M.n > 0 or M.i then M.release() end M.far = false; return end
    local ok, e = pcall(function()
        local ar = sdk.get_managed_singleton("app.CharacterManager"):call("get_ManualPlayer")
        if not ar then M.release(); M.far = false; return end
        M.home = ar:call("get_Transform"):call("get_UniversalPosition")
        local qs, far = {}, M.far and 30 or 40
        for p = 1, 4 do
            local c = players[p]
            if c and sdk.is_managed_object(c) and c:get_address() ~= ar:get_address() then
                local q = c:call("get_Transform"):call("get_UniversalPosition")
                if (q.x - M.home.x) ^ 2 + (q.z - M.home.z) ^ 2 > far * far then qs[#qs + 1] = { x = q.x, z = q.z } end
            end
        end
        M.qs, M.far = qs, #qs > 0
        if not M.far then if M.n > 0 or M.i then M.release() end return end
        if not M.i then
            if now < M.next_t then return end
            local all = { M.home }
            for _, q in ipairs(qs) do all[#all + 1] = q end
            M.full = M.moved(all) or now - (M.full_t or -1e9) >= 6.0
            if M.full then M.was, M.full_t = {}, now; for n, q in ipairs(all) do M.was[n] = { x = q.x, z = q.z } end end
            M.i, M.q, M.j, M.seen = 1, 0, 0, {}
        end
        local gm = sdk.get_managed_singleton("app.GenerateManager")
        local left = 200
        while left > 0 do
            local s = M.steps[M.i]
            if not s then -- the round is done: what no far player is near any more gets its own value back
                for at, k in pairs(M.marks) do
                    local m = M.at(at)
                    if not m then M.give_back(at, k)
                    else
                        local cat, la, x, z, dun, id = M.read(m)
                        local q = M.seen[at]
                        if q then x, z = q[1], q[2] end
                        if cat ~= k.cat or la ~= 5 or id ~= k.id then M.give_back(at, k)
                        else
                            local _, r = M.range(gm, cat, k.la, dun)
                            if not M.near(x, z, r) then M.give_back(at, k) end
                        end
                    end
                end
                M.i, M.next_t, M.passes = nil, now + 1.5, M.passes + 1
                return
            end
            if not s[2] and not M.full then M.i = M.i + 1
            else
                local l, lists = M.list(gm, s, M.q)
                local n = l and l:call("get_Count") or 0
                left = left - 5
                while M.j < n and left > 0 do
                    local it = l:call("get_Item", M.j)
                    M.j = M.j + 1
                    left = left - (s[2] and 3 or 1)
                    local c = it and it:get_field(s[2] and "<Container>k__BackingField" or "Container")
                    local m = c and c:get_field("_CommonInfo")
                    if m then
                        local q
                        if s[2] and s[1] ~= 5 then
                            local ch = it:get_field("<Chara>k__BackingField")
                            if ch and sdk.is_managed_object(ch) then q = ch:call("get_Transform"):call("get_UniversalPosition") end
                        end
                        M.look(gm, m, q and q.x, q and q.z)
                    end
                end
                if M.j >= n then
                    M.q, M.j = M.q + 1, 0
                    if M.q >= lists then M.i, M.q = M.i + 1, 0 end
                end
            end
        end
    end)
    if not ok then M.err = M.err + 1; M.last_err = tostring(e); M.release(); log("things around far players: " .. M.last_err) end
end
re.on_script_reset(function() S.life.release() end)

-- 0.2.2-dev58 (dev54 brought players back at 60 m, which was too restrictive; a gentle warning and a teleport on request are better). The game makes and runs its world around the Arisen, so far from him enemies may stand
-- idle. From far_dist metres a player's view gets a soft violet edge, stronger the further they are, an arrow to him and the
-- distance. They go back only when they ask: hold D-pad down, or player 1's F8 key (DPC api.set_regroup), with the game's own
-- PawnManager.safeWarp. With the Arisen played by nobody the middle is player 1's character, and the Arisen, whom nobody steers,
-- is brought along. Nobody is moved off a monster or a ladder or out of the air, or to someone who is on one: it waits 3 s for that.


S.keep = { far = {}, notes = {}, want = {}, todo = {}, checks = {}, warps = 0, fixed = 0, err = 0 }
function S.keep.busy(c, since, now) -- true: not now
    if c:call("get_IsDead") == true or c:call("get_IsClimbOnCharacter") == true or c:call("get_IsClimbOnBridgeLadder") == true then return true end
    return c:call("get_IsGround") == false and now - since < 8.0
end
function S.keep.ask(chara, always) -- DPC: this player wants to go back. true = it is taken care of
    local M = S.keep
    if not chara or not M.who or not S.active then return false end
    for p, c in pairs(M.who) do
        if p ~= "ar" and c ~= M.home and sdk.is_managed_object(c) and c:get_address() == chara:get_address() then
            if not (always or M.notes[p]) then return false end
            M.want[p] = M.want[p] or os.clock()
            return true
        end
    end
    return false
end
function S.keep.tick(players, now)
    local M = S.keep
    local had = M.notes
    M.notes = {}
    local n = 0
    for _ in pairs(players) do n = n + 1 end
    if not cfg.enabled or M.err > 5 or n < 2 or S.menu_open or S.world_loading then M.far, M.want, M.who = {}, {}, nil; return end
    local ok, e = pcall(function()
        local ar = sdk.get_managed_singleton("app.CharacterManager"):call("get_ManualPlayer")
        if not ar then M.far, M.who = {}, nil; return end
        local home, hp
        for p = 1, 4 do if players[p] and players[p]:get_address() == ar:get_address() then home, hp = ar, p end end
        if not home then home, hp = players[1], 1 end
        if not home or not sdk.is_managed_object(home) then M.far, M.who = {}, nil; return end
        local h = home:call("get_Transform"):call("get_UniversalPosition")
        local lim = math.max(50, tonumber(cfg.far_dist) or 100)
        local who = { ar = home ~= ar and ar or nil }
        for p = 1, 4 do who[p] = players[p] end
        M.who, M.home = who, home
        for k, c in pairs(who) do
            if c ~= home and sdk.is_managed_object(c) then
                local q = c:call("get_Transform"):call("get_UniversalPosition")
                local dx, dz = h.x - q.x, h.z - q.z
                local d = math.sqrt(dx * dx + dz * dz)
                local t0
                if k == "ar" then -- nobody's character: along with player 1
                    if d <= lim then M.far[k] = nil else M.far[k] = M.far[k] or now end
                    t0 = M.far[k] and now - M.far[k] >= 1.5 and M.far[k] or nil
                else
                    if d > lim * (had[k] and 0.9 or 1.0) then
                        M.notes[k] = { d = d, dx = dx / d, dz = dz / d, to = hp, ar = home == ar, t = had[k] and had[k].t or now, k = math.min(1.0, math.max(0.0, (d / lim - 0.9) / 0.7)) }
                    end
                    t0 = M.want[k]
                    if t0 and now - t0 > 3.0 then M.want[k], M.cant, t0 = nil, { p = k, t = now }, nil end
                end
                if t0 and not M.busy(c, t0, now) and not M.busy(home, t0, now) then
                    if k == "ar" then M.far[k] = now + 4.0 else M.want[k] = nil end -- no second one at once
                    M.todo[#M.todo + 1] = { c = c, home = home, k = k, d = d }
                end
            elseif c == home then M.far[k], M.want[k] = nil, nil end
        end
    end)
    if not ok then M.err = M.err + 1; M.last_err = tostring(e) end
end
function S.keep.beside(w) -- the plain way, when the game's own did not bring them
    local p = w.home:call("get_Transform"):call("get_Position")
    w.c:call("warp(via.vec3, app.CharacterWarpOption)", Vector3f.new(p.x + 1.5, p.y + 0.5, p.z + 1.5), nil)
end
function S.keep.run(now)
    local M = S.keep
    if #M.todo == 0 and #M.checks == 0 then return end
    local todo, checks = M.todo, M.checks
    M.todo, M.checks = {}, {}
    for _, w in ipairs(todo) do
        if sdk.is_managed_object(w.c) and sdk.is_managed_object(w.home) then
            local ok = pcall(function()
                sdk.get_managed_singleton("app.PawnManager"):call("safeWarp(app.Character, via.Position)", w.c, w.home:call("get_Transform"):call("get_UniversalPosition"))
            end)
            if not ok then M.beside(w) end
            M.warps = M.warps + 1
            log(string.format("%s was %.0f m away: taken to the others", w.k == "ar" and "the Arisen" or "player " .. w.k, w.d))
            w.t = now + 0.5
            M.checks[#M.checks + 1] = w
        end
    end
    for _, w in ipairs(checks) do
        if now < w.t then M.checks[#M.checks + 1] = w
        elseif sdk.is_managed_object(w.c) and sdk.is_managed_object(w.home) then
            local a, b = w.c:call("get_Transform"):call("get_Position"), w.home:call("get_Transform"):call("get_Position")
            if not (math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2) < 30) then M.beside(w); M.fixed = M.fixed + 1 end
        end
    end
end
-- the soft edge: thin frames one inside the other, fading out towards the middle. k 0 to 1, breathing slowly
S.keep.N = 32
function S.keep.edge(v, k, now)
    local n = S.keep.N
    local step = math.max(1, math.floor(math.min(v.w, v.h) * 0.20 / n + 0.5))
    local top = 125 * (0.4 + 0.6 * k) -- dev60 had 205 (softer looked better)
        * (0.86 + 0.14 * math.sin(now * 1.6))
    local x, y, w, h = math.floor(v.x), math.floor(v.y), math.floor(v.w), math.floor(v.h)
    for i = 0, n - 1 do
        local a = math.floor(top * (1 - i / n) ^ 1.8 + 0.5)
        if a > 0 then
            local c, o = (a << 24) | 0x6E2440, i * step -- a deep violet: shows on a dark wood and on a bright sky
            draw.filled_rect(x + o, y + o, w - 2 * o, step, c)
            draw.filled_rect(x + o, y + h - o - step, w - 2 * o, step, c)
            draw.filled_rect(x + o, y + o + step, step, h - 2 * (o + step), c)
            draw.filled_rect(x + w - o - step, y + o + step, step, h - 2 * (o + step), c)
        end
    end
end
-- the arrow: ahead in this view is up. f: where the view looks; dx, dz: the way to go
function S.keep.heading(f, dx, dz)
    local l = math.sqrt(f[1] * f[1] + f[3] * f[3])
    if l < 1e-4 then return 0, -1 end
    local fx, fz = f[1] / l, f[3] / l
    return dz * fx - dx * fz, -(dx * fx + dz * fz)
end
-- dev61 (asked for: the arrow out of the way, beside the minimap; it
-- was at the top middle): one small row beside the minimap, from x outwards: side 1 to the right, -1 to the left (a view the
-- minimap ends, as player 1's: there above the game's button guide). A view the minimap isn't in: the same place at its left edge.
function S.keep.place(v, px)
    local m = S.map
    local y = v.y + v.h * 0.83
    if m.e and m.x then
        local r, u = m.center * 1.2 * m.k * math.min(m.W / 1920, m.H / 1080), px * 0.5
        if m.x > v.x - r and m.x < v.x + v.w + r and m.y > v.y - r and m.y < v.y + v.h + r then
            if m.y < v.y + v.h * 0.3 then y = v.y + px * 1.5 end -- a lower view of a grid: the map is at its top
            if m.x < v.x + v.w * 0.75 then return m.x + r + u, y, 1 end
            return m.x - r - u, y == v.y + v.h * 0.83 and v.y + v.h * 0.765 or y, -1
        end
    elseif v.player == 1 then -- the game's own minimap is in player 1's view
        local u = math.max(0.5, math.min(1.0, cfg.hud_size or 0.75)) * v.h / 1080
        return v.x + (252 + 138 * 1.2) * u + px * 0.5, v.y + v.h - 232 * u, 1
    end
    return v.x + px, y, 1
end
-- dev63, who the others have to stay near: the Arisen, whoever plays him. What the game measures from him (decompile):
-- what appears and is removed (GenerateManager; S.life does the same round every player), the party's battle state (past 100 m a
-- pawn isn't counted, BattleManager.isArisenRecognizePawnRange), quest steps (CheckNpcDistance) and who can be talked to.

function S.keep.blurb()
    local life = cfg.world_views ~= false and cfg.world_life == true and S.life.err <= 5
    return life and "Too far: quests, talks and battles may not react" or "Too far: enemies and people may not appear"
end
function S.keep.draw()
    local M = S.keep
    if not next(M.notes) and not M.cant or not (api and api.text) or S.menu_open then return end
    local now = os.clock()
    if M.cant and now - M.cant.t > 2.0 then M.cant = nil end
    for _, v in ipairs(S.active and S.view_list_cache or {}) do
        local q = M.notes[v.player]
        local px = math.max(12, math.min(v.h / 60, v.w / 46))
        local x, cy, side = S.keep.place(v, px)
        local cx, tx0, al = x + side * px, x + side * px * 2.5, side > 0 and 0.0 or 1.0
        if q and cfg.far_warn ~= false then
            S.keep.edge(v, q.k, now)
            local hx, hy = S.keep.heading(cam_forward(v.rot), q.dx, q.dz)
            local col = 0xFF000000 | ((api.player_color and api.player_color(q.to) or 0xFFFFFF) & 0xFFFFFF)
            for i = 1, 2 do -- a dark rim, then their colour
                local r, c = px * (i == 1 and 1.18 or 1.0), i == 1 and 0xE00A0908 or col
                local tx, ty, bx, by = cx + hx * r, cy + hy * r, cx - hx * r * 0.75, cy - hy * r * 0.75
                draw.filled_quad(tx, ty, bx - hy * r * 0.72, by + hx * r * 0.72, cx - hx * r * 0.35, cy - hy * r * 0.35, bx + hy * r * 0.72, by - hx * r * 0.72, c)
            end
            api.text(string.format("%s  %.0f m", q.ar and "Arisen" or "P" .. q.to, q.d), tx0, cy - px * 0.6, px, al, 0xFFE8ECF0)
            local how = api.regroup_hint and api.regroup_hint(v.player)
            if (now - q.t) % 45 < 9 then
                api.text(S.keep.blurb(), x, cy + px * 1.3, px * 0.8, al, 0xD0E8ECF0)
                if how and not (M.cant and M.cant.p == v.player) then api.text(how .. ": teleport", x, cy + px * 2.4, px * 0.8, al, 0xD0E8ECF0) end
            end
        end
        if M.cant and M.cant.p == v.player then api.text("Can't teleport right now", x, cy + px * 2.4, px * 0.8, al, 0xFF50A0FF) end
    end
end
re.on_pre_application_entry("UpdateBehavior", function()
    local ok, e = pcall(S.keep.run, os.clock())
    if not ok then S.keep.err = S.keep.err + 1; S.keep.last_err = "bring back: " .. tostring(e) end
end)
re.on_frame(function() local ok, e = pcall(S.keep.draw); if not ok then S.keep.last_err = "draw: " .. tostring(e) end end)

-- dev62: nothing of the split's is left in a game one player plays, or with the mod switched off or stopped after an error (then the
-- frame code below doesn't run, and these parts waited for it to be let go)
function S.let_go()
    cull.n, S.menu_open = 0, false
    for _, t in ipairs({ S.world, S.life, S.keep }) do pcall(t.tick, {}, os.clock()) end
end
local resume_t, pfx_t, pfx_rr = 0, 0, 0
local menu_t = 0 -- 0.2.2-dev7: no new split before this (os.clock)
local function tick()
    if not S.cleaned then pcall(cleanup_once) end
    local now = os.clock()
    local raw_dt = now - clock.last
    local dt = math.min(raw_dt, 0.1)
    clock.last = now
    cull.n = 0

    -- dev2: co-op is (DPC's coop.active is false while both players are on
    -- pawns: the first build split, then ended the split when player 1 took a pawn)
    local players = {}
    if api then
        pcall(function()
            for _, e in ipairs(api.players()) do if e.chara and e.player and e.player <= 4 then players[e.player] = e.chara end end
        end)
    end
    S.world.tick(players)
    S.life.tick(players, now)
    S.keep.tick(players, now)
    local n = 0
    -- dev21: who = the players with a character. It stopped at the first one without (test_four.py: player 3's pawn was
    -- killed and left the party, and player 4 lost his view with him)
    local who = {}
    if players[1] then for p = 1, 4 do if players[p] then who[#who + 1] = p end end end
    n = #who
    if not (cfg.enabled and api and n >= 2) then
        if S.active or next(V.ex) then stop(not cfg.enabled and "switched off" or "co-op ended") end
        S.menu_open = false -- dev62: read in co-op only, so it could stay on from a menu co-op ended in
        st.suspended_by = nil
        fg.coop, fg.warned = false, false
        fg.seen, fg.off_since = false, nil
        if guard.planned or guard.stopped then guard_reset() end
        fg_release(not cfg.enabled and "split screen switched off" or "co-op ended")
        return
    end
    local fg_was = fg.on
    local fg_now = frame_gen_on(now)
    if cfg.fg_auto_off and (fg_now or fg.held) then
        local first = not fg.held
        fg_hold(now, fg_now and not fg_was)
        if first or (fg_now and not fg_was) then fg_now = frame_gen_on(now) end
        if first and not fg_now then fg.off_note_t = os.clock() + 8.0 end -- off at once: say so, briefly
    elseif fg.held and not cfg.fg_auto_off then
        fg_release("switch unticked")
    end
    if fg_now then
        local waiting = fg.held and (now - fg.hold_t) < FG_GRACE
        if not waiting and not fg.warned then fg_warn(now); fg.warned = true end -- co-op just started, or frame generation just came on
        fg.coop = true
        if S.active or next(V.ex) then stop("frame generation is on") end
        st.suspended_by = waiting and "turning frame generation off for co-op" or "frame generation is on (turn it off in the graphics options)"
        return
    end
    if fg.held and fg_was and not fg.off_note_t then fg.off_note_t = os.clock() + 8.0 end -- went off after the wait
    fg.warned = false
    if fg.seen then -- 0.2.2-dev7: frame generation was on: wait until it has stayed off (see FG_SETTLE)
        local since = fg.off_since or now
        if S.active or next(V.ex) then stop("frame generation was on") end
        if now - since < FG_SETTLE then
            st.suspended_by = "frame generation is off: waiting for the graphics to settle"
            return
        end
        fg.seen, fg.off_since, st.suspended_by = false, nil, nil
        if guard.planned and not guard.stopped then guard.level, guard.cap, guard.planned = 1, nil, nil end -- plan again with frame generation's memory freed
        log(string.format("frame generation off for %.0f s: split screen starts", FG_SETTLE))
    end
    if swap.on then swap_restore(); swap.missed = (swap.missed or 0) + 1 end -- 0.2.1-dev3: a processor post-hook was missed
    local main = find_main()
    if not main then return end
    if V.matrix_ok == nil then
        V.matrix_ok = check_matrix(main.t)
        if not V.matrix_ok then fail("start", "camera transform layout is not what this build expects; split screen stays off") end
    end
    if not V.matrix_ok then return end

    local why = suspend_reason(main)
    if why then
        -- dev26: one screen often leads to the next with a short gap (camp: 0.26 s), so a little longer after a menu
        resume_t = S.menu_open and 0.5 or 0.2
        if S.menu_open and not next(V.ex) then menu_t = now + MENU_SETTLE end
        suspend(why); return
    end
    if not next(V.ex) then -- 0.2.2-dev7: no split starts in a menu or just after one (see MENU_SETTLE)
        if S.menu_open then menu_t = now + MENU_SETTLE; st.suspended_by = "a menu is open: the split starts once it closes"; return end
        if now < menu_t then st.suspended_by = "a menu just closed"; return end
    end
    -- 0.2.2-dev24 (reported: the vocation guild's menu came out squeezed into half the screen): Edgar's talk had the split paused;
    -- his menu opening skips the camera check (menus_keep), so the split came back under a full-screen menu. menus_keep
    -- keeps a split that is up; one that is paused stays paused until the menu closes.
    if S.menu_open and not S.active then resume_t = 0.2; suspend("a menu is open: the split comes back once it closes"); return end
    if resume_t > 0 then resume_t = resume_t - dt; return end
    st.suspended_by = nil
    if S.resync_why then -- 0.2.1-dev1: back from a talk / cutscene / loading: views copy the main camera's look afresh
        local why = S.resync_why
        S.resync_why = nil
        for _, v in pairs(V.ex) do local ok, e = pcall(resync, v, main, why); if not ok then log("resync failed: " .. tostring(e)) end end
    end

    local r = main.t:call("get_Rotation")
    local mq = { r.x, r.y, r.z, r.w }
    if not FWD.set then -- which way cameras face along Z, from where player 1 stands
        local cp = main.t:call("get_Position")
        local pp = chara_pos(players[1])
        if pp then
            local z = qrotate(mq, { 0, 0, -1 })
            FWD[1] = (z[1] * (pp[1] - cp.x) + z[2] * (pp[2] - cp.y) + z[3] * (pp[3] - cp.z)) >= 0 and -1 or 1
            FWD.set, S.fwd = true, FWD[1]
        end
    end
    clock.p1_yaw = yaw_of(cam_forward(mq))
    do -- the angle app.PlayerInputProcessorDetail.getCameraAngleRad gives for the main camera
        local f = qrotate(mq, { 0, 0, 1 })
        local a = math.atan(f[1], f[3]) - math.pi
        if a < -math.pi then a = a + 2 * math.pi end
        S.main_angle = a
    end

    -- 0.2.2-dev4: the guard (plan when the number of players changes; a cap; paused by the watchdog)
    if guard.stopped then
        if S.active or next(V.ex) then stop("frame times stayed too long") end
        st.suspended_by = "paused by the safety guard: frame times stayed too long (untick and tick to try again)"
        return
    end
    -- 0.2.2-dev9 (the second test PC: -2.3 GB free before the split, then DEVICE_HUNG): graphics memory already over budget
    -- before any extra view: no split; read again every 2 s
    if cfg.guard and cfg.guard_refuse_over ~= false and not next(V.ex) then
        if now >= (guard.over_t or 0) then
            guard.over_t = now + 2.0
            local room = vram_headroom(vram_read())
            guard.over = (room and room < 0) and room or nil
        end
        if guard.over then
            local msg = string.format("graphics memory is over budget (%.1f GB): no split screen (lower texture quality or the DLSS setting)", guard.over / GB)
            if not guard.over_said then guard_say(msg); guard.over_said = true end
            st.suspended_by = msg
            return
        end
        guard.over_said = nil
    end
    if cfg.guard and guard.planned ~= n then
        local r = vram_read()
        local iq = 1.0
        pcall(function() iq = main.ro:call("get_ImageQuality") or 1.0 end)
        local lv, cap = guard_plan(n, V.disp_w or 1920, V.disp_h or 1080, iq, vram_headroom(r))
        guard.planned = n
        if lv > guard.level or cap then
            guard.level, guard.cap = math.max(lv, guard.level), cap
            guard.steps = guard.steps + 1
            local free = vram_headroom(r)
            guard_say(string.format("graphics memory is short (%.1f GB free): %s%s", (free or 0) / GB, GUARD_STEPS[guard.level].name,
                cap and string.format("; split for %d players only", cap) or ""))
        end
    elseif not cfg.guard and guard.planned then
        guard.level, guard.cap, guard.planned = 1, nil, nil
    end
    if guard.cap and n > guard.cap then n = guard.cap end
    local cells0, kind = cells_for(n)
    local cells = { ov = cells0.ov } -- by player number: the k-th player here gets the k-th cell
    for k = 1, n do cells[who[k]] = cells0[k] end
    -- cameras for this frame; a view whose character is missing waits
    local ready = {}
    for p = 2, 4 do if cells[p] and update_player_cam(p, players[p], dt, main) then ready[p] = true end end
    if cells.ov then
        local list = {}
        for k = 1, n do list[#list + 1] = players[who[k]] end
        if update_overview(list, dt, main) then ready.ov = true end
    end
    -- views in, views out
    for key in pairs(V.ex) do if not (cells[key] and ready[key]) then put_away(key, main) end end
    for key in pairs(ready) do
        if not V.ex[key] then
            local ok, v = pcall(make_view, main, key)
            if ok then V.ex[key] = v; st.starts = st.starts + 1; guard.grace = now + 3.0 else fail("view " .. tostring(key), v); ready[key] = nil end
        end
    end

    local W, H = V.disp_w or 1920, V.disp_h or 1080
    local full = W / H
    local key = kind .. ":" .. W .. "x" .. H
    for k in pairs(V.ex) do key = key .. ":" .. tostring(k) end
    if V.layout_key ~= key then
        main.ro:call("set_Region(via.Rect)", rect(cells[1]))
        for k, v in pairs(V.ex) do v.ro:call("set_Region(via.Rect)", rect(cells[k])) end
        V.layout_key = key
        V.rt_hold = now + 0.5 -- 0.2.2-dev21: see copy_pfx_enabled
        for _, v in pairs(V.ex) do for _, e in ipairs(v.pfx or {}) do if e.rt then pcall(copy_pfx_enabled, e) end end end
        guard.grace = now + 3.0
    end
    -- 0.2.2-dev50 (reported: only half of the minimap was drawn): the shared minimap is laid over the whole screen by the other
    -- players' views, so they must be drawn after player 1's. The big map and the pause menu bring in the game's own BgCamera over a split
    -- that stays up, and after it player 1's view is drawn last and covers his half of the map (seen live; nothing readable says the
    -- order). A view switched off and on goes to the end again, as after Reset Scripts: so once, for 3 frames, as such a menu closes.
    local shown = S.relay_step(S.menu_open)
    for _, v in pairs(V.ex) do show_view(v, shown) end
    S.active = true
    S.kind, S.cells = kind, cells
    pcall(LIGHT.step, now)
    do -- 0.2.2-dev4: the guard's render scale on players 2-4's views, and the watchdog
        -- 0.2.2-dev12 (crash 4 on the second test PC, 2026-12-10, DEVICE_HUNG): crashes 2 and 4 both came about 2 minutes after
        -- the guard stepped player 2's render scale to 0.85 while the split was up (crash 4 as a menu closed). Changing ImageQuality on a live RenderOutput re-makes its render
        -- targets mid-frame-stream. Now the scale is set once, on the view's first frame; a later step is kept and
        -- applies when the split next starts (after a talk, cutscene, loading or co-op restart). S.guard_pending says so.

        guard_apply_scale(V.ex)
        local gw = nil
        local nv = native()
        if nv and type(nv.gpu_ms) == "function" then
            local okg, last, avg, worst = pcall(nv.gpu_ms)
            if okg and type(worst) == "number" then gw = worst; guard.gpu_last, guard.gpu_avg = last, avg end
        end
        local gwr = cfg.guard_watch and guard_watch(now, raw_dt, gw)
        if gwr == "step" or gwr == "step2" then
            if guard.level < #GUARD_STEPS then
                guard.level = math.min(#GUARD_STEPS, guard.level + (gwr == "step2" and 2 or 1))
                guard_say(string.format("frames ran long (%.0f ms): %s from the next split start", guard.avg_ms or 0, GUARD_STEPS[guard.level].name))
            elseif n > 2 then
                guard.cap = n - 1
                guard_say(string.format("frames still ran long at the lowest quality: split for %d players only", n - 1))
            else
                guard.stopped = true
                guard_say("frames still ran long at the lowest quality: split screen paused for this co-op session")
            end
            guard.steps = guard.steps + 1
        end
    end
    pcall(fade_update, players, now)
    do local okh, eh = pcall(S.hide.frame, players, main, now); if not okh then S.hide.err = tostring(eh); pcall(S.hide.restore) end end

    local vert = main.cam:call("get_VerticalEnable")
    local f1 = main.cam:call("get_FOV")
    if fov_mem.w1 and math.abs(f1 - fov_mem.w1) < 1e-3 then f1 = fov_mem.b1 end -- the game did not write it again
    local function cell_px(c) return (c[3] - c[1]) * W, (c[4] - c[2]) * H end
    local function fov_for(c, cam)
        local cw, chh = cell_px(c)
        return view_fov(S.lance.fov(cam, f1), vert, full, cw / chh, chh < H - 0.5 and cw > W - 0.5), cw / chh
    end
    local w1, a1 = fov_for(cells[1])
    fov_mem.b1, fov_mem.w1 = f1, w1
    main.cam:call("set_AspectRatio", a1)
    main.cam:call("set_FOV", w1)
    S.p1_aspect, S.full_aspect = a1, full -- 0.2.2-dev2: for the getScreenPos fix
    S.p1_cam_addr = main.cam:get_address()
    do -- dev72: before player 1's fits, which then leave the layer alone (it has not their bit)
        local okf, ef = pcall(S.bowrings.fit, cells, W, H)
        if not okf then S.bowrings.err = S.bowrings.err + 1; S.bowrings.last_err = tostring(ef); S.bowrings.restore() end
    end
    do local okf, ef = pcall(S.subs.fit, now, kind, W, H); if not okf then S.subs.err = tostring(ef) end end
    do local okf, ef = pcall(gui_fit, a1 / full, now, full); if not okf then GUIFIT.err = tostring(ef) end end
    do local okf, ef = pcall(world_fit, a1, full, now); if not okf then WF.err = tostring(ef) end end
    do local okf, ef = pcall(S.map.fit, now, cells, kind, W, H); if not okf then S.map.err = tostring(ef) end end
    do local okf, ef = pcall(RING.fit, now); if not okf then RING.err = tostring(ef) end end
    do local okf, ef = pcall(EDGE.fit, now); if not okf then EDGE.err = tostring(ef); EDGE.gui = {} end end

    local list = {}
    do
        local cw, chh = cell_px(cells[1])
        local p = main.t:call("get_Position")
        list[1] = { player = 1, x = cells[1][1] * W, y = cells[1][2] * H, w = cw, h = chh, pos = { p.x, p.y, p.z }, rot = mq,
            fov = w1, vertical = vert, aspect = a1, fwd = FWD[1] }
    end
    for k, v in pairs(V.ex) do
        local c = cams[k]
        local fv, asp = fov_for(cells[k], c)
        if k == "ov" then fv = math.min(150.0, fv * 1.1) end
        v.cam:call("set_AspectRatio", asp)
        v.cam:call("set_VerticalEnable", vert)
        v.cam:call("set_FOV", fv)
        v.cam:call("set_NearClipPlane", main.cam:call("get_NearClipPlane"))
        v.cam:call("set_FarClipPlane", main.cam:call("get_FarClipPlane"))
        write_pose(v.t, c.pos, c.rot)
        local cw, chh = cell_px(cells[k])
        if type(k) == "number" then
            list[#list + 1] = { player = k, x = cells[k][1] * W, y = cells[k][2] * H, w = cw, h = chh, pos = { c.pos[1], c.pos[2], c.pos[3] },
                rot = { c.rot[1], c.rot[2], c.rot[3], c.rot[4] }, fov = fv, vertical = vert, aspect = asp, fwd = FWD[1] }
        end
        if cfg.keep_seen then
            local f = cam_forward(c.rot)
            cull.n = cull.n + 1
            cull.v[cull.n] = { x = c.pos[1], y = c.pos[2], z = c.pos[3], fx = f[1], fy = f[2], fz = f[3],
                half = math.atan(math.tan(math.rad(fv) / 2) * math.max(1.0, asp) * 1.2) }
        end
    end
    table.sort(list, function(a, b) return a.player < b.player end)
    S.view_list_cache = list

    -- dev8 (reported: right-stick turning hitched about every second in four views): the post-effect copy ran for
    -- every view every 0.5 s in one frame, and the sun lights were searched scene-wide each time. Now one component
    -- of one view per frame (a full pass takes about 20 frames per view), and the lights every 5 s.
    if cfg.post_effects then
        local list = {}
        for k, v in pairs(V.ex) do if not v.own or cfg.own_pfx or cfg.own_pfx_light then list[#list + 1] = v end end
        if #list > 0 then
            pfx_rr = (pfx_rr % #list) + 1
            local v = list[pfx_rr]
            -- dev3: player 2's view got 0 post effects once (the main camera's list read empty); build again
            if #(v.pfx or {}) == 0 then pcall(build_pfx, v, main) end
            local pf = v.pfx or {}
            if #pf > 0 then
                v.pfx_i = ((v.pfx_i or 0) % #pf) + 1
                copy_pfx_one(pf[v.pfx_i])
            end
        end
    end
    pfx_t = pfx_t - dt
    if pfx_t <= 0 then
        pfx_t = 5.0
        pcall(find_suns)
        if not shadows_on() then restore_shadows() end
    end
    shadow_t = (shadow_t or 0) - dt
    if shadow_t <= 0 then
        shadow_t = 0.2
        if shadows_on() then apply_shadows() end
        sunlight.apply(V.ex)
    end
    st.frames = st.frames + 1
end

S.fn = { gauge_hold = gauge_hold, stretch_walk = stretch_walk, stretch_pieces = stretch_pieces, stretch_anchor = stretch_anchor, gui_fit = gui_fit, gui_restore = gui_restore, view_fov = view_fov, cells_for = cells_for, yaw_of = yaw_of, cam_forward = cam_forward, turn_for = turn_for, world_layout = world_layout, fg_release = fg_release,
    guard_plan = guard_plan, guard_need = guard_need, guard_watch = guard_watch, guard_apply_scale = guard_apply_scale, shadows_on = shadows_on, guard = guard, guard_reset = guard_reset, vram_read = vram_read, vram_headroom = vram_headroom } -- tests

re.on_pre_application_entry("BeginRendering", function()
    -- dev10: switched off = nothing at all (no mirroring either)
    if not cfg.enabled then
        if S.active or next(V.ex) then pcall(stop, "switched off") end
        if fg.held then pcall(fg_release, "split screen switched off") end
        S.let_go()
        return
    end
    if S.halted then
        if fg.held then pcall(fg_release, "split screen stopped after an error") end
        S.let_go()
        if cfg.mirror then pcall(mirror_main) end; return
    end
    local ok, err = pcall(tick)
    if not S.active and cfg.mirror then pcall(mirror_main) end
    if ok then return end
    fail("frame", err)
    pcall(stop, "error")
    -- one error stops the split until it is switched on again in the settings
    S.halted = tostring(err)
    st.why_off = "stopped after an error; untick and tick \"Split the screen\" to try again"
end)

-- 0.2.2-dev24 (reported in the vocation guild: player 1's room went light and dark). The
-- game hides lamps and some objects that are behind something (via.render.VolumeOccludee). The engine does that once
-- per view (DD2.exe+0x52b80e0): it writes the object's DrawSelf with that view's answer, so with two views they undo
-- each other (live: 22 of 455 lamps switched many times a second, all with this check on, none without it). With
-- ManualDisableDrawControl set it only keeps one bit per view, and get_Visibility is 1 when any view sees the object,
-- 0 when none does, 2 when the check is off. So: set it while the split is up, and write DrawSelf from that.
S.occ = { list = {}, next_t = 0, n = 0, changes = 0, err = 0 }
-- dev62 (split screen must leave nothing behind in solo; read live in a solo game: all 438 still had the
-- flag, with an empty list here): the scene search comes back empty now and then, and everything was forgotten on the spot with
-- the flag on; found again a moment later it passed for one the game handles itself. So nothing leaves the list without its flag
-- taken off, and only after 2 s out of sight.
S.occ.drop = function(a, e)
    pcall(function() if sdk.is_managed_object(e.c) and e.c:call("get_Valid") then e.c:call("set_ManualDisableDrawControl", false) end end)
    S.occ.list[a] = nil
end
S.occ.restore = function()
    for a, e in pairs(S.occ.list) do S.occ.drop(a, e) end
    S.occ.next_t, S.occ.n = 0, 0
end
S.occ.tick = function(now)
    local O = S.occ
    if not (S.active and cfg.occlusion_views ~= false) then
        if next(O.list) then O.restore() end
        return
    end
    if now >= O.next_t then -- new ones load as the players walk
        O.next_t = now + 0.5
        local sc = scene()
        local n = 0
        for _, c in ipairs(elems(sc and sc:call("findComponents(System.Type)", sdk.typeof("via.render.VolumeOccludee")))) do
            local a = c:get_address()
            n = n + 1
            if not O.list[a] and not c:call("get_ManualDisableDrawControl") then -- one the game handles itself stays so
                c:call("set_ManualDisableDrawControl", true)
                O.list[a] = { c = c:add_ref(), go = c:call("get_GameObject") }
            end
            if O.list[a] then O.list[a].seen = now end
        end
        for a, e in pairs(O.list) do if now - e.seen > 2.0 then O.drop(a, e) end end
        O.n = n
    end
    for a, e in pairs(O.list) do
        local ok, err = pcall(function()
            if not e.c:call("get_Valid") or not e.go:call("get_Valid") then return end -- the area unloaded it: asking it throws in the game
            local v = e.c:call("get_Visibility")
            if v == 2 then return end -- the check is off: the game shows or hides it
            local want = v == 1
            if e.go:call("get_DrawSelf") ~= want then
                e.go:call("set_DrawSelf", want); O.changes = O.changes + 1
            end
        end)
        if not ok then O.drop(a, e); O.err = O.err + 1; O.last_err = tostring(err) end
    end
end
re.on_pre_application_entry("BeginRendering", function()
    local ok, err = pcall(S.occ.tick, os.clock())
    if not ok then S.occ.err = S.occ.err + 1; S.occ.last_err = "tick: " .. tostring(err) end
end)

re.on_script_reset(function() pcall(S.occ.restore); pcall(stop, "scripts reset"); pcall(fg_release, "scripts reset"); if api then pcall(api.set_view_turn, nil); if api.set_view_list then pcall(api.set_view_list, nil) end; if api.set_regroup then pcall(api.set_regroup, nil) end end end)

-- ---------------------------------------------------------------------------------------------------------------
-- Drawing (read only): lines between the views, the blank quarter, the frame generation note
-- ---------------------------------------------------------------------------------------------------------------
re.on_frame(function()
    local sz = imgui.get_display_size()
    V.disp_w, V.disp_h = sz.x, sz.y
    local w, h = sz.x, sz.y
    if fg.note_t and os.clock() < fg.note_t and fg.on then
        local lines = { "Split screen can't run while frame generation is on.",
                        "Turn frame generation off in the game's graphics options (upscaling is fine); the screen splits as soon as it is off." }
        if fg.tip then lines[#lines + 1] = "Split screen draws the world once per player: if the frame rate drops, lower the graphics settings instead." end
        local lh, bw = 22, 0
        for _, l in ipairs(lines) do bw = math.max(bw, #l * 8) end
        local x, y = w * 0.5 - bw * 0.5, h * 0.12
        draw.filled_rect(x - 16, y - 12, bw + 32, #lines * lh + 24, 0xD0000000)
        draw.outline_rect(x - 16, y - 12, bw + 32, #lines * lh + 24, 0xFF60D0FF)
        for i, l in ipairs(lines) do draw.text(l, x, y + (i - 1) * lh, i == 1 and 0xFF60D0FF or 0xFFFFFFFF) end
    end
    if guard.note_t and os.clock() < guard.note_t and guard.why then
        local l = "Split screen safety guard: " .. guard.why
        draw.filled_rect(w * 0.5 - #l * 4 - 12, h * 0.17 - 8, #l * 8 + 24, 34, 0xB0000000)
        draw.text(l, w * 0.5 - #l * 4, h * 0.17, 0xFF60D0FF)
    end
    if fg.off_note_t and os.clock() < fg.off_note_t and fg.held and not fg.on then
        local l = "Frame generation is off while the screen is split; it comes back when co-op ends."
        draw.filled_rect(w * 0.5 - #l * 4 - 12, h * 0.12 - 8, #l * 8 + 24, 34, 0xB0000000)
        draw.text(l, w * 0.5 - #l * 4, h * 0.12, 0xFFFFFFFF)
    end
    S.draw_lines()
end)
-- dev79 (asked for: the boss bar over the line between the views, not behind it): draw.* paints in the order of the calls, so whichever
-- script loaded first lay underneath. DPC calls this right before it paints the boss bar; the lines are then done for that frame.
re.on_pre_application_entry("BeginRendering", function() S.lines_done = nil end)
S.draw_lines = function()
    if S.lines_done then return end
    S.lines_done = true
    if not (S.active and S.cells) then return end
    if S.menu_open then return end -- dev3: no lines or blank quarter over a menu (the menu covers the whole screen)
    local w, h = V.disp_w, V.disp_h
    if not (w and h) then return end
    local c = S.cells
    if S.kind == "grid3" and not c.ov then draw.filled_rect(w * 0.5, h * 0.5, w * 0.5, h * 0.5, 0xFF000000) end
    if not cfg.divider then return end
    local t = math.max(2, math.floor(math.min(w, h) * 0.003))
    local function vpart(x, a, b) if b > a then draw.filled_rect(x - t, a, 2 * t, b - a, 0xFF0A0908); draw.filled_rect(x - 1, a, 2, b - a, 0xFF4C80A0) end end
    local function hpart(y, a, b) if b > a then draw.filled_rect(a, y - t, b - a, 2 * t, 0xFF0A0908); draw.filled_rect(a, y - 1, b - a, 2, 0xFF4C80A0) end end
    local function line(part, vertical, at, len) -- dev35: in two parts, above and below the minimap
        local ok, a, b = pcall(S.map.gap, vertical, at)
        if ok and a then part(at, 0, math.min(a, len)); part(at, math.max(b, 0), len) else part(at, 0, len) end
    end
    local function vline(x) line(vpart, true, x, h) end
    local function hline(y) line(hpart, false, y, w) end
    if S.kind == "side" then vline(w / 2)
    elseif S.kind == "stack" then hline(h / 2)
    elseif S.kind == "row3" then vline(w / 3); vline(w * 2 / 3)
    elseif S.kind == "row4" then vline(w / 4); vline(w / 2); vline(w * 3 / 4)
    else vline(w / 2); hline(h / 2) end
end

-- ---------------------------------------------------------------------------------------------------------------
-- Settings
-- ---------------------------------------------------------------------------------------------------------------
re.on_draw_ui(function()
    if not imgui.tree_node("DPC Split Screen " .. VERSION) then return end
    local ch, c = false, false
    c, cfg.enabled = imgui.checkbox("Split the screen in co-op", cfg.enabled); ch = ch or c
    if c then S.halted = nil end
    if fg.on then imgui.text_colored("Frame generation is on: the split waits until it is off (graphics options).", 0xFF60D0FF) end
    c, cfg.guard = imgui.checkbox("Safety guard: lower players 2-4's quality if graphics memory is short", cfg.guard); ch = ch or c
    c, cfg.guard_watch = imgui.checkbox("Safety guard: lower it further when frames run long", cfg.guard_watch); ch = ch or c
    c, cfg.guard_refuse_over = imgui.checkbox("Safety guard: no split while graphics memory is already over budget", cfg.guard_refuse_over ~= false); ch = ch or c
    do
        local r = guard.vram or {}
        imgui.text(string.format("  now: %s; graphics memory %s of %s GB (menu estimate %s of %s GB)%s",
            GUARD_STEPS[guard.level].name, r.used and string.format("%.1f", r.used / GB) or "?", r.total and string.format("%.1f", r.total / GB) or "?",
            r.menu_used and string.format("%.1f", r.menu_used) or "?", r.menu_usable and string.format("%.1f", r.menu_usable) or "?",
            guard.cap and string.format("; %d views at most", guard.cap) or ""))
        if guard.steps > 0 then imgui.text(string.format("  guard steps: %d; last: %s", guard.steps, tostring(guard.why))) end
        local nv = native()
        imgui.text(nv and string.format("  native plugin %s%s", tostring(nv.version),
            (r.os_budget and string.format(": OS budget %.1f GB, in use %.1f GB", r.os_budget / GB, r.os_usage / GB) or "")
            .. (guard.gpu_avg and string.format("; GPU frame %.1f ms (avg %.1f)", guard.gpu_last or 0, guard.gpu_avg) or ""))
            or "  native plugin: not installed (optional)")
        if imgui.button("Read graphics memory now") then vram_read() end
    end
    c, cfg.fg_auto_off = imgui.checkbox("Turn frame generation off during co-op (back on after)", cfg.fg_auto_off); ch = ch or c
    if fg.held or fg.n_hold > 0 then
        imgui.text(string.format("  frame generation %s: %d of %d switches; held %d, put back %d, new objects %d", fg.held and "held off" or "not held", fg.n_obj, #FG_OBJS, fg.n_hold, fg.n_release, fg.n_new or 0))
    end
    c, cfg.layout = imgui.combo("Layout with 2 players", cfg.layout, { "Auto (side by side on wide screens)", "Side by side", "Top and bottom" }); ch = ch or c
    c, cfg.layout3 = imgui.combo("Layout with 3 players", cfg.layout3, { "Auto (three across on wide screens)", "Three across", "2 x 2 grid" }); ch = ch or c
    c, cfg.spare = imgui.combo("3 players in the 2 x 2 grid: fourth quarter", cfg.spare, { "Blank", "The party from above" }); ch = ch or c
    c, cfg.layout4 = imgui.combo("Layout with 4 players", cfg.layout4, { "2 x 2 grid", "Four across" }); ch = ch or c
    c, cfg.menus_keep = imgui.checkbox("Keep the split behind the pause menu (every other menu gets the whole screen)", cfg.menus_keep); ch = ch or c
    if imgui.tree_node("Players' cameras") then
        c, cfg.cam_distance = imgui.slider_float("Distance (m)", cfg.cam_distance, 2.0, 8.0, "%.1f"); ch = ch or c
        c, cfg.cam_height = imgui.slider_float("Height (m)", cfg.cam_height, 0.8, 2.5, "%.2f"); ch = ch or c
        c, cfg.cam_speed = imgui.slider_float("Turn speed", cfg.cam_speed, 0.5, 6.0, "%.1f"); ch = ch or c
        c, cfg.stick_game = imgui.checkbox("   ... as the game turns its own camera (2.6 = its speed, with your camera speed options)", cfg.stick_game ~= false); ch = ch or c
        c, cfg.gyro_speed = imgui.slider_float("Gyro aim speed (1.0 = the game's)", cfg.gyro_speed or 1.0, 0.1, 2.0, "%.2f"); ch = ch or c
        c, cfg.invert_x = imgui.checkbox("Invert left / right", cfg.invert_x); ch = ch or c
        c, cfg.invert_y = imgui.checkbox("Invert up / down", cfg.invert_y); ch = ch or c
        c, cfg.fov_scale = imgui.slider_float("Field of view (all views)", cfg.fov_scale, 0.7, 1.6, "x%.2f"); ch = ch or c
        do -- dev13: players 2-4 each pick a Camera Distance preset
            local CD = rawget(_G, "CameraDistance_API")
            local okp, list = pcall(function() return CD and CD.presets and CD.presets() end)
            if okp and list and #list > 0 then
                local names = { "This mod's Distance / Height" }
                for _, pr in ipairs(list) do names[#names + 1] = pr.name end
                cfg.pcam = cfg.pcam or {}
                for p = 2, 4 do
                    local c2, v2 = imgui.combo("Player " .. p .. "'s camera (Camera Distance preset)", (tonumber(cfg.pcam["p" .. p]) or 0) + 1, names)
                    if c2 then cfg.pcam["p" .. p] = v2 - 1; ch = true end
                end
                imgui.text("Player 1's camera is Camera Distance's own preset.")
            end
        end
        c, cfg.turn_flip = imgui.checkbox("Players walk the wrong way: flip", cfg.turn_flip); ch = ch or c
        imgui.tree_pop()
    end
    if imgui.tree_node("Picture and sound") then
        c, cfg.divider = imgui.checkbox("Lines between the views", cfg.divider); ch = ch or c
        c, cfg.post_effects = imgui.checkbox("Copy the picture settings to the other views", cfg.post_effects); ch = ch or c
        c, cfg.mirror = imgui.checkbox("Keep hidden cameras on yours in one view (nameplate placement)", cfg.mirror); ch = ch or c
        c, cfg.own_pfx_light = imgui.checkbox("Players 3-4's views get the game's brightness and colour (from the next start)", cfg.own_pfx_light); ch = ch or c
        c, cfg.own_pfx = imgui.checkbox("...also to players 3-4's cameras (crash test, from the next start)", cfg.own_pfx); ch = ch or c
        c, cfg.shadows = imgui.checkbox("Shadows in every view", cfg.shadows); ch = ch or c
        do -- dev12
            local cur = cfg.sound_from or 2
            imgui.text("Sound heard from")
            local c1 = imgui.checkbox("   Player 1's view (the game's own)##sfrom1", cur == 1)
            local c2 = imgui.checkbox("   The middle of the players##sfrom2", cur == 2)
            if c1 and cur ~= 1 then cfg.sound_from = 1; ch = true end
            if c2 and cur ~= 2 then cfg.sound_from = 2; ch = true end
            if (cfg.sound_from or 2) == 2 then
                local c3, v3 = imgui.checkbox("      ... far apart: the player who is fighting or casting##sfollow", cfg.sound_follow ~= false)
                if c3 then cfg.sound_follow = v3; ch = true end
            end
        end
        c, cfg.fit_hud = imgui.checkbox("Fit the game's HUD to player 1's view", cfg.fit_hud); ch = ch or c
        if not cfg.fit_hud then pcall(gui_restore) end
        c, cfg.hud_stretch = imgui.checkbox("   ... at its true shape and a readable size when player 1's view is narrow (side by side, three or four across)", cfg.hud_stretch ~= false); ch = ch or c
        do
            local c2, v2 = imgui.slider_float("   HUD size##hudsize", cfg.hud_size or 0.75, 0.5, 1.0, "%.2f")
            if c2 then cfg.hud_size = v2; ch = true end
        end
        c, cfg.subs_shared = imgui.checkbox("   Spoken lines of pawns and people across all views, not only player 1's", cfg.subs_shared ~= false); if c then ch = true; pcall(S.subs.restore); pcall(gui_restore) end
        c, cfg.map_shared = imgui.checkbox("   Minimap between the views, for every player (middle of a grid)", cfg.map_shared ~= false); if c then ch = true; pcall(S.map.restore); pcall(gui_restore) end
        if cfg.map_shared then c, cfg.map_views = imgui.checkbox("      ... drawn across the line (untick if you see only half of it: it then sits in player 1's corner)", cfg.map_views ~= false); ch = ch or c end
        c, cfg.map_big = imgui.checkbox("   Players and pawns on the big map", cfg.map_big ~= false); ch = ch or c
        imgui.text(string.format("   HUD fit: %s, %d panels stretched, %d pieces sized, scan %.1f ms", tostring(GUIFIT.mode), STRETCH.n_ra, STRETCH.n_pieces, GUIFIT.scan_ms or 0))
        c, cfg.listener = imgui.checkbox("Also a second listener at player 2's camera (experimental; from the next start)", cfg.listener); ch = ch or c
        c, cfg.see_through = imgui.checkbox("See through walls near player 2's camera (from the next start)", cfg.see_through); ch = ch or c
        c, cfg.no_near_fade = imgui.checkbox("The party doesn't fade out when player 1's camera is close", cfg.no_near_fade); ch = ch or c
        if cfg.no_near_fade then
            c, cfg.near_hide = imgui.checkbox("Hide a party member only in the view whose camera is right against them", cfg.near_hide); ch = ch or c
        end
        c, cfg.keep_seen = imgui.checkbox("Draw what the other views see even when player 1's camera does not", cfg.keep_seen); ch = ch or c
        c, cfg.occlusion_views = imgui.checkbox("Lamps and objects hide only when no view sees them (stops rooms flickering)", cfg.occlusion_views ~= false); ch = ch or c
        c, cfg.far_warn = imgui.checkbox("Warn a player who is far from the Arisen (soft violet edge, arrow and distance)", cfg.far_warn ~= false); ch = ch or c
        c, cfg.far_dist = imgui.slider_int("   from how far, metres (also when hold D-pad down teleports back)", math.floor(tonumber(cfg.far_dist) or 100), 50, 300); ch = ch or c
        c, cfg.world_views = imgui.checkbox("The world is loaded around every player, not only the Arisen", cfg.world_views ~= false); ch = ch or c
        c, cfg.world_life = imgui.checkbox("Enemies, people and objects appear around every player (being tested)", cfg.world_life == true); ch = ch or c
        if S.life.n > 0 or S.life.err > 0 then imgui.text(string.format("  %d kept for players far from the Arisen%s", S.life.n, S.life.err > 0 and " (errors: " .. S.life.err .. ")" or "")) end
        c, cfg.grass_views = imgui.checkbox("Grass loads around every player's view (not only player 1's)", cfg.grass_views ~= false); ch = ch or c
        c, cfg.grass_all = imgui.checkbox("   ... and every loaded area stays drawn (turning changes no light or shadow)", cfg.grass_all ~= false); ch = ch or c
        c, cfg.light_steady = imgui.checkbox("Keep the light on rocks steady while split, whichever way anyone turns", cfg.light_steady ~= false); ch = ch or c
        c, cfg.light_grid = imgui.checkbox("Rebuild the bounced light when the split starts (rocks stay the same when player 1 turns)", cfg.light_grid ~= false); ch = ch or c
        if cfg.grass_views then imgui.text(string.format("   grass: %d asks, %d areas added, %d refreshes, %d errors", S.grass.calls, S.grass.added, S.grass.pokes, S.grass.err)) end
        imgui.tree_pop()
    end
    imgui.text(S.active and ("Split (" .. tostring(S.kind) .. ")") or ("One view" .. (st.suspended_by and (" (paused: " .. st.suspended_by .. ")") or (st.why_off and (" (" .. st.why_off .. ")") or ""))))
    imgui.text(string.format("frames %d, views made %d, stops %d, stick turns %d, angle fixes %d, kept drawn %d, errors %d",
        st.frames, st.starts, st.stops, st.turns, st.angle_fix, st.kept, st.errors))
    imgui.text(string.format("View swaps for players 2+'s input: %d (restored %d, missed %d)", swap.n, swap.restores, swap.missed or 0))
    c, cfg.proc_view_swap = imgui.checkbox("Players 2+'s lock-on and spell aim use their own view", cfg.proc_view_swap); ch = ch or c
    c, cfg.aim_frame_on = imgui.checkbox("Players 2-4 aiming a bow: the game's aim camera framing (over the shoulder; test)", cfg.aim_frame_on == true); ch = ch or c
    imgui.text(string.format("  aim framing from %s: right %.2f m, %.2f m behind the aim point", AIM_SHAPE.src, AIM_SHAPE.side, AIM_SHAPE.back - AIM_SHAPE.pog_back))
    c, cfg.arisen_aim_own_view = imgui.checkbox("The Arisen played by player 2+ aims his spells along that player's view", cfg.arisen_aim_own_view); ch = ch or c
    c, cfg.arisen_effect_own_view = imgui.checkbox("... and his chant effect faces that player's view", cfg.arisen_effect_own_view ~= false); ch = ch or c
    c, cfg.arisen_bow_own_view = imgui.checkbox("... and his arrows, throws and pulls go where that player looks", cfg.arisen_bow_own_view ~= false); ch = ch or c
    c, cfg.arisen_lance_own_view = imgui.checkbox("... and his guided lance: that player's view follows it and their stick steers it", cfg.arisen_lance_own_view ~= false); ch = ch or c
    c, cfg.bow_rings_own_view = imgui.checkbox("... and his Magick Archer rings are drawn in that player's view", cfg.bow_rings_own_view ~= false); ch = ch or c
    if S.bowrings.n > 0 then imgui.text(string.format("   Magick Archer rings: %s, %d frames, %d errors %s", S.bowrings.e and "in their view" or "the game's", S.bowrings.calls, S.bowrings.err, S.bowrings.last_err or "")) end
    if S.fxswap then imgui.text(string.format("   chant effect frames %d, put back %d, player 1 processor %d", S.fxswap.n, S.fxswap.restores, S.fxswap.p1)) end
    imgui.text(string.format("Arisen aim fixes: %d (skipped %d, errors %d)", aimfix.n, aimfix.skips, aimfix.err))
    c, cfg.hud_pos_fix = imgui.checkbox("Enemy bars and prompts in player 1's view placed for his view", cfg.hud_pos_fix ~= false); ch = ch or c
    imgui.text(string.format("   %d layers placed, scan %.1f ms%s", WF.n, WF.scan_ms, WF.err and (", error: " .. WF.err) or ""))
    if st.last_error then imgui.text_colored("Last error: " .. st.last_error, 0xFF6060FF) end
    for key, v in pairs(V.ex) do -- 0.2.1-dev1: how much of the main view's look each view copies
        local n, held = 0, 0
        for _, e in ipairs(v.pfx or {}) do n = n + #e.props; held = held + #(e.held or {}) end
        local d = S.pfx_diag[key]
        imgui.text(string.format("View %s look: %d effects, %d settings copied, %d held%s", tostring(key), #(v.pfx or {}), n, held,
            d and string.format(" (read again %d times, last after %s)", d.resyncs, tostring(d.why)) or ""))
    end
    c, cfg.view_scale = imgui.slider_float("Render scale of players 2-4's views (from the next start)", cfg.view_scale, 0.5, 1.0, "%.2f"); ch = ch or c
    if S.iq then imgui.text("Image quality: " .. S.iq) end
    if S.ro_after then imgui.text("Player 2's output id: " .. S.ro_after .. ", hidden by " .. tostring(S.hide_method)) end
    c, cfg.p2_output_id = imgui.slider_int("Player 2's output id (0 = auto, test only)", cfg.p2_output_id, 0, 16); ch = ch or c
    if ch then save_cfg() end
    imgui.text("Split-screen findings and code ideas: guitarguy1104 (DD2CouchCoop).")
    imgui.tree_pop()
end)

if _G.DPC_API then setup(_G.DPC_API)
else
    _G.DPC_API_QUEUE = _G.DPC_API_QUEUE or {}
    table.insert(_G.DPC_API_QUEUE, setup)
end

-- 0.2.2-dev19: detail by distance from the nearest view, not only player 1's. The game picks each character's level
-- of detail (app.lod: animation update rate, cloth, facial, AI decisions...) per section from rules; the distance rules
-- measure from player 1's camera: app.lod.rule.DistanceToCamera.evaluate(points) from its _CameraTransform, and
-- app.lod.rule.DistanceTo.evaluate(points) from its _Camera. With player 2 by a cyclops 99 m from player 1 (all 13 of
-- its distance sections on DistanceToCamera), the cyclops was animated every other frame, and so was its lock-on update
-- (LockOnTarget.lateUpdate is a motion callback): player 2's spell lock held a part only every other frame (DPC
-- tools/capture test_split_lockon.py, recorded frame by frame: lock list filled exactly on the frames the cyclops was
-- updated). Now, in split, the rule is asked again with each player 2-4's view and the most detailed level wins
-- (lower = more detail): what is close to any player gets the detail it gets in solo. Measured: the cyclops updated
-- every frame, player 2's lock held a part 95% of the chant (6 flips; before: 29-48%, 470-817 flips). Cost about
-- 3 fps (70.8 -> 67.2 with two views). Switch cfg.lod_per_view.
S.lodv = { n = 0, better = 0, err = 0 }
local function lod_hook(tname, field, key)
    local td = sdk.find_type_definition(tname)
    local m = td and td:get_method("evaluate")
    if not m then return end
    sdk.hook(m, function(args)
        local hs = thread.get_hook_storage()
        hs.a = nil
        if S.lodv.inner or not S.active or cfg.lod_per_view == false or S.lodv.err > 20 then return end
        hs.a = { args[2], args[3] }
    end, function(rv)
        local hs = thread.get_hook_storage()
        local a = hs.a
        hs.a = nil
        if not a then return rv end
        local lod = sdk.to_int64(rv) & 0xffffffff
        if lod == 0 or lod >= 0x80000000 then return rv end
        local best = lod
        local ok, err = pcall(function()
            local rule = sdk.to_managed_object(a[1])
            local pts = sdk.to_managed_object(a[2])
            local f0 = rule:get_field(field)
            S.lodv.inner = true
            for p, v in pairs(V.ex) do
                if type(p) == "number" and p >= 2 and v and v[key] then
                    rule:set_field(field, v[key])
                    local l = rule:call("evaluate", pts)
                    if type(l) == "number" and l >= 0 and l < best then best = l end
                end
            end
            rule:set_field(field, f0)
            S.lodv.inner = false
        end)
        S.lodv.inner = false
        S.lodv.n = S.lodv.n + 1
        if not ok then S.lodv.err = S.lodv.err + 1; S.lodv.last_err = tostring(err) end
        if best < lod then S.lodv.better = S.lodv.better + 1; return sdk.to_ptr(best) end
        return rv
    end)
end
lod_hook("app.lod.rule.DistanceToCamera", "_CameraTransform", "t")
lod_hook("app.lod.rule.DistanceTo", "_Camera", "cam")
-- app.lod.rule.OcclusionCheck.evaluate returns _LodAtOccluding while the character's app.OcclusionChecker says it is
-- hidden (Occluding bit 1), from rays cast from player 1's camera only. Players 2-4 have no such check, so in split a
-- character hidden from player 1 but closer to another player's view than to player 1's camera is not lowered for
-- being hidden (it may be in plain sight in that view): detail can only go up, never down.
do
    local td = sdk.find_type_definition("app.lod.rule.OcclusionCheck")
    local m = td and td:get_method("evaluate")
    if m then
        sdk.hook(m, function(args)
            local hs = thread.get_hook_storage()
            hs.p = nil
            if not S.active or cfg.lod_per_view == false then return end
            hs.p = args[3]
        end, function(rv)
            local hs = thread.get_hook_storage()
            local pa = hs.p
            hs.p = nil
            if not pa or (sdk.to_int64(rv) & 0xffffffff) == 0 then return rv end
            local keep = true
            pcall(function()
                local pts = sdk.to_managed_object(pa)
                if not pts or pts:get_size() < 1 then return end
                local q = pts:get_element(0)
                local function d2(t) local c = t:call("get_Position"); return (c.x - q.x) ^ 2 + (c.y - q.y) ^ 2 + (c.z - q.z) ^ 2 end
                local mc = main_ctrl()
                local mt = mc and mc:get_field("_Transform")
                if not mt then return end
                local dm = d2(mt)
                for p, v in pairs(V.ex) do
                    if type(p) == "number" and p >= 2 and v and v.t and d2(v.t) < dm then keep = false end
                end
            end)
            if keep then return rv end
            S.lodv.occl = (S.lodv.occl or 0) + 1
            return sdk.to_ptr(0)
        end)
    end
end

log("loaded " .. VERSION)
