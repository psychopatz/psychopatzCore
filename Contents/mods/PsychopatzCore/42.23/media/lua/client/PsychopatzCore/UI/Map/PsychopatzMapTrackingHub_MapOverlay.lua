-- Hub lifecycle controls, World Map non-actor pin overlay, and session reset hooks for MapTrackingHub.
-- Loaded by PsychopatzMapTrackingHub_UI.lua; attaches Hub.Open/Close/Toggle and overlay registration.

local Tracking = require "PsychopatzCore/World/PsychopatzMapTracking"
local Host = require "PsychopatzCore/UI/Map/PsychopatzMapHost"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.MapTrackingHub = PsychopatzCore.MapTrackingHub or {}
local Hub = PsychopatzCore.MapTrackingHub
local I = Hub.Internal

function Hub.Open(map, opts)
    opts = type(opts) == "table" and opts or {}
    if opts.persist ~= false then
        Hub.SetPinnedOpen(true)
    end
    if Hub.instance then
        Hub.instance.map = map or Hub.instance.map
        Hub.instance:refreshData(true)
        if Hub.instance.bringToTop then Hub.instance:bringToTop() end
        return Hub.instance
    end
    local st = I.readPersistedState() or {}
    local core = type(getCore) == "function" and getCore() or nil
    local sw = core and type(core.getScreenWidth) == "function" and tonumber(core:getScreenWidth()) or 1280
    local sh = core and type(core.getScreenHeight) == "function" and tonumber(core:getScreenHeight()) or 720
    local x = tonumber(st.x) or 18
    local y = tonumber(st.y) or math.max(90, math.floor(sh * 0.42))
    x = math.max(8, math.min(sw - I.DEFAULT_WIDTH - 8, x))
    y = math.max(48, math.min(sh - 160, y))
    local modal = PsychopatzMapTrackingHubWindow:new(
        x, y, I.DEFAULT_WIDTH, I.HEADER_HEIGHT + I.ROW_HEIGHT + I.FOOTER_HEIGHT,
        map, st.category or "all"
    )
    if modal.initialise then modal:initialise() end
    if modal.instantiate then modal:instantiate() end
    if modal.addToUIManager then modal:addToUIManager() end
    if modal.setAlwaysOnTop then modal:setAlwaysOnTop(true) end
    if modal.bringToTop then modal:bringToTop() end
    Hub.instance = modal
    return modal
end

function Hub.Close(preservePinned)
    if preservePinned ~= true then
        Hub.SetPinnedOpen(false)
    end
    if Hub.instance and type(Hub.instance.close) == "function" then
        Hub.instance:close()
    end
    Hub.instance = nil
    return true
end

function Hub.HideForMapClose()
    return Hub.Close(true)
end

function Hub.OnMapOpen(map)
    if Hub.IsPinnedOpen() then
        return Hub.Open(map, { persist = false })
    end
    return nil
end

function Hub.Toggle(map)
    if Hub.instance then
        Hub.Close(false)
        return false
    end
    return Hub.Open(map, { persist = true }) ~= nil
end

local PIN_DOT_TEXTURE = getTexture and getTexture("media/ui/circle.png") or nil

local function drawPinCircleRing(map, cx, cy, radius, r, g, b, a)
    if map.javaObject and map.javaObject.DrawLine then
        local segments = 24
        local step = (math.pi * 2) / segments
        local prevX = cx + radius
        local prevY = cy
        for i = 1, segments do
            local ang = step * i
            local nx = cx + math.cos(ang) * radius
            local ny = cy + math.sin(ang) * radius
            map.javaObject:DrawLine(nil, prevX, prevY, nx, ny, 2, r, g, b, a)
            prevX, prevY = nx, ny
        end
        return true
    end
    return false
end

local function renderNonActorPins(map)
    if not map or not map.mapAPI then return end
    local rows = Tracking.ResolveAll(nil, {})
    local t = I.nowMs()
    local pulse = 0.5 + 0.5 * math.sin((t % 2000) / 2000 * math.pi * 2)
    for i = 1, #rows do
        local row = rows[i]
        if row.kind ~= "actor" and tonumber(row.x) ~= nil and tonumber(row.y) ~= nil then
            local sx = map.mapAPI:worldToUIX(tonumber(row.x), tonumber(row.y))
            local sy = map.mapAPI:worldToUIY(tonumber(row.x), tonumber(row.y))
            local col = row.color or { r = 0.98, g = 0.62, b = 0.20, a = 1.0 }
            local searchRadius = type(row.meta) == "table" and tonumber(row.meta.radius) or nil
            if searchRadius and searchRadius > 0 then
                local edgeX = map.mapAPI:worldToUIX(tonumber(row.x) + searchRadius, tonumber(row.y))
                local uiRadius = math.max(12, math.abs(edgeX - sx))
                if PIN_DOT_TEXTURE and map.drawTextureScaledAspect then
                    map:drawTextureScaledAspect(
                        PIN_DOT_TEXTURE,
                        sx - uiRadius, sy - uiRadius, uiRadius * 2, uiRadius * 2,
                        0.12 + 0.05 * pulse, col.r, col.g, col.b
                    )
                end
                drawPinCircleRing(map, sx, sy, uiRadius, col.r, col.g, col.b, 0.55 + 0.20 * pulse)
            end
            local isIconPin = (row.kind == "event")
                or (type(row.meta) == "table" and type(row.meta.markerIcon) == "string" and row.meta.markerIcon ~= "")
            local iconTex = isIconPin and I.resolveCategoryIconTexture(row) or nil
            local size = iconTex and (row.focused and 24 or 20) or (row.focused and 13 or 10)
            local half = size / 2
            if row.focused then
                local ring = half + 4 + math.floor(pulse * 4)
                local ringAlpha = 0.65 + 0.30 * pulse
                if PIN_DOT_TEXTURE and map.drawTextureScaledAspect then
                    map:drawTextureScaledAspect(PIN_DOT_TEXTURE, sx - ring, sy - ring, ring * 2, ring * 2,
                        0.15 + 0.10 * pulse, col.r, col.g, col.b)
                end
                if not drawPinCircleRing(map, sx, sy, ring, col.r, col.g, col.b, ringAlpha)
                    and map.drawRectBorder
                then
                    map:drawRectBorder(sx - ring, sy - ring, ring * 2, ring * 2, ringAlpha, col.r, col.g, col.b)
                end
            end
            if iconTex and map.drawTextureScaledAspect then
                local bgPad = 3
                if PIN_DOT_TEXTURE then
                    map:drawTextureScaledAspect(PIN_DOT_TEXTURE,
                        sx - half - bgPad, sy - half - bgPad,
                        size + bgPad * 2, size + bgPad * 2,
                        0.88, 0.05, 0.06, 0.08)
                end
                drawPinCircleRing(map, sx, sy, half + bgPad, col.r, col.g, col.b, 0.90)
                map:drawTextureScaledAspect(iconTex, sx - half, sy - half, size, size,
                    col.a or 1, 1, 1, 1)
            elseif PIN_DOT_TEXTURE and map.drawTextureScaledAspect then
                local pad = 1.5
                map:drawTextureScaledAspect(PIN_DOT_TEXTURE, sx - half - pad, sy - half - pad,
                    size + pad * 2, size + pad * 2, 0.95, 0.05, 0.05, 0.05)
                map:drawTextureScaledAspect(PIN_DOT_TEXTURE, sx - half, sy - half, size, size,
                    col.a or 1, col.r, col.g, col.b)
            else
                if map.drawRect then
                    map:drawRect(sx - half, sy - half, size, size, col.a or 1, col.r, col.g, col.b)
                end
                if map.drawRectBorder then
                    map:drawRectBorder(sx - half - 1, sy - half - 1, size + 2, size + 2, 0.95, 0.05, 0.05, 0.05)
                end
            end
            if map.drawTextCentre then
                map:drawTextCentre(tostring(row.label or row.id), sx, sy + half + 3, 1, 1, 1, 1, UIFont.Small)
            end
        end
    end
end

if Host and Host.Overlays and type(Host.Overlays.Register) == "function" then
    Host.Overlays.Register("PsychopatzCore:MapTrackingPins", {
        order = 88,
        render = renderNonActorPins,
        enabled = function() return Tracking.Count() > 0 end,
    })
end

if Host and Host.Events and type(Host.Events.Register) == "function" then
    Host.Events.Register("PsychopatzCore:MapTrackingHub", {
        order = 90,
        onOpen = function(map)
            Hub.OnMapOpen(map)
            return false
        end,
        onClose = function()
            Hub.HideForMapClose()
            return false
        end,
    })
end

local function resetSession()
    if Hub.instance and type(Hub.instance.close) == "function" then
        Hub.instance:close()
    end
    Hub.instance = nil
    Hub._pinnedOpen = false
    Hub._savedState = nil
    Hub._hydratedPlayer = nil
end

if Events and not Hub._resetHooksInstalled then
    Hub._resetHooksInstalled = true
    if Events.OnMainMenuEnter and type(Events.OnMainMenuEnter.Add) == "function" then
        Events.OnMainMenuEnter.Add(resetSession)
    end
    if Events.OnResetLua and type(Events.OnResetLua.Add) == "function" then
        Events.OnResetLua.Add(resetSession)
    end
end

return Hub
