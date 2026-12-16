"""People (not party, not enemies) near the first player."""
import dpctest as T

LUA = """local o={} local sc=sdk.call_native_func(sdk.get_native_singleton('via.SceneManager'),sdk.find_type_definition('via.SceneManager'),'get_CurrentScene')
local a=sc:call('findComponents(System.Type)',sdk.typeof('app.Character')) local p0=DPC_dbg.R.players()[1]:call('get_Transform'):call('get_Position')
for _,ch in pairs(a:get_elements()) do pcall(function() local go=ch:call('get_GameObject') local p=go:call('get_Transform'):call('get_Position') local id=tostring(ch:call('get_CharaIDString'))
if ch:call('get_Human') and not id:find('^ch2') then o[#o+1]=string.format('%s %.0fm (%.1f,%.1f,%.1f) dead=%s hp=%.0f',go:call('get_Name'),math.sqrt((p.x-p0.x)^2+(p.z-p0.z)^2),p.x,p.y,p.z,tostring(ch:call('get_IsDead')),ch:call('get_Hit'):call('get_Hp')) end end) end return table.concat(o,'\\n')"""
if __name__ == "__main__":
    print(T.lua(LUA))
