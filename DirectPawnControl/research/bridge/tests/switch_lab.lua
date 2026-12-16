-- switch_lab: player 1 cycles characters with cp_next (the F6 path) in co-op; progress written before every switch
if _G.SWL and _G.SWL.running then return "already running" end
local S = require("DirectPawnControl/shared"); local R = S.R
local W = { running = true, t0 = os.clock(), i = 0, log = {}, phase = "start" }
_G.SWL = W
local OUT = "agent_bridge/switch_lab.json"
local function dump() pcall(json.dump_file, OUT, { phase = W.phase, i = W.i, t = os.clock() - W.t0, log = W.log, running = W.running }) end
local n = 0
local function cmd(t) n = n + 1; t.id = "swl" .. n .. "_" .. tostring(os.clock()); pcall(json.dump_file, "DPC_cmd.json", t) end
local PLAN = {}
PLAN[#PLAN + 1] = { at = 1.0, f = function() W.phase = "coop"; cmd({ cmd = "coop", on = true, idx = 1 }) end }
local t = 8.0
for k = 1, 20 do PLAN[#PLAN + 1] = { at = t, f = function() W.phase = "normal " .. k; W.i = W.i + 1; cmd({ cmd = "cp_next", player = 1 }) end }; t = t + 2.0 end
t = t + 4.0
for k = 1, 30 do PLAN[#PLAN + 1] = { at = t, f = function() W.phase = "fast " .. k; W.i = W.i + 1; cmd({ cmd = "cp_next", player = 1 }) end }; t = t + 0.6 end
t = t + 4.0
-- idle 25 s so pawns sit down, then fast switches again (takeovers during sit / stand-up)
for r = 1, 3 do
  t = t + 25.0
  for k = 1, 8 do PLAN[#PLAN + 1] = { at = t, f = function() W.phase = "sit round " .. r .. " " .. k; W.i = W.i + 1; cmd({ cmd = "cp_next", player = 1 }) end }; t = t + 0.6 end
end
PLAN[#PLAN + 1] = { at = t + 5.0, f = function() W.phase = "done"; W.running = false end }
local idx, last = 1, 0
re.on_frame(function()
  if not W.running then return end
  local now = os.clock() - W.t0
  while PLAN[idx] and now >= PLAN[idx].at do
    W.log[#W.log + 1] = string.format("%.1f %s", now, W.phase)
    local p = PLAN[idx]; idx = idx + 1
    local ok, e = pcall(p.f)
    W.log[#W.log] = string.format("%.1f %s%s", now, W.phase, ok and "" or (" ERR " .. tostring(e)))
    dump()
  end
  if os.clock() - last > 1.0 then last = os.clock(); dump() end
end)
return "started: " .. string.format("%.0f s", t + 5)
