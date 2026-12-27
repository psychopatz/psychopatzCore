-- Domain test suite: Strict Map Fog-of-War, Radio-OFF Complete Hide,
-- Sandbox-configurable Tracking Timer (2h default / 0=permanent / 1.75x HAM),
-- HAM Base Repeater Link, Expanded Radio Memory Caps & Bidirectional Sync,
-- Relationship-Gated Contact Exchange, and Unified Arrow Navigator.

local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

local function makeMockDevice(opts)
    opts = opts or {}
    local modData = {}
    local dev = {
        _powered = opts.powered ~= false,
        _power = opts.power ~= nil and opts.power or (opts.powered ~= false and 0.8 or 0),
        _range = opts.range or 1000,
        _portable = opts.portable ~= false,
        _fullType = opts.fullType or (opts.portable == false and "Base.HamRadio2" or "Base.WalkieTalkie2"),
        getModData = function() return modData end,
        getFullType = function(self) return self._fullType end,
        getCondition = function() return 10 end,
        getConditionMax = function() return 10 end,
        getX = function() return opts.x or 0 end,
        getY = function() return opts.y or 0 end,
        getZ = function() return 0 end,
    }
    dev.getDeviceData = function(self)
        return {
            getIsPortable = function() return self._portable end,
            getIsTwoWay = function() return true end,
            getIsTelevision = function() return false end,
            getIsTurnedOn = function() return self._powered end,
            getPower = function() return self._powered and self._power or 0 end,
            getDeviceVolume = function() return 0.6 end,
            getMicIsMuted = function() return false end,
            getTransmitRange = function() return self._range end,
        }
    end
    return dev
end

local function makeMockPlayer(x, y, handheld)
    local pModData = {}
    local spoken = {}
    return {
        _x = x,
        _y = y,
        _spoken = spoken,
        getX = function(self) return self._x end,
        getY = function(self) return self._y end,
        getZ = function() return 0 end,
        getModData = function() return pModData end,
        getEquipedRadio = function() return handheld end,
        getPerkLevel = function() return 0 end,
        Say = function(_, msg) spoken[#spoken + 1] = tostring(msg) end,
    }
end

T.suite("world_survivors.map_fog_of_war_radio_tracking_and_ham", function()
    T.test("radio_off_hide_ham_repeater_memory_sync_contact_gate_and_navigator", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
        })
        local prevISUI, prevGetCore, prevGetTex, prevTs, prevMs, prevIso =
            _G.ISUIElement, _G.getCore, _G.getTexture, _G.getGametimeTimestamp, _G.getTimeInMillis, _G.IsoUtils
        local prevISUIMod = package.preload["ISUI/ISUIElement"]
        _G.ISUIElement = {
            new = function(self, x, y, w, h)
                return setmetatable({ x = x or 0, y = y or 0, width = w or 45, height = h or 45 }, { __index = self })
            end,
            initialise = function() end,
            instantiate = function() end,
            addToUIManager = function() end,
            removeFromUIManager = function() end,
            setVisible = function(self, v) self._visible = v end,
            getWidth = function() return 45 end,
            getHeight = function() return 45 end,
            derive = function(base, name)
                local c = { Type = name }
                c.__index = c
                setmetatable(c, { __index = base })
                return c
            end,
        }
        package.preload["ISUI/ISUIElement"] = function() return _G.ISUIElement end
        _G.getCore = function() return { getScreenWidth = function() return 1280 end, getScreenHeight = function() return 720 end } end
        local clockMs = 1000
        _G.getTexture = function() return {} end
        _G.getGametimeTimestamp = function() return 1000 end
        _G.getTimeInMillis = function() clockMs = clockMs + 50; return clockMs end
        _G.IsoUtils = {
            DistanceTo = function(x1, y1, x2, y2)
                local dx, dy = (x1 or 0) - (x2 or 0), (y1 or 0) - (y2 or 0)
                return math.sqrt(dx * dx + dy * dy)
            end,
        }

        local RadioState = require "PsychopatzCore/Radio/PC_RadioDeviceState"
        local MapTracking = require "PsychopatzCore/World/PsychopatzMapTracking"
        local Rendezvous = require "PsychopatzCore/Actors/PsychopatzActorRendezvous"
        local Signals = require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSSignals"
        local Navigator = require "PsychopatzCore/UI/Map/PsychopatzMapTrackingNavigator"

        RadioState.ClearRepeaters()
        MapTracking.ResetForTests()
        Navigator.StopNavigation("test", true)

        -- 1. Sandbox duration defaults (2.0h handheld, 3.5h HAM, nil when 0 = permanent)
        local origSandbox = _G.SandboxVars
        _G.SandboxVars = { PsychopatzCore = { RadioTrackingDurationHours = 2.0, MapVisualProximityRadius = 55 } }
        T.equal(MapTracking.GetRadioTrackingDurationHours(false), 2.0, "default handheld tracking = 2h")
        T.equal(MapTracking.GetRadioTrackingDurationHours(true), 3.5, "HAM tracking bonus = 1.75x (3.5h)")
        T.equal(MapTracking.GetVisualProximityRadius(), 55, "default local visual proximity = 55 tiles")
        _G.SandboxVars.PsychopatzCore.RadioTrackingDurationHours = 0
        T.equal(MapTracking.GetRadioTrackingDurationHours(false), nil, "0 hours = permanent (nil expiry)")
        _G.SandboxVars.PsychopatzCore.RadioTrackingDurationHours = 2.0

        -- 2. Expanded device memory caps & bidirectional HAM <-> Handheld sync
        local walkie = makeMockDevice({ portable = true, range = 800, fullType = "Base.WalkieTalkie2" })
        local ham = makeMockDevice({ portable = false, range = 9000, fullType = "Base.HamRadio2", x = 100, y = 100 })
        T.equal(Signals.MemoryCapacity({ device = walkie, fullType = "Base.WalkieTalkie2" }), 12, "WalkieTalkie2 cap = 12")
        T.equal(Signals.MemoryCapacity({ device = ham, fullType = "Base.HamRadio2" }), 40, "HamRadio2 cap = 40")
        Signals.SaveMemorySlot({ device = ham, fullType = "Base.HamRadio2" }, 98400, { label = "Anna", signalID = "dt:trader:t1" })
        Signals.SaveMemorySlot({ device = walkie, fullType = "Base.WalkieTalkie2" }, 101200, { label = "Bob", signalID = "dt:trader:t2" })
        local addHam, addWalkie = Signals.SyncDeviceMemories(ham, walkie)
        T.equal(addHam, 1, "HAM receives Bob from handheld")
        T.equal(addWalkie, 1, "Handheld receives Anna from HAM")

        -- HAM scan perks: faster scan, higher lock chance, 50% lower wear
        T.truthy(Signals.ScanStepMs(2, true) < Signals.ScanStepMs(2, false), "HAM scans faster than handheld")
        T.truthy(Signals.FringeLockChance(2, true) > Signals.FringeLockChance(2, false), "HAM locks fringe signals better")
        T.truthy(Signals.EffectiveScanWearChance(2, 2, 1.0, true) < Signals.EffectiveScanWearChance(2, 2, 1.0, false),
            "HAM suffers 50% less scan wear")

        -- 3. Radio-OFF hides pins completely; Base HAM Repeater extends handheld range ONLY while handheld is ON
        local player = makeMockPlayer(200, 200, walkie)
        local prevGetPlayer = _G.getSpecificPlayer
        _G.getSpecificPlayer = function() return player end

        MapTracking.Pin({
            id = "tr_far", kind = "actor", actorID = "tr_far",
            category = "trader", pinnedBy = "radio_locate",
            x = 3000, y = 200, expiresAtHours = 100,
        })
        MapTracking.Pin({
            id = "pnc:base", kind = "waypoint", category = "base",
            pinnedBy = "auto_base", label = "Home Base", x = 100, y = 100,
            meta = { requiresRadio = false },
        })
        -- Direct handheld (range 800) cannot reach trader at 2800 tiles away
        local directVis = MapTracking.ResolveAll(nil, { enforceRadio = true, player = player })
        T.equal(#directVis, 1, "out-of-range trader hidden; non-radio Base pin still visible")
        T.equal(directVis[1].id, "pnc:base", "Base pin stays visible without radio")

        -- Register powered Base HAM Repeater (range 9000): handheld ON now reaches tr_far via relay!
        RadioState.RegisterBaseRepeater(ham, 100, 100, 0)
        local relayVis = MapTracking.ResolveAll(nil, { enforceRadio = true, player = player })
        T.equal(#relayVis, 2, "Base HAM Repeater relays distant trader while handheld is ON")

        -- Turn handheld OFF: battery discipline hides ALL radio pins immediately (even with HAM at base!)
        walkie._powered = false
        local offVis = MapTracking.ResolveAll(nil, { enforceRadio = true, player = player })
        T.equal(#offVis, 1, "turning handheld OFF hides radio-tracked trader completely")
        walkie._powered = true

        -- Clear Timed preserves auto_colonist and auto_base
        MapTracking.Pin({
            id = "col_1", kind = "actor", actorID = "col_1",
            category = "colonist", pinnedBy = "auto_colonist", x = 250, y = 200,
        })
        MapTracking.Clear({ preserveAuto = true })
        T.equal(MapTracking.IsPinned("tr_far"), false, "timed trader cleared")
        T.equal(MapTracking.IsPinned("col_1"), true, "auto_colonist preserved across Clear Timed")
        T.equal(MapTracking.IsPinned("pnc:base"), true, "auto_base preserved across Clear Timed")

        -- 4. Unified Arrow Navigator: drives real EventMarkerHandler, auto-clears on dead battery with cue
        local EventMarkers = require "PsychopatzCore/EventMarkers/PsychopatzEventMarkerHandler"
        EventMarkers.removeAll()
        local okNav = Navigator.NavigateTo("col_1")
        T.equal(okNav, true, "Navigator activates arrow for radio-equipped colonist")
        T.truthy(EventMarkers.markers[Navigator.MARKER_ID] ~= nil, "EventMarkers created live navigation marker")
        -- Battery dies -> stops arrow & emits grounded signal-lost cue
        walkie._power = 0
        Navigator.Update(true)
        T.equal(Navigator.IsNavigating("col_1"), false, "dead battery stops radio arrow immediately")
        T.equal(EventMarkers.markers[Navigator.MARKER_ID], nil, "dead battery removed navigation marker")
        T.truthy(#player._spoken > 0 and string.find(player._spoken[#player._spoken], "Battery dead", 1, true) ~= nil,
            "dead battery emits grounded radio cue: " .. tostring(player._spoken[#player._spoken]))
        EventMarkers.removeAll()
        package.preload["ISUI/ISUIElement"] = prevISUIMod
        _G.ISUIElement, _G.getCore, _G.getTexture, _G.getGametimeTimestamp, _G.getTimeInMillis, _G.IsoUtils =
            prevISUI, prevGetCore, prevGetTex, prevTs, prevMs, prevIso

        -- 5. Relationship-gated Contact Exchange prevents mass hoarding from strangers/hostiles
        local coldEval = Rendezvous.EvaluateContactExchange({ relationship = { approval = 0, respect = 0, familiarity = 0 } })
        T.equal(coldEval.accepted, false, "unacquainted stranger refuses frequency exchange")
        local hostileEval = Rendezvous.EvaluateContactExchange({ relationship = { approval = -30, respect = 0, familiarity = 20 } })
        T.equal(hostileEval.accepted, false, "hostile actor refuses frequency exchange")
        local warmEval = Rendezvous.EvaluateContactExchange({ relationship = { approval = 10, respect = 5, familiarity = 15 }, nameKnown = true })
        T.equal(warmEval.accepted, true, "friendly acquainted actor agrees to share radio frequency")
        local tradedEval = Rendezvous.EvaluateContactExchange({ relationship = { approval = 2, respect = 0, familiarity = 5 }, completedTrades = 1 })
        T.equal(tradedEval.accepted, true, "prior completed trade unlocks radio frequency sharing")

        -- 6. Restart Persistence: active tracks, focus, navigator arrow, and Base HAM repeaters
        --    survive full RAM reset via player:getModData() hydration!
        walkie._power = 0.8
        walkie._powered = true
        MapTracking.ResetForTests()
        RadioState.ClearRepeaters()
        RadioState.RegisterBaseRepeater(ham, 100, 100, 0, player)
        MapTracking.Pin({
            id = "anna_rv", kind = "actor", actorID = "anna_rv",
            category = "trader", pinnedBy = "auto_rendezvous",
            x = 2800, y = 200,
        })
        MapTracking.Pin({
            id = "timed_trader", kind = "actor", actorID = "timed_trader",
            category = "trader", pinnedBy = "radio_locate",
            x = 500, y = 200, expiresAtHours = 200,
        })
        MapTracking.SetPersistedNavPin("anna_rv", player)

        -- Simulate quit-to-menu / game restart (wipe all RAM caches, keep player:getModData())
        MapTracking.ResetForTests()
        RadioState.ClearRepeaters()
        T.equal(MapTracking.IsPinned("anna_rv"), true, "auto_rendezvous pin survives restart automatically")
        T.equal(MapTracking.IsPinned("timed_trader"), true, "unexpired timed radio pin survives restart")
        T.equal(MapTracking.GetPersistedNavPin(player), "anna_rv", "active Locate arrow target survives restart")
        local persistedLink = RadioState.ResolveRadioLink(player, 2800, 200)
        T.equal(persistedLink.inRange, true, "Base HAM Repeater link survives restart in the field")
        T.equal(persistedLink.viaRepeater, true, "Base HAM Repeater hydrated from player ModData")

        -- 7. Separate SETTLEMENTS and PLACES categories (radio-exempt), entity portrait spec resolution,
        --    and toggleable/sticky MapTrackingHub open state across map close/reopen.
        MapTracking.Pin({
            id = "pnc:settlement:echo", kind = "waypoint", category = "settlement",
            pinnedBy = "auto_settlement", label = "Echo Creek Base", status = "KNOWN SETTLEMENT",
            x = 1200, y = 1200, meta = { requiresRadio = false, markerIcon = "tent.png" },
        })
        MapTracking.Pin({
            id = "pnc:place:rumor1", kind = "waypoint", category = "place",
            pinnedBy = "auto_place", label = "Old Depot (?)", status = "RUMORED SITE",
            x = 1600, y = 1400, meta = { requiresRadio = false, markerIcon = "roadblock.png" },
        })
        walkie._powered = false
        local nonRadioVis = MapTracking.ResolveAll(nil, { enforceRadio = true, player = player })
        local sawSettlement, sawPlace = false, false
        for _, row in ipairs(nonRadioVis) do
            if row.id == "pnc:settlement:echo" and row.category == "settlement" then sawSettlement = true end
            if row.id == "pnc:place:rumor1" and row.category == "place" then sawPlace = true end
        end
        T.equal(sawSettlement, true, "known settlement stays visible even when radio is OFF")
        T.equal(sawPlace, true, "discovered place stays visible even when radio is OFF")
        T.equal(MapTracking.ResolvePortraitSpec(MapTracking.GetPin("pnc:settlement:echo")), nil,
            "settlement pin returns nil portraitSpec (uses icon instead of face)")
        MapTracking.Pin({
            id = "anna_face", kind = "actor", actorID = "anna_face", category = "trader",
            pinnedBy = "radio_locate", x = 300, y = 300,
            meta = { portraitSpec = { actorID = "anna_face", isFemale = true } },
        })
        local annaSpec = MapTracking.ResolvePortraitSpec(MapTracking.GetPin("anna_face"))
        T.truthy(type(annaSpec) == "table" and annaSpec.actorID == "anna_face",
            "entity pin resolves portraitSpec for face rendering on arrow & hub")

        local HubUI = require "PsychopatzCore/UI/Map/PsychopatzMapTrackingHub_UI"
        HubUI.SetPinnedOpen(false, player)
        T.equal(HubUI.IsPinnedOpen(player), false, "hub starts closed when untoggled")
        HubUI.Toggle({})
        T.equal(HubUI.IsPinnedOpen(player), true, "toggling hub ON pins it open in player ModData")
        HubUI.HideForMapClose()
        T.equal(HubUI.instance, nil, "closing World Map hides the hub panel cleanly")
        T.equal(HubUI.IsPinnedOpen(player), true, "closing World Map preserves sticky open state")
        local reopened = HubUI.OnMapOpen({})
        T.truthy(reopened ~= nil and HubUI.instance ~= nil, "reopening World Map restores the toggled-ON hub automatically")
        HubUI.Close(false)
        T.equal(HubUI.IsPinnedOpen(player), false, "explicit Close turns sticky toggle OFF")

        -- 8. Live <-> Abstract coordinate & distance tracking continuity:
        --    Abstract actors project smoothly along their route as game time advances,
        --    and transitioning to a live body updates ResolvePin + EventMarker distance immediately.
        local prevGameTime = _G.getGameTime
        local simHour = 10.0
        _G.getGameTime = function() return { getWorldAgeHours = function() return simHour end } end
        local swClient = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
        local origGetActor = swClient.GetActor
        local travelingEntry = {
            actorID = "tr_moving",
            groupID = "grp_moving",
            positionSource = "group",
            providerState = "abstract",
            updatedAt = 10.0,
            position = { x = 1000, y = 200, z = 0 },
            journey = {
                id = "j_moving",
                groupID = "grp_moving",
                state = "en_route",
                startedAt = 10.0,
                eta = 12.0,
                speed = 500,
                distanceTotal = 1000,
                route = {
                    distanceTotal = 1000,
                    points = {
                        { x = 1000, y = 200, z = 0 },
                        { x = 2000, y = 200, z = 0 },
                    },
                },
            },
        }
        swClient.GetActor = function(id)
            if tostring(id) == "tr_moving" then return travelingEntry end
            return origGetActor(id)
        end
        MapTracking.Pin({
            id = "tr_moving", kind = "actor", actorID = "tr_moving",
            category = "trader", pinnedBy = "auto_rendezvous", x = 1000, y = 200,
        })
        local rStart = MapTracking.ResolvePin(MapTracking.GetPin("tr_moving"), { player = player })
        simHour = 11.0 -- halfway along 1000->2000 route!
        local rMid = MapTracking.ResolvePin(MapTracking.GetPin("tr_moving"), { player = player })
        T.truthy(rMid.x > rStart.x + 200,
            "abstract traveling actor position projects dynamically with world time: " .. tostring(rStart.x) .. " -> " .. tostring(rMid.x))

        -- Simulate materialization into a physically spawned LIVE body (ProjectHoomans / DTLive)
        local liveActive = true
        MapTracking.RegisterMetadataProvider("Test:LiveBody", {
            priority = 200,
            resolve = function(pin)
                if liveActive and pin.actorID == "tr_moving" then
                    return { x = 260, y = 200, z = 0, presence = "live" }
                end
                return nil
            end,
        })
        local rLive = MapTracking.ResolvePin(MapTracking.GetPin("tr_moving"), { player = player })
        T.equal(rLive.x, 260, "materialized live body overrides abstract coords seamlessly")
        T.equal(rLive.presence, "live", "presence transitions to live")
        -- Dematerialize back to abstract -> seamlessly resumes projected abstract route
        liveActive = false
        local rBackAbs = MapTracking.ResolvePin(MapTracking.GetPin("tr_moving"), { player = player })
        T.truthy(rBackAbs.x > 1200, "dematerialized actor seamlessly resumes abstract projected coords")
        MapTracking.UnregisterMetadataProvider("Test:LiveBody")
        swClient.GetActor = origGetActor
        _G.getGameTime = prevGameTime

        -- 9. Core MapDisplaySettings + Long Diagonal Corridor Routing (collectCombinedGraph)
        local DisplaySettings = require "PsychopatzCore/UI/Map/PsychopatzMapDisplaySettings"
        T.equal(DisplaySettings.AreSettlementsVisible(), true, "settlements visible by default")
        T.equal(DisplaySettings.AreRoutesVisible(), true, "travel routes visible by default")
        T.equal(DisplaySettings.AreNamesVisible(), false, "persistent name tags off by default")
        DisplaySettings.ToggleSettlements()
        T.equal(DisplaySettings.AreSettlementsVisible(), false, "toggle settlements OFF works")
        DisplaySettings.ToggleSettlements()
        T.equal(DisplaySettings.AreSettlementsVisible(), true, "toggle settlements ON restores")
        DisplaySettings.ToggleRoutes()
        T.equal(DisplaySettings.AreRoutesVisible(), false, "toggle routes OFF works")
        DisplaySettings.ToggleRoutes()

        local CorridorGraph = require "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldCorridorGraph"
        local RoutePlanner = require "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldRoutePlanner"
        CorridorGraph.Reset()
        RoutePlanner.ClearCache()
        -- Register synthetic road nodes along a 1,100-tile diagonal trip (5x5 sector span = 25 bbox sectors)
        local prevWorld = _G.getWorld
        _G.getWorld = function()
            return {
                getMetaGrid = function()
                    return {
                        getZonesIntersecting = function(_, minX, minY, _, w, h)
                            local list = {
                                {
                                    getType = function() return "Nav" end,
                                    getX = function() return minX + 40 end,
                                    getY = function() return minY + 40 end,
                                    getWidth = function() return w - 80 end,
                                    getHeight = function() return h - 80 end,
                                },
                            }
                            return {
                                size = function() return #list end,
                                get = function(_, idx) return list[idx + 1] end,
                            }
                        end,
                    }
                end,
            }
        end
        local diagRoute, diagReason = RoutePlanner.PlanRoute(
            { x = 100, y = 100, z = 0 },
            { x = 1150, y = 1150, z = 0 },
            { archetype = "TRADER", bypassBudget = true }
        )
        T.equal(diagReason, "corridor_planned", "long 1.5km diagonal route plans along corridors instead of direct_outside_snap")
        T.truthy(diagRoute and type(diagRoute.points) == "table" and #diagRoute.points >= 3,
            "corridor-planned diagonal route contains intermediate road waypoints")
        _G.getWorld = prevWorld
        CorridorGraph.Reset()
        RoutePlanner.ClearCache()

        -- 10. Unified Core Settlement Banner Map Marker (known faction + '?' mystery banner)
        local BannerRenderer = require "PsychopatzCore/UI/Components/PsychopatzFactionBannerRenderer"
        local drawCount = { rect = 0, text = 0, line = 0 }
        local fakeMap = {
            mapAPI = {
                worldToUIX = function(_, wx) return wx / 10 end,
                worldToUIY = function(_, _, wy) return wy / 10 end,
            },
            javaObject = {
                DrawLine = function() drawCount.line = drawCount.line + 1 end,
            },
            drawRect = function() drawCount.rect = drawCount.rect + 1 end,
            drawRectBorder = function() end,
            drawTextCentre = function() drawCount.text = drawCount.text + 1 end,
        }
        T.equal(BannerRenderer.DrawMapSettlementMarker(fakeMap, 400, 300, {
            unknown = true, label = "Unknown settlement",
            territoryRadius = 65, worldX = 4000, worldY = 3000,
        }), true, "mystery settlement marker renders centered '?' banner + territory circle + pill")
        T.truthy(drawCount.rect >= 6 and drawCount.line >= 24 and drawCount.text >= 1,
            "settlement banner rendered cloth, territory circle, and nameplate pill")

        _G.getSpecificPlayer = prevGetPlayer
        _G.SandboxVars = origSandbox
        RadioState.ClearRepeaters()
        MapTracking.ResetForTests()
    end)
end)

T.finish()
