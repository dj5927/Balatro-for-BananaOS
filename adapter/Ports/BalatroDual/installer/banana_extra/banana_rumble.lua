-- The PortMaster LÖVE 11.5 runtime was built with the legacy SDL_Haptic API.
-- Use the firmware SDL joystick-rumble API for the built-in pad, without
-- changing the game's events, its vibration toggle, or external controllers.
local R = {}

-- Touch/mouse input can clear the stock controller target. Select the
-- built-in pad for this stock rumble dispatch only; don't change input mode,
-- gamepad prompts or settings, or steal an active external pad's rumble.
function R.route(update, get_game, choose_builtin)
    return function(...)
        local g = get_game()
        local pad = g and g.CONTROLLER and g.CONTROLLER.GAMEPAD
        local current = pad and pad.object
        if not pad or not g.F_RUMBLE or not g.SETTINGS.rumble or
           current and type(current.setVibration) == "function" then
            return update(...)
        end
        local j = choose_builtin()
        if not j then return update(...) end
        pad.object = j
        local ok, result = pcall(update, ...)
        pad.object = current
        if not ok then error(result, 0) end
        return result
    end
end
local function builtin(name)
    return name == "retrogame_joypad" or name == "ANBERNIC-rk3568-keys"
end
local function strength(value)
    return math.floor(math.max(0,math.min(1,tonumber(value) or 0))*65535+0.5)
end

function R.wrap(methods, output)
    if methods.bananaRumbleInstalled then return true end
    local support, set, get = methods.isVibrationSupported, methods.setVibration, methods.getVibration
    if not (support and set and get) then return false end
    local current = setmetatable({}, {__mode="k"})
    local reported = false
    local pulses = setmetatable({}, {__mode="k"})
    -- Balatro emits a decaying envelope every frame. The internal eccentric
    -- motor needs spin-up time: don't restart FF for every change in amplitude.
    local gate, jump, floor, pulse_ms = strength(0.025), strength(0.055), strength(0.70), 110
    local function pulse(j, ptr, low, high)
        local now, level = output.now(), math.max(low,high)
        local p = pulses[j]
        if not p then p={level=0,ready=0};pulses[j]=p end
        if output.enabled and not output.enabled() then
            if p.ready > now then output.rumble(ptr,0,0,0) end
            pulses[j],current[j]=nil,nil
            return true
        end
        local edge = level >= gate and (p.level < gate or level >= p.level+jump)
        p.level=level
        if not edge or now < p.ready then return true end
        if low>0 then low=math.max(low,floor) end
        if high>0 then high=math.max(high,floor) end
        local sent=output.rumble(ptr,low,high,pulse_ms)
        if not reported then
            reported=true
            print("[banana-rumble] game-pulse SDL="..tostring(sent).." ms="..pulse_ms.." level="..math.max(low,high))
        end
        if sent then
            p.ready=now+pulse_ms/1000
            current[j]={low/65535,high/65535,p.ready}
        end
        return sent
    end
    local function handle(j)
        if not builtin(j:getName()) then return end
        local _,id=j:getID()
        if type(id)=="number" and id>=1 then return output.find(id-1) end
    end
    function methods:isVibrationSupported()
        local ptr=handle(self)
        if ptr and output.has(ptr) then return true end
        return support(self)
    end
    function methods:setVibration(left,right,duration,...)
        local ptr=handle(self)
        if ptr and output.has(ptr) then
            local low,high=strength(left),strength(right)
            if duration==nil and left~=nil and output.stock and output.stock() then
                if pulse(self,ptr,low,high) then return true end
            end
            -- Explicit stop/duration or another caller retains the old API semantics.
            pulses[self]=nil
            local time=tonumber(duration) or -1
            if low==0 and high==0 then time=0
            elseif time<0 then time=3 end -- bounded fail-safe for legacy engine continuous requests
            local ms=math.max(0,math.min(3000,math.floor(time*1000+0.5)))
            local sent = output.rumble(ptr,low,high,ms)
            if not reported and (low > 0 or high > 0) then
                reported = true
                print("[banana-rumble] game-pulse SDL="..tostring(sent))
            end
            if sent then
                current[self]={low/65535,high/65535,output.now()+ms/1000}
                return true
            end
        end
        current[self]=nil
        if left==nil then return set(self) end
        return set(self,left,right,duration,...)
    end
    function methods:getVibration()
        local state=current[self]
        if state then
            if output.now()<state[3] then return state[1],state[2] end
            current[self]=nil
            return 0,0
        end
        return get(self)
    end
    methods.bananaRumbleInstalled=true
    return true
end

function R.install()
    if os.getenv("BALATRO_PM_SKIP_RUMBLE")=="1" then return end
    local ok,ffi=pcall(require,"ffi")
    if not ok then return end
    local loaded,sdl=pcall(ffi.load,"libSDL2-2.0.so.0")
    if not loaded then return end
    ffi.cdef[[
        typedef struct _SDL_Joystick banana_sdl_joystick;
        banana_sdl_joystick *SDL_JoystickFromInstanceID(int instance_id);
        int SDL_JoystickHasRumble(banana_sdl_joystick *joy);
        int SDL_JoystickRumble(banana_sdl_joystick *joy, unsigned short low, unsigned short high, unsigned int ms);
    ]]
    local symbols,find,has,rumble=pcall(function()
        return sdl.SDL_JoystickFromInstanceID,sdl.SDL_JoystickHasRumble,sdl.SDL_JoystickRumble
    end)
    if not symbols then return end
    local in_stock = false
    local transport={
        stock=function() return in_stock end,
        enabled=function() return G and G.F_RUMBLE and G.SETTINGS.rumble end,
        find=function(id) local p=find(id); if p~=nil then return p end end,
        has=function(p) return has(p)==1 end,
        rumble=function(p,l,h,t) return rumble(p,l,h,t)==0 end,
        now=love.timer.getTime,
    }
    local function patch(j)
        local mt=debug.getmetatable(j)
        local methods=mt and mt.__index
        if type(methods)=="table" and R.wrap(methods,transport) and builtin(j:getName()) then
            local _,id=j:getID()
            local ptr=id and transport.find(id-1)
            print("[banana-rumble] device="..j:getName().." SDL="..tostring(ptr and transport.has(ptr) or false))
        end
    end
    if love.joystick then
        local function select_builtin()
            for _,j in ipairs(love.joystick.getJoysticks()) do
                if builtin(j:getName()) and j:isVibrationSupported() then return j end
            end
        end
        -- Remember the currently connected built-in device outside the per-frame path.
        local preferred
        for _,j in ipairs(love.joystick.getJoysticks()) do patch(j) end
        preferred = select_builtin()
        if type(update_canvas_juice) == "function" then
            local dispatch = R.route(update_canvas_juice, function() return G end,
                function() return preferred and preferred:isConnected() and preferred or nil end)
            update_canvas_juice = function(...)
                in_stock = true
                local ok, result = pcall(dispatch, ...)
                in_stock = false
                if not ok then error(result,0) end
                return result
            end
        end
        local added=love.joystickadded
        function love.joystickadded(j,...)
            patch(j)
            if builtin(j:getName()) then preferred = select_builtin() end
            if added then return added(j,...) end
        end
    end
end
return R
