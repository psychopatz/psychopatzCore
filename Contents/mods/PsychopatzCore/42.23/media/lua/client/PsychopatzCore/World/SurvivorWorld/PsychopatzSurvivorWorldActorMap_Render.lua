-- Route drawing, dot rendering, interpolation, and hit-testing for SurvivorWorldActorMap.
local Role = {}

function Role.attach(ActorMap)
    local I = ActorMap.Internal
    local Client = I.Client
    local Hover = I.Hover
    local HOVER_OWNER = I.HOVER_OWNER

    local ROUTE_ARCHETYPE_COLORS = {
        looter = { r = 1.00, g = 0.22, b = 0.16 },
        raider = { r = 1.00, g = 0.22, b = 0.16 },
        bandit = { r = 1.00, g = 0.22, b = 0.16 },
        hostile = { r = 1.00, g = 0.22, b = 0.16 },
        trader = { r = 1.00, g = 0.78, b = 0.18 },
        caravan = { r = 1.00, g = 0.78, b = 0.18 },
        scavenger = { r = 0.95, g = 0.55, b = 0.15 },
        refugee = { r = 0.25, g = 0.75, b = 1.00 },
    }

    local function routeColorFor(marker)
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
        local journey = marker.entry and marker.entry.journey or nil
        local route = journey and journey.route or marker.entry and marker.entry.route or nil
        local isRendezvous = (type(journey) == "table" and (journey.purpose == "rendezvous" or journey.isRendezvous == true))
            or (type(route) == "table" and route.isRendezvous == true)
        if not (marker.selected or marker.tracked or isRendezvous
            or Client.IsDebugPresentationEnabled and Client.IsDebugPresentationEnabled())
        then return end
        local points = route and route.points or nil
        if type(points) ~= "table" and type(route) == "table" then points = route end
        if type(points) ~= "table" or #points < 2 or not map.javaObject or not map.javaObject.DrawLine then
            return
        end
        local rCol = routeColorFor(marker)
        for index = 1, #points - 1 do
            local from, to = points[index], points[index + 1]
            if from and to then
                map.javaObject:DrawLine(
                    nil,
                    map.mapAPI:worldToUIX(from.x, from.y),
                    map.mapAPI:worldToUIY(from.x, from.y),
                    map.mapAPI:worldToUIX(to.x, to.y),
                    map.mapAPI:worldToUIY(to.x, to.y),
                    2, rCol.r, rCol.g, rCol.b, 0.8
                )
            end
        end
    end

    local function drawDot(map, marker, sx, sy, frameMs)
        local size, half, color = marker.size, marker.size / 2, marker.color
        if ActorMap.DotTexture and map.drawTextureScaledAspect then
            map:drawTextureScaledAspect(ActorMap.DotTexture, sx - half, sy - half, size, size,
                color.a or 1, color.r, color.g, color.b)
        elseif map.drawRect then
            map:drawRect(sx - half, sy - half, size, size, color.a or 1, color.r, color.g, color.b)
        end
        if map.drawRectBorder then
            map:drawRectBorder(sx - half - 1, sy - half - 1, size + 2, size + 2, 0.95, 0.05, 0.05, 0.05)
            if marker.focused == true then
                local t = tonumber(frameMs) or 0
                local pulse = 0.5 + 0.5 * math.sin((t % 1800) / 1800 * math.pi * 2)
                local ring = half + 4 + math.floor(pulse * 5)
                map:drawRectBorder(sx - ring, sy - ring, ring * 2, ring * 2,
                    0.55 + 0.40 * pulse, color.r, color.g, color.b)
            end
        end

        local icon = marker.icon or marker.banner
        if type(icon) == "table" then
            if icon.texture and map.drawTextureScaledAspect then
                local iconSize = math.max(8, math.min(size, tonumber(icon.size) or size))
                map:drawTextureScaledAspect(icon.texture, sx - iconSize / 2, sy - iconSize / 2,
                    iconSize, iconSize, tonumber(icon.alpha) or 1,
                    tonumber(icon.r) or 1, tonumber(icon.g) or 1, tonumber(icon.b) or 1)
            elseif icon.glyph and map.drawTextCentre then
                map:drawTextCentre(tostring(icon.glyph), sx, sy - math.max(6, size / 2),
                    tonumber(icon.r) or 1, tonumber(icon.g) or 1, tonumber(icon.b) or 1,
                    tonumber(icon.a) or 1, UIFont.Small)
            end
        end

        local badge = marker.badge
        if type(badge) == "table" and badge.glyph and map.drawTextCentre then
            map:drawTextCentre(tostring(badge.glyph), sx + size / 2, sy - size / 2,
                tonumber(badge.r) or 1, tonumber(badge.g) or 1, tonumber(badge.b) or 1,
                tonumber(badge.a) or 1, UIFont.Small)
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

    function ActorMap.Render(map)
        if not ActorMap.Enabled or not map or not map.mapAPI then
            if Hover and Hover.Hide then Hover.Hide(map, true, HOVER_OWNER) end
            return
        end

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
