-- Route drawing, dot rendering, interpolation, and hit-testing for SurvivorWorldActorMap.
local Role = {}

function Role.attach(ActorMap)
    local I = ActorMap.Internal
    local Client = I.Client
    local Hover = I.Hover
    local HOVER_OWNER = I.HOVER_OWNER

    local RADIO_RING_COLOR = { r = 0.18, g = 0.90, b = 1.00 }
    local RENDEZVOUS_ROUTE_COLOR = { r = 0.42, g = 0.92, b = 0.92 }

    local ROUTE_ARCHETYPE_COLORS = {
        looter = { r = 0.95, g = 0.28, b = 0.22 },
        raider = { r = 0.95, g = 0.28, b = 0.22 },
        bandit = { r = 0.95, g = 0.28, b = 0.22 },
        hostile = { r = 0.95, g = 0.28, b = 0.22 },
        trader = { r = 0.96, g = 0.72, b = 0.24 },
        caravan = { r = 0.96, g = 0.72, b = 0.24 },
        scavenger = { r = 0.92, g = 0.58, b = 0.22 },
        refugee = { r = 0.35, g = 0.78, b = 0.98 },
    }

    local function drawCircleRing(map, cx, cy, radius, thickness, r, g, b, a, segments)
        if map.javaObject and map.javaObject.DrawLine then
            local count = segments or 24
            local step = (math.pi * 2) / count
            local prevX = cx + radius
            local prevY = cy
            for i = 1, count do
                local ang = step * i
                local nx = cx + math.cos(ang) * radius
                local ny = cy + math.sin(ang) * radius
                map.javaObject:DrawLine(nil, prevX, prevY, nx, ny, thickness or 1, r, g, b, a)
                prevX, prevY = nx, ny
            end
            return true
        end
        return false
    end

    local function routeColorFor(marker, isRendezvous)
        if isRendezvous == true then
            return RENDEZVOUS_ROUTE_COLOR
        end
        local entry = marker and marker.entry or nil
        if type(entry) == "table" then
            if entry.recruited == true or entry.colonyOwned == true then return marker.color end
            local hint = string.lower(table.concat({
                tostring(entry.groupType or ""),
                tostring(entry.archetypeID or entry.archetype or ""),
                tostring(entry.role or entry.roleTag or ""),
                tostring(entry.tacticalClass or ""),
                tostring(entry.factionKind or ""),
            }, " "))
            for key, col in pairs(ROUTE_ARCHETYPE_COLORS) do
                if string.find(hint, key, 1, true) then return col end
            end
        end
        return marker.color
    end

    local function drawRoute(map, marker)
        if not marker then return end
        local debugOn = Client.IsDebugPresentationEnabled and Client.IsDebugPresentationEnabled() == true
        local displayMod = PsychopatzCore and PsychopatzCore.MapDisplaySettings or nil
        if (not debugOn) and displayMod and type(displayMod.AreRoutesVisible) == "function"
            and displayMod.AreRoutesVisible() == false
        then
            return
        end
        local journey = marker.entry and marker.entry.journey or nil
        local route = journey and journey.route or marker.entry and marker.entry.route or nil
        local isRendezvous = (type(journey) == "table" and (journey.purpose == "rendezvous" or journey.isRendezvous == true))
            or (type(route) == "table" and (route.isRendezvous == true or tostring(route.kind or "") == "rendezvous"))
        if not (marker.selected or marker.tracked or isRendezvous or debugOn) then return end
        local points = route and route.points or nil
        if type(points) ~= "table" and type(route) == "table" then points = route end
        if type(points) ~= "table" or #points < 2 or not map.javaObject or not map.javaObject.DrawLine then
            return
        end
        local rCol = routeColorFor(marker, isRendezvous)
        for index = 1, #points - 1 do
            local from, to = points[index], points[index + 1]
            if from and to then
                map.javaObject:DrawLine(
                    nil,
                    map.mapAPI:worldToUIX(from.x, from.y),
                    map.mapAPI:worldToUIY(from.x, from.y),
                    map.mapAPI:worldToUIX(to.x, to.y),
                    map.mapAPI:worldToUIY(to.x, to.y),
                    1, rCol.r, rCol.g, rCol.b, 0.65
                )
            end
        end
        local dest = points[#points]
        if dest and tonumber(dest.x) and tonumber(dest.y) then
            local dx = map.mapAPI:worldToUIX(dest.x, dest.y)
            local dy = map.mapAPI:worldToUIY(dest.x, dest.y)
            drawCircleRing(map, dx, dy, 4, 1, rCol.r, rCol.g, rCol.b, 0.85, 16)
        end
    end

    local function drawDot(map, marker, sx, sy, frameMs)
        local size, half, color = marker.size, marker.size / 2, marker.color
        if marker.tracked == true then
            local t = tonumber(frameMs) or 0
            local pulse = 0.5 + 0.5 * math.sin((t % 1800) / 1800 * math.pi * 2)
            local ring = half + (marker.focused and (4 + math.floor(pulse * 5)) or (3 + math.floor(pulse * 2)))
            local ringAlpha = marker.focused and (0.58 + 0.36 * pulse) or (0.38 + 0.22 * pulse)
            local rc = RADIO_RING_COLOR
            if ActorMap.DotTexture and map.drawTextureScaledAspect then
                local halo = ring * 2
                map:drawTextureScaledAspect(ActorMap.DotTexture, sx - ring, sy - ring, halo, halo,
                    marker.focused and (0.14 + 0.08 * pulse) or 0.08, rc.r, rc.g, rc.b)
            end
            if not drawCircleRing(map, sx, sy, ring, marker.focused and 1.5 or 1, rc.r, rc.g, rc.b, ringAlpha, 24)
                and map.drawRectBorder
            then
                map:drawRectBorder(sx - ring, sy - ring, ring * 2, ring * 2,
                    ringAlpha, rc.r, rc.g, rc.b)
            end
        end

        if ActorMap.DotTexture and map.drawTextureScaledAspect then
            local borderPad = 1.5
            local outerSize = size + borderPad * 2
            map:drawTextureScaledAspect(ActorMap.DotTexture, sx - half - borderPad, sy - half - borderPad,
                outerSize, outerSize, 0.95, 0.05, 0.05, 0.05)
            map:drawTextureScaledAspect(ActorMap.DotTexture, sx - half, sy - half, size, size,
                color.a or 1, color.r, color.g, color.b)
        else
            if map.drawRect then
                map:drawRect(sx - half, sy - half, size, size, color.a or 1, color.r, color.g, color.b)
            end
            if map.drawRectBorder then
                map:drawRectBorder(sx - half - 1, sy - half - 1, size + 2, size + 2, 0.95, 0.05, 0.05, 0.05)
            end
        end

        -- Render only real icon textures on the dot; keep raw text glyphs ("T", "F")
        -- off the small dot itself so they don't overlap as noisy orange/white strokes
        -- (hover metadata and label already communicate role and faction cleanly).
        local icon = marker.icon or marker.banner
        if type(icon) == "table" and icon.texture and map.drawTextureScaledAspect then
            local iconSize = math.max(8, math.min(size, tonumber(icon.size) or size))
            map:drawTextureScaledAspect(icon.texture, sx - iconSize / 2, sy - iconSize / 2,
                iconSize, iconSize, tonumber(icon.alpha) or 1,
                tonumber(icon.r) or 1, tonumber(icon.g) or 1, tonumber(icon.b) or 1)
        end
    end

    function ActorMap.FindMarkerAt(x, y, padding)
        local best, bestDistance
        for _, marker in pairs(ActorMap.LastMarkers or {}) do
            local dx, dy = (tonumber(x) or 0) - marker.x, (tonumber(y) or 0) - marker.y
            local distance = math.sqrt(dx * dx + dy * dy)
            local radius = (marker.radius or 6) + (tonumber(padding) or 0)
            if distance <= radius and (bestDistance == nil or distance < bestDistance) then
                best, bestDistance = marker, distance
            end
        end
        return best
    end

    local function interpolatedDisplayPosition(actorID, targetX, targetY, frameMs)
        if not actorID or not targetX or not targetY then return targetX, targetY end
        local state = ActorMap.DisplayPos[actorID]
        if not state then
            ActorMap.DisplayPos[actorID] = { x = targetX, y = targetY, lastMs = frameMs }
            return targetX, targetY
        end
        local dx, dy = targetX - state.x, targetY - state.y
        local distSq = dx * dx + dy * dy
        if distSq <= 0.04 or distSq > ActorMap.INTERP_SNAP_DISTANCE_SQ or not frameMs or not state.lastMs then
            state.x, state.y, state.lastMs = targetX, targetY, frameMs
            return targetX, targetY
        end
        local dt = math.max(0, math.min(0.25, (frameMs - state.lastMs) / 1000.0))
        state.lastMs = frameMs
        if dt > 0 then
            local alpha = 1.0 - math.exp(-dt * ActorMap.INTERP_RATE)
            state.x, state.y = state.x + dx * alpha, state.y + dy * alpha
        end
        return state.x, state.y
    end

    local function drawLocalAwarenessRing(map)
        if Client.IsDebugPresentationEnabled and Client.IsDebugPresentationEnabled() == true then return end
        local mapTrack = PsychopatzCore and PsychopatzCore.MapTracking or nil
        local radiusTiles = mapTrack and type(mapTrack.GetVisualProximityRadius) == "function"
            and mapTrack.GetVisualProximityRadius() or 55
        if radiusTiles <= 0 then return end
        local p = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
            or (type(getPlayer) == "function" and getPlayer()) or nil
        if not p or type(p.getX) ~= "function" or type(p.getY) ~= "function" then return end
        local okX, px = pcall(p.getX, p)
        local okY, py = pcall(p.getY, p)
        if not (okX and okY and tonumber(px) and tonumber(py)) then return end
        local cx = map.mapAPI:worldToUIX(tonumber(px), tonumber(py))
        local cy = map.mapAPI:worldToUIY(tonumber(px), tonumber(py))
        local edgeX = map.mapAPI:worldToUIX(tonumber(px) + radiusTiles, tonumber(py))
        local edgeY = map.mapAPI:worldToUIY(tonumber(px) + radiusTiles, tonumber(py))
        local uiRadius = math.sqrt((edgeX - cx) * (edgeX - cx) + (edgeY - cy) * (edgeY - cy))
        if uiRadius >= 6 and uiRadius <= 900 then
            drawCircleRing(map, cx, cy, uiRadius, 1, 0.78, 0.88, 0.96, 0.18, 32)
        end
    end

    function ActorMap.Render(map)
        if not ActorMap.Enabled or not map or not map.mapAPI then
            if Hover and Hover.Hide then Hover.Hide(map, true, HOVER_OWNER) end
            return
        end

        drawLocalAwarenessRing(map)

        local markers = ActorMap.BuildMarkers()
        ActorMap.LastMarkers = {}
        local frameMs = I.nowMs()
        local mouseX = map.getMouseX and map:getMouseX() or -10000
        local mouseY = map.getMouseY and map:getMouseY() or -10000
        local hovered

        for _, marker in ipairs(markers) do
            local rawX, rawY = tonumber(marker.position.x), tonumber(marker.position.y)
            if rawX and rawY then
                local x, y = interpolatedDisplayPosition(marker.actorID, rawX, rawY, frameMs)
                local sx = map.mapAPI:worldToUIX(x, y)
                local sy = map.mapAPI:worldToUIY(x, y)
                local half = marker.size / 2
                if sx >= -marker.size and sy >= -marker.size
                    and sx <= (tonumber(map.width) or 0) + marker.size
                    and sy <= (tonumber(map.height) or 0) + marker.size
                then
                    drawRoute(map, marker)
                    drawDot(map, marker, sx, sy, frameMs)
                    ActorMap.LastMarkers[marker.actorID] = {
                        actorID = marker.actorID, marker = marker,
                        x = sx, y = sy, radius = half + 4,
                    }
                    if math.abs(mouseX - sx) <= half + 4 and math.abs(mouseY - sy) <= half + 4 then
                        hovered = ActorMap.LastMarkers[marker.actorID]
                    elseif (marker.selected or marker.tracked or marker.showLabel) and map.drawTextCentre then
                        map:drawTextCentre(marker.label, sx, sy + half + 2, 1, 1, 1, 1, UIFont.Small)
                    end
                end
            end
        end

        if hovered then
            if Client.SetHighlighted then Client.SetHighlighted(hovered.actorID) end
            if Hover and Hover.Update then
                Hover.Update(map, hovered.marker.entry, hovered.x, hovered.y, hovered.marker, HOVER_OWNER)
            end
        else
            if Client.SetHighlighted then Client.SetHighlighted(nil) end
            if Hover and Hover.Hide then Hover.Hide(map, true, HOVER_OWNER) end
        end
    end
end

return Role
