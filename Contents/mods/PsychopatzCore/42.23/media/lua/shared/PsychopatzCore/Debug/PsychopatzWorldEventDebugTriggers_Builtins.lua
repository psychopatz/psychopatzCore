-- Built-in native PZ Build 42 world-event trigger registrations for DebugTriggers.
local Role = {}

function Role.attach(Triggers)
    local I = Triggers.Internal
    local EngineSignals = I.EngineSignals
    local safeCall = I.safeCall
    local isPureMPClient = I.isPureMPClient

    local function findNearestRoomDef(x, y, searchRadius)
        local ix, iy = math.floor(tonumber(x) or 0), math.floor(tonumber(y) or 0)
        local radius = math.max(8, math.min(80, math.floor(tonumber(searchRadius) or 48)))

        local cell = type(getCell) == "function" and getCell() or nil
        if cell and type(cell.getGridSquare) == "function" then
            local okSq, sq = pcall(cell.getGridSquare, cell, ix, iy, 0)
            if okSq and sq then
                local okR, room = safeCall(sq, "getRoom")
                if okR and room then
                    local okDef, rDef = safeCall(room, "getRoomDef")
                    if okDef and rDef then return rDef end
                end
            end
        end

        local world = type(getWorld) == "function" and getWorld() or nil
        local okMG, mg = safeCall(world, "getMetaGrid")
        if okMG and mg then
            local okB, bDef = safeCall(mg, "getBuildingAtRelax", ix, iy)
            if okB and bDef then
                local okFR, rDef = safeCall(bDef, "getFirstRoom")
                if okFR and rDef then return rDef end
            end
            if type(ArrayList) == "table" and type(ArrayList.new) == "function"
                and type(mg.getBuildingsIntersecting) == "function"
            then
                local okList, list = pcall(ArrayList.new)
                if okList and list then
                    local okQ = pcall(mg.getBuildingsIntersecting, mg,
                        ix - radius, iy - radius, radius * 2, radius * 2, list)
                    if okQ then
                        local okSz, sz = safeCall(list, "size")
                        local bestRoom, bestDistSq = nil, math.huge
                        for idx = 0, (tonumber(sz) or 0) - 1 do
                            local okGet, bd = safeCall(list, "get", idx)
                            if okGet and bd then
                                local okFR, rDef = safeCall(bd, "getFirstRoom")
                                if okFR and rDef then
                                    local okX, bx = safeCall(bd, "getX")
                                    local okY, by = safeCall(bd, "getY")
                                    local dx, dy = (tonumber(bx) or ix) - ix, (tonumber(by) or iy) - iy
                                    local dSq = dx * dx + dy * dy
                                    if dSq < bestDistSq then bestDistSq, bestRoom = dSq, rDef end
                                end
                            end
                        end
                        if bestRoom then return bestRoom end
                    end
                end
            end
        end

        if cell and type(cell.getGridSquare) == "function" then
            for step = 4, math.min(radius, 32), 4 do
                for ox = -step, step, 4 do
                    for oy = -step, step, 4 do
                        if math.abs(ox) == step or math.abs(oy) == step then
                            local okSq, sq = pcall(cell.getGridSquare, cell, ix + ox, iy + oy, 0)
                            if okSq and sq then
                                local okR, room = safeCall(sq, "getRoom")
                                if okR and room then
                                    local okDef, rDef = safeCall(room, "getRoomDef")
                                    if okDef and rDef then return rDef end
                                end
                            end
                        end
                    end
                end
            end
        end
        return nil
    end

    function Triggers.SyncDynamicWeatherTriggers()
        local stages = Triggers.DiscoverWeatherStages()
        for i = 1, #stages do
            local st = stages[i]
            local tid = "weather_stage_" .. tostring(st.stageID)
            if not Triggers.entries[tid] then
                local stageID, stageName = st.stageID, st.constName
                local isSevere = stageID == 3 or stageID == 7 or stageID == 8 or stageID >= 10
                Triggers.Register(tid, {
                    label = "Weather: " .. st.label,
                    category = "weather", sourceMod = st.source, order = 20 + stageID,
                    variant = stageID == 7 and "primary" or (isSevere and "warning" or "quiet"),
                    usesCoords = false, native = true,
                    description = "Calls native ClimateManager:triggerCustomWeatherStage("
                        .. tostring(stageName) .. " [" .. tostring(stageID) .. "], 4.0).",
                    execute = function()
                        local cm = type(getClimateManager) == "function" and getClimateManager() or nil
                        if not cm then return false, "climate_manager_unavailable" end
                        if isPureMPClient() then
                            if stageID == 3 then safeCall(cm, "transmitTriggerStorm", 4.0)
                            elseif stageID == 7 then safeCall(cm, "transmitTriggerBlizzard", 4.0)
                            elseif stageID == 8 then safeCall(cm, "transmitTriggerTropical", 4.0)
                            else safeCall(cm, "transmitGenerateWeather", 0.75, 0) end
                            return true, "transmitted_stage_" .. tostring(stageID)
                        end
                        local ok, triggered = safeCall(cm, "triggerCustomWeatherStage", stageID, 4.0)
                        if not ok then return false, "trigger_stage_error" end
                        return triggered ~= false, "native_stage_" .. tostring(stageID)
                    end,
                })
            end
        end
        return #stages
    end

    if Triggers._builtinsRegistered then return end
    Triggers._builtinsRegistered = true

    Triggers.Register("house_alarm", {
        label = "House Alarm (Nearest Building)", category = "alarms_meta",
        sourceMod = "Base PZ", order = 10, variant = "danger", native = true,
        description = "Calls native AmbientStreamManager:doAlarm(roomDef, true) on the nearest building (plays real 49s siren, pulls zombies, fires real OnWorldSound/OnAmbientSound).",
        execute = function(ctx)
            local asm = type(getAmbientStreamManager) == "function" and getAmbientStreamManager() or nil
            if not asm then return false, "ambient_stream_manager_unavailable" end
            local roomDef = findNearestRoomDef(ctx.x, ctx.y, 48)
            if not roomDef then return false, "no_building_within_48_tiles" end
            local ok, err = safeCall(asm, "doAlarm", roomDef, true)
            if not ok then return false, tostring(err) end
            return true, "native_doAlarm_fired"
        end,
    })

    Triggers.Register("helicopter_start", {
        label = "Helicopter: Start", category = "alarms_meta",
        sourceMod = "Base PZ", order = 20, variant = "warning", usesCoords = false, native = true,
        description = "Calls native Build 42 testHelicopter() (flies real helicopter, pulls zombies, detected organically by ObserveHelicopterEpisode).",
        execute = function()
            if type(testHelicopter) ~= "function" then return false, "testHelicopter_unavailable" end
            local ok, err = pcall(testHelicopter)
            if not ok then return false, tostring(err) end
            return true, "native_helicopter_started"
        end,
    })

    Triggers.Register("helicopter_stop", {
        label = "Helicopter: Stop", category = "alarms_meta",
        sourceMod = "Base PZ", order = 25, variant = "quiet", usesCoords = false, native = true,
        description = "Calls native Build 42 endHelicopter() to deactivate the active helicopter.",
        execute = function()
            if type(endHelicopter) ~= "function" then return false, "endHelicopter_unavailable" end
            local ok, err = pcall(endHelicopter)
            if not ok then return false, tostring(err) end
            return true, "native_helicopter_stopped"
        end,
    })

    Triggers.Register("gunfire", {
        label = "Distant Gunfire Event", category = "alarms_meta",
        sourceMod = "Base PZ", order = 30, variant = "danger", usesCoords = false, native = true,
        description = "Calls native AmbientStreamManager:doGunEvent() (real 600-tile gunshot sound + MP sync + native OnAmbientSound).",
        execute = function()
            local asm = type(getAmbientStreamManager) == "function" and getAmbientStreamManager() or nil
            if not asm then return false, "ambient_stream_manager_unavailable" end
            local ok, err = safeCall(asm, "doGunEvent")
            if not ok then return false, tostring(err) end
            return true, "native_doGunEvent_fired"
        end,
    })

    Triggers.Register("thunder_strike", {
        label = "Thunder & Lightning Strike", category = "weather",
        sourceMod = "Base PZ", order = 10, variant = "warning", native = true,
        description = "Calls native ThunderStorm:triggerThunderEvent(x, y, true, true, true) (real flash, thunderclap, 5000-tile sound, native OnThunderEvent).",
        execute = function(ctx)
            local cm = type(getClimateManager) == "function" and getClimateManager() or nil
            local okTS, ts = safeCall(cm, "getThunderStorm")
            if not okTS or not ts then return false, "thunderstorm_unavailable" end
            local ok, err = safeCall(ts, "triggerThunderEvent", ctx.x, ctx.y, true, true, true)
            if not ok then return false, tostring(err) end
            return true, "native_thunder_fired"
        end,
    })

    Triggers.Register("weather_clear", {
        label = "Weather: Stop & Clear Skies", category = "weather",
        sourceMod = "Base PZ", order = 90, variant = "success", usesCoords = false, native = true,
        description = "Calls native ClimateManager:stopWeatherAndThunder() (or transmitStopWeather on MP client).",
        execute = function()
            local cm = type(getClimateManager) == "function" and getClimateManager() or nil
            if not cm then return false, "climate_manager_unavailable" end
            if isPureMPClient() then
                safeCall(cm, "transmitStopWeather")
                return true, "transmitted_stop_weather"
            end
            local ok, err = safeCall(cm, "stopWeatherAndThunder")
            if not ok then return false, tostring(err) end
            return true, "native_weather_stopped"
        end,
    })

    function Triggers.SyncWorldEventArchetypes()
        local okA, Archetypes = pcall(require, "PsychopatzCore/WorldEvents/PsychopatzEventArchetypeRegistry")
        local okL, Lifecycle = pcall(require, "PsychopatzCore/WorldEvents/PsychopatzEventLifecycleEngine")
        if not okA or type(Archetypes) ~= "table" or not okL or type(Lifecycle) ~= "table" then return 0 end
        if type(Archetypes.EnsureBuiltins) == "function" then Archetypes.EnsureBuiltins() end
        local list = Archetypes.List() or {}
        local added = 0
        for i = 1, #list do
            local def = list[i]
            local tid = "we_arch_" .. tostring(def.id)
            if not Triggers.entries[tid] then
                local archID = def.id
                local primaryScope = (type(def.allowedScopes) == "table" and def.allowedScopes[1]) or "settlement"
                Triggers.Register(tid, {
                    label = "Event: " .. tostring(def.label or archID),
                    category = "modded",
                    sourceMod = tostring(def.sourceMod or "PsychopatzCore"),
                    order = 100 + i,
                    variant = (tonumber(def.severity) or 0.5) >= 0.65 and "danger" or "primary",
                    usesCoords = true,
                    native = false,
                    description = "Starts unified World Event archetype '" .. tostring(archID) .. "' (" .. tostring(def.category) .. ").",
                    execute = function(ctx)
                        local scope = primaryScope
                        local scopeID = scope == "global" and "global" or ("debug_" .. tostring(scope) .. "_" .. tostring(ctx.x or 0))
                        local ev, reason = Lifecycle.Start(archID, {
                            scope = scope, scopeID = scopeID,
                            scopeLabel = "Debug Target (" .. tostring(ctx.x or 0) .. "," .. tostring(ctx.y or 0) .. ")",
                            x = ctx.x, y = ctx.y, z = ctx.z or 0,
                        }, {
                            nowHours = tonumber(ctx.worldAgeHours) or 0,
                            originKind = "debug_trigger", force = true, ignoreCooldown = true,
                        })
                        if not ev then return false, tostring(reason or "start_failed") end
                        return true, "started:" .. tostring(ev.eventID)
                    end,
                })
                added = added + 1
            end
        end
        return added
    end

    Triggers.SyncDynamicWeatherTriggers()
    Triggers.SyncWorldEventArchetypes()

    Triggers.Register("power_shutoff", {
        label = "Power Grid: Cut Power", category = "utilities",
        sourceMod = "Base PZ", order = 10, variant = "danger", usesCoords = false, native = true,
        description = "Cuts real world electricity via SandboxOptions ElecShutModifier = -1 + checkHaveElectricity() (plays real shutdown sound & fires native OnElectricityChanged).",
        execute = function()
            local sb = type(getSandboxOptions) == "function" and getSandboxOptions() or nil
            if not sb then return false, "sandbox_options_unavailable" end
            if Triggers._savedElecShut == nil then
                local okCur, cur = safeCall(sb, "getElecShutModifier")
                Triggers._savedElecShut = (okCur and tonumber(cur)) or 14
            end
            safeCall(sb, "set", "ElecShutModifier", -1)
            if type(SandboxVars) == "table" then SandboxVars.ElecShutModifier = -1 end
            local asm = type(getAmbientStreamManager) == "function" and getAmbientStreamManager() or nil
            if asm then safeCall(asm, "checkHaveElectricity") end
            return true, "native_power_cut"
        end,
    })

    Triggers.Register("power_restore", {
        label = "Power Grid: Restore Power", category = "utilities",
        sourceMod = "Base PZ", order = 20, variant = "success", usesCoords = false, native = true,
        description = "Restores real world electricity via SandboxOptions ElecShutModifier + checkHaveElectricity().",
        execute = function()
            local sb = type(getSandboxOptions) == "function" and getSandboxOptions() or nil
            if not sb then return false, "sandbox_options_unavailable" end
            local daysNow = math.floor(EngineSignals.GetWorldAgeHours() / 24)
            local restoreVal = math.max(daysNow + 30, tonumber(Triggers._savedElecShut) or 30)
            safeCall(sb, "set", "ElecShutModifier", restoreVal)
            if type(SandboxVars) == "table" then SandboxVars.ElecShutModifier = restoreVal end
            local asm = type(getAmbientStreamManager) == "function" and getAmbientStreamManager() or nil
            if asm then safeCall(asm, "checkHaveElectricity") end
            return true, "native_power_restored:" .. tostring(restoreVal) .. "d"
        end,
    })

    Triggers.Register("water_shutoff", {
        label = "Water Grid: Cut Water", category = "utilities",
        sourceMod = "Base PZ", order = 30, variant = "danger", usesCoords = false, native = true,
        description = "Cuts real world water via SandboxOptions WaterShutModifier = -1.",
        execute = function()
            local sb = type(getSandboxOptions) == "function" and getSandboxOptions() or nil
            if not sb then return false, "sandbox_options_unavailable" end
            if Triggers._savedWaterShut == nil then
                local okCur, cur = safeCall(sb, "getWaterShutModifier")
                Triggers._savedWaterShut = (okCur and tonumber(cur)) or 14
            end
            safeCall(sb, "set", "WaterShutModifier", -1)
            if type(SandboxVars) == "table" then SandboxVars.WaterShutModifier = -1 end
            return true, "native_water_cut"
        end,
    })

    Triggers.Register("water_restore", {
        label = "Water Grid: Restore Water", category = "utilities",
        sourceMod = "Base PZ", order = 40, variant = "success", usesCoords = false, native = true,
        description = "Restores real world water via SandboxOptions WaterShutModifier.",
        execute = function()
            local sb = type(getSandboxOptions) == "function" and getSandboxOptions() or nil
            if not sb then return false, "sandbox_options_unavailable" end
            local daysNow = math.floor(EngineSignals.GetWorldAgeHours() / 24)
            local restoreVal = math.max(daysNow + 30, tonumber(Triggers._savedWaterShut) or 30)
            safeCall(sb, "set", "WaterShutModifier", restoreVal)
            if type(SandboxVars) == "table" then SandboxVars.WaterShutModifier = restoreVal end
            return true, "native_water_restored:" .. tostring(restoreVal) .. "d"
        end,
    })
end

return Role
