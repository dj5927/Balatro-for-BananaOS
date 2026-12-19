#!/usr/bin/env python3
import ctypes as c
from ctypes.util import find_library
from pathlib import Path
import json
import os
import re
import subprocess
import sys

root = Path(__file__).resolve().parents[1]
installer = root/"adapter/Ports/BalatroDual/installer"
files = json.loads((root/"metadata/patch-map.json").read_text())["files"]
lua_path = os.environ.get("TEST_LIBLUA") or find_library("lua5.4")
if not lua_path:
    sys.exit("Install liblua 5.4 or set TEST_LIBLUA to its absolute path")
lua = c.CDLL(lua_path)
lua.luaL_newstate.restype = c.c_void_p
lua.luaL_openlibs.argtypes = [c.c_void_p]
lua.lua_close.argtypes = [c.c_void_p]
lua.luaL_loadstring.argtypes = [c.c_void_p,c.c_char_p]
lua.lua_pcallk.argtypes = [c.c_void_p,c.c_int,c.c_int,c.c_int,c.c_longlong,c.c_void_p]
lua.lua_tolstring.argtypes = [c.c_void_p,c.c_int,c.c_void_p]
lua.lua_tolstring.restype = c.c_char_p

def run(code):
    L = lua.luaL_newstate()
    lua.luaL_openlibs(L)
    try:
        rc = lua.luaL_loadstring(L,code.encode())
        if not rc:
            rc = lua.lua_pcallk(L,0,0,0,0,None)
        if rc:
            raise AssertionError(lua.lua_tolstring(L,-1,None))
    finally:
        lua.lua_close(L)
q = json.dumps
for w,h,board in ((640,480,"rgds"),(1024,768,"rgds-plus")):
    result = subprocess.check_output(["bash","-c",'. "$1"; banana_profile "$2" ""; echo "$BALATRO_BANANA_W $BALATRO_BANANA_H"',"_",str(root/"adapter/Ports/BalatroDual/platform.sh"),board],text=True)
    assert result.strip() == f"{w} {h}"
    os.environ.update(BALATRO_BANANA_W=str(w),BALATRO_BANANA_H=str(h))
    code=f'''
local p=assert(dofile({q(str(installer/"banana.lua"))}))
assert(p.width=={w} and p.height=={h})
local function fixture(path,payload)
   local f=assert(io.open(payload,"rb"))
   local c=f:read("*a"); f:close()
   return p.apply(path,c)
end
'''
    for e in files:
        f=e["path"]
        if f in {"conf.lua","portmaster/perf.lua","portmaster/loc_fix.lua","rgds_background.lua","rgds_dual.lua","rgds_evdev.lua","rgds_input.lua","rgds_settings.lua","resources/shaders/CRT.fs","resources/shaders/flash.fs"}:
            code += f"local out=fixture({q(f)},{q(str(installer/e['payload']))})\n"
            if f=="conf.lua":
                code+='love={conf=function(t) end}; assert(load(out))(); local t={window={}}; love.conf(t);'
                code+=f"assert(t.window.width=={w*2} and t.window.height=={h} and t.identity=='balatro-dual')\n"
            elif f=="rgds_evdev.lua":
                code += f'''
local E=assert(load(out))()
local events={{}}
local d=E.decoder({{xmin=7,xmax=2000,ymin=5,ymax=1000,slots=2}},
    function(...) events[#events+1]={{...}} end,function() end)
d:feed(3,57,1); d:feed(3,53,7); d:feed(3,54,5); d:feed(0,0,0)
d:feed(3,53,2000); d:feed(3,54,1000); d:feed(0,0,0)
d:feed(3,57,-1); d:feed(0,0,0)
assert(#events==3 and events[1][1]=="down" and events[1][2]==0 and events[1][3]==0)
assert(events[2][1]=="move" and events[2][2]=={w-1} and events[2][3]=={h-1})
assert(events[3][1]=="up" and events[3][2]=={w-1} and events[3][3]=={h-1})
'''
            elif f.endswith(".lua"):
                code += "assert(load(out))\n"
                if f=="portmaster/perf.lua":
                    code += "assert(not out:find('self.SETTINGS.GRAPHICS.crt = 0',1,true) and not out:find('self:save_settings()',1,true))\n"
                if f=="rgds_dual.lua":
                    code += "assert(not out:find('self.SETTINGS.GRAPHICS.texture_scaling = 1',1,true) and out:find('banana_font',1,true) and out:find('banana_rumble',1,true))\n"
            else:
                code += f"assert(out:find('{w}.0',1,true) and out:find('{h}.0',1,true))\n"
    code+= f"assert(loadfile({q(str(installer/'main.lua'))}))\n"
    code+= f"local recipe=dofile({q(str(installer/'recipe.lua'))}); assert(#recipe.files==312)\n"
    code+="local langs={}; for _,e in ipairs(recipe.files) do if e.path:match('^localization/.*%.lua$') then langs[e.path]=e end end; local n=0; for _ in pairs(langs) do n=n+1 end; assert(n==15 and langs['localization/ko.lua'].source=='localization/ko.lua');"
    code+="local kr=false; for _,e in ipairs(recipe.files) do if e.path=='resources/fonts/NotoSansKR-Bold.ttf' then kr=e.source==e.path end end; assert(kr)"
    run(code)
    print(f"PASS {board}: profile, exact R4.5 patch points, input corners, scripts and 15 localizations")
subprocess.run(["bash","-n",str(root/"adapter/Ports/BalatroDual/launch.sh")],check=True)
subprocess.run(["sh","-n",str(root/"adapter/Ports/Balatro.sh")],check=True)

lease = subprocess.run(["bash",str(root/"adapter/Ports/Balatro.sh")],
    env={**os.environ,"BANANA_DRM_LEASE_FD":"9"},capture_output=True,text=True)
assert lease.returncode==2 and "needs both panels" in lease.stderr
print("PASS single-panel lease rejected before initialization (BananaOS retries with both panels released)")

font_path=installer/"banana_extra/banana_font.lua"
run(f"local K=assert(dofile({q(str(font_path))}));"+"""
local face={getHeight=function() return 20 end,getWidth=function(_,s) return #s*11 end,
            setFallbacks=function(self,f) self.fallback=f end,setFilter=function() end}
local base={FONT={getHeight=function() return 20 end,getWidth=function(_,s) return #s*10 end},
            file='NotoSansKR.ttf',render_scale=20,FONTSCALE=1,TEXT_OFFSET={x=1,y=2}}
local d=K.make(base,{newFont=function() return face end})
assert(d~=base and math.abs(d.FONTSCALE-1.1)<1e-6 and face.fallback)
assert(K.fit(d,{'123456789012345678901234567890'}).FONTSCALE <= 10/11+1e-6)
assert(K.fit(d,{'test'},20).FONTSCALE*44 <= 20+1e-6)
assert(base.FONTSCALE==1)
""")
print("PASS Korean font 1.1x target, width guard, and original metrics unchanged")
