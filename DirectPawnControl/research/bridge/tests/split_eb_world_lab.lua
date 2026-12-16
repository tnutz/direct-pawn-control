-- split_eb_world_lab.lua (Claude, 2026-12-10, the main test PC bot run): can the game's own enemy bar (app.ui020601) draw
-- in-scene in every split view? Experiment through the agent bridge (eval this file's text, then call _G.EBW.*).
-- Idea: a ui020601 bar is a screen GUI (via.gui.View ViewType 0) that lateUpdate moves to getScreenPos(over-head
-- point, main camera) each frame (Root +0x60 = View Position). via.gui.View also has ViewType 1 (World): the GUI is
-- then drawn in 3D at its GameObject's transform, by every camera whose RenderOutput bit is in the GUI's
-- RenderOutputID. So: World view, RenderOutputID = every view's bit, GameObject at the over-head point facing the
-- cameras, View Position zeroed after the game's lateUpdate. Everything put back by EBW.off().
-- Read-outs: EBW.st (n hooked frames, bars switched, last error), EBW.info() (a bar's current GUI settings).
if _G.EBW and _G.EBW.installed then return "already installed: EBW.on{...} / EBW.off() / EBW.info()" end
local EBW = { installed = true, active = false, scale = 0.004, outputs = 1 | 4 | 2 | 16, depth = false,
    st = { n = 0, set = 0, put_back = 0, err = 0 }, orig = {} }
_G.EBW = EBW
local GUI_T = sdk.typeof("via.gui.GUI")
local EB_T = sdk.typeof("app.ui020601")
local V3 = sdk.find_type_definition("via.vec3")

local function gui_of(g)
    local gui = g:get_field("CachedGUI")
    if gui then return gui end
    return g:call("get_GameObject"):call("getComponent(System.Type)", GUI_T)
end

local function cams()
    -- every view's camera position (Split Screen's view list when split, else the main camera)
    local out = {}
    pcall(function()
        local R = require("DirectPawnControl/shared").R
        for _, v in ipairs(R.views_now and R.views_now() or {}) do
            if v.pos then out[#out + 1] = { x = v.pos[1], y = v.pos[2], z = v.pos[3] } end
        end
    end)
    if #out == 0 then
        local c = sdk.get_primary_camera()
        if c then out[1] = c:call("get_GameObject"):call("get_Transform"):call("get_Position") end
    end
    return out
end

-- yaw-only facing: the bar's front (-Z of the GUI plane, measured) toward the average camera
local function face_quat(px, pz, cl)
    local sx, sz, n = 0, 0, 0
    for _, c in ipairs(cl) do sx = sx + c.x; sz = sz + c.z; n = n + 1 end
    if n == 0 then return nil end
    local dx, dz = sx / n - px, sz / n - pz
    local yaw = math.atan(dx, dz) + (EBW.yaw_add or 0)
    local q = Quaternion.new(0, 0, 0, 1)
    q.y = math.sin(yaw * 0.5); q.w = math.cos(yaw * 0.5)
    return q
end

local function apply_one(g, cl)
    local gui = gui_of(g)
    if not gui then return end
    local view = gui:call("get_View")
    local go = g:call("get_GameObject")
    local tr = go:call("get_Transform")
    local a = g:get_address()
    if not EBW.orig[a] then
        local sc = tr:call("get_LocalScale")
        local lp = tr:call("get_LocalPosition")
        local lr = tr:call("get_LocalRotation")
        EBW.orig[a] = { g = g:add_ref(), gui = gui:add_ref(), view = view:add_ref(), tr = tr:add_ref(),
            vt = view:call("get_ViewType"), out = gui:call("get_RenderOutputID"), dt = view:call("get_DepthTest"),
            sc = { sc.x, sc.y, sc.z }, lp = { lp.x, lp.y, lp.z }, lr = { lr.x, lr.y, lr.z, lr.w } }
        view:call("set_ViewType", 1)
        gui:call("set_RenderOutputID", EBW.outputs)
        view:call("set_DepthTest", EBW.depth)
        EBW.st.set = EBW.st.set + 1
    end
    -- the over-head point (universal -> local as DPC's R.eb_calc), the game's own
    local pc = g:get_field("PosCtrl")
    local ch = g:get_field("CompChara")
    if not (pc and ch) then return end
    local ctr = ch:call("get_Transform")
    local p, u = ctr:call("get_Position"), ctr:call("get_UniversalPosition")
    local x, y, z = pc:read_double(0x88) - (u.x - p.x), pc:read_double(0x90) - (u.y - p.y), pc:read_double(0x98) - (u.z - p.z)
    if not ((x - p.x) ^ 2 + (z - p.z) ^ 2 < 400 and math.abs(y - p.y) < 30) then x, y, z = p.x, p.y + 2.0, p.z end
    y = y + (EBW.lift or 0.3)
    tr:call("set_Position", Vector3f.new(x, y, z))
    local q = face_quat(x, z, cl)
    if q then tr:call("set_Rotation", q) end
    local s = EBW.scale
    tr:call("set_LocalScale", Vector3f.new(s, s, s))
    -- the game moved the view to a screen point this frame; in world space that is an offset: zero it
    local vp = view:call("get_Position")
    vp.x, vp.y, vp.z = EBW.vx or 0, EBW.vy or 0, 0
    view:call("set_Position", vp)
end

local function put_back(a)
    local o = EBW.orig[a]
    if not o then return end
    pcall(function()
        if sdk.is_managed_object(o.view) then o.view:call("set_ViewType", o.vt); o.view:call("set_DepthTest", o.dt) end
        if sdk.is_managed_object(o.gui) then o.gui:call("set_RenderOutputID", o.out) end
        if sdk.is_managed_object(o.tr) then
            o.tr:call("set_LocalScale", Vector3f.new(o.sc[1], o.sc[2], o.sc[3]))
            o.tr:call("set_LocalPosition", Vector3f.new(o.lp[1], o.lp[2], o.lp[3]))
            local q = Quaternion.new(o.lr[4], o.lr[1], o.lr[2], o.lr[3]); q.x, q.y, q.z, q.w = o.lr[1], o.lr[2], o.lr[3], o.lr[4]
            o.tr:call("set_LocalRotation", q)
        end
    end)
    EBW.orig[a] = nil
    EBW.st.put_back = EBW.st.put_back + 1
end

local m = sdk.find_type_definition("app.ui020601"):get_method("lateUpdate")
sdk.hook(m, function(args)
    if EBW.active then thread.get_hook_storage().g = args[2] end
end, function(rv)
    if not EBW.active then return rv end
    local stg = thread.get_hook_storage()
    local gp = stg.g
    stg.g = nil
    if not gp then return rv end
    local ok, e = pcall(function()
        local g = sdk.to_managed_object(gp)
        if not g then return end
        EBW.st.n = EBW.st.n + 1
        if g:get_field("FlowNow") ~= 1 and not EBW.orig[g:get_address()] then return end
        apply_one(g, EBW.cl or {})
    end)
    if not ok then EBW.st.err = EBW.st.err + 1; EBW.st.last_err = tostring(e) end
    return rv
end)
re.on_pre_application_entry("UpdateBehavior", function()
    if EBW.active then local ok, cl = pcall(cams); if ok then EBW.cl = cl end end
end)

function EBW.on(t)
    for k, v in pairs(t or {}) do EBW[k] = v end
    EBW.active = true
    return "on"
end
function EBW.off()
    EBW.active = false
    for a in pairs(EBW.orig) do put_back(a) end
    return "off, put back " .. EBW.st.put_back
end
function EBW.info()
    local out = {}
    local sm = sdk.get_native_singleton("via.SceneManager")
    local sc = sdk.call_native_func(sm, sdk.find_type_definition("via.SceneManager"), "get_CurrentScene")
    local arr = sc:call("findComponents(System.Type)", EB_T)
    for i = 0, arr:get_size() - 1 do
        local g = arr:get_element(i)
        pcall(function()
            local gui = gui_of(g)
            local v = gui:call("get_View")
            local go = g:call("get_GameObject")
            local p = go:call("get_Transform"):call("get_Position")
            local vp = v:call("get_Position")
            local ss = v:call("get_ScreenSize")
            out[#out + 1] = string.format("%s flow %s draw %s vt %s out %s depth %s ss %.0fx%.0f vpos %.0f,%.0f go %.1f,%.1f,%.1f",
                tostring(go:call("get_Name")), tostring(g:get_field("FlowNow")), tostring(go:call("get_DrawSelf")),
                tostring(v:call("get_ViewType")), tostring(gui:call("get_RenderOutputID")), tostring(v:call("get_DepthTest")),
                ss.w, ss.h, vp.x, vp.y, p.x, p.y, p.z)
        end)
    end
    return out
end
re.on_script_reset(function() pcall(EBW.off) end)
return "installed"
