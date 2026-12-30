local recipe = require("recipe")
local banana = require("banana")
local id = recipe.id .. banana.suffix
local korean = os.getenv("BALATRO_BANANA_LANG") == "ko"
local function tr(en, ko) if korean then return ko end return en end
local app = assert(os.getenv("BALATRO_RGDS_ROOT"), "Missing application directory")
local testing = os.getenv("BALATRO_IMPORT_TEST") == "1"
local fs = love.filesystem
local build = "builds/" .. id
local game = build .. "/game"
local progress, title, detail = 0, tr("Preparing Balatro", "발라트로 준비 중"), ""
local failed, visible, worker, mounted, archive_data
local heading_font, body_font
local result = {status = "starting", build = id}

local function hash(data)
    return love.data.encode("string", "hex", love.data.hash("sha256", data))
end

local function safe(path)
    if type(path) ~= "string" or path == "" or path:find("[\\:%c]") or
       path:sub(1, 1) == "/" or path:sub(-1) == "/" or path:find("//", 1, true) then
        return false
    end
    for part in path:gmatch("[^/]+") do
        if part == "." or part == ".." then return false end
    end
    return true
end

local function read(path)
    local value, err = fs.read(path)
    if not value then error("Cannot read " .. path .. ": " .. tostring(err), 0) end
    return value
end

local function write(path, data)
    assert(safe(path), "Unsafe installation path")
    local parent = path:match("^(.*)/[^/]+$")
    if parent then
        local ok, err = fs.createDirectory(parent)
        if not ok then error("Cannot create cache directory: " .. tostring(err), 0) end
    end
    local ok, err = fs.write(path, data)
    if not ok then error("Cannot write cache. Check free space / SD card: " .. tostring(err), 0) end
end

local function show()
    if testing or visible then return end
    local ok, err = love.window.setMode(banana.width*2, banana.height, {
        fullscreen = false, borderless = true, resizable = false, vsync = 1,
    })
    if not ok then error("Cannot open installer display: " .. tostring(err), 0) end
    love.window.setTitle("Balatro for BananaOS")
    local font
    if korean then
        for _, path in ipairs({"/pkg/korean-fallback-font.ttf", "/usr/share/retroarch/assets/pkg/korean-fallback-font.ttf"}) do
            local f = io.open(path,"rb")
            if f then
                local bytes = f:read("*a"); f:close()
                font = fs.newFileData(bytes,"korean.ttf")
                break
            end
        end
    end
    if korean and not font then korean=false; title="Preparing Balatro" end
    local head = math.floor(banana.height*0.041)
    local body = math.floor(banana.height*0.030)
    heading_font = font and love.graphics.newFont(font,head) or love.graphics.newFont(head)
    body_font = font and love.graphics.newFont(font,body) or love.graphics.newFont(body)
    visible = true
end

local function step(message, fraction)
    detail, progress = message, fraction or progress
    coroutine.yield()
end

local function validate_recipe()
    assert(recipe.format == 1 and recipe.id:match("^[a-f0-9]+$") and #recipe.id == 64,
           "Invalid patch recipe")
    local seen = {}
    for _, entry in ipairs(recipe.files) do
        assert(safe(entry.path) and not seen[entry.path], "Invalid target path")
        seen[entry.path] = true
        assert(entry.size >= 0 and entry.size < 64 * 1024 * 1024, "Invalid target size")
        if entry.source then
            assert(safe(entry.source) and recipe.sources[entry.source], "Invalid source path")
        end
        if entry.payload then
            assert(safe(entry.payload) and entry.payload:match("^payload/"), "Invalid payload path")
        end
    end
    for name in pairs(recipe.sources) do assert(safe(name), "Invalid source path") end
end

local function check_payloads()
    for _, entry in ipairs(recipe.files) do
        if entry.payload then
            assert(hash(read(entry.payload)) == entry.payload_sha256,
                   "Adapter files are damaged. Extract the adapter ZIP again.")
        end
    end
end

local extra_files = {
    {"Galmuri9.ttf", "resources/fonts/Galmuri9-Banana.ttf"},
    {"banana_font.lua", "banana_font.lua"},
    {"banana_cards.lua", "banana_cards.lua"},
    {"banana_rumble.lua", "banana_rumble.lua"},
}

local function extras_valid()
    for _, entry in ipairs(extra_files) do
        local dest = game .. "/" .. entry[2]
        if not fs.getInfo(dest, "file") or read(dest) ~= read("banana_extra/" .. entry[1]) then
            return false
        end
    end
    return true
end

-- Earlier builds kept verified original bytes for each transformed file. New
-- overlays can reuse these bytes even after the user removed Balatro.exe.
local old_overlays = {
    ["conf.lua"]=true, ["rgds_background.lua"]=true, ["rgds_dual.lua"]=true,
    ["rgds_evdev.lua"]=true, ["rgds_input.lua"]=true, ["rgds_settings.lua"]=true,
    ["portmaster/loc_fix.lua"]=true,
    ["resources/shaders/CRT.fs"]=true, ["resources/shaders/flash.fs"]=true,
}
local function previous_base()
    for _, suffix in ipairs(banana.previous) do
        local prior = "builds/" .. recipe.id .. suffix
        local marker = prior .. "/ready.txt"
        if fs.getInfo(marker,"file") and read(marker) == recipe.id .. suffix .. "\n" then
            local has_perf_base = suffix:match("^%-banana[234]%-") ~= nil
            return function(entry)
                local transformed = old_overlays[entry.path] or (has_perf_base and entry.path == "portmaster/perf.lua")
                local original_path = prior .. (transformed and "/base/" or "/game/") .. entry.path
                local info = fs.getInfo(original_path,"file")
                assert(info and info.size == entry.size, "Old cache is incomplete. Copy Balatro.exe again.")
                return read(original_path)
            end
        end
    end
end

local function existing_valid()
    if not fs.getInfo(build .. "/ready.txt", "file") then return false end
    if read(build .. "/ready.txt") ~= id .. "\n" then return false end
    for i, entry in ipairs(recipe.files) do
        local path = game .. "/" .. entry.path
        local info = fs.getInfo(path, "file")
        if not info then return false end
        if banana.targets[entry.path] then
            local original_path = build .. "/base/" .. entry.path
            local base = fs.getInfo(original_path, "file")
            if not base or base.size ~= entry.size then return false end
            local original = read(original_path)
            if hash(original) ~= entry.sha256 or read(path) ~= banana.apply(entry.path, original) then
                return false
            end
        elseif info.size ~= entry.size or hash(read(path)) ~= entry.sha256 then
            return false
        end
        if i % 16 == 0 then step(tr("Checking installed files", "설치된 파일 확인 중"), i / #recipe.files) end
    end
    return extras_valid()
end

local function open_original()
    local path = app .. "/gamedata/Balatro.exe"
    local file = io.open(path, "rb")
    if not file then
        error("Game file not found.\n\nCopy your purchased Balatro.exe to:\n" ..
              "roms/ports/BalatroDual/gamedata/Balatro.exe", 0)
    end
    local size = file:seek("end")
    if not size or size < 1024 or size > 128 * 1024 * 1024 then
        file:close()
        error("Invalid Balatro.exe size. Copy the original game file again.", 0)
    end
    file:seek("set", 0)
    local data = file:read("*a")
    file:close()
    if not data or #data ~= size then error("Could not read Balatro.exe completely.", 0) end
    local digest = hash(data)
    archive_data = fs.newFileData(data, "Balatro.zip")
    data = nil
    local ok, err = fs.mount(archive_data, "purchased", false)
    if not ok then
        error("Cannot open Balatro.exe as a game archive.\nCopy the original Steam file again.\n" ..
              tostring(err), 0)
    end
    mounted = true
    return digest
end

local function validate_original()
    local count, total = 0, 0
    for _ in pairs(recipe.sources) do total = total + 1 end
    for name, expected in pairs(recipe.sources) do
        local path = "purchased/" .. name
        local info = fs.getInfo(path, "file")
        if not info or info.size ~= expected.size or hash(read(path)) ~= expected.sha256 then
            error("Unsupported or modified game file.\nRequired version: " .. recipe.version ..
                  "\nMismatch: " .. name ..
                  "\n\nUse the original supported Balatro.exe. Saves have not been changed.", 0)
        end
        count = count + 1
        step(tr("Verifying purchased game: ", "게임 파일 확인 중: ") .. count .. " / " .. total, count / total * 0.35)
    end
end

local function materialize(entry)
    local source = entry.source and read("purchased/" .. entry.source) or ""
    local payload = entry.payload and read(entry.payload) or ""
    if not entry.ops then return source end
    local chunks, length = {}, 0
    for _, op in ipairs(entry.ops) do
        assert(op[1] == "copy" or op[1] == "insert", "Unknown patch instruction")
        local input = op[1] == "copy" and source or payload
        local offset, size = op[2], op[3]
        assert(offset >= 0 and size > 0 and offset % 1 == 0 and size % 1 == 0 and
               offset + size <= #input, "Invalid patch range")
        length = length + size
        assert(length <= entry.size, "Patch output is too large")
        chunks[#chunks + 1] = input:sub(offset + 1, offset + size)
    end
    return table.concat(chunks)
end

local function install()
    validate_recipe()
    check_payloads()
    local cached = existing_valid()
    local original = io.open(app .. "/gamedata/Balatro.exe", "rb")
    if not original and cached then
        result.status = "cached"
        return
    end
    local source_hash, create
    if not original then
        create = previous_base()
        if create then
            show()
        else
            show()
            source_hash = open_original() -- reports the correct install path
        end
    else
        original:close()
        if not cached then show() end
        step(tr("Reading gamedata/Balatro.exe", "gamedata/Balatro.exe 읽는 중"), 0)
        source_hash = open_original()
        if cached and fs.getInfo(build .. "/source.sha256", "file") and
           read(build .. "/source.sha256") == source_hash .. "\n" then
            result.status = "cached"
            return
        end
        show()
        validate_original()
        if cached then
            write(build .. "/source.sha256", source_hash .. "\n")
            result.status = "cached"
            return
        end
        create = materialize
    end
    assert(create, "No verified source")
    title = tr("Installing Balatro", "발라트로 설치 중")
    fs.remove(build .. "/ready.txt")
    for i, entry in ipairs(recipe.files) do
        local data = create(entry)
        assert(#data == entry.size and hash(data) == entry.sha256,
               "Patch output mismatch: " .. entry.path)
        local path = game .. "/" .. entry.path
        if banana.targets[entry.path] then
            local base_path = build .. "/base/" .. entry.path
            write(base_path, data)
            assert(hash(read(base_path)) == entry.sha256, "Could not verify adapter base: " .. entry.path)
            data = banana.apply(entry.path, data)
        end
        write(path, data)
        assert(read(path) == data,
               "SD card write verification failed: " .. entry.path)
        step(tr("Installing: ", "설치 중: ") .. i .. " / " .. #recipe.files, 0.35 + i / #recipe.files * 0.65)
        collectgarbage("step", 128)
    end
    for _, entry in ipairs(extra_files) do
        write(game .. "/" .. entry[2], read("banana_extra/" .. entry[1]))
    end
    assert(extras_valid(), "Could not verify adapter extras")
    if source_hash then write(build .. "/source.sha256", source_hash .. "\n") end
    -- Only a fully verified build receives a completion marker.
    write(build .. "/ready.txt", id .. "\n")
    result.status = "installed"
end

local function report()
    result.game = fs.getSaveDirectory() .. "/" .. game
    print("[importer] status=" .. result.status .. " build=" .. id)
    if testing then
        local out = assert(io.open(app .. "/import-test-result.txt", "wb"))
        out:write(result.status, "\n", result.game, "\n", detail)
        out:close()
    end
end

local function finish(code)
    result.exit = code
    if mounted then fs.unmount(archive_data); mounted = false end
    archive_data = nil
    report()
    love.event.quit(code)
end

function love.load()
    worker = coroutine.create(install)
end

function love.update()
    if failed then return end
    local ok, err = coroutine.resume(worker)
    if not ok then
        failed, title, detail = true, tr("Balatro setup stopped", "발라트로 설치 실패"), tostring(err)
        result.status = "error"
        print("[importer] " .. detail)
        if testing then finish(2) else show() end
    elseif coroutine.status(worker) == "dead" then
        finish(0)
    end
end

function love.draw()
    if not visible then return end
    love.graphics.clear(0.07, 0.08, 0.09)
    local width, height = love.graphics.getDimensions()
    local panel = width / 2
    for i = 0, 1 do
        local x = i * panel + 64
        local content = panel - 128
        love.graphics.setColor(0.93, 0.94, 0.95)
        love.graphics.setFont(heading_font)
        love.graphics.printf(title, x, height*0.15, content)
        love.graphics.setFont(body_font)
        love.graphics.setColor(0.78, 0.82, 0.84)
        love.graphics.printf(detail, x, height*0.27, content)
        if not failed then
            love.graphics.setColor(0.2, 0.23, 0.25)
            love.graphics.rectangle("fill", x, height*0.78, content, 12)
            love.graphics.setColor(0.2, 0.77, 0.53)
            love.graphics.rectangle("fill", x, height*0.78, content * progress, 12)
        else
            love.graphics.setColor(0.86, 0.69, 0.35)
            love.graphics.printf(tr("Press a button to return to Ports.", "버튼을 누르면 Ports로 돌아갑니다."), x, height*0.81, content)
        end
    end
end

function love.keypressed()
    if failed then finish(2) end
end

function love.joystickpressed()
    if failed then finish(2) end
end

function love.touchpressed()
    if failed then finish(2) end
end

function love.quit()
    if not failed and result.status == "starting" then return true end
end
