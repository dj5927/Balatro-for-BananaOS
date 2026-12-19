-- Modified for BananaOS by SET MAN's BananaOS project; based on Blood_roc's R4.5.
local P = {}
local w, h = tonumber(os.getenv("BALATRO_BANANA_W")), tonumber(os.getenv("BALATRO_BANANA_H"))
assert((w == 640 and h == 480) or (w == 1024 and h == 768), "Unsupported 4:3 panel size")
P.width, P.height = w, h
P.previous = {"-banana3-" .. w, "-banana2-" .. w, "-banana1-" .. w}
P.suffix = "-banana4-" .. w
P.targets = {
    ["conf.lua"]=true, ["portmaster/perf.lua"]=true, ["portmaster/loc_fix.lua"]=true, ["rgds_background.lua"]=true, ["rgds_dual.lua"]=true,
    ["rgds_evdev.lua"]=true, ["rgds_input.lua"]=true, ["rgds_settings.lua"]=true,
    ["resources/shaders/CRT.fs"]=true, ["resources/shaders/flash.fs"]=true,
}
local function replace(s, needle, replacement, count)
    local parts, pos, n = {}, 1, 0
    while true do
        local a,b = s:find(needle, pos, true)
        if not a then break end
        n = n+1
        parts[#parts+1] = s:sub(pos,a-1)
        parts[#parts+1] = replacement
        pos = b+1
    end
    assert(n > 0 and (not count or n == count), "Unsupported R4.5 patch point: " .. needle)
    parts[#parts+1] = s:sub(pos)
    return table.concat(parts)
end

function P.apply(path, data)
    if path == "conf.lua" then
        data = replace(data, 't.window.width = 2048', 't.window.width = ' .. 2*w, 1)
        data = replace(data, 't.window.height = 768', 't.window.height = ' .. h, 1)
        return replace(data, 'Balatro for RGDSplus', 'Balatro for BananaOS', 1)
    elseif path == "rgds_background.lua" or path == "rgds_dual.lua" then
        data = replace(data, 'local W, H = 1024, 768', ('local W, H = %d, %d'):format(w,h), 1)
        if path == "rgds_dual.lua" then
            data = replace(data, "        self.SETTINGS.GRAPHICS.texture_scaling = 1\n", "", 1)
            data = replace(data, '    require("rgds_settings").install()',
                '    require("rgds_settings").install()\n    require("banana_font").install()\n    require("banana_rumble").install()', 1)
            -- Stock R4.5 treats the controller Guide button as an immediate quit.
            data = replace(data, 'if button == "guide" then love.event.quit(); return end',
                'if button == "guide" then return end', 1)
            data = replace(data, '    function love.gamepadreleased(joystick,button)\n',
                '    function love.gamepadreleased(joystick,button)\n        if button == "guide" then return end\n', 1)
            -- Install after the port's scene/flight wrapper so its effects keep working.
            data = replace(data, '    local load = love.load',
                '    require("banana_cards").install()\n    local load = love.load', 1)
            data = replace(data, 'love.window.setPosition(0, 0, 1)',
                'assert(select(1, actual_dimensions()) == W*2 and select(2, actual_dimensions()) == H, "BananaOS: unexpected two-panel drawable")', 1)
            data = replace(data, 'local language = G.LANGUAGES.zh_CN', "local language = G.LANGUAGES['en-us']", 1)
            data = replace(data, 'row("Balatro "..version.." for RGDSplus")', 'row("Balatro "..version.." for BananaOS")', 1)
            data = replace(data, [=[row("\231\167\187\230\164\141by Blood_roc")]=], 'row("R4.5: Blood_roc")', 1)
        end
        return data
    elseif path == "rgds_input.lua" or path == "rgds_evdev.lua" then
        data = replace(data, 'local W,H = 1024,768', ('local W,H = %d,%d'):format(w,h), 1)
        if path == "rgds_evdev.lua" then
            data = replace(data,
               'if name=="gt9xx-0" then path="/dev/input/event"..index; break end',
               [=[local physfile=io.open("/sys/class/input/event"..index.."/device/phys","r")
            local phys=physfile and physfile:read("*l") or ""
            if physfile then physfile:close() end
            if name=="gt9xx-0" or phys:find("fe5e0000.i2c",1,true) or
               (name and name:lower():find("gt9xx",1,true)) then
                path="/dev/input/event"..index; break
            end]=], 1)
        end
        return data
    elseif path == "portmaster/perf.lua" then
        local marker = "local original_start_up = Game.start_up"
        local start = assert(data:find(marker,1,true))
        local ending = assert(data:find("local original_dyna_text_update",start,true))
        local removed = data:sub(start,ending-1)
        assert(removed:find("self.SETTINGS.GRAPHICS.crt = 0",1,true)
           and removed:find("self:save_settings()",1,true), "Unexpected R4.5 graphics preset")
        data = data:sub(1,start-1) .. data:sub(ending)
        -- Don't restore defaults over an existing profile when optimization is disabled.
        start = assert(data:find("if not PERF_OPTIMIZATIONS then",1,true))
        ending = assert(data:find("if PERF_OPTIMIZATIONS then",start+1,true))
        return data:sub(1,start-1) .. data:sub(ending)
    elseif path == "portmaster/loc_fix.lua" then
        return replace(data, "lang == 'es_419' or looks_russian_mult(vd.a_mult)", "lang == 'es_419'", 1)
    elseif path == "rgds_settings.lua" then
        return replace(data, '1024 x 768', ("%d x %d"):format(w,h), 2)
    elseif path == "resources/shaders/CRT.fs" or path == "resources/shaders/flash.fs" then
        data = replace(data, "1024.0", w..".0")
        return replace(data, "768.0", h..".0")
    end
    return data
end
return P
