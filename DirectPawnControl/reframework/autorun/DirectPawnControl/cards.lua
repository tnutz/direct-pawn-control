-- Direct Pawn Control: co-op player cards, skill windows and world bars.
-- Part of DirectPawnControl.lua, which loads the files in this folder in order (this one is 21 of 26).
-- Never run on its own: REFramework only runs the files directly in reframework/autorun.
local S = require("DirectPawnControl/shared")
local cfg, R, field, JOB_NAMES, VOCATION_ACTION_NAMES = S.cfg, S.R, S.field, S.JOB_NAMES, S.VOCATION_ACTION_NAMES
local skill_name, state, coop, coop_pad_values = S.skill_name, S.state, S.coop, S.coop_pad_values

-- 0.9.172: one player's skill list window (player 2's, and players 3+'s beside their bars). pivot_x 0 = the window's
-- left edge at wx, 1 = its right edge. The window is always closed, whatever goes wrong inside (an error here left it
-- open once: ImGui "Missing End()").
R.palette_draw = function(s, pn, win, wx, wy, pivot_x)
    if cfg.coop_player_card ~= false and R.card_req then return R.card_req(s, pn, win, wx, wy, pivot_x) end
    imgui.set_next_window_pos(Vector2f.new(wx, wy), 1, Vector2f.new(pivot_x or 0.0, 1.0))
    imgui.begin_window(win, nil, (1 << 0) | (1 << 1) | (1 << 3) | (1 << 6))
    local okb, errb = pcall(function()
        imgui.text_colored(string.format("Player %d: %s (%s)", pn, tostring(s.name), JOB_NAMES[s.job] or "Pawn"), 0xFF88EEFF)
        imgui.separator()
        local sk = s.skills or {}
        local six = (sk[5] or 0) ~= 0 or (sk[6] or 0) ~= 0
        for n = 1, 6 do
            local sid = sk[n] or 0
            if sid ~= 0 then
                local sbl = R.SLOT_BIND_LABELS or {} -- set where the table is declared (later in the file)
                local lbl = (six and sbl.six and sbl.six[n]) or sbl[n] or ("[Skill " .. n .. "]")
                local okg, gl = pcall(R.bind_label, n)
                if okg and gl then lbl = "[Num" .. n .. " / " .. tostring(gl) .. "]" end
                local inner = lbl:match("/ ([^%]]+)%]") or (lbl:gsub("[%[%]]", ""))
                local okp, pl = pcall(R.pad_label, "[" .. inner .. "]", R.dev_style(s.dev or (pn == 2 and R.tp.p2) or nil))
                imgui.text_colored(string.format("   %s  %s", okp and tostring(pl) or ("[" .. inner .. "]"), skill_name(sid, s.job)), 0xFFFFFFFF)
            end
        end
    end)
    if not okb then s.hud_err = tostring(errb) end
    imgui.end_window()
end

-- 0.9.177: one card per co-op player, a compact interface for each that behaves like the main player's. Title bar in the player's colour with name and
-- vocation; health and stamina; the skills on that player's controller buttons (the running one highlighted); the
-- D-pad item cross (what up / down will use and how many, and whose bag; the lantern). Player 1's interface is the
-- game's own. Colours: P1 blue, P2 red, P3 green, P4 gold, then repeating.

R.PLAYER_RGB = { 0x4A90E2, 0xE2584A, 0x5BC26B, 0xE2C14A }
-- 0.9.180-dev25: a line of text at a size in a view, with a soft shadow like the game's own HUD text. Fonts are loaded once
-- per size (not on the frames right after loading: the atlas is rebuilt first). align 0 left, 0.5 middle, 1 right.
R.vt_fonts = {}
R.vt = function(text, x, y, px, align, col)
    px = math.max(8, math.floor(px + 0.5))
    local now = os.clock()
    local f = R.vt_fonts[px]
    if not f then
        f = { t = now }; R.vt_fonts[px] = f
        pcall(function() f.font = imgui.load_font(nil, px) end)
    end
    local pushed = false
    if f.font and now - f.t > 0.5 then pushed = pcall(imgui.push_font, f.font) end
    local w = 0
    pcall(function() local z = imgui.calc_text_size(text); w = z and z.x or 0 end)
    if w <= 0 then w = #text * px * 0.5 end
    x = x - w * (align or 0)
    local a = (col or 0xFFFFFFFF) >> 24
    local d = math.max(1, px * 0.06)
    pcall(draw.text, text, x + d, y + d, math.floor(a * 0.75) << 24)
    pcall(draw.text, text, x, y, col or 0xFFFFFFFF)
    if pushed then pcall(imgui.pop_font) end
    return w
end
-- 0.9.180-dev15 (the hint overlapped the subtitles, in player 1's view): in split screen the take-control hint goes in player 2's view, along its bottom edge.
-- dev31 (the text sat under the health and stamina bars): under the two bars (R.pal_draw: the lower one ends at 0.967 of the view), sized by his view, not the screen.


R.hint_split = function(v)
    local px = math.max(12, v.h * 0.0135)
    local y = v.y + v.h * 0.9675 + px * 0.15
    R.vt(R.hint, v.x + v.w * (0.2760 + 0.2766 * 0.5), math.min(y, v.y + v.h - px * 1.25), px, 0.5, 0xD0E6E6E6)
end
-- 0.9.180-dev25 (reported, split screen: player 2 saw no loot prompt, and the pickup text ran across the whole screen): what a played pawn gets is also named in his player's own view, where the
-- game names it in player 1's (right side, a little below the middle). R.got_note is called from the item award hook
-- (numbers only there); whose it is and the name are worked out here, in the frame.

R.got = { q = {}, show = {}, n = 0 }
R.got_note = function(id, num, who)
    local q = R.got.q
    for i = 1, #q do if q[i].id == id and q[i].who == who then return end end -- the award calls itself for some items
    if R.view_list and #R.got.q < 32 then R.got.q[#R.got.q + 1] = { id = id, num = num, who = who } end
end
R.got_tick = function()
    local G = R.got
    if #G.q == 0 and #G.show == 0 then return end
    local views = R.views_now and R.views_now()
    if not views then G.q, G.show = {}, {}; return end
    local now = os.clock()
    if #G.q > 0 then
        local q = G.q
        G.q = {}
        local who = {}
        local function add(pn, ch)
            if not (pn and pn >= 2 and ch) then return end
            local ok, id = pcall(ch.call, ch, "get_CharaID")
            if ok and tonumber(id) then who[tonumber(id) & 0xFFFFFFFF] = pn end
        end
        if coop.active and not (R.cp and R.cp.on and R.cp.arisen_side == 2) then add(2, state.pawn_chara) end
        if R.s2 and R.s2.active then add(R.s2.player or 2, R.s2.chara) end
        for pn, sl in pairs(R.np and R.np.slots or {}) do if sl.active then add(pn, sl.chara) end end
        if R.cp and R.cp.on and R.cp.arisen_side == 2 then add(2, state.arisen_chara) end
        G.name_m = G.name_m or sdk.find_type_definition("app.GUIBase"):get_method("getItemName(System.Int32)")
        for _, e in ipairs(q) do
            local pn = who[e.who]
            if pn then
                local ok, nm = pcall(G.name_m.call, G.name_m, nil, e.id)
                if ok and nm and tostring(nm) ~= "" then
                    G.n = G.n + 1
                    G.show[#G.show + 1] = { pn = pn, t = now, text = tostring(nm) .. ((e.num or 1) > 1 and ("  x" .. tostring(e.num)) or "") }
                end
            end
        end
    end
    local row = {}
    for i = #G.show, 1, -1 do
        local e = G.show[i]
        local age = now - e.t
        local v = R.view_of(views, e.pn)
        if age > 4.0 or not v then table.remove(G.show, i)
        else
            local n = row[e.pn] or 0
            row[e.pn] = n + 1
            if n < 6 then
                local a = math.floor(255 * math.max(0.0, math.min(1.0, math.min(age / 0.2, (4.0 - age) / 0.6))))
                local px = v.h * 0.020
                R.vt(e.text, v.x + v.w * 0.955, v.y + v.h * 0.50 - n * px * 1.7, px, 1.0, (a << 24) | 0xF0F0F0)
            end
        end
    end
end
R.abgr = function(rgb, a)
    return ((a or 0xFF) << 24) | ((rgb & 0xFF) << 16) | (rgb & 0xFF00) | ((rgb >> 16) & 0xFF)
end
-- dev22 (the palette changed height when L1 was held; the game has a fixed place for each button): the controller's shape, fixed size. Shoulders on top, face buttons as a
-- diamond; each place shows what that button does now (the actions; the skills while the skill shift is held, as
-- the game's palette does); a held button lights up. Read from the game's own assignment (R.bind.list).
-- dev30 (reported: the Arisen on keyboard and mouse showed PlayStation buttons): player 1 on keyboard and mouse gets his own keys,
-- from the game's key bindings (R.kbind, read from KeyBindController), in fixed spots like the pad card.

R.KB_EXTRA = { [1] = "Left mouse", [2] = "Right mouse", [4] = "Middle mouse", [5] = "Mouse 4", [6] = "Mouse 5",
               [0x10] = "Shift", [0x11] = "Ctrl", [0x12] = "Alt", [0xA0] = "Shift", [0xA1] = "R Shift", [0xA2] = "Ctrl",
               [0xA3] = "R Ctrl", [0xA4] = "Alt", [0xA5] = "R Alt" }
R.kb_key = function(action)
    local a = S.ACTION_ENUM and S.ACTION_ENUM[action]
    local ks = a and R.kbind and R.kbind[a]
    local k = ks and ks[1]
    if not k then return nil end
    return R.KB_EXTRA[k] or R.vk_name(k)
end
R.card_short = function(t, n)
    t = tostring(t or "")
    n = n or 17
    if #t > n then return t:sub(1, n - 1) .. "." end
    return t
end
R.card_kb_grid = function(s, shift, held)
    local sk = s.skills or {}
    local items
    if shift then
        items = { { "Shift1", "Skills" } }
        for n = 1, 6 do
            if (sk[n] or 0) ~= 0 then items[#items + 1] = { "Skill" .. n, skill_name(sk[n], s.job) } end
        end
    else
        items = { { "AttackS", "Light attack" }, { "AttackL", "Heavy attack" }, { "JobSpecialAction", VOCATION_ACTION_NAMES[s.job] or "Vocation" },
                  { "Jump", "Jump" }, { "Dash", "Dash" }, { "Grab", "Grab" }, { "Sheathe", "Sheathe / draw" }, { "Shift1", "Skills (hold)" },
                  { "Interact", "Interact" } }
    end
    local w = cfg.card_grid_w or 460
    if not imgui.begin_table("kb##" .. tostring(s.name), 2, (4 << 13), Vector2f.new(w, 0), 0) then return end
    local okt, errt = pcall(function()
        for i = 1, 10 do -- always five rows of two: the card keeps its size
            if i % 2 == 1 then imgui.table_next_row() end
            imgui.table_next_column()
            local e = items[i]
            if e then
                local key = R.kb_key(e[1])
                local on = held(e[1])
                imgui.text_colored("[" .. (key or "?") .. "] " .. R.card_short(e[2], 18), on and 0xFF66DDFF or (shift and 0xFFFFFFFF or 0xFFCCCCCC))
            else
                imgui.text(" ")
            end
        end
    end)
    imgui.end_table()
    if not okt then error(errt) end
end
R.card_pad_grid = function(s, shift, held, glyph, btn)
    if s.kb then return R.card_kb_grid(s, shift, held) end
    local pv = coop_pad_values()
    local B = { L1 = pv.LTrigTop or 0x100, L2 = pv.LTrigBottom or 0x200, R1 = pv.RTrigTop or 0x400, R2 = pv.RTrigBottom or 0x800,
                Tri = pv.RUp or 0x10, Sq = pv.RLeft or 0x40, Ci = pv.RRight or 0x80, Cr = pv.RDown or 0x20 }
    local ACT = { "AttackS", "AttackL", "JobSpecialAction", "Jump", "Dash", "Grab", "Sheathe", "Interact" }
    local NAMES = { AttackS = "Light attack", AttackL = "Heavy attack", JobSpecialAction = VOCATION_ACTION_NAMES[s.job] or "Vocation",
                    Jump = "Jump", Dash = "Dash", Grab = "Grab", Sheathe = "Sheathe / draw", Interact = "Interact" }
    local sk = s.skills or {}
    local bp = R.bind and R.bind.pad or {}
    local function what(mask)
        if shift then
            if mask == B.L1 then return "Skills", true end
            for n = 1, 6 do
                if (sk[n] or 0) ~= 0 and bp[n] == mask then return skill_name(sk[n], s.job), held("Skill" .. n) end
            end
            return "", false
        end
        if mask == B.L1 then return "Skills (hold)", false end
        for _, a in ipairs(ACT) do
            for _, e in ipairs(R.bind and R.bind.list or {}) do
                if e.name == a and e.pad == mask and not e.pre then return NAMES[a], held(a) end
            end
        end
        return "", false
    end
    local function cell(key)
        local mask = B[key]
        local t, on = what(mask)
        local g = glyph(R.btn_text(mask) or key)
        if t == "" then imgui.text_colored(g, 0xFF606060) return end
        imgui.text_colored(g .. " " .. R.card_short(t, 16), on and 0xFF66DDFF or (shift and 0xFFFFFFFF or 0xFFCCCCCC))
    end
    local w = cfg.card_grid_w or 360
    if not imgui.begin_table("pad##" .. tostring(s.name), 3, (4 << 13), Vector2f.new(w, 0), 0) then return end
    -- the table is always closed, whatever goes wrong inside (an open ImGui table / window can take the game down)
    local okt, errt = pcall(function()
    local rows = { { "L2", nil, "R2" }, { "L1", nil, "R1" }, { nil, "Tri", nil }, { "Sq", nil, "Ci" }, { nil, "Cr", nil } }
    for _, r in ipairs(rows) do
        imgui.table_next_row()
        for c = 1, 3 do
            imgui.table_next_column()
            if r[c] then cell(r[c]) else imgui.text(" ") end
        end
    end
    -- chord skills (slots 5 / 6) keep one fixed row
    local six = (sk[5] or 0) ~= 0 or (sk[6] or 0) ~= 0
    imgui.table_next_row()
    for c = 1, 3 do
        imgui.table_next_column()
        local n = (c == 1) and 5 or ((c == 3) and 6 or nil)
        if six and n and (sk[n] or 0) ~= 0 then
            local g = glyph(R.btn_text(bp[n] or 0) or "?") -- dev30: the row is the L1 chords; "L1+" left out to fit
            imgui.text_colored(g .. " " .. R.card_short(skill_name(sk[n], s.job), 14), (shift and held("Skill" .. n)) and 0xFF66DDFF or 0xFFAAAAAA)
        else
            imgui.text(" ")
        end
    end
    end)
    imgui.end_table()
    if not okt then error(errt) end
end
-- 0.9.180-dev28 , the split-screen palette looks and sits like player 1's: in a player's own view their palette is drawn like the game's: no box, the action's name beside its button,
-- at the lower right; the two thin health / stamina lines; the D-pad orders at the lower left (the curatives and the lantern
-- while the skill button is held, as in the game). Places measured on the main test PC on player 1's half (3840 x 2160, the HUD at
-- its split size), kept in view heights from the view's corners. The names are the game's own messages (ui010201.getAtkName /
-- getAtk2Name / getUniqName and its shared ones), so they follow the game's language. Switch card_native (off: the old card).

R.ACT_MSG = {
    AttackS = { "f0e031c8-569f-4814-91b7-5b20727730e9", "c4ecd667-a721-441f-a7eb-7fd2573699c5", "7bb84be1-3348-4fc3-bac8-9e9fa367310e",
        "d2dd7e00-7eeb-4adc-804e-e851b06da082", "72653d1b-24bc-4cd6-a52d-36d1e549a39c", "7bb84be1-3348-4fc3-bac8-9e9fa367310e",
        "8f81f01e-4087-4ed3-a5d9-478052e430cd", "6dbdff9c-fd20-4140-ab88-012486178eca", "007997ee-e4f9-41cc-8755-ecb73c693c11" },
    AttackL = { "92805121-7367-4b71-be53-a8cc8d6473fd", "69620a7f-7b03-4283-844a-7b1a8e814a84", "1467fdf8-d6ea-4ae2-a167-56dffd013326",
        "4748c29b-ec1e-4bf4-9b17-b0e9a6c326b8", "8c59f34d-fd75-4e0a-90c8-1ea2d5011fbc", "69ef211d-4679-4df6-903c-0046d3735494",
        "d5dc57b9-2fa2-4d38-abea-3a121e0870f1", "c36ef884-f912-4086-ad18-56c682694927", "d5dff9be-efb9-48fe-9c5f-ef0ee143736e" },
    JobSpecialAction = { "f727b53e-1ca4-4bda-b530-808229930a55", "ea6a0c80-0605-4a2d-88fb-227e6c68de12", "f88f0765-cc04-4469-ae1c-7c021349c61d",
        "c8673090-be90-4673-b24e-185c4f56ee5c", "ad33e17c-4937-40c6-8f27-4bde0a204cdd", "f88f0765-cc04-4469-ae1c-7c021349c61d",
        "804e0679-cec0-4541-b9aa-fe6fec2441c1", "ab2dc7ff-a911-4b3e-95e0-b10cf6ee38d0", "988c29a2-7b54-4e50-82fb-9ee3abc9628d" },
    any = { AttackS = "1d2461a7-f0c6-480e-9f69-9d8e66f77c68", AttackL = "92d640bd-133d-43a1-8ec7-9b1e1bae2ed4",
        JobSpecialAction = "8054ee29-4a2b-4060-8a7f-5e3537399451", Jump = "f1f8b964-cd5d-4fa1-b96b-d0c57f5133e2",
        Dash = "b9b70ed8-f9ad-41a7-b201-c3aebbcd58b4", Grab = "24db7bc8-9f73-42cb-a380-daa6961de482",
        Sheathe = "8b4fd36c-be27-449c-8bba-86080d965b1d", Shift1 = "a17299cb-7f6e-4213-8d40-9be12e12312b",
        Interact = "a8be83a8-c296-47ba-b13b-79c5e29ba87c", PinpointVolley = "d28d06ac-8a09-4e47-bed0-593a52493bd4",
        Cancel = "821808f4-3635-4c6d-b893-a5c4b506f0bd" },
}
R.ACT_EN = { AttackS = "Light Attack", AttackL = "Heavy Attack", JobSpecialAction = "Vocation Action", Jump = "Jump", Dash = "Dash",
    Grab = "Grab", Sheathe = "Sheathe/Draw", Shift1 = "Switch Weapon Skill", Interact = "Examine", PinpointVolley = "Pinpoint Volley", Cancel = "Cancel" }
R.act_names = { t = -100 }
R.act_name = function(action, job, arrow)
    -- dev50 (DD2.exe getUniqName): the Magick Archer's goes by the arrow in use (Conversion): 0 Pinpoint Volley, else Rivet Shot
    if action == "JobSpecialAction" and job == 8 and arrow == 0 then action = "PinpointVolley" end
    local C, now = R.act_names, os.clock()
    if now - C.t > 30 then R.act_names = { t = now }; C = R.act_names end -- the language can be changed
    local key = action .. (tostring(job or 0))
    if C[key] then return C[key] end
    local function msg(g)
        if not g then return nil end
        local ok, t = pcall(function()
            R.msg_m = R.msg_m or sdk.find_type_definition("via.gui.message"):get_method("get(System.Guid)")
            -- (this build's System.Guid has no Parse: its 16 bytes are written, the first three groups low byte first)
            local h = g:gsub("-", "")
            local id = ValueType.new(sdk.find_type_definition("System.Guid"))
            for i, at in ipairs({ 3, 2, 1, 0, 5, 4, 7, 6, 8, 9, 10, 11, 12, 13, 14, 15 }) do
                id:write_byte(at, tonumber(h:sub(i * 2 - 1, i * 2), 16))
            end
            return R.msg_m:call(nil, id)
        end)
        if ok and type(t) == "string" and t ~= "" and not t:find("<", 1, true) then return t end
        return nil
    end
    local byjob = R.ACT_MSG[action]
    local t = msg(byjob and byjob[job]) or msg(R.ACT_MSG.any[action]) or R.ACT_EN[action] or action
    C[key] = t
    return t
end
-- a button as the game draws it: a small dark tile with the button's sign. name = R.btn_text's ("Triangle", "L1", a key)
-- 2026-12-12 (it said "Triangle+Circle" in words): a
-- two-button skill is one tile per button, side by side. The first tile's inner edge (toward the diamond's middle line) stays
-- where a single tile's is; side = -1 grows to the left, 1 to the right, nil both ways. Returns the width and the middle.
R.btn_tile = function(name, cx, cy, sz, style, on, a, side)
    local one, two = name:match("^(.-[^%+])%+(.+)$")
    if one then
        local gap = sz * 0.12
        local n = select(2, two:gsub("%+", "")) + 2
        local w = n * sz + (n - 1) * gap -- every sign and two-letter name fits one sz
        local x = cx - w * 0.5
        if side == -1 then x = cx + sz * 0.5 - w elseif side == 1 then x = cx - sz * 0.5 end
        local x0 = x
        for part in name:gmatch("[^%+]+") do
            local pw = R.btn_tile(part, x + sz * 0.5, cy, sz, style, on, a)
            x = x + math.max(sz, pw) + gap
        end
        return w, x0 + w * 0.5
    end
    a = a or 1.0
    local function col(rgb, k) return (math.floor(255 * k * a) << 24) | rgb end
    local ink = on and col(0xFFFFFF, 1.0) or col(0xCDD6DA, 0.95)
    local face = style ~= "xbox" and (name == "Triangle" or name == "Square" or name == "Circle" or name == "Cross")
    local label = style == "xbox" and R.pad_label(name, "xbox") or name
    local px = sz * 0.62
    local w = sz
    if not face and #label > 1 then w = math.max(sz, px * 0.56 * #label + sz * 0.25) end
    local x, y = cx - w * 0.5, cy - sz * 0.5
    draw.filled_rect(x, y, w, sz, on and col(0x6A6A6A, 0.85) or col(0x1C1C1C, 0.62))
    draw.outline_rect(x, y, w, sz, col(0x8A8A8A, 0.35))
    if face then
        local q, th = sz * 0.27, math.max(1, math.floor(sz / 16 + 0.5))
        for i = 0, th do
            local o = i * 0.8
            if name == "Triangle" then
                draw.line(cx, cy - q + o, cx + q - o, cy + q * 0.75 - o * 0.5, ink); draw.line(cx + q - o, cy + q * 0.75 - o * 0.5, cx - q + o, cy + q * 0.75 - o * 0.5, ink)
                draw.line(cx - q + o, cy + q * 0.75 - o * 0.5, cx, cy - q + o, ink)
            elseif name == "Square" then draw.outline_rect(cx - q * 0.9 + o, cy - q * 0.9 + o, (q * 0.9 - o) * 2, (q * 0.9 - o) * 2, ink)
            elseif name == "Circle" then draw.outline_circle(cx, cy, q - o, ink, 24)
            else
                draw.line(cx - q * 0.85 + o, cy - q * 0.85, cx + q * 0.85 + o, cy + q * 0.85, ink)
                draw.line(cx + q * 0.85 - o, cy - q * 0.85, cx - q * 0.85 - o, cy + q * 0.85, ink)
            end
        end
    else R.vt(label, cx, cy - px * 0.5, px, 0.5, ink) end
    return w
end
-- which action / skill each place shows: { left or right of the middle line, row, button name, text, held }
-- 0.9.180-dev50, R1 shows the skills too: DD2.exe ui010201.job02 / job08 (the Archer and the Magick Archer):
-- while he aims the skills are shown too (isInputCustomSkillShift(true): Shift1 or Shift1OnlySpecificJob), L2 reads "Cancel", and R2
-- has no name. Returns: skills shown, aiming, the skill button itself held.
R.card_shift = function(s, btn, fl)
    local l1, aim
    local function on(a, def)
        if fl then return (fl & (S.ACTION_FLAGS[a] or 0)) ~= 0 end
        return R.bind_held(a, btn, def) == true
    end
    l1 = on("Shift1", 0x100)
    aim = (s.job == 2 or s.job == 8) and on("Shift1OnlySpecificJob", 0x400) or false
    return l1 or aim, aim, l1
end
-- 0.9.180-dev64 (reported: player 2's pawn's skills did not change or grey out while climbing, as they do solo):
-- the game has one button guide (app.ui010201, GuiManager.KeyGuide), player 1's. What it says depends on more than the vocation: on a
-- monster, carrying, pushing, held, shaken off, in the air (DD2.exe setupActionKeyGuide 0x4f5d820: ClimbCtrl +0x240, CatchController,
-- PushAndPullCtrl, ObjectCarry, the restriction bits, then job01..job10 and setCustomSkill). So the game is asked: right after its own
-- lateUpdate (its list is empty then: updateKeyGuide 0x5598c40 clears each line it has drawn) the guide is lent to the other player's
-- character, writes its lines, they are read and cleared, and everything is put back before the call returns. Nothing of it is drawn.
R.KG_BTN = { AttackS = "BtnAtk", AttackL = "BtnAtk2", JobSpecialAction = "BtnUniq", Jump = "BtnJump", Dash = "BtnDash", Grab = "BtnGrab",
    Sheathe = "BtnSheathe", Shift1 = "BtnShift" }
R.KG_KEEP = { "PlChara", "PlHuman", "SkillContext", "PlInput", "Job", "WeaponJob", "IsBtnAssigned", "BtnDash", "TalkCounter", "ImportantTalkCounter",
    "TimerButtonDownShift1OnlySpecificJob" }
-- a controller button -> its line (ui010201.BTN_*: R2 0, L2 1, L1 2, R1 3, Triangle 4, Circle 5, Square 6, Cross 7)
R.kg_line = function(mask)
    local pv = coop_pad_values()
    local t = { [pv.RTrigBottom or 0x800] = 0, [pv.LTrigBottom or 0x200] = 1, [pv.LTrigTop or 0x100] = 2, [pv.RTrigTop or 0x400] = 3,
        [pv.RUp or 0x10] = 4, [pv.RRight or 0x80] = 5, [pv.RLeft or 0x40] = 6, [pv.RDown or 0x20] = 7 }
    return mask and t[mask]
end
R.kg_texts = { t = -100 }
R.kg_text = function(info)
    local m = info:call("get_Msg")
    if type(m) ~= "string" or m == "" then
        local id = info:call("get_MsgId")
        local key = id and tostring(id:call("ToString()")) or ""
        if key == "" or key == "00000000-0000-0000-0000-000000000000" then return nil end
        if os.clock() - R.kg_texts.t > 30 then R.kg_texts = { t = os.clock() } end -- the language can be changed
        m = R.kg_texts[key]
        if not m then
            R.msg_m = R.msg_m or sdk.find_type_definition("via.gui.message"):get_method("get(System.Guid)")
            m = R.msg_m:call(nil, id)
            R.kg_texts[key] = m
        end
    end
    m = S.msg_refs(m) -- dev67
    m = type(m) == "string" and m:gsub("<[^>]*>", ""):gsub("^%s+", ""):gsub("%s+$", "") or ""
    return m ~= "" and m or nil
end
R.kg_want = {}
R.kg_read = function(kg, pn, s)
    local ch = R.players()[pn]
    local hu = ch and ch:call("get_Human")
    local sc, inp = hu and S.get_skill_ctx(hu), ch and ch:call("get_Input")
    local infos, F = kg:get_field("BtnApplyInfoList"), S.ACTION_FLAGS
    if not (hu and sc and inp and infos and F and F.Shift1) or (kg:get_field("ImportantTalkCounter") or 0) > 0 then return nil end
    local job = S.get_job(hu, ch)
    local _, aim, l1 = R.card_shift(s, s.btn or 0, s.flags)
    local n, keep, g = infos:get_size(), {}, nil
    for _, k in ipairs(R.KG_KEEP) do keep[k] = kg:get_field(k) end
    local was = inp:get_field("ButtonOnFlags") or 0
    -- off a monster a played pawn's skills are never grey, as for player 1 (hooks.lua 2d); the Arisen's are the game's word always
    local grey = ch:call("get_IsClimbOnCharacter") == true or S.addr_of(ch) == state.arisen_chara_addr
    S.in_internal_query, R.kg_on = true, { grey = grey }
    local ok, err = pcall(function()
        kg:set_field("PlChara", ch); kg:set_field("PlHuman", hu); kg:set_field("SkillContext", sc); kg:set_field("PlInput", inp)
        kg:set_field("Job", job); kg:set_field("WeaponJob", job)
        kg:set_field("IsBtnAssigned", true) -- false while a pawn is played, and the skills would not be looked up (R.dash_slots_keep)
        if keep.BtnDash == -1 then kg:set_field("BtnDash", R.kg_line(R.bind_mask("Dash")) or -1) end
        local f = l1 and (was | F.Shift1) or (was & ~F.Shift1)
        local f2 = F.Shift1OnlySpecificJob
        if f2 and (job == 2 or job == 8) then f = aim and (f | f2) or (f & ~f2) end
        inp:set_field("ButtonOnFlags", f)
        kg:call("setupCustomSkillMsgId")
        if not R.kg_guid then
            R.kg_guid = ValueType.new(sdk.find_type_definition("System.Guid"))
            for i = 0, 15 do R.kg_guid:write_byte(i, 0) end
        end
        kg:call("setupActionKeyGuide(System.Guid, System.Boolean)", R.kg_guid, false)
        local function num(v) return type(v) == "number" and v or (v and (v:get_field("m_value") or v:get_field("value__"))) or -1 end
        local act, sk, nos = {}, {}, kg:get_field("SkillBtnNo")
        for a, fld in pairs(R.KG_BTN) do act[a] = kg:get_field(fld) end
        for i = 1, nos and nos:get_size() or 0 do sk[i] = num(nos:get_element(i - 1)) end
        local r = { t = os.clock(), l1 = l1, aim = aim, job = job, act = act, sk = sk, pad = n == 10 }
        for i = 0, n - 1 do
            local e = infos:get_element(i)
            local text = e and R.kg_text(e)
            if text then r[i] = { text = text, off = e:call("get_IsDisable") == true }; g = r end
        end
    end)
    for i = 0, n - 1 do pcall(function() infos:get_element(i):call("clear") end) end
    pcall(inp.set_field, inp, "ButtonOnFlags", was)
    for _, k in ipairs(R.KG_KEEP) do if k ~= "IsBtnAssigned" then pcall(kg.set_field, kg, k, keep[k]) end end
    pcall(kg.set_field, kg, "IsBtnAssigned", true)
    pcall(kg.call, kg, "setupCustomSkillMsgId") -- player 1's skills again
    pcall(kg.set_field, kg, "IsBtnAssigned", keep.IsBtnAssigned)
    pcall(kg.set_field, kg, "Job", keep.Job)
    S.in_internal_query, R.kg_on = false, nil
    if not ok then error(err, 0) end
    return g
end
R.kg_tick = function()
    if cfg.card_game_guide == false or (R.kg_err or 0) >= 5 or not next(R.kg_want) then return end
    local now, kg = os.clock(), nil
    for pn, w in pairs(R.kg_want) do
        if now - w.t > 0.5 then R.kg_want[pn] = nil
        else
            local s, g = w.s, w.s.kg
            local _, aim, l1 = R.card_shift(s, s.btn or 0, s.flags)
            if not g or now - (s.kg_t or 0) >= 0.1 or now < (s.kg_t or 0) or g.l1 ~= l1 or g.aim ~= aim then
                local gm = not kg and sdk.get_managed_singleton("app.GuiManager")
                kg = kg or gm and gm:get_field("KeyGuide")
                if not kg then return end
                s.kg_t = now
                local ok, r = pcall(R.kg_read, kg, pn, s)
                s.kg = ok and r or nil
                if not ok then R.kg_err = (R.kg_err or 0) + 1; S.dev_error("player " .. pn .. "'s button guide", r) end
            end
        end
    end
end
do
    local td = sdk.find_type_definition("app.ui010201")
    local m = td and td:get_method("lateUpdate")
    if m then sdk.hook(m, function() end, function(retval) pcall(R.kg_tick); return retval end) end
end
R.pal_rows = function(s, shift, held, aim, l1, g)
    if l1 == nil then l1 = shift end
    local out = {}
    -- the game's own lines for this character, when there are some: where a button stands, its word, grey or not
    local function line(i) local e = g and i and i >= 0 and g[i]; if e then return e.text, e.off end end
    if g then
        local function row(side, r, btn, text, off, on) if btn and text then out[#out + 1] = { side, r, btn, text, on and not off, off } end end
        if s.kb then
            local function key(side, r, act, n)
                local k = R.kb_key(act)
                if k then k = k:gsub("Left mouse", "LMB"):gsub("Right mouse", "RMB"):gsub("Middle mouse", "MMB") end
                local text, off = line(n and g.sk[n] or g.act[act])
                row(side, r, k or (n and tostring(n)), text, off, held(act))
            end
            local st, so = line(g.act.Shift1); row(-1, 2, R.kb_key("Shift1") or "Ctrl", st, so, l1)
            if shift then for n, at in ipairs({ { -1, 1 }, { 1, 1 }, { -1, 4 }, { 1, 4 }, { 1, 2 }, { 1, 5 } }) do if ((s.skills or {})[n] or 0) ~= 0 then key(at[1], at[2], "Skill" .. n, n) end end
            else for _, e in ipairs({ { -1, 1, "Sheathe" }, { 1, 1, "Grab" }, { 1, 2, "JobSpecialAction" }, { -1, 3, "AttackL" }, { -1, 4, "AttackS" }, { 1, 4, "Dash" }, { 1, 5, "Jump" } }) do key(e[1], e[2], e[3]) end end
            return out
        end
        local pv, bp, list = coop_pad_values(), R.bind and R.bind.pad or {}, R.bind and R.bind.list or {}
        local sm = R.bind_mask("Shift1") or pv.LTrigTop or 0x100
        for _, pl in ipairs({ { -1, 1, pv.LTrigBottom or 0x200 }, { 1, 1, pv.RTrigBottom or 0x800 }, { -1, 2, pv.LTrigTop or 0x100 }, { 1, 2, pv.RTrigTop or 0x400 },
            { -1, 3, pv.RUp or 0x10 }, { -1, 4, pv.RLeft or 0x40 }, { 1, 4, pv.RRight or 0x80 }, { 1, 5, pv.RDown or 0x20 } }) do
            local mask, text, off, on = pl[3], nil, nil, false
            if g.pad then text, off = line(R.kg_line(pl[3])) end -- player 1 on a controller: the same buttons
            if mask == sm then on = l1; if not text and not g.pad then text, off = line(g.act.Shift1) end end
            for n = 1, 4 do if shift and bp[n] == mask then
                on = on or held("Skill" .. n)
                if not text and not g.pad then text, off = line(g.sk[n]) end
            end end
            for _, e in ipairs(list) do if e.pad == mask and not e.pre and mask ~= sm then
                on = on or held(e.name)
                if not text and not g.pad then text, off = line(g.act[e.name]) end
            end end
            row(pl[1], pl[2], R.btn_text(mask), text, off, on)
        end
        for n = 5, 6 do if shift and (bp[n] or 0) ~= 0 then
            local text, off = line(g.sk[n]); row(n == 5 and -1 or 1, 0, R.btn_text(bp[n]), text, off, held("Skill" .. n))
        end end
        return out
    end
    local sk = s.skills or {}
    local function add(side, row, btn, text, on) if btn and text and text ~= "" then out[#out + 1] = { side, row, btn, text, on } end end
    if s.kb then
        add(-1, 2, R.kb_key("Shift1") or "Ctrl", R.act_name("Shift1", s.job), l1)
        if shift then
            local at = { { -1, 1 }, { 1, 1 }, { -1, 4 }, { 1, 4 }, { 1, 2 }, { 1, 5 } }
            for n = 1, 6 do if (sk[n] or 0) ~= 0 then add(at[n][1], at[n][2], R.kb_key("Skill" .. n) or tostring(n), skill_name(sk[n], s.job), held("Skill" .. n)) end end
        else
            for _, e in ipairs({ { -1, 1, "Sheathe" }, { 1, 1, "Grab" }, { 1, 2, "JobSpecialAction" }, { -1, 3, "AttackL" }, { -1, 4, "AttackS" },
                { 1, 4, "Dash" }, { 1, 5, "Jump" } }) do
                local k = R.kb_key(e[3])
                if k then k = k:gsub("Left mouse", "LMB"):gsub("Right mouse", "RMB"):gsub("Middle mouse", "MMB") end
                add(e[1], e[2], k, R.act_name(e[3], s.job, s.arrow), held(e[3]))
            end
        end
        return out
    end
    local pv = coop_pad_values()
    local bp = R.bind and R.bind.pad or {}
    local places = { { -1, 1, pv.LTrigBottom or 0x200 }, { 1, 1, pv.RTrigBottom or 0x800 }, { -1, 2, pv.LTrigTop or 0x100 }, { 1, 2, pv.RTrigTop or 0x400 },
        { -1, 3, pv.RUp or 0x10 }, { -1, 4, pv.RLeft or 0x40 }, { 1, 4, pv.RRight or 0x80 }, { 1, 5, pv.RDown or 0x20 } }
    local six = (sk[5] or 0) ~= 0 or (sk[6] or 0) ~= 0
    local sm = R.bind_mask("Shift1") or pv.LTrigTop or 0x100
    for _, pl in ipairs(places) do
        local mask, text, on = pl[3], nil, false
        if mask == sm then text, on = R.act_name("Shift1", s.job), l1
        else
            if shift then
                for n = 1, 4 do if (sk[n] or 0) ~= 0 and bp[n] == mask then text, on = skill_name(sk[n], s.job), held("Skill" .. n) end end
            end
            -- dev50: as the game's, the skills take only the buttons they are on: drawing, grabbing and the vocation's action stay
            for _, a in ipairs(shift and { "JobSpecialAction", "Grab", "Sheathe" }
                or { "AttackS", "AttackL", "JobSpecialAction", "Jump", "Dash", "Grab", "Sheathe" }) do
                for _, e in ipairs(R.bind and R.bind.list or {}) do
                    if not text and e.name == a and e.pad == mask and not e.pre and not (aim and a == "Grab") then
                        text, on = R.act_name(aim and a == "Sheathe" and "Cancel" or a, s.job, s.arrow), held(a)
                    end
                end
            end
        end
        add(pl[1], pl[2], R.btn_text(mask), text, on)
    end
    if shift and six then
        for n = 5, 6 do if (sk[n] or 0) ~= 0 then add(n == 5 and -1 or 1, 0, R.btn_text(bp[n] or 0), skill_name(sk[n], s.job), held("Skill" .. n)) end end
    end
    return out
end
-- dev65: the states of the game's own bars (tools/audit/drawn_by_us.md). app.ui020901: setupHpGauge draws the health that can still be
-- healed (ReducedMaxHp) and turns the line when Hp <= DangerHp or the ratio < DangerHpRate (GUIParameterData: 200, 0.25);
-- setupStGauge the limit (ReducedMaxValue: heavy blows, cold) and the warning at MaxValue * RateNearlyRunOut; setupStatusIcon an icon
-- for each ConditionIconRef.ConditionEnum that checkCondition finds. v: the player's card table, read on the game thread 4-5x a second
R.COND = { -- ConditionEnum -> { word, good }: the game draws an icon here, DPC has no picture of it. Every key written out
    [0] = { "Burning" }, [1] = { "Tarred" }, [2] = { "Frostbite" }, [3] = { "Frozen" }, [4] = { "Unconscious" }, [5] = { "Poisoned" }, [6] = { "Asleep" }, [7] = { "Silenced" },
    [8] = { "Petrifying" }, [9] = { "Oil" }, [10] = { "Drenched" }, [12] = { "Strength up", true }, [13] = { "Defense up", true }, [14] = { "Stamina saver", true },
    [15] = { "Loss gauge guard", true }, [16] = { "Stamina recovery up", true }, [17] = { "Experience up", true }, [18] = { "Discipline up", true }, [22] = { "Fire weapon", true },
    [23] = { "Ice weapon", true }, [24] = { "Lightning weapon", true }, [25] = { "Faster", true }, [26] = { "Cold" }, [27] = { "Warm", true }, [28] = { "Holy weapon", true },
    [29] = { "Will be revived", true }, [30] = { "Endless stamina", true },
}
R.bars_read = function(v, ch)
    local hit = ch:call("get_Hit")
    local omx = hit and hit:call("get_OriginalMaxHp") or 0
    local function k01(a) return math.max(0.0, math.min(1.0, a)) end
    v.hp_cap, v.hp_low, v.st_cap, v.st_low = nil, nil, nil, nil
    if omx > 0 then
        local hp, cap = hit:call("get_Hp") or 0, hit:call("get_ReducedMaxHp")
        if type(cap) == "number" then v.hp_cap = k01(cap / omx) end
        local lim = R.hp_danger
        if not lim then
            local gm = sdk.get_managed_singleton("app.GuiManager")
            local pd = gm and gm:get_field("_ParameterData")
            if pd then lim = { pd:get_field("DangerHp"), pd:get_field("DangerHpRate") }; R.hp_danger = lim end
        end
        v.hp_low = hp <= (lim and lim[1] or 200) or hp / omx < (lim and lim[2] or 0.25)
    end
    local sm = ch:call("get_StaminaManager")
    local mx = sm and sm:call("get_MaxValue") or 0
    if mx > 0 then
        local cap, near = sm:call("get_ReducedMaxValue"), sm:call("get_NearlyRunOutRate")
        if type(cap) == "number" then v.st_cap = k01(cap / mx) end
        if type(near) == "number" then v.st_low = (sm:call("get_RemainingAmount") or 0) <= mx * near end
    end
end
R.conds_read = function(v, ch)
    R.cond_m = R.cond_m or sdk.find_type_definition("app.GUIBase.ConditionIconRef"):get_method("getConditions(app.Character)")
    local l = R.cond_m:call(nil, ch)
    local out = {}
    for i = 0, (l and l:call("get_Count") or 0) - 1 do
        local id = l:call("get_Item", i)
        local c = R.COND[type(id) == "userdata" and id:get_field("value__") or id]
        if c then out[#out + 1] = c end
    end
    table.sort(out, function(a, b) if a[2] ~= b[2] then return not a[2] end return a[1] < b[1] end) -- what hurts first
    v.conds = out
end
R.states_read = function(v, ch)
    local ok, e = pcall(R.bars_read, v, ch)
    if not ok then R.bars_err = tostring(e) end
    if v.conds_t and os.clock() - v.conds_t < 0.4 then return end
    v.conds_t = os.clock()
    ok, e = pcall(R.conds_read, v, ch)
    if not ok then v.conds = nil; R.conds_err = tostring(e) end
end
-- one bar: what is lost until a rest is darker, as in the game; al: alpha of the fill
R.bar_draw = function(x, y, w, h, val, cap, rgb, al, back)
    draw.filled_rect(x, y, w, h, back or 0x99000000)
    if cap and cap < 0.995 then
        draw.filled_rect(x, y, w * cap, h, 0x60A0A0A0)
        draw.filled_rect(x + w * cap, y, w * (1 - cap), h, 0xE0000000)
    end
    if val > 0 then draw.filled_rect(x, y, w * val, h, R.abgr(rgb, al)) end
end
R.LOW_HP, R.LOW_ST = 0xD0493C, 0xD0713C
R.pal_draw = function(s, pn, v)
    local h = v.h
    local style = R.dev_style(s.dev or (pn == 2 and R.tp.p2) or nil)
    local btn, fl = s.btn or 0, s.flags
    local shift, aim, l1 = R.card_shift(s, btn, fl)
    local function held(action)
        if fl then local f = S.ACTION_FLAGS[action]; return f ~= nil and (fl & f) ~= 0 end
        local m = R.bind_mask(action); return m ~= nil and m ~= 0 and (btn & m) == m
    end
    R.kg_want[pn] = { t = os.clock(), s = s }
    local g = s.kg
    if g and not (os.clock() - g.t < 0.5 and g.l1 == l1 and g.aim == aim and g.job == s.job) then g = nil end
    local px, sz = h * 0.0125, h * 0.0165
    local DIM, LIT, OFF = 0xE6CDD6DA, 0xFFFFFFFF, 0x80707070
    local right, left = v.x + v.w, v.x
    if (cfg.card_palette or 4) ~= 5 then
        local ROW = { [0] = 0.8340, 0.8556, 0.8773, 0.9032, 0.9236, 0.9435 }
        for _, e in ipairs(R.pal_rows(s, shift, held, aim, l1, g)) do
            local side, row = e[1], e[2]
            -- the button above and the one below the diamond sit nearer the middle line
            local off = side < 0 and (row == 3 and 0.2470 or 0.2519) or (row == 5 and 0.2330 or 0.2264)
            local x, y = right - h * off, v.y + h * ROW[row]
            local w, mid = R.btn_tile(e[3], x, y, sz, style, e[5], e[6] and 0.45 or nil, side)
            x = mid or x
            R.vt(e[4], x + side * (w * 0.5 + h * 0.0035), y - px * 0.5, px, side < 0 and 1.0 or 0.0, e[6] and OFF or (e[5] and LIT or DIM))
        end
    end
    -- health and stamina
    local bx, bw = v.x + v.w * 0.2760, v.w * 0.2766
    local function line(val, cap, y, th, rgb)
        if not val then return end
        val = math.max(0.0, math.min(1.0, val))
        draw.filled_rect(bx - 1, y - 1, bw + 2, th + 2, 0x80000000)
        R.bar_draw(bx, y, bw, th, val, cap, rgb, 0xE0, 0)
    end
    line(s.hp, s.hp_cap, v.y + h * 0.9505, math.max(3, h * 0.0034), s.hp_low and R.LOW_HP or 0x7FA878)
    line(s.st, s.st_cap, v.y + h * 0.9640, math.max(2, h * 0.0022), s.st_low and R.LOW_ST or 0xC9A468)
    if s.conds and #s.conds > 0 then -- dev65: the game's status icons as words, over the D-pad words; what hurts first
        local x = bx
        for i, c in ipairs(s.conds) do
            local left_n = #s.conds - i + 1
            local last = i == 4 and left_n > 1
            local t = last and ("+" .. left_n) or c[1]
            R.vt(t, x, v.y + h * 0.8850, px, 0.0, last and DIM or (c[2] and 0xE6A8D8A0 or 0xFF7C8CF4))
            if last then break end
            x = x + px * (#t * 0.52 + 1.0)
        end
    end
    -- the D-pad: orders, or the curatives and the lantern while the game's item button is held
    local ipre = R.qi_pre_mask and R.qi_pre_mask("RecoverHpItem") or 0
    local items = ipre ~= 0 and l1
    local up, down, lf, rt
    local it = s.items or {}
    local function item(e) return e and string.format("%s x%d", e.name, e.n) or nil end
    local ow, oh, ofar, omiss -- dev41: the order that stands for this player, the one he is holding for, too far
    if items then up, down, rt = item(it.hp), item(it.stamina), cfg.pawn_quick_lantern and (s.lantern and "Lantern: on" or "Lantern") or nil
    elseif (cfg.coop_dpad_orders or 2) == 2 and R.ord_open ~= false then -- dev65: gone while the game takes no orders (ui020401.flow)
        up, down, lf, rt = "Go!", "To me!", "Help!", "Wait!"
        if R.ord_word then ow, oh, ofar, omiss = R.ord_word(pn) end
        if ow == 5 or oh == 5 then down = "High Five" end
        if ow == 6 or oh == 6 then up = "Explore" end
        if omiss == 2 or omiss == 6 then up = "Too far" elseif omiss == 1 or omiss == 5 then down = "Too far"
        elseif omiss == 3 then lf = "Too far" elseif omiss == 4 then rt = "Too far" end
    end
    if (up or down or lf or rt) and not s.kb then
        local cx, cy, d, t = left + h * 0.2710, v.y + h * 0.9320, h * 0.0105, h * 0.0098
        local a = items and 0xE6CDD6DA or 0x90CDD6DA
        if ofar or (items and R.qi_open == false) then a = 0x48CDD6DA end -- nobody in earshot, or no item can be used now: the words fade
        for _, e in ipairs({ { 0, -1, up, 0x1, 2, 6 }, { 0, 1, down, 0x2, 1, 5 }, { -1, 0, lf, 0x4, 3 }, { 1, 0, rt, 0x8, 4 } }) do
            local x, y = cx + e[1] * d, cy + e[2] * d
            local on = (btn & e[4]) ~= 0
            draw.filled_rect(x - t * 0.5, y - t * 0.5, t, t, on and 0xC06A6A6A or 0x801C1C1C)
            draw.outline_rect(x - t * 0.5, y - t * 0.5, t, t, 0x50A0A0A0)
            local lit = on or (ow ~= nil and (ow == e[5] or ow == e[6])) or (oh ~= nil and oh == e[6])
            local col = e[3] == "Too far" and 0xFF7080F0 or (lit and LIT or a)
            if e[3] then
                local al = e[1] < 0 and 1.0 or (e[1] > 0 and 0.0 or 0.5)
                R.vt(e[3], x + e[1] * (t * 0.5 + h * 0.004), y - px * 0.5 + e[2] * (t * 0.5 + px * 0.6), px, al, col)
            end
        end
    end
    s.pal_t = os.clock()
end
R.card_draw = function(s, pn, win, wx, wy, pivot_x)
    -- the player's own colour (the one their glow, target dot and off-screen marker use, so the cards match the glows)

    local okc, pc = pcall(R.player_abgr, pn)
    local base = (okc and pc) and (pc & 0x00FFFFFF) or R.abgr(R.PLAYER_RGB[((pn - 1) % #R.PLAYER_RGB) + 1], 0)
    local np = 0
    if imgui.push_style_color then
        imgui.push_style_color(10, base | 0xD0000000) -- TitleBg
        imgui.push_style_color(11, base | 0xFF000000) -- TitleBgActive
        imgui.push_style_color(12, base | 0xB0000000) -- TitleBgCollapsed
        imgui.push_style_color(2, (math.floor(255 * math.max(0.1, math.min(1.0, cfg.card_bg_alpha or 0.5))) << 24) | 0x141414) -- WindowBg
        np = 4
    end
    imgui.set_next_window_pos(Vector2f.new(wx, wy), 1, Vector2f.new(pivot_x or 0.0, 1.0))
    local title = string.format("P%d  %s  -  %s###%s", R.person(pn), tostring(s.name or "?"), JOB_NAMES[s.job] or "Pawn", win)
    -- no resize / move / scrollbar / collapse, sized to fit, never takes focus
    imgui.begin_window(title, nil, (1 << 1) | (1 << 2) | (1 << 3) | (1 << 5) | (1 << 6) | (1 << 12))
    local okb, errb = pcall(function()
        local function bar(v, rgbb, label)
            if v == nil then return end
            if imgui.progress_bar then
                local n = 0
                if imgui.push_style_color then
                    -- the bar's fill colour (PlotHistogram) sits at a different index in different ImGui versions; 42 /
                    -- 44 were not it in REFramework's build (grey bars). Only the bar is drawn while these are pushed,
                    -- so colouring the whole plot / table range is harmless.
                    for i = 36, 50 do imgui.push_style_color(i, R.abgr(rgbb)); n = n + 1 end
                end
                imgui.progress_bar(v, Vector2f.new(240, 12), "")
                if n > 0 then imgui.pop_style_color(n) end
                imgui.same_line()
                imgui.text(string.format("%s %d%%", label, math.floor(v * 100 + 0.5)))
            else
                imgui.text(string.format("%s %d%%", label, math.floor(v * 100 + 0.5)))
            end
        end
        local bm = cfg.card_bars or 5
        if bm == 1 or bm == 4 or bm == 5 or R.views_now() then -- dev32: split: no bar over himself in his own view, so always here
            bar(s.hp, 0x60A878, "HP")
            bar(s.st, 0xD2B450, "ST")
            imgui.separator()
        end
        local style = R.dev_style(s.dev or (pn == 2 and R.tp.p2) or nil)
        local function glyph(inner) local ok, pl = pcall(R.pad_label, "[" .. inner .. "]", style); return ok and tostring(pl) or ("[" .. inner .. "]") end
        local btn = s.btn or 0
        -- 0.9.177: like the game's own palette: the skill shift held shows the skills, otherwise the actions; a held
        -- button lights its line. Player 1's card (keyboard or the game's input) uses the game's action flags.
        local fl = s.flags
        local shift = R.card_shift(s, btn, fl)
        local pm = cfg.card_palette or 4
        local show_sk = pm == 1 or pm == 3 or (pm == 2 and shift)
        local show_act = pm == 3 or (pm == 2 and not shift)
        local function held(action)
            if fl then local f = S.ACTION_FLAGS[action]; return f ~= nil and (fl & f) ~= 0 end
            local m = R.bind_mask(action); return m ~= nil and m ~= 0 and (btn & m) == m
        end
        if pm == 4 then pcall(R.card_pad_grid, s, shift, held, glyph, btn) end
        if show_sk then
            local sk = s.skills or {}
            local six = (sk[5] or 0) ~= 0 or (sk[6] or 0) ~= 0
            for n = 1, 6 do
                local sid = sk[n] or 0
                if sid ~= 0 then
                    local sbl = R.SLOT_BIND_LABELS or {}
                    local lbl = (six and sbl.six and sbl.six[n]) or sbl[n] or ("[Skill " .. n .. "]")
                    local okg, gl = pcall(R.bind_label, n)
                    if okg and gl then lbl = "[Num" .. n .. " / " .. tostring(gl) .. "]" end
                    local inner = lbl:match("/ ([^%]]+)%]") or (lbl:gsub("[%[%]]", ""))
                    local live = (s.sk_now or 0) == sid
                    local press = shift and held("Skill" .. n)
                    local colr = live and 0xFF44FF44 or (press and 0xFF66DDFF or 0xFFFFFFFF)
                    imgui.text_colored(string.format("%s %s  %s", (live or press) and ">" or " ", glyph(inner), skill_name(sid, s.job)), colr)
                end
            end
        end
        if show_act then
            if show_sk then imgui.separator() end
            local acts = {
                { "AttackS", "Light attack" }, { "AttackL", "Heavy attack" },
                { "JobSpecialAction", VOCATION_ACTION_NAMES[s.job] or "Vocation action" },
                { "Jump", "Jump" }, { "Dash", "Dash" }, { "Grab", "Grab" }, { "Sheathe", "Sheathe / draw" },
            }
            for _, a in ipairs(acts) do
                local t = R.btn_text(R.bind_mask(a[1]))
                if t then
                    local press = held(a[1]) and not shift
                    imgui.text_colored(string.format("%s %s  %s", press and ">" or " ", glyph(t), a[2]), press and 0xFF66DDFF or 0xFFCCCCCC)
                end
            end
            if pm == 2 then imgui.text_colored(string.format("   %s  skills", glyph(R.btn_text(R.bind_mask("Shift1")) or "L1")), 0xFF909090) end
        end
        if s.int_label then
            -- 0.9.179-dev139 (reported: the main pawn on keyboard and mouse showed a controller button to loot): on keyboard and
            -- mouse the prompt shows his Interact key, not the pad's button
            local ib = s.kb and ("[" .. (R.kb_key("Interact") or "F") .. "]") or glyph(R.btn_text(R.bind_mask("Interact") or 0x80) or "Circle")
            imgui.text_colored(string.format("  %s  %s", ib, s.int_label), 0xFF66FFFF)
        end
        local it = s.items or {}
        local im = cfg.card_items or 1
        local ipre = R.qi_pre_mask and R.qi_pre_mask("RecoverHpItem") or 0
        local ipre_t = ipre ~= 0 and R.btn_text(ipre) or nil
        local low = (it.hp and it.hp.n <= 1) or (it.stamina and it.stamina.n <= 1)
        if im == 3 or (im == 2 and not low and os.clock() - (s.dpad_t or 0) > 2.5) then
            s.card_w, s.card_h = imgui.get_window_size and (function() local z = imgui.get_window_size(); return z.x, z.y end)()
            return
        end
        imgui.separator()
        local function item_line(kind, dir)
            local e = it[kind]
            local txt = e and string.format("%s x%d%s", e.name, e.n, e.arisen and "  (Arisen's)" or "") or "none"
            -- dev30: grey until the held button the game wants (ipre) is held
            imgui.text_colored(string.format("  %s  %s", glyph(dir), txt), (e and (ipre == 0 or shift)) and 0xFFE0E0E0 or 0xFF808080)
        end
        if s.kb then
            -- dev30: player 1 on keyboard and mouse: his own keys for the items, the lantern and the orders
            local function kk(a) return "[" .. (R.kb_key(a) or "?") .. "]" end
            -- reported: show the modifier, and grey the line until it is held (the shortcut needs it, as in the game)
            local mod = R.kb_key("Shift1") or "Ctrl"
            local function kline(kind, a)
                local e = it[kind]
                local txt = e and string.format("%s x%d%s", e.name, e.n, e.arisen and "  (Arisen's)" or "") or "none"
                local pre = R.qi_pre_mask and R.qi_pre_mask(a) ~= 0
                local key = pre and ("[" .. mod .. "+" .. (R.kb_key(a) or "?") .. "]") or kk(a)
                imgui.text_colored(string.format("  %s  %s", key, txt), (e and (shift or not pre)) and 0xFFE0E0E0 or 0xFF808080)
            end
            kline("hp", "RecoverHpItem")
            kline("stamina", "RecoverStaminaItem")
            local lpre = R.qi_pre_mask and R.qi_pre_mask("Lantern") ~= 0
            imgui.text_colored(string.format("  %s  Lantern: %s", lpre and ("[" .. mod .. "+" .. (R.kb_key("Lantern") or "?") .. "]") or kk("Lantern"), s.lantern and "on" or "off"),
                (shift or not lpre) and (s.lantern and 0xFF66DDFF or 0xFFC0C0C0) or 0xFF808080)
            imgui.text_colored(string.format("  Orders:  %s Go  %s Come  %s Help  %s Wait", kk("Go"), kk("Come"), kk("Help"), kk("Wait")), 0xFF909090)
        else
        item_line("hp", ipre_t and (ipre_t .. "+Up") or "Up")
        item_line("stamina", ipre_t and (ipre_t .. "+Down") or "Down")
        if cfg.pawn_quick_lantern then
            imgui.text_colored(string.format("  %s  Lantern: %s", glyph("Right"), s.lantern and "on" or "off"), s.lantern and 0xFF66DDFF or 0xFF808080)
        end
        if (cfg.coop_dpad_orders or 2) ~= 1 then -- dev23: the plain D-pad
            if (cfg.coop_dpad_orders or 2) == 2 then imgui.text_colored("  D-pad:  Go / Come / Wait / Help  (hold up: explore, down: high five)", 0xFF909090) end
        end
        end
        if imgui.get_window_size then local z = imgui.get_window_size(); s.card_w, s.card_h = z.x, z.y end
    end)
    if not okb then s.hud_err = tostring(errb) end
    imgui.end_window()
    if np > 0 then imgui.pop_style_color(np) end
end

-- 0.9.177: cards are requested during the frame and drawn together at its end (layout 2 / 3), or at once where
-- they were asked for (layout 1). The world bars use the same list.
R.cards_q = {}
R.card_req = function(s, pn, win, wx, wy, pivot_x)
    R.cards_q[pn] = { s = s, win = win, wx = wx, wy = wy, px = pivot_x }
    if (cfg.card_layout or 2) == 1 and not (R.views_now and R.views_now()) then return R.card_draw(s, pn, win, wx, wy, pivot_x) end
end
R.cards_flush = function()
    local q = R.cards_q
    R.cards_q = {}
    -- dev22, player 1 can have the same card as the others: card_p1
    if R.card_p1_on() and next(q) and R.c1view and R.c1view.chara and os.clock() - (R.c1view.card_t or 0) < 1.0 then
        q[1] = { s = R.c1view, win = "DirectPawnControl_SkillHUD_P1" }
    end
    if not next(q) then return end
    -- dev7 (reported: the "Own Spot" layout had no card for player 1): with layout 1 every other card was drawn where
    -- it was asked for (R.card_req); player 1's card is only added here, so it is drawn here, in player 1's spot
    if (cfg.card_layout or 2) == 1 and not R.views_now() and q[1] and q[1].s == R.c1view then
        local hx1, hy1, hw1, hh1 = R.hud_rect()
        pcall(R.card_draw, q[1].s, 1, q[1].win, hx1 + hw1 * (cfg.card_p1_left or 0.25), hy1 + hh1 * (cfg.coop_palette_bottom or 0.93), 0.0)
    end
    local ns = {}
    for n in pairs(q) do ns[#ns + 1] = n end
    table.sort(ns)
    local lay = cfg.card_layout or 2
    local hx, hy, hw, hh = R.hud_rect()
    local bottom = hy + hh * (cfg.card_bottom or 0.985)
    local views = R.views_now()
    -- dev49, cards off to one side so they don't cover the character:
    -- layout 4 stacks the cards up from a point near the left (or right) edge; in split screen, of each player's view.
    local function side_stack(list, x0, y0, w0, h0)
        local right = (cfg.card_side or 1) == 2
        local x = right and (x0 + w0 * (1.0 - (cfg.card_side_x or 0.01))) or (x0 + w0 * (cfg.card_side_x or 0.01))
        local y = y0 + h0 * (cfg.card_side_bottom or 0.80)
        for i = #list, 1, -1 do
            local n = list[i]
            local e = q[n]
            pcall(R.card_draw, e.s, n, e.win, x, y, right and 1.0 or 0.0)
            y = y - (e.s.card_h or 200.0) - 6.0
        end
    end
    -- dev53 (the card options of a shared screen made no sense with one view per player): split screen has its own choice, card_layout_split (1 at the side of each view, 2 its bottom
    -- middle); card_layout is for a shared screen only.

    local split_lay = cfg.card_layout_split or 1
    if views and split_lay == 1 then
        local loose = {}
        for _, n in ipairs(ns) do
            local v = R.view_of(views, n)
            if v and n ~= 1 and cfg.card_native ~= false then
                local ok, e = pcall(R.pal_draw, q[n].s, n, v)
                if not ok then q[n].s.hud_err = tostring(e) end
            elseif v then side_stack({ n }, v.x, v.y, v.w, v.h) else loose[#loose + 1] = n end
        end
        if #loose > 0 then side_stack(loose, hx, hy, hw, hh) end
    elseif lay == 4 and not views then
        side_stack(ns, hx, hy, hw, hh)
    elseif views then
        -- dev39: split screen: each player's card at the bottom of their own view
        local loose = {}
        for _, n in ipairs(ns) do
            local e, v = q[n], R.view_of(views, n)
            if v then
                local w = e.s.card_w or 260.0
                pcall(R.card_draw, e.s, n, e.win, v.x + v.w * 0.5 - w * 0.5, v.y + v.h * (cfg.card_bottom or 0.985), 0.0)
            else loose[#loose + 1] = n end
        end
        local x = hx + hw * 0.5
        for _, n in ipairs(loose) do
            local e = q[n]
            pcall(R.card_draw, e.s, n, e.win, x, bottom, 0.0)
            x = x + (e.s.card_w or 260.0) + 8.0
        end
    elseif lay == 2 then
        local gap, total = 8.0, 0.0
        for _, n in ipairs(ns) do total = total + (q[n].s.card_w or 260.0) end
        total = total + gap * (#ns - 1)
        local x = hx + hw * 0.5 - total * 0.5
        for _, n in ipairs(ns) do
            local e = q[n]
            pcall(R.card_draw, e.s, n, e.win, x, bottom, 0.0)
            x = x + (e.s.card_w or 260.0) + gap
        end
    elseif lay == 3 then
        local y = bottom
        for i = #ns, 1, -1 do
            local e = q[ns[i]]
            pcall(R.card_draw, e.s, ns[i], e.win, hx + hw * 0.5, y, 0.5)
            y = y - (e.s.card_h or 200.0) - 6.0
        end
    end
    -- health / stamina over or under each player's character
    local bm = cfg.card_bars or 5
    -- dev32: split: player 1's
    -- character has a bar as well (his card is the game's own HUD, so he is not among the cards), and nobody's own view shows
    -- his own bar (R.cards_pos_calc).
    if views and not q[1] and R.c1view and R.c1view.chara and os.clock() - (R.c1view.card_t or 0) < 1.0 then
        q[1] = { s = R.c1view }
        table.insert(ns, 1, 1)
    end
    R.cards_last = q
    if bm == 2 or bm == 3 or bm == 4 or bm == 5 then
        for _, n in ipairs(ns) do
            local s = q[n].s
            local spots = s.spos_multi or (s.spos and { s.spos }) or {}
            for _, spot in ipairs(spots) do
            local sp = spot
            if (s.hp or s.st) and os.clock() - (s.spos_t or 0) < 0.2 then
                pcall(function()
                    -- dev34 (reported: the overhead bars grew more with distance than the game's):
                    -- the game's pawn bar (app.ui022601) is 128 wide and its line 3 high on a 1080 screen at any distance, and
                    -- is gone past 20 m. Ours was 1.35 x that. Now the game's size is the most it gets
                    local vh = sp.v and sp.v.h or hh
                    local w, h = math.max(60.0, vh * 128 / 1080), math.max(3.0, vh * 3 / 1080)
                    local full = w
                    -- dev33 (the bars looked huge on far characters): as wide as 0.8 m
                    -- at that character, like a thing in the scene; never wider than before, never too small to read
                    if sp.ppm then
                        if sp.v then w = math.min(w, sp.v.w * 0.25); full = w end
                        w = math.max(math.min(w, math.max(28.0, vh * 0.02)), math.min(w, 0.8 * sp.ppm))
                        h = math.max(2.0, vh * 0.0014, h * w / full)
                    end
                    local px = math.floor(math.max(12.0, 20.0 * w / full) / 4 + 0.5) * 4 -- steps of 4: each size is a font of its own
                    local lh = px + 2.0 -- dev44: the label sits just above the bar's left end (it was a long way left of it,
                    -- and crossed into the next view)
                    if sp.v then -- dev39: keep the bar and its label inside its view
                        w = math.min(w, sp.v.w * 0.25)
                        sp = { x = math.max(sp.v.x + w * 0.5 + 4, math.min(sp.v.x + sp.v.w - w * 0.5 - 4, sp.x)),
                            y = math.max(sp.v.y + lh + 4, sp.y) }
                    end
                    local x, y = sp.x - w * 0.5, sp.y
                    local okc, abgr = pcall(R.player_abgr, n)
                    R.vt(R.cp_label(n), x, y - lh, px, 0.0, okc and abgr or 0xFFFFFFFF)
                    if s.hp then
                        R.bar_draw(x, y, w, h, s.hp, s.hp_cap, s.hp_low and R.LOW_HP or 0x60A878)
                        y = y + h + math.max(1.0, 2.0 * w / full)
                    end
                    if s.st then
                        R.bar_draw(x, y, w, h, s.st, s.st_cap, s.st_low and R.LOW_ST or 0xD2B450)
                    end
                end)
            end
            end
        end
    end
end

-- dev22: player 1's card data (card_p1): his character, the game's input flags he presses, his skills
R.c1_tick = function()
    local bar_only = not R.card_p1_on()
    if bar_only and not (R.views_now() and R.cards_world_on()) then return end -- dev32: split: only his health and stamina
    if not (coop.active or (R.cp and R.cp.on)) then return end
    local on_pawn = (not coop.active and state.active) or (coop.active and R.cp and R.cp.on and R.cp.arisen_side == 2 and state.active)
    local ch = on_pawn and state.pawn_chara or state.arisen_chara
    if not ch then return end
    local v = R.c1view or {}
    R.c1view = v
    if bar_only then v.want_skills = false; R.card_refresh(v, ch, nil); return end
    v.want_skills, v.dev = true, (R.cp_dev and R.cp_dev(1)) or (R.tp and R.tp.p1) -- dev18: his own controller (R.tp.p1 is the Arisen side's)
    v.kb = R.p1_on_kb and R.p1_on_kb() or false -- dev30: keyboard and mouse: the card shows his keys
    -- 0.9.179-dev78 (reported: Ctrl lit player 1's palette, but it still showed controller buttons): player 1 with keyboard and a controller: his card follows the game's prompt mode, which since dev76/77
    -- follows only his own devices (keyboard mode 1)

    if not v.kb and cfg.coop_glyphs_follow_p1 ~= false then
        pcall(function()
            local mgr = sdk.get_managed_singleton("app.UserInputManager")
            v.kb = mgr ~= nil and mgr:call("get_HIDInputMode") == 1
        end)
    end
    v.name = on_pawn and tostring(state.pawn_name) or "the Arisen"
    if on_pawn then v.flags = state.last_on_flags or 0
    else v.flags = state.arisen_input and field(state.arisen_input, "ButtonOnFlags") or 0 end
    R.card_refresh(v, ch, nil)
end
re.on_pre_application_entry("UpdateBehavior", function() if R.world_now and R.c1_tick then pcall(R.c1_tick) end end)

-- dev22: the world bars' screen positions are worked out at LockScene, when scene and camera are final for the
-- frame (computed at draw time they wiggle as the characters move: the 0.9.43 lesson for player 2's bar). Over =
-- above the head joint; under = at the feet.
R.cards_pos_calc = function()
    local q = R.cards_last
    if not q then return end
    local bm = cfg.card_bars or 5
    if not (bm == 2 or bm == 3 or bm == 4 or bm == 5) then return end
    for pn, e in pairs(q) do
        local s = e.s
        local ch = s.chara
        if ch then
            pcall(function()
                local tr = ch:call("get_Transform")
                local p
                if bm == 3 or bm == 5 then
                    p = tr:call("get_Position"); p = Vector3f.new(p.x, p.y - 0.05, p.z)
                else
                    local j = tr:call("getJointByName", "Head_0")
                    local jp = j and j:call("get_Position") or tr:call("get_Position")
                    p = Vector3f.new(jp.x, jp.y + (j and 0.45 or 1.95), jp.z) -- dev34: 0.55; the game's: 0.4
                end
                local views = R.views_now()
                if views then -- dev39: in every view that sees the character; dev32: but not in his own
                    local m = {}
                    local own = R.view_of(views, pn)
                    for _, v in ipairs(views) do
                        local sx, sy, ppm
                        if v ~= own then sx, sy, ppm = R.vproj(v, p.x, p.y, p.z) end
                        if sx then m[#m + 1] = { x = sx, y = sy, v = v, ppm = ppm } end
                    end
                    s.spos, s.spos_multi, s.spos_t = nil, m, os.clock()
                    return
                end
                s.spos_multi = nil
                local sp = draw.world_to_screen(p)
                if sp then
                    local ppm -- dev33: a metre to the camera's right, in pixels
                    pcall(function()
                        local r = R.primary_cam():call("get_GameObject"):call("get_Transform"):call("get_AxisX")
                        local s2 = draw.world_to_screen(Vector3f.new(p.x + r.x * 0.5, p.y + r.y * 0.5, p.z + r.z * 0.5))
                        if s2 then ppm = 2.0 * math.sqrt((s2.x - sp.x) ^ 2 + (s2.y - sp.y) ^ 2) end
                    end)
                    s.spos, s.spos_t = { x = sp.x, y = sp.y, ppm = ppm }, os.clock()
                else s.spos = nil end
            end)
        end
    end
end
pcall(re.on_pre_application_entry, "LockScene", function() if R.cards_pos_calc then pcall(R.cards_pos_calc) end end)

-- 0.9.180-dev1 (the tester, 2026-12-09: enemy health bars only in player 1's view in split screen): the game's enemy bars
-- (app.ui020601, one per enemy, GuiManager.AttackTargetHpGauge) show after the player, a party pawn or a guarded NPC
-- hurts the enemy (ui020601.EventDamageCalcEnd -> disp, FlowNow 1 = Disp) and are placed with player 1's camera into
-- his view only (Split Screen 0.2.2-dev2 corrects their place there). While a split-screen mod gives a view list, DPC
-- draws a bar for every enemy whose game bar is up into the views of players 2-4 that see it: at the game's own
-- over-head point (OverHeadPosCtrl._Position, +0x88, universal coordinates), within the gauge's own display range
-- (DispRangeSq, +0x200) of that player's character. Scanned on the game thread (LockScene), drawn from the cache.
-- The game does not hide its bars behind walls either: ui020601.OcclusionChecker is read only for the icon over an enemy of
-- an appraisal event (lateUpdate 0x4da851f), so ours show through walls as the game's do.
-- 0.9.180-dev5 (the tester on the second test PC, 5120x1440 side by side, screenshot: the game's pink bar in player 1's view floated
-- far above its enemy, near the horizon; Split Screen's getScreenPos fix did not place it there): while split (and
-- split_enemy_bars_p1), the game's own bars are hidden (their GameObject's DrawSelf off; the ui020601 behaviour keeps
-- running, so FlowNow still says when a bar is up) and DPC draws its bar in every view, player 1's included, projected
-- in that view each frame at the same over-head point. Put back (DrawSelf on) when the split ends or the switch is off.
R.eb = { gauges = {}, list = {}, next_scan = 0, scans = 0, n = 0, err = 0, hidden = {}, n_hide = 0 }
-- 0.9.180-dev8 (read live on the second test PC): the game itself switches the bar's DrawSelf (off while idle, on when it shows a
-- bar), so dev5's one-time "off" was undone at the next hit and never redone (n_hide 1 in a whole session). Now it is
-- held off every scene update while split; put back only for bars that are up (FlowNow 1): idle ones the game turns on
-- itself when they next show.
R.eb_unhide = function()
    for a, g in pairs(R.eb.hidden) do
        pcall(function()
            if sdk.is_managed_object(g) and g:get_field("FlowNow") == 1 then g:call("get_GameObject"):call("set_DrawSelf", true) end
        end)
        R.eb.hidden[a] = nil
    end
end
R.eb_hide = function(g)
    local go = g:call("get_GameObject")
    if not go then return end
    local a = g:get_address()
    if not R.eb.hidden[a] then R.eb.hidden[a] = g; R.eb.n_hide = R.eb.n_hide + 1 end
    if go:call("get_DrawSelf") ~= false then go:call("set_DrawSelf", false) end
end
local EB_T = nil
R.eb_scan = function(now)
    if now < R.eb.next_scan then return end
    R.eb.next_scan = now + 0.5
    EB_T = EB_T or sdk.typeof("app.ui020601")
    local sm = sdk.get_native_singleton("via.SceneManager")
    local sc = sm and sdk.call_native_func(sm, sdk.find_type_definition("via.SceneManager"), "get_CurrentScene")
    local arr = sc and sc:call("findComponents(System.Type)", EB_T)
    local out = {}
    -- dev8: now and then the call gives something without get_size (R.eb.err counted 19 in 3 minutes): keep the last list
    local okn, n = pcall(function() return arr:get_size() end)
    if not (okn and type(n) == "number") then return end
    for i = 0, n - 1 do
        local g = arr:get_element(i)
        if g then out[#out + 1] = g:add_ref() end
    end
    R.eb.gauges = out
    R.eb.scans = R.eb.scans + 1
end
R.eb_calc = function()
    R.eb.list = {}
    local views = R.views_now and R.views_now()
    local all = cfg.split_enemy_bars ~= false and cfg.split_enemy_bars_p1 ~= false and views and #views >= 2
    if not all and next(R.eb.hidden) then R.eb_unhide() end
    if cfg.split_enemy_bars == false then return end
    -- dev8 (the bars were drawn over menus): nothing while the pause / item / map / options menu is up
    if R.game_menu_open then local okm, mo = pcall(R.game_menu_open, os.clock()); if okm and mo then return end end
    if not views or #views < 2 then return end
    R.eb_scan(os.clock())
    local pl = R.players and R.players() or {}
    for _, g in ipairs(R.eb.gauges) do
        pcall(function()
            if not sdk.is_managed_object(g) then return end
            if all then R.eb_hide(g) end
            if g:get_field("FlowNow") ~= 1 then return end
            local ch = g:get_field("CompChara")
            if not (ch and sdk.is_managed_object(ch)) then return end
            local hit = ch:call("get_Hit")
            local hp, mx = hit and hit:call("get_Hp"), hit and hit:call("get_OriginalMaxHp")
            if not (hp and mx and mx > 0 and hp > 0) then return end
            local tr = ch:call("get_Transform")
            local p, u = tr:call("get_Position"), tr:call("get_UniversalPosition")
            local x, y, z = p.x, p.y + 2.0, p.z
            local pc = g:get_field("PosCtrl")
            if pc and u then
                local px, py, pz = pc:read_double(0x88) - (u.x - p.x), pc:read_double(0x90) - (u.y - p.y), pc:read_double(0x98) - (u.z - p.z)
                if (px - p.x) ^ 2 + (pz - p.z) ^ 2 < 400 and math.abs(py - p.y) < 30 then x, y, z = px, py, pz end
            end
            local range2 = g:get_field("DispRangeSq") or 0
            local e = { hp = math.min(1.0, hp / mx), spots = {}, key = g:get_address() }
            for _, v in ipairs(views) do
                if v.player and (v.player >= 2 or (all and v.player == 1)) then
                    local mine = pl[v.player]
                    local okd, near = pcall(function()
                        if range2 <= 0 or not mine then return true end
                        local q = mine:call("get_Transform"):call("get_Position")
                        return (q.x - x) ^ 2 + (q.y - y) ^ 2 + (q.z - z) ^ 2 <= range2
                    end)
                    if okd and near then
                        local sx, sy = R.vproj(v, x, y, z)
                        if sx then e.spots[#e.spots + 1] = { x = sx, y = sy, v = v } end
                    end
                end
            end
            if #e.spots > 0 then R.eb.list[#R.eb.list + 1] = e end
        end)
    end
    R.eb.t = os.clock()
end
re.on_script_reset(function() pcall(R.eb_unhide) end) -- dev5: the game's bars back if scripts are reset mid-split

-- 0.9.180-dev9 (the main test PC bot run 2026-12-10, 5120x1440 side by side, the screen of the second test PC's report): the
-- game's bar in player 1's view sat well above its enemy. Measured live: ui020601.lateUpdate writes the bar's View
-- Position (Root +0x60) from getScreenPos with the main camera, and Split Screen's getScreenPos fix maps that for a
-- HUD fitted to the view; but the bar's lateUpdate overwrites the very field the fit moves, and the result read
-- 0.195 of the view height where the enemy's over-head point projects at 0.391 (x was right). Pinning a bar's
-- View Position showed the canvas mapping in player 1's view: x_frac = (x + (W - ScreenSize.w) / 2) / W with
-- W = ScreenSize.h * view aspect, y_frac = y / ScreenSize.h (1080 -> 0.499, 400 -> 0.182). So after the game's
-- lateUpdate, while split, the bar's View Position is set from the over-head point projected in player 1's view
-- (R.vproj, the same projection DPC's bars use): placed with that, the bar read 0.465 / 0.440 for a point at
-- 0.465 / 0.440. Bars not in view are left to the game (its isBehind / occlusion checks still decide showing).
-- Counts in R.ebp (n, off, err). Switch split_game_bar_place.
R.ebp = { n = 0, off = 0, err = 0, hidden = {}, n_hide = 0 }
-- 0.9.180-dev10 (reported, dev9: bars from the left view could streak across the right one):
-- the bar's GUI is a full-screen canvas, so a bar whose enemy is outside player 1's view (or behind his camera, or
-- close enough to the view's edge that the bar would hang over the divider) kept the game's own position, which can
-- be anywhere on the screen, player 2's half included. Those bars are now hidden (their GameObject's DrawSelf off,
-- as R.eb_hide) and shown again as soon as the point is back inside player 1's view; all put back when the split ends.
-- The margin is cfg.split_game_bar_edge of the view's width at each side (default 0.08).
R.ebp_hide = function(g)
    local go = g:call("get_GameObject")
    if not go then return end
    local a = g:get_address()
    if not R.ebp.hidden[a] then R.ebp.hidden[a] = g:add_ref(); R.ebp.n_hide = R.ebp.n_hide + 1 end
    if go:call("get_DrawSelf") ~= false then go:call("set_DrawSelf", false) end
end
R.ebp_show = function(g)
    local a = g:get_address()
    if not R.ebp.hidden[a] then return end
    R.ebp.hidden[a] = nil
    local go = g:call("get_GameObject")
    if go and go:call("get_DrawSelf") == false then go:call("set_DrawSelf", true) end
end
R.ebp_unhide = function()
    for a, g in pairs(R.ebp.hidden) do
        pcall(function()
            if sdk.is_managed_object(g) and g:get_field("FlowNow") == 1 then g:call("get_GameObject"):call("set_DrawSelf", true) end
        end)
        R.ebp.hidden[a] = nil
    end
end
re.on_script_reset(function() pcall(R.ebp_unhide) end)
pcall(function()
    local m = sdk.find_type_definition("app.ui020601"):get_method("lateUpdate")
    sdk.hook(m, function(args)
        if cfg.split_game_bar_place ~= false and R.ebp_views then thread.get_hook_storage().g = args[2] end
    end, function(rv)
        local stg = thread.get_hook_storage()
        local gp = stg.g
        if not gp then return rv end
        stg.g = nil
        local v1 = R.ebp_views
        if not v1 then return rv end
        local ok, e = pcall(function()
            local g = sdk.to_managed_object(gp)
            if not g or g:get_field("FlowNow") ~= 1 then return end
            local ch, pc = g:get_field("CompChara"), g:get_field("PosCtrl")
            if not (ch and pc) then return end
            local tr = ch:call("get_Transform")
            local p, u = tr:call("get_Position"), tr:call("get_UniversalPosition")
            u = u or p
            local x, y, z = pc:read_double(0x88) - (u.x - p.x), pc:read_double(0x90) - (u.y - p.y), pc:read_double(0x98) - (u.z - p.z)
            if not ((x - p.x) ^ 2 + (z - p.z) ^ 2 < 400 and math.abs(y - p.y) < 30) then x, y, z = p.x, p.y + 2.0, p.z end
            local sx, sy = R.vproj(v1, x, y, z)
            -- dev10: hidden when the point is outside player 1's view or too near its edge for the bar to fit
            local mx = (tonumber(cfg.split_game_bar_edge) or 0.08) * v1.w
            if not sx or sx < v1.x + mx or sx > v1.x + v1.w - mx or sy < v1.y + 0.02 * v1.h or sy > v1.y + v1.h then
                R.ebp.off = R.ebp.off + 1
                R.ebp_hide(g)
                return
            end
            R.ebp_show(g)
            local vw = g:get_field("Root")
            local ss = vw:call("get_ScreenSize")
            if not (ss and ss.h > 0 and v1.h > 0) then return end
            local wu = ss.h * v1.w / v1.h
            local vp = vw:call("get_Position")
            vp.x = (sx - v1.x) / v1.w * wu - (wu - ss.w) * 0.5
            vp.y = (sy - v1.y) / v1.h * ss.h
            vw:call("set_Position", vp)
            R.ebp.n = R.ebp.n + 1
        end)
        if not ok then R.ebp.err = R.ebp.err + 1; R.ebp.last_err = tostring(e) end
        return rv
    end)
end)
-- player 1's view, refreshed on the game thread (the hook only reads it); nil when not split
pcall(re.on_pre_application_entry, "LockScene", function()
    local v1 = nil
    if cfg.split_game_bar_place ~= false then
        pcall(function()
            local views = R.views_now and R.views_now()
            if views and #views >= 2 then v1 = R.view_of(views, 1) end
        end)
    end
    -- dev10: with split_enemy_bars_p1 the game's bars are hidden by R.eb_hide (DPC draws player 1's); not placed then
    if v1 and cfg.split_enemy_bars ~= false and cfg.split_enemy_bars_p1 == true then v1 = nil end
    if not v1 and next(R.ebp.hidden) then pcall(R.ebp_unhide) end
    R.ebp_views = v1
end)
pcall(re.on_pre_application_entry, "LockScene", function()
    if R.eb_calc then local ok, e = pcall(R.eb_calc); if not ok then R.eb.err, R.eb.last_err = R.eb.err + 1, tostring(e) end end
end)
-- 0.9.180-dev16 (one boss bar centred at the top of the whole screen in a side by side split): the
-- game's boss bar (app.ui020501, GuiManager's one boss gauge) draws only in player 1's half (its GUI is on output 1,
-- player 1's view; a GUI cannot span two views). While split (and split_boss_bar), when the game shows it (FlowNow 0)
-- it is hidden (its top panel's Visible held off) and DPC draws it once, centred at the top of the whole screen, in the
-- game's layout measured live (1920 x 1080 units, times Split Screen's HUD size): base 776 x 7 at y 106, the HP line
-- 772 x 3 at y 108, the spare-bar diamonds (16, every 18) at y 122 from the bar's left. The bar is one "dot" of HP
-- (OneDotHp); each diamond is a full dot still to go. A pale trail follows damage down after a short wait.
R.bb = { g = nil, next_scan = 0, hidden = nil, on = false, n = 0, err = 0 }
R.bb_unhide = function()
    local g = R.bb.hidden
    R.bb.hidden = nil
    if g then pcall(function()
        if sdk.is_managed_object(g) then g:get_field("All"):call("set_Visible", true) end
    end) end
end
re.on_script_reset(function() pcall(R.bb_unhide) end)
R.bb_calc = function()
    local now = os.clock()
    local views = R.views_now and R.views_now()
    local split = cfg.split_boss_bar ~= false and views and #views >= 2
    if not split then R.bb.on = false; if R.bb.hidden then R.bb_unhide() end; return end
    if now >= R.bb.next_scan or not (R.bb.g and sdk.is_managed_object(R.bb.g)) then
        R.bb.next_scan = now + 2.0
        local sm = sdk.get_native_singleton("via.SceneManager")
        local sc = sm and sdk.call_native_func(sm, sdk.find_type_definition("via.SceneManager"), "get_CurrentScene")
        local arr = sc and sc:call("findComponents(System.Type)", sdk.typeof("app.ui020501"))
        local okn, n = pcall(function() return arr:get_size() end)
        R.bb.g = (okn and n and n > 0) and arr:get_element(0):add_ref() or nil
    end
    local g = R.bb.g
    if not g then R.bb.on = false; return end
    -- 0.9.180-dev21 (first look at it on a real griffin: the game's bar was still in player 1's half and DPC's never came):
    -- DrawSelf does not stop this GUI from drawing, its top panel's Visible does; and FlowId is IN 0 (shown), OUT 1
    -- (closing), HIDE 2: the old check (1) was the closing state.
    local all = g:get_field("All")
    if all and all:call("get_Visible") ~= false then all:call("set_Visible", false) end
    R.bb.hidden = g
    local menu = false
    if R.game_menu_open then local okm, mo = pcall(R.game_menu_open, now); menu = okm and mo end
    if menu or g:get_field("FlowNow") ~= 0 then R.bb.on = false; return end
    local hc = g:get_field("TargetHitCtrl")
    local hp = hc and hc:call("get_Hp")
    local mx = hc and hc:call("get_OriginalMaxHp")
    if not (hp and mx and mx > 0) then R.bb.on = false; return end
    hp = math.max(0, hp)
    local one = g:get_field("OneDotHp") or 0
    local frac, spare
    if one > 0 then
        spare = math.max(0, math.ceil(hp / one - 1e-4) - 1)
        frac = (hp - spare * one) / one
    else
        spare, frac = 0, hp / mx
    end
    frac = math.max(0, math.min(1, frac))
    -- the trail: holds 0.6 s after a hit, then slides down; a new bar (fewer diamonds) starts it full
    local b = R.bb
    if b.spare ~= spare then b.trail, b.trail_t = (b.spare and spare < b.spare) and 1.0 or frac, now end
    if not b.trail or frac > b.trail then b.trail, b.trail_t = frac, now end
    if frac < (b.frac or frac) then b.trail_t = now end
    if now - (b.trail_t or now) > 0.6 then b.trail = math.max(frac, b.trail - 0.6 * (now - (b.last or now))) end
    b.frac, b.spare, b.last, b.on, b.t = frac, spare, now, true, now
end
pcall(re.on_pre_application_entry, "LockScene", function()
    if R.bb_calc then local ok, e = pcall(R.bb_calc); if not ok then R.bb.err, R.bb.last_err = R.bb.err + 1, tostring(e) end end
end)
R.BB_RGB = { fill = 0xD287CD } -- the diamonds (the bar itself uses R.EB_RGB, defined with the enemy bars below)
re.on_frame(function()
    local b = R.bb
    if not b.on or os.clock() - (b.t or 0) > 0.3 then return end
    pcall(function()
        local disp = imgui.get_display_size()
        local W, H = disp.x, disp.y
        if not (W and H and W > 400) then return end
        local SS = rawget(_G, "DPC_SplitScreen")
        local k = 1.0
        if SS and SS.stretch_state and SS.gui_fit_state and SS.gui_fit_state.mode == "stretch" then k = SS.stretch_state.size or 1.0 end
        local u = H / 1080.0 * k * (cfg.split_boss_bar_size or 1.0)
        local bw = 772 * u
        local x0 = W * 0.5 - bw * 0.5
        local y0 = 108 * u -- the game's y, from the top edge (its piece shrinks toward the top)
        local lh = math.max(2, 3 * u)
        if SS and SS.draw_lines then pcall(SS.draw_lines) end -- dev62: the lines between the views first, so the bar lies over them
        -- 0.9.180-dev16: the same art as the enemy bars (R.eb_bar), with the boss bar's 45-wide highlight
        R.eb_bar(x0, y0, bw, lh, u, b.frac, b.trail or b.frac, 45)
        -- the diamonds: one per full bar still to go, under the bar from its left
        local d = 7 * u
        for i = 0, (b.spare or 0) - 1 do
            local cx, cy = x0 + 5 * u + i * 18 * u + d, (122 + 8) * u
            draw.filled_quad(cx, cy - d - u, cx + d + u, cy, cx, cy + d + u, cx - d - u, cy, 0xC0000000)
            draw.filled_quad(cx, cy - d, cx + d, cy, cx, cy + d, cx - d, cy, R.abgr(R.BB_RGB.fill, 0xFF))
        end
        b.n = b.n + 1
    end)
end)

-- 0.9.180-dev16, DPC's enemy bars match the game's (ours were red and much taller): drawn as the game's ui020601, from its
-- layout read live (1920 x 1080 units: base 128 x 7, HP line 124 x 3, glow 11 high, a 24-wide highlight at the HP
-- line's end) and its colours sampled from a screenshot of one in player 1's half (the main test PC, 7680 x 2160): line pink
-- (210, 135, 205) brightening to near white (248, 246, 248) over the highlight, purple glow (142, 72, 131), the damage
-- trail (216, 167, 166) behind it, a faint grey base. The trail holds 0.6 s after a hit, then slides down.

R.EB_RGB = { line0 = 0xB662AC, line = 0xE6AEE4, hi = 0xF6F0F4, glow = 0x96468C, trail = 0xDCCCDC, track = 0x2E2628, tick = 0xE070C8 }
R.eb.tr = {}
local function eb_mix(a, b, t)
    local function ch(s) return math.floor(((a >> s) & 0xFF) * (1 - t) + ((b >> s) & 0xFF) * t + 0.5) end
    return (ch(16) << 16) | (ch(8) << 8) | ch(0)
end
-- one bar in the game's art (checked against the game's side by side, the main test PC): a dark track with a pink tick at its
-- end, a soft purple glow (three layers) round the filled part, the HP line magenta at its start, near white along it
-- and whitest over the highlight at its end, the pale damage trail behind it
R.eb_bar = function(x, y, w, lh, u, frac, trail, hi_units)
    local C = R.EB_RGB
    local fw = w * math.max(0, math.min(1, frac))
    draw.filled_rect(x - u, y - u, w + 2 * u, lh + 2 * u, R.abgr(C.track, 0x90))
    draw.filled_rect(x + w - u, y - 1.5 * u, 2 * u, lh + 3 * u, R.abgr(C.tick, 0xE0))
    if fw > 0 then
        draw.filled_rect(x - 3 * u, y - 5 * u, fw + 6 * u, lh + 10 * u, R.abgr(C.glow, 0x22))
        draw.filled_rect(x - 2 * u, y - 3.5 * u, fw + 4 * u, lh + 7 * u, R.abgr(C.glow, 0x30))
        draw.filled_rect(x - u, y - 2 * u, fw + 2 * u, lh + 4 * u, R.abgr(C.glow, 0x48))
    end
    if trail and trail > frac then draw.filled_rect(x + fw, y, w * (math.min(1, trail) - frac), lh, R.abgr(C.trail, 0xF0)) end
    if fw <= 0 then return end
    local hw = math.min(fw, hi_units * u)
    local body = fw - hw
    if body > 0 then
        local s = math.min(body, 6 * u)
        draw.filled_rect(x, y, s, lh, R.abgr(eb_mix(C.line0, C.line, 0.4), 0xFF))
        if body > s then draw.filled_rect(x + s, y, body - s, lh, R.abgr(C.line, 0xFF)) end
    end
    for i = 0, 5 do
        draw.filled_rect(x + body + hw * i / 6, y, hw / 6 + 0.5, lh, R.abgr(eb_mix(C.line, C.hi, (i + 1) / 6), 0xFF))
    end
end
re.on_frame(function()
    local list = R.eb.list
    if #list == 0 or os.clock() - (R.eb.t or 0) > 0.2 then return end
    local now = os.clock()
    for _, e in ipairs(list) do
        -- the trail, per enemy
        local tr = e.key and R.eb.tr[e.key]
        if not tr or e.hp > tr.v then tr = { v = e.hp, t = now, last = now, hp = e.hp }; if e.key then R.eb.tr[e.key] = tr end end
        if e.hp < tr.hp then tr.t = now end
        if now - tr.t > 0.6 then tr.v = math.max(e.hp, tr.v - 0.8 * (now - tr.last)) end
        tr.hp, tr.last = e.hp, now
        for _, sp in ipairs(e.spots) do
            pcall(function()
                local v = sp.v
                local u = v.h / 1080.0
                local w, lh = 124 * u, math.max(2, 3 * u)
                local x = math.max(v.x + 4 * u, math.min(v.x + v.w - w - 4 * u, sp.x - w * 0.5))
                local y = math.max(v.y + 6 * u, math.min(v.y + v.h - 8 * u, sp.y - lh))
                local fw = w * e.hp
                R.eb_bar(x, y, w, lh, u, e.hp, tr.v, 24)
                R.eb.n = R.eb.n + 1
            end)
        end
    end
    if now - (R.eb.tr_gc or 0) > 10 then
        R.eb.tr_gc = now
        for k, t in pairs(R.eb.tr) do if now - t.last > 5 then R.eb.tr[k] = nil end end
    end
end)

-- 0.9.180-dev53: what players 2 and up can loot, open or pick up, at the thing itself, in their own view with their own button
-- (until now only with the player cards on, and without the button). Out of sight: the lower middle of their view. The main
-- played pawn's prompt is ui.lua's. A player on the Arisen: the game's own words (R.ar_int).
R.prompt_list = function()
    local out, c = {}, R.cp
    local function add(n, s) if s and s.int_label and s.int_pos then out[#out + 1] = { n, s } end end
    local ar = c and c.on and R.ar_int_seat and R.ar_int_seat() or nil
    if ar then add(2, ar)
    elseif R.s2 and R.s2.active then add(2, R.s2) end
    if R.np and R.np.slots then for n, sl in pairs(R.np.slots) do if sl.active then add(sl.player or n, sl) end end end
    return out
end
-- dev60: who is down, in the middle of their own player's view, with the button that gives them somebody else
R.downs_draw = function()
    if cfg.coop_stay_on_down == false or not R.in_coop() or (R.hud_hidden and R.hud_hidden()) then return end
    local function say(n, name, x, y, px, who)
        local kb = n == 1 and R.p1_kb_now()
        local key = kb and (cfg.keys.toggle_possess ~= 0 and R.key_label("toggle_possess") or nil) or (not kb and cfg.pad_l1_l3_possess and R.combo_name(R.take_mask()) or nil)
        R.vt(who .. name .. " is down", x, y, px, 0.5, 0xFF6060FF)
        R.vt("Somebody can revive them" .. (key and ("  -  " .. key .. ": play somebody else") or ""), x, y + px * 1.5, px * 0.7, 0.5, 0xFFE0E0E0)
    end
    local views = R.views_now()
    if views then
        for _, v in ipairs(views) do
            local name = R.down_of(v.player)
            if name then say(v.player, name, v.x + v.w * 0.5, v.y + v.h * 0.36, math.max(15, v.h * 0.026), "") end
        end
        return
    end
    -- 0.9.182-dev1 (audit of the shared screen): one picture for everybody: one under the other, with whose character it is
    local hx, hy, hw, hh = R.hud_rect()
    local ns = {}
    for n in pairs(R.players()) do ns[#ns + 1] = n end
    table.sort(ns, function(a, b) return R.person(a) < R.person(b) end)
    local px, y = math.max(14, hh * 0.020), hy + hh * 0.22
    for _, n in ipairs(ns) do
        local name = R.down_of(n)
        if name then say(n, name, hx + hw * 0.5, y, px, R.cp_label(n) .. ": "); y = y + px * 3.2 end
    end
end
-- v0.9.69's ring for a held button, as the game fills one: dim, filled clockwise from the top; k = 1 on a 2160 high view
R.hold_ring = function(cx, cy, k, prog)
    local r1, r0, N = 24.0 * k, 16.0 * k, 48
    for i = 0, N - 1 do
        local a0 = (i / N) * 2 * math.pi - math.pi / 2
        local a1 = ((i + 1) / N) * 2 * math.pi - math.pi / 2
        local c0, s0, c1, s1 = math.cos(a0), math.sin(a0), math.cos(a1), math.sin(a1)
        local col = ((i + 0.5) / N <= prog) and 0xFFF0F0F0 or 0x70000000
        draw.filled_quad(cx + c0 * r0, cy + s0 * r0, cx + c0 * r1, cy + s0 * r1,
                         cx + c1 * r1, cy + s1 * r1, cx + c1 * r0, cy + s1 * r0, col)
    end
end
R.prompts_draw = function()
    R.downs_draw()
    local list = R.prompt_list()
    if #list == 0 or (R.hud_hidden and R.hud_hidden()) then return end
    local views = R.views_now()
    local hx, hy, hw, hh = R.hud_rect()
    for _, e in ipairs(list) do
        local n, s = e[1], e[2]
        local p = s.int_pos
        local v = views and R.view_of(views, n)
        local x, y, h = nil, nil, v and v.h or hh
        if v then
            x, y = R.vproj(v, p[1], p[2] + 0.6, p[3])
            if not x then x, y = v.x + v.w * 0.5, v.y + v.h * 0.62 end
        elseif not views then
            local sp = draw.world_to_screen(Vector3f.new(p[1], p[2] + 0.6, p[3]))
            if sp then x, y = sp.x, sp.y end
        end
        if x then
            local px, sz = math.max(13, h * 0.0165), math.max(16, h * 0.0215)
            local okc, col = pcall(R.player_abgr, n)
            local text = views and s.int_label or string.format("P%d  %s", R.person(n), s.int_label)
            local name = s.kb and (R.kb_key("Interact") or "F") or R.btn_text(R.bind_mask("Interact") or 0x80) or "Circle"
            if v then x = math.max(v.x + sz, math.min(v.x + v.w - sz * 8, x)); y = math.max(v.y + sz, math.min(v.y + v.h - sz, y)) end
            local w, mid = R.btn_tile(name, x, y, sz, R.dev_style(s.dev or (n == 2 and R.tp.p2) or nil), true)
            if s.int_hold then -- dev63, a ring that fills: left of the button
                local k = h / 2160.0
                R.hold_ring((mid or x) - w * 0.5 - 34.0 * k, y, k, s.int_hold)
            end
            R.vt(text, (mid or x) + w * 0.5 + sz * 0.3, y - px * 0.5, px, 0.0, okc and col or 0xFFFFFFFF)
        end
    end
end
