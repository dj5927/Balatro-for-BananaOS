-- The PortMaster LÖVE 11.5 runtime was built with the legacy SDL_Haptic API.
-- Use the firmware SDL joystick-rumble API for the built-in pad, without
-- changing the game's events, its vibration toggle, or external controllers.
local R = {}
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
            local time=tonumber(duration) or -1
            if low==0 and high==0 then time=0
            elseif time<0 then time=3 end -- bounded fail-safe for legacy engine continuous requests
            local ms=math.max(0,math.min(3000,math.floor(time*1000+0.5)))
            if output.rumble(ptr,low,high,ms) then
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
    local transport={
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
        for _,j in ipairs(love.joystick.getJoysticks()) do patch(j) end
        local added=love.joystickadded
        function love.joystickadded(j,...)
            patch(j)
            if added then return added(j,...) end
        end
    end
end
return R
