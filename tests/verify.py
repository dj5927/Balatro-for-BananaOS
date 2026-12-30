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
                    code += "assert(not out:find('self.SETTINGS.GRAPHICS.texture_scaling = 1',1,true) and out:find('banana_font',1,true) and out:find('banana_rumble',1,true) and out:find('banana_cards',1,true) and not out:find('if button == \"guide\" then love.event.quit()',1,true))\n"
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
assert(base.FONTSCALE==1 and base.TEXT_OFFSET.y==2)
assert(math.abs(d.TEXT_OFFSET.y-3.66)<1e-6 and d.TEXT_OFFSET.x==1)
""")
print("PASS Korean font 1.1x target, width guard, and original metrics unchanged")

cards=installer/"banana_extra/banana_cards.lua"
run(f"local C=dofile({q(str(cards))});"+"""
local card, covered, other, score={},{},{},{}
local seen, n={},0
Sprite={draw_shader=function(sprite, shader, shadow, sends, tilt, target)
    n=n+1; seen[n]={sprite,shader,shadow,sends,tilt,target}
end}
local front, back, overlay={role={draw_major=card}},{role={draw_major=covered}},{}
Card={draw=function(self)
    Sprite.draw_shader(front,'dissolve',nil,nil,false)
    Sprite.draw_shader(back,'foil',0.2,42,false, self)
    Sprite.draw_shader(overlay,'dissolve',nil,nil,false)
end}
C.install()
Card.draw(card)
Sprite.draw_shader(front,'dissolve',nil,nil,false)
assert(n==4 and seen[1][5]==true and seen[2][5]==true)
assert(seen[2][2]=='foil' and seen[2][3]==0.2 and seen[2][4]==42)
assert(seen[3][5]==false and seen[4][5]==false)
""")
print("PASS per-card shader tilt only; foil, dissolve, shadow and unrelated UI preserved")

rumble=installer/"banana_extra/banana_rumble.lua"
run(f"local R=dofile({q(str(rumble))});"+"""
local pad, external, keyboard, calls = {}, {}, {}, {}
pad.setVibration=function(_,x) calls[#calls+1]={'builtin',x} end
external.setVibration=function(_,x) calls[#calls+1]={'external',x} end
local device={object=nil}
local game={CONTROLLER={GAMEPAD=device}, F_RUMBLE=0.7, SETTINGS={rumble=true}}
local function stock(value)
  local j=device.object
  if j and j.setVibration and game.F_RUMBLE and game.SETTINGS.rumble then
    j:setVibration(value*game.F_RUMBLE)
  end
end
local dispatch=R.route(stock,function() return game end,function() return pad end)
dispatch(0.4); assert(device.object==nil and calls[1][1]=='builtin' and math.abs(calls[1][2]-0.28)<1e-6)
device.object=keyboard; dispatch(0.4)
assert(device.object==keyboard and calls[2][1]=='builtin')
device.object=external; dispatch(0.5)
assert(device.object==external and calls[3][1]=='external')
game.SETTINGS.rumble=false; dispatch(1); assert(#calls==3)
game.SETTINGS.rumble=true; device.object=nil
local broken=R.route(function() error('fixture') end,function() return game end,function() return pad end)
assert(not pcall(broken) and device.object==nil)
""")
print("PASS stock game event reaches built-in rumble after touch; external, opt-out and input target preserved")

dual_entry = next(e for e in files if e["path"]=="rgds_dual.lua")
run(f"""
local p=dofile({q(str(installer/'banana.lua'))})
local f=assert(io.open({q(str(installer/dual_entry['payload']))},'rb'))
local src=p.apply('rgds_dual.lua',f:read('*a')); f:close()
local a=assert(src:find('    local pressed, released = love.gamepadpressed, love.gamepadreleased',1,true))
local b=assert(src:find('    local add = add_to_drawhash',a,true))
"""+"""
local presses,releases,quits=0,0,0
local input={gamepad=function() end}
local love={gamepadpressed=function() presses=presses+1 end,
    gamepadreleased=function() releases=releases+1 end,event={quit=function() quits=quits+1 end}}
assert(load(src:sub(a,b-1),'test-guide','t',setmetatable({input=input,love=love},{__index=_G})))()
love.gamepadpressed({},'guide'); love.gamepadreleased({},'guide')
assert(presses==0 and releases==0 and quits==0)
love.gamepadpressed({},'a'); love.gamepadreleased({},'a')
assert(presses==1 and releases==1 and quits==0)
""")
print("PASS launcher Guide press/release consumed, normal buttons forwarded")

run(f"""
local path={q(str(installer/'main.lua'))}
local f=assert(io.open(path,'rb'))
local src=f:read('*a'); f:close()
local a=assert(src:find('local old_overlays',1,true))
local b=assert(src:find('local function existing_valid()',a,true))
"""+r"""
local bytes={}
local function read(path) return assert(bytes[path],path) end
local fs={getInfo=function(path)
    if bytes[path] then return {size=#bytes[path]} end
end}
local recipe={id='abc'}
local banana={previous={'-banana4-640','-banana3-640','-banana2-640','-banana1-640'}}
local make=assert(load(src:sub(a,b-1)..'return previous_base','test-cache','t',
  setmetatable({read=read,fs=fs,recipe=recipe,banana=banana},{__index=_G})))()
assert(make()==nil)
bytes['builds/abc-banana1-640/ready.txt']='abc-banana1-640\n'
bytes['builds/abc-banana1-640/game/portmaster/perf.lua']='v1perf'
assert(make()({path='portmaster/perf.lua',size=6})=='v1perf')
bytes['builds/abc-banana2-640/ready.txt']='abc-banana2-640\n'
bytes['builds/abc-banana2-640/game/portmaster/perf.lua']='patched'
bytes['builds/abc-banana2-640/base/portmaster/perf.lua']='v2base'
bytes['builds/abc-banana2-640/base/rgds_dual.lua']='layout'
assert(make()({path='portmaster/perf.lua',size=6})=='v2base')
assert(make()({path='rgds_dual.lua',size=6})=='layout')
assert(not pcall(make(),{path='rgds_dual.lua',size=5}))
bytes['builds/abc-banana3-640/ready.txt']='abc-banana3-640\n'
bytes['builds/abc-banana3-640/base/portmaster/perf.lua']='v3base'
assert(make()({path='portmaster/perf.lua',size=6})=='v3base')
bytes['builds/abc-banana4-640/ready.txt']='abc-banana4-640\n'
bytes['builds/abc-banana4-640/base/portmaster/perf.lua']='v4base'
bytes['builds/abc-banana4-640/game/engine/controller.lua']='original'
assert(make()({path='portmaster/perf.lua',size=6})=='v4base')
assert(make()({path='engine/controller.lua',size=8})=='original')
""")
print("PASS cache migration v1, v2, v3 and v4 without EXE; changed source size rejected")

run(f"local R=dofile({q(str(rumble))});"+"""
local now, active, enabled, hits, stock = 0, true, true, {}, 0
local methods={
   isVibrationSupported=function() return false end,
   setVibration=function() stock=stock+1; return true end,
   getVibration=function() return 0,0 end,
   getName=function(j) return j.name end,
   getID=function() return 1,1 end,
}
local j=setmetatable({name='retrogame_joypad'},{__index=methods})
local ext=setmetatable({name='external'},{__index=methods})
assert(R.wrap(methods,{
    stock=function() return active end,
    enabled=function() return enabled end,
    now=function() return now end,
    find=function(id) assert(id==0); return 1 end,
    has=function() return true end,
    rumble=function(_,lo,hi,ms) hits[#hits+1]={lo,hi,ms};return true end,
}))
assert(j:setVibration(0.01,0.01) and #hits==0)
assert(j:setVibration(0.20,0.20) and #hits==1)
assert(hits[1][1]>=45874 and hits[1][1]==hits[1][2] and hits[1][3]==110)
now=.017;j:setVibration(.16,.16)
now=.034;j:setVibration(.12,.12)
now=.09;j:setVibration(0,0)
assert(#hits==1)
now=.119;j:setVibration(.25,.25)
assert(#hits==2 and hits[2][3]==110)
enabled=false
now=.122;j:setVibration(0,0)
assert(#hits==3 and hits[3][3]==0)
ext:setVibration(.5,.5);assert(#hits==3 and stock==1)
j:setVibration(.4,.8,.05);assert(#hits==4 and hits[4][3]==50)
j:setVibration();assert(#hits==5 and hits[5][1]==0 and hits[5][2]==0 and hits[5][3]==0)
""")
print("PASS built-in stock rumble: bounded 110ms pulse, no per-frame restart, toggle-off stop and explicit duration unchanged")

# Run the actual transformed adapter input and menu with synthetic events.
entries = {e["path"]: e for e in files}
for w,h in ((640,480),(1024,768)):
    os.environ.update(BALATRO_BANANA_W=str(w), BALATRO_BANANA_H=str(h))
    run(f"""
local patch=dofile({q(str(installer/'banana.lua'))})
assert(patch.suffix=='-banana5-{w}' and patch.previous[1]=='-banana4-{w}')
local function transform(name,path)
    local f=assert(io.open(path,'rb')); local raw=f:read('*a'); f:close()
    return assert(load(patch.apply(name,raw)))()
end
local W,H={w},{h}
local input=transform('rgds_input.lua',{q(str(installer/entries['rgds_input.lua']['payload']))})
local settings=transform('rgds_settings.lua',{q(str(installer/entries['rgds_settings.lua']['payload']))})
"""+"""
local axes,events={},{}
local j={isGamepad=function() return true end,getGamepadAxis=function(_,n) return axes[n] or 0 end}
local c={HID={},dragging={},cursor_down={},cursor_up={},clicked={},released_on={},
    set_HID_flags=function(self,mode) self.mode=mode end}
local counts={axis=0,move=0,press=0,release=0,save=0}
G={CONTROLLER=c,SETTINGS={language='en-us'},UIDEF={settings_tab=function(t) return {stock=t} end},
   UIT={R=1,C=2,T=3,ROOT=4},C={UI={TEXT_LIGHT={}},CLEAR={}},
   save_settings=function() counts.save=counts.save+1 end}
love={mouse={getPosition=function() return W,0 end,setPosition=function() end,isDown=function() return false end},
    timer={getTime=function() return 0 end},touch={getTouches=function() return {} end},
    mousepressed=function() counts.press=counts.press+1 end,
    mousereleased=function() counts.release=counts.release+1 end,
    mousemoved=function() counts.move=counts.move+1 end,
    joystickaxis=function() counts.axis=counts.axis+1 end}
package.loaded.rgds_evdev={open=function() return nil end}
input.install()
-- Stick noise / free right-stick motion must not steal touch or focus.
axes.rightx=0.9; love.joystickaxis(j,3,.9)
assert(counts.axis==0 and not input.pad_mode)
input.pointer('down',20,30,'touch'); input.before_update()
assert(input.down and counts.press==1 and c.mode=='touch')
axes.leftx=.12; love.joystickaxis(j,1,.3)
assert(input.down and counts.axis==0)
axes.leftx=.8; love.joystickaxis(j,1,.8)
assert(not input.down and input.pad_mode and input.source==nil and counts.axis==1)
love.mousemoved(W+10,10,1,1,false)
assert(counts.move==0)
-- The next real touch or mouse click can reclaim the same coordinates.
input.pointer('down',20,30,'touch'); input.before_update()
input.pointer('up',20,30,'touch'); input.before_update()
assert(counts.press==2 and counts.release==1 and not input.pad_mode)
input.gamepad()
love.mousepressed(W+19,19,1,false); input.before_update()
love.mousereleased(W+19,19,1,false); input.before_update()
assert(counts.press==3 and counts.release==2 and not input.pad_mode)
-- Turning the feature on restores virtual cursor input; triggers remain usable.
axes.leftx=0; G.SETTINGS.banana_analog_cursor=true
love.joystickaxis(j,3,.9); assert(counts.axis==2 and input.pad_mode)
G.SETTINGS.banana_analog_cursor=false; axes.rightx=0; axes.triggerleft=.8
love.joystickaxis(j,4,.8); assert(counts.axis==3)
local toggle
create_option_cycle=function(a) return a end
create_toggle=function(a) toggle=a; return a end
localize=function(k) return k=='ml_windowmode_opt' and {'a','b','c'} or k=='ml_vsync_opt' and {'on'} or k end
settings.install(); assert(G.UIDEF.settings_tab('Game').stock=='Game')
local video=G.UIDEF.settings_tab('Video')
assert(toggle.label=='Analog cursor' and toggle.ref_value=='banana_analog_cursor')
c.HID.axis_cursor=true; toggle.callback(false)
assert(c.mode=='button' and counts.save==1)
G.SETTINGS.language='ko'; G.UIDEF.settings_tab('Video')
assert(toggle.label~='Analog cursor')
""")
    print(f"PASS {w}x{h}: cursor toggle, pad/touch/mouse ownership, stick noise and trigger")
# The original game is not included in the source or test package. A local
# legally supplied file can optionally verify the actual controller patch.
game_exe=os.environ.get('BALATRO_TEST_EXE')
if game_exe:
    import zipfile, hashlib
    with zipfile.ZipFile(game_exe) as z:
        original=z.read('engine/controller.lua')
    assert hashlib.sha256(original).hexdigest()=='0963792ad59392a4d9b55d9636dc6ff6f7f390fbdbff5efa1c8910053a25dc08'
    # No original game bytes are written or distributed by this test.
    literal=''.join('\\%03d'%b for b in original)
    run(f"""
local patch=dofile({q(str(installer/'banana.lua'))})
local src=patch.apply('engine/controller.lua',"{literal}")
assert(load(src))
local a=assert(src:find('function Controller:update_axis(dt)',1,true))
local b=assert(src:find('function Controller:button_press_update',a,true))
local Controller={{}}
assert(load(src:sub(a,b-1),'axis','t',setmetatable({{Controller=Controller}},{{__index=_G}})))()
"""+"""
local axes={}
G={SETTINGS={},CURSOR={T={x=0,y=0},VT={x=0,y=0}},TILESCALE=1,TILESIZE=1}
local c={HID={controller=true},GAMEPAD={object={getGamepadAxis=function(_,name) return axes[name] or 0 end}},
    axis_buttons={l_stick={current=''},r_stick={current=''},l_trig={current=''},r_trig={current=''}},
    dragging={},focused={},interrupt={},cursor_position={},axis_cursor_speed=20,handle_axis_buttons=function() end}
axes.rightx=.9; assert(Controller.update_axis(c,.1)==nil and G.CURSOR.T.x==0)
axes.leftx=.9; assert(Controller.update_axis(c,.1)=='button' and c.axis_buttons.l_stick.current=='dpright')
axes.leftx=0; G.SETTINGS.banana_analog_cursor=true
assert(Controller.update_axis(c,.1)=='axis_cursor' and G.CURSOR.T.x>0)
local x=G.CURSOR.T.x; G.SETTINGS.banana_analog_cursor=false; axes.rightx=0; axes.leftx=.9; c.dragging.target={}
assert(Controller.update_axis(c,.1)=='axis_cursor' and G.CURSOR.T.x>x)
""")
    print("PASS local supported controller: focus, optional right-stick cursor, intentional drag preserved")
