-- Live Lua 5.1 runtime bridge for the Psychopatz Asset Harness.
-- Loads the ACTUAL PsychopatzCore Radio OS Lua modules and DeviceManifest.json,
-- executes real window input/prerender/render, and emits the exact ISPanel draw
-- calls as one JSON line per request over stdin/stdout.

local REPO_ROOT = arg[1] or "."
local MOD_42_CLIENT = REPO_ROOT .. "/Contents/mods/PsychopatzCore/42.23/media/lua/client"
local MOD_42_SHARED = REPO_ROOT .. "/Contents/mods/PsychopatzCore/42.23/media/lua/shared"
local MOD_COMMON_SHARED = REPO_ROOT .. "/Contents/mods/PsychopatzCore/common/media/lua/shared"
local MOD_COMMON_ROOT = REPO_ROOT .. "/Contents/mods/PsychopatzCore/common"

package.path = table.concat({
    MOD_42_CLIENT .. "/?.lua",
    MOD_42_SHARED .. "/?.lua",
    MOD_COMMON_SHARED .. "/?.lua",
    package.path,
}, ";")

-- Silence mod print() chatter on stdout (stdout is reserved for JSON RPC).
local rawPrint = print
print = function(...)
    local parts = {}
    for i = 1, select("#", ...) do
        parts[i] = tostring(select(i, ...))
    end
    io.stderr:write(table.concat(parts, "\t") .. "\n")
end

-- Minimal JSON encoder (Kahlua2/Lua 5.1 safe) + PsychopatzJson decoder.
local Json = require "PsychopatzCore/Serialization/PsychopatzJson"

local function jsonEscape(str)
    str = tostring(str or "")
    str = str:gsub("\\", "\\\\")
        :gsub('"', '\\"')
        :gsub("\n", "\\n")
        :gsub("\r", "\\r")
        :gsub("\t", "\\t")
    return '"' .. str .. '"'
end

local function isArray(tbl)
    local count = 0
    for k, _ in pairs(tbl) do
        if type(k) ~= "number" or k <= 0 or math.floor(k) ~= k then
            return false
        end
        count = count + 1
    end
    for i = 1, count do
        if tbl[i] == nil then return false end
    end
    return true
end

local function jsonEncode(val)
    local t = type(val)
    if val == nil then return "null" end
    if t == "boolean" then return val and "true" or "false" end
    if t == "number" then
        if val ~= val or val == math.huge or val == -math.huge then return "0" end
        return tostring(val)
    end
    if t == "string" then return jsonEscape(val) end
    if t == "table" then
        if isArray(val) then
            local items = {}
            for i = 1, #val do items[i] = jsonEncode(val[i]) end
            return "[" .. table.concat(items, ",") .. "]"
        end
        local items = {}
        for k, v in pairs(val) do
            items[#items + 1] = jsonEscape(tostring(k)) .. ":" .. jsonEncode(v)
        end
        return "{" .. table.concat(items, ",") .. "}"
    end
    return "null"
end

-- Engine shims matching Project Zomboid Build 42.23 APIs.
local simClockMs = 1000
local screenWidth, screenHeight = 1920, 1080
local simMouseX, simMouseY = 0, 0
local textureCache = {}
local activeDraws = {}

function getTimeInMillis()
    return simClockMs
end

function getMouseX()
    return simMouseX
end

function getMouseY()
    return simMouseY
end

function getCore()
    return {
        getScreenWidth = function() return screenWidth end,
        getScreenHeight = function() return screenHeight end,
    }
end

UIFont = {
    Tiny = "Tiny",
    Small = "Small",
    Medium = "Medium",
    Large = "Large",
}

local FONT_METRICS = {
    Tiny = { h = 10, cw = 6.0 },
    Small = { h = 14, cw = 7.5 },
    Medium = { h = 18, cw = 9.8 },
    Large = { h = 22, cw = 12.0 },
}

function getTextManager()
    return {
        MeasureStringX = function(_, font, text)
            local m = FONT_METRICS[tostring(font or "Tiny")] or FONT_METRICS.Tiny
            return math.floor(#tostring(text or "") * m.cw + 0.5)
        end,
        MeasureStringY = function(_, font)
            local m = FONT_METRICS[tostring(font or "Tiny")] or FONT_METRICS.Tiny
            return m.h
        end,
    }
end

function getTextOrNull(key) return nil end
function getText(key) return tostring(key or "") end

function getModFileReader(modId, relPath)
    local full = MOD_COMMON_ROOT .. "/" .. tostring(relPath or "")
    local file = io.open(full, "r")
    if not file then return nil end
    return {
        readLine = function() return file:read("*l") end,
        close = function() file:close() end,
    }
end

local function readPngSize(path)
    local f = io.open(path, "rb")
    if not f then return nil, nil end
    local header = f:read(24)
    f:close()
    if not header or #header < 24 then return nil, nil end
    local b1, b2, b3, b4 = string.byte(header, 17, 20)
    local h1, h2, h3, h4 = string.byte(header, 21, 24)
    local w = ((b1 * 256 + b2) * 256 + b3) * 256 + b4
    local h = ((h1 * 256 + h2) * 256 + h3) * 256 + h4
    return w, h
end

function getTexture(relPath)
    relPath = tostring(relPath or "")
    if textureCache[relPath] ~= nil then
        return textureCache[relPath] or nil
    end
    local full = MOD_COMMON_ROOT .. "/" .. relPath
    local w, h = readPngSize(full)
    if not w or not h then
        textureCache[relPath] = false
        return nil
    end
    local tex = {
        _path = relPath,
        _width = w,
        _height = h,
        getWidth = function(self) return self._width end,
        getHeight = function(self) return self._height end,
    }
    textureCache[relPath] = tex
    return tex
end

-- Lightweight ISPanel shim that records exact draw calls for Pillow replay.
ISPanel = {}
ISPanel.__index = ISPanel

function ISPanel:derive(typeName)
    local cls = {}
    cls.__index = cls
    cls.Type = typeName
    setmetatable(cls, { __index = self })
    return cls
end

function ISPanel:new(x, y, width, height)
    local o = {
        x = tonumber(x) or 0,
        y = tonumber(y) or 0,
        width = tonumber(width) or 0,
        height = tonumber(height) or 0,
        visible = true,
        children = {},
    }
    setmetatable(o, self)
    return o
end

function ISPanel:initialise() end
function ISPanel:instantiate() end
function ISPanel:prerender() end
function ISPanel:render() end
function ISPanel:addToUIManager() end
function ISPanel:removeFromUIManager() end
function ISPanel:bringToTop() end
function ISPanel:setCapture(v) self._captured = v == true end
function ISPanel:isCapture() return self._captured == true end
function ISPanel:setVisible(v) self.visible = v == true end
function ISPanel:isVisible() return self.visible ~= false end
function ISPanel:getX() return self.x end
function ISPanel:getY() return self.y end
function ISPanel:getAbsoluteX() return self.x end
function ISPanel:getAbsoluteY() return self.y end
function ISPanel:setX(v) self.x = tonumber(v) or 0 end
function ISPanel:setY(v) self.y = tonumber(v) or 0 end
function ISPanel:getWidth() return self.width end
function ISPanel:getHeight() return self.height end
function ISPanel:setWidth(v) self.width = tonumber(v) or 0 end
function ISPanel:setHeight(v) self.height = tonumber(v) or 0 end
function ISPanel:addChild(c) self.children[#self.children + 1] = c end
function ISPanel:removeChild(c) end

function ISPanel:setStencilRect(x, y, w, h)
    activeDraws[#activeDraws + 1] = { op = "stencil_push", x = x, y = y, w = w, h = h }
end

function ISPanel:clearStencilRect()
    activeDraws[#activeDraws + 1] = { op = "stencil_pop" }
end

function ISPanel:drawTextureScaled(tex, x, y, w, h, a, r, g, b)
    if not tex or not tex._path then return end
    activeDraws[#activeDraws + 1] = {
        op = "texture", path = tex._path,
        x = x, y = y, w = w, h = h,
        a = a or 1, r = r or 1, g = g or 1, b = b or 1,
    }
end

function ISPanel:drawSubTexture(tex, sx, sy, sw, sh, dx, dy, dw, dh, a, r, g, b)
    if not tex or not tex._path then return end
    activeDraws[#activeDraws + 1] = {
        op = "subtexture", path = tex._path,
        sx = sx, sy = sy, sw = sw, sh = sh,
        x = dx, y = dy, w = dw, h = dh,
        a = a or 1, r = r or 1, g = g or 1, b = b or 1,
    }
end

function ISPanel:drawRect(x, y, w, h, a, r, g, b)
    activeDraws[#activeDraws + 1] = {
        op = "rect", x = x, y = y, w = w, h = h,
        a = a or 1, r = r or 1, g = g or 1, b = b or 1,
    }
end

function ISPanel:drawRectBorder(x, y, w, h, a, r, g, b)
    activeDraws[#activeDraws + 1] = {
        op = "rect_border", x = x, y = y, w = w, h = h,
        a = a or 1, r = r or 1, g = g or 1, b = b or 1,
    }
end

function ISPanel:drawText(text, x, y, r, g, b, a, font)
    activeDraws[#activeDraws + 1] = {
        op = "text", text = tostring(text or ""),
        x = x, y = y,
        r = r or 1, g = g or 1, b = b or 1, a = a or 1,
        font = tostring(font or "Tiny"),
    }
end

package.loaded["ISUI/ISPanel"] = ISPanel

-- Load the ACTUAL PsychopatzCore Radio OS modules.
local Manifest = require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioRuntimeManifest"
local OS = require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOS"
require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSDevice"
require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSWindow"

-- Mock PZ DeviceData + InventoryItem backed by mutable harness state.
local function createMockDevice(fullType, initial)
    initial = initial or {}
    local state = {
        fullType = fullType,
        turnedOn = initial.powered == true,
        power = tonumber(initial.power) or 0.82,
        volume = tonumber(initial.volume) or 0.5,
        channel = tonumber(initial.frequency_khz) or 88200,
        minRange = 88000,
        maxRange = 108000,
        micMuted = initial.mic_muted == true,
        condition = tonumber(initial.condition) or 10,
        conditionMax = tonumber(initial.condition_max) or 10,
        itemId = tonumber(initial.seed) or 48291,
        presets = {
            { freq = 88200, name = "Emergency Broadcast" },
            { freq = 94600, name = "Valley Relay" },
            { freq = 101400, name = "Riverside Net" },
        },
    }
    local presetList = {
        size = function() return #state.presets end,
        get = function(_, idx)
            local p = state.presets[idx + 1]
            if not p then return nil end
            return {
                getFrequency = function() return p.freq end,
                getName = function() return p.name end,
            }
        end,
    }
    local data = {
        getIsPortable = function() return true end,
        getIsTwoWay = function() return true end,
        getIsTelevision = function() return false end,
        getIsTurnedOn = function() return state.turnedOn end,
        setIsTurnedOn = function(_, v) state.turnedOn = v == true end,
        getPower = function() return state.power end,
        setPower = function(_, v) state.power = tonumber(v) or 0 end,
        getDeviceVolume = function() return state.volume end,
        setDeviceVolume = function(_, v) state.volume = math.max(0, math.min(1, tonumber(v) or 0)) end,
        getChannel = function() return state.channel end,
        setChannel = function(_, v) state.channel = math.floor(tonumber(v) or 88000) end,
        getMinChannelRange = function() return state.minRange end,
        getMaxChannelRange = function() return state.maxRange end,
        getMicIsMuted = function() return state.micMuted end,
        setMicIsMuted = function(_, v) state.micMuted = v == true end,
        getDevicePresets = function() return { getPresets = function() return presetList end } end,
    }
    local item = {
        _state = state,
        getFullType = function() return state.fullType end,
        getDeviceData = function() return data end,
        getID = function() return state.itemId end,
        getCondition = function() return state.condition end,
        getConditionMax = function() return state.conditionMax end,
    }
    return item
end

local currentDevice = nil
local currentWindow = nil

local function openDevice(cmd)
    local deviceId = tostring(cmd.device_id or "walkie_5")
    local skin = Manifest.GetDevice(deviceId)
    if not skin then
        return { ok = false, error = "unknown device: " .. deviceId }
    end
    if currentWindow and currentWindow.close then
        currentWindow:close()
    end
    currentDevice = createMockDevice(skin.fullType, cmd)
    local scale = tonumber(cmd.scale) or 0.55
    local window, err = OS.Open(0, currentDevice, {
        scale = scale,
        variant = cmd.variant,
        persistGeometry = false,
        immersive = false,
        touchscreen = cmd.touchscreen == true,
    })
    if not window then
        return { ok = false, error = tostring(err or "open_failed") }
    end
    currentWindow = window
    return { ok = true }
end

local function buildControlsMeta(window)
    local out = {}
    local scale = tonumber(window.scale) or 1
    for _, comp in ipairs(window.skin and window.skin.interactiveComponents or {}) do
        local hb = comp.hitbox
        if hb then
            out[#out + 1] = {
                id = comp.id,
                label = comp.id,
                action = comp.action or comp.id,
                kind = comp.kind or "momentary",
                rect = {
                    math.floor(hb.x * scale + 0.5),
                    math.floor(hb.y * scale + 0.5),
                    math.max(1, math.floor(hb.w * scale + 0.5)),
                    math.max(1, math.floor(hb.h * scale + 0.5)),
                },
                pressed = window._pressedControl == comp.id,
            }
        end
    end
    return out
end

local function renderFrame(cmd)
    if not currentWindow then
        return { ok = false, error = "no_open_window" }
    end
    if currentWindow.presentationMode ~= "immersive" then
        if cmd.scale and math.abs((tonumber(cmd.scale) or 0) - currentWindow:currentScale()) > 0.0005 then
            currentWindow:applyScale(tonumber(cmd.scale))
        end
    end
    if currentWindow.stepPresentation then
        currentWindow:stepPresentation()
    end
    currentWindow.debugCompositor = cmd.debug == true
    activeDraws = {}
    if currentWindow:isVisible() then
        currentWindow:prerender()
        currentWindow:render()
    end
    local st = currentDevice and currentDevice._state or {}
    local lcd = currentWindow:lcdBackdropRect()
    local screen = currentWindow:screenRect()
    local pState = tostring(currentWindow.presentationState or "docked")
    local pAnim = (pState == "opening" or pState == "showing" or pState == "hiding")
    return {
        ok = true,
        x = currentWindow:getX(),
        y = currentWindow:getY(),
        width = currentWindow:getWidth(),
        height = currentWindow:getHeight(),
        scale = currentWindow:currentScale(),
        visible = currentWindow:isVisible(),
        presentation_mode = currentWindow.presentationMode or "classic",
        presentation_state = pState,
        animating = pAnim or (currentWindow.hasActiveAnimations and currentWindow:hasActiveAnimations()) or (currentWindow._powerAnim ~= nil) or (currentWindow._knobHold ~= nil),
        clock_ms = simClockMs,
        state = {
            device_id = currentWindow.skin and currentWindow.skin.id or "",
            full_type = currentWindow.skin and currentWindow.skin.fullType or "",
            variant = currentWindow.variant or "pristine",
            powered = currentWindow.context and currentWindow.context.powered == true,
            page = currentWindow.page or "home",
            frequency_khz = st.channel or 88200,
            volume = math.floor((st.volume or 0) * 10 + 0.5),
            battery = math.floor((st.power or 0) * 100 + 0.5),
            mic_muted = st.micMuted == true,
            condition = st.condition or 10,
            condition_max = st.conditionMax or 10,
            seed = st.itemId or 0,
            wear_slots = currentWindow.wearState and currentWindow.wearState.slots or {},
            touchscreen = currentWindow.touchscreen == true,
            pressed_control = currentWindow._pressedControl,
            ptt_held = currentWindow._pttHeld == true,
            presentation_state = pState,
        },
        controls = buildControlsMeta(currentWindow),
        lcd_rect = { lcd.x, lcd.y, lcd.w, lcd.h },
        screen_content_rect = { screen.x, screen.y, screen.w, screen.h },
        draws = activeDraws,
    }
end

local function handleCommand(cmd)
    local op = tostring(cmd.op or "")
    if cmd.clock_ms ~= nil then
        simClockMs = tonumber(cmd.clock_ms) or simClockMs
    end
    if op == "open" then
        local res = openDevice(cmd)
        if not res.ok then return res end
        return renderFrame(cmd)
    elseif op == "tick" then
        simClockMs = simClockMs + math.max(0, tonumber(cmd.ms) or 16)
        return renderFrame(cmd)
    elseif op == "press" then
        if not currentWindow then return { ok = false, error = "no_open_window" } end
        currentWindow:triggerControl(tostring(cmd.control or ""))
        return renderFrame(cmd)
    elseif op == "wheel" then
        if not currentWindow then return { ok = false, error = "no_open_window" } end
        if currentWindow.turnRotaryControl then
            currentWindow:turnRotaryControl(tostring(cmd.control or ""), tonumber(cmd.delta) or 0)
        end
        return renderFrame(cmd)
    elseif op == "pointer_down" then
        if not currentWindow then return { ok = false, error = "no_open_window" } end
        local ctrl = tostring(cmd.control or "")
        local comp = currentWindow.componentByID and currentWindow:componentByID(ctrl) or nil
        if comp and (comp.kind == "rotary" or comp.kind == "knob") then
            currentWindow._pointerDown = true
            currentWindow._pressedControl = ctrl
        else
            currentWindow:pressControl(ctrl)
        end
        return renderFrame(cmd)
    elseif op == "pointer_move" then
        if not currentWindow then return { ok = false, error = "no_open_window" } end
        local ctrl = tostring(cmd.control or "")
        local delta = tonumber(cmd.delta) or 0
        if delta ~= 0 and currentWindow.turnRotaryControl then
            currentWindow:turnRotaryControl(ctrl, delta)
        end
        return renderFrame(cmd)
    elseif op == "pointer_up" then
        if not currentWindow then return { ok = false, error = "no_open_window" } end
        local ctrl = tostring(cmd.control or "")
        currentWindow._pointerDown = false
        if cmd.dragged == true then
            currentWindow._pressedControl = nil
            currentWindow._pttHeld = false
        else
            local comp = currentWindow.componentByID and currentWindow:componentByID(ctrl) or nil
            if comp and (comp.kind == "rotary" or comp.kind == "knob") then
                currentWindow._pressedControl = nil
                if currentWindow.turnRotaryControl then
                    local step = tonumber(cmd.step) or 1
                    currentWindow:turnRotaryControl(ctrl, step)
                end
            else
                currentWindow:releaseControl(ctrl)
            end
        end
        return renderFrame(cmd)
    elseif op == "pointer_cancel" then
        if not currentWindow then return { ok = false, error = "no_open_window" } end
        currentWindow._pressedControl = nil
        currentWindow._pttHeld = false
        return renderFrame(cmd)
    elseif op == "click" then
        if not currentWindow then return { ok = false, error = "no_open_window" } end
        currentWindow:onMouseDown(tonumber(cmd.x) or 0, tonumber(cmd.y) or 0)
        currentWindow:onMouseUp(tonumber(cmd.x) or 0, tonumber(cmd.y) or 0)
        return renderFrame(cmd)
    elseif op == "set" then
        if not currentWindow or not currentDevice then return { ok = false, error = "no_open_window" } end
        local field = tostring(cmd.field or "")
        local st = currentDevice._state
        if field == "condition" or field == "seed" then
            if field == "condition" then
                st.condition = math.max(0, math.min(st.conditionMax, tonumber(cmd.value) or st.condition))
            else
                st.itemId = math.abs(math.floor(tonumber(cmd.value) or 1))
            end
            local wear = Manifest.ResolveWear(currentWindow.skin, st.condition, st.conditionMax, st.itemId)
            currentWindow.wearState = wear
            currentWindow.variant = wear.variant
            currentWindow.conditionOverlays = wear.overlays
        elseif field == "variant" then
            local v = tostring(cmd.value or "pristine")
            if v == "clean" then v = "pristine" end
            currentWindow.variant = v
        elseif field == "powered" then
            local target = cmd.value == true
            if st.turnedOn ~= target then
                currentWindow:togglePower()
            end
        elseif field == "scale" then
            currentWindow:applyScale(tonumber(cmd.value) or 0.55)
        elseif field == "volume" then
            st.volume = math.max(0, math.min(1, (tonumber(cmd.value) or 5) / 10))
        elseif field == "frequency_khz" then
            st.channel = math.floor(tonumber(cmd.value) or 88200)
        elseif field == "touchscreen" then
            currentWindow.touchscreen = cmd.value == true
        end
        return renderFrame(cmd)
    elseif op == "set_viewport" then
        if not currentWindow then return { ok = false, error = "no_open_window" } end
        local w = math.max(320, math.floor(tonumber(cmd.width) or screenWidth))
        local h = math.max(240, math.floor(tonumber(cmd.height) or screenHeight))
        screenWidth, screenHeight = w, h
        if cmd.immersive == true then
            currentWindow.presentationMode = "immersive"
            currentWindow._layoutEditing = false
            if currentWindow.reconcileScreenGeometry then
                currentWindow:reconcileScreenGeometry()
            end
            if cmd.reset_scale ~= false and currentWindow.resetScale then
                currentWindow:resetScale()
            end
            if cmd.animate == true and currentWindow.showImmersive then
                currentWindow:showImmersive({ animate = true })
            else
                if currentWindow.setVisible then currentWindow:setVisible(true) end
                currentWindow.presentationState = "docked"
                if currentWindow.applyDockPosition then currentWindow:applyDockPosition() end
                if currentWindow.applyPresentationClip then currentWindow:applyPresentationClip() end
            end
        else
            currentWindow.presentationMode = "classic"
            currentWindow.presentationState = "docked"
            if currentWindow.setVisible then currentWindow:setVisible(true) end
            if currentWindow.reconcileScreenGeometry then
                currentWindow:reconcileScreenGeometry()
            end
        end
        return renderFrame(cmd)
    elseif op == "dock_drag_start" then
        if not currentWindow then return { ok = false, error = "no_open_window" } end
        simMouseX = tonumber(cmd.x) or 0
        simMouseY = tonumber(cmd.y) or 0
        if currentWindow.beginPresentationDrag then
            currentWindow:beginPresentationDrag(simMouseX, simMouseY)
        end
        return renderFrame(cmd)
    elseif op == "dock_drag_move" then
        if not currentWindow then return { ok = false, error = "no_open_window" } end
        simMouseX = tonumber(cmd.x) or 0
        simMouseY = tonumber(cmd.y) or 0
        if currentWindow.trackPresentationDrag then
            currentWindow:trackPresentationDrag(tonumber(cmd.dx) or 0, tonumber(cmd.dy) or 0)
        end
        return renderFrame(cmd)
    elseif op == "dock_drag_end" then
        if not currentWindow then return { ok = false, error = "no_open_window" } end
        if currentWindow.finishPresentationDrag then
            currentWindow:finishPresentationDrag()
        end
        return renderFrame(cmd)
    elseif op == "dock_reopen" then
        if not currentWindow then return { ok = false, error = "no_open_window" } end
        if currentWindow.showImmersive then
            currentWindow:showImmersive({ animate = true })
        end
        return renderFrame(cmd)
    elseif op == "render" then
        return renderFrame(cmd)
    elseif op == "quit" then
        return { ok = true, quit = true }
    end
    return { ok = false, error = "unknown_op: " .. op }
end

-- Main JSON-lines stdin/stdout loop
for line in io.lines() do
    if line and line ~= "" then
        local cmd, parseErr = Json.Decode(line, { maxDepth = 16, maxCollection = 256 })
        local response
        if type(cmd) ~= "table" then
            response = { ok = false, error = "invalid_json: " .. tostring(parseErr) }
        else
            local ok, res = pcall(handleCommand, cmd)
            response = ok and res or { ok = false, error = tostring(res) }
        end
        io.stdout:write(jsonEncode(response) .. "\n")
        io.stdout:flush()
        if response.quit then break end
    end
end
