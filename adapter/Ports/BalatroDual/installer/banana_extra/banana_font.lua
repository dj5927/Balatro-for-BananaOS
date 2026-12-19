local K = {factor=1.1}
local file = "resources/fonts/Galmuri9-Banana.ttf"
local original = setmetatable({}, {__mode = "k"})

local function copy(t)
    local r = {}; for k,v in pairs(t) do r[k]=v end; return r
end

-- Preserve the game units of the original font across different raster sizes.
-- A non-rescaling fallback face is rasterized at matching line height.
function K.make(base, gfx)
    local source = base.FONT:getHeight()
    local ras = base.render_scale or source
    local px = math.max(10, math.floor(ras/10 + 0.5)*10)
    local face = gfx.newFont(file,px,"normal",1)
    local height = face:getHeight()
    assert(height > 0 and source > 0)
    local oldpx = math.max(1,math.floor(ras*height/source+0.5))
    local fallback = gfx.newFont(base.file,oldpx,"normal",1)
    face:setFallbacks(fallback)
    face:setFilter("linear","linear")
    local record = copy(base)
    record.FONT, record.file, record.render_scale = face,file,px
    record.FONTSCALE = base.FONTSCALE*(source/height)*K.factor
    local offset = base.TEXT_OFFSET or {x=0,y=0}
    record.TEXT_OFFSET = {x=offset.x*height/source,y=offset.y*height/source + height*0.083}
    record.GLYPH_PX_SCALE = (base.GLYPH_PX_SCALE or 1)*source/height
    original[record] = base
    return record
end

local function measured(font,s)
    return font.FONT:getWidth(s)*font.FONTSCALE*(font.squish or 1)
end

function K.fit(record, texts, maxw_pixels_scaled)
    local base=original[record]
    if not base then return record end
    local ratio=1
    for _,s in ipairs(texts) do
        if type(s)=="string" and s~="" then
            for line in (s.."\n"):gmatch("(.-)\n") do
                local old, new=measured(base,line),measured(record,line)
                if new>0 and old>0 then
                    -- Known box limits win. For longer strings with no explicit bounds
                    -- permit no extra width. Short standalone labels may grow up to 10%.
                    local limit = #line>27 and old or old*1.1
                    if maxw_pixels_scaled then limit=math.min(limit,maxw_pixels_scaled) end
                    ratio=math.min(ratio,limit/new)
                end
            end
        end
    end
    if ratio>=1 then return record end
    local fit=copy(record); fit.FONTSCALE=record.FONTSCALE*ratio
    return fit
end

local function fit_text(config)
    local raw=config.string
    if type(raw)=="string" then return {raw} end
    local texts={}
    if type(raw)=="table" then
        for _,item in ipairs(raw) do
            if type(item)=="table" and item.ref_table and item.ref_value then
                item=item.ref_table[item.ref_value]
            elseif type(item)=="table" then item=item.string end
            if type(item)=="number" then item=tostring(item) end
            if type(item)=="string" then texts[#texts+1]=item end
        end
    end
    return texts
end

function K.install()
    local old_language=Game.set_language
    local saved_lang, saved_font, selected, selected_from
    local function restore()
        if saved_lang then saved_lang.font=saved_font end
        saved_lang,saved_font=nil,nil
    end
    local function apply()
        if G.SETTINGS.language~="ko" or not G.LANG then return end
        local base=G.LANG.font
        if not (base and base.FONT and base.file and base.FONTSCALE) then return end
        if base~=selected_from then
            local ok,result=pcall(K.make,base,love.graphics)
            if not ok then print("[banana-font] stock Korean fallback: "..tostring(result)); return end
            selected_from,selected=base,result
        end
        saved_lang,saved_font=G.LANG,base
        G.LANG.font=selected
    end
    function Game:set_language(...)
        restore()
        local result=old_language(self,...)
        apply()
        return result
    end
    local old_init=DynaText.init
    function DynaText:init(config,...)
        config=config or {}
        if G.SETTINGS.language=="ko" and G.LANG then
            local record=config.font or G.LANG.font
            if record and original[record] then
                config=copy(config)
                local maxw = tonumber(config.maxw)
                if maxw and maxw>0 then maxw=maxw*G.TILESIZE/math.max(0.001,tonumber(config.scale) or 1) else maxw=nil end
                config.font=K.fit(record,fit_text(config),maxw)
            end
        end
        return old_init(self,config,...)
    end
    apply()
end
return K
