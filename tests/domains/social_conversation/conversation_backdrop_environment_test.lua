local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

local function makeTexture(name, w, h, offX, offY, origW, origH)
    return {
        _name = name, _w = w or 128, _h = h or 256,
        _offX = offX or 0, _offY = offY or 0,
        _ow = origW or w or 128, _oh = origH or h or 256,
        getName = function(self) return self._name end,
        getWidth = function(self) return self._w end,
        getHeight = function(self) return self._h end,
        getOffsetX = function(self) return self._offX end,
        getOffsetY = function(self) return self._offY end,
        getWidthOrig = function(self) return self._ow end,
        getHeightOrig = function(self) return self._oh end,
    }
end

local function makeIsoObject(spriteName, flags, texW, texH, objName, opts)
    opts = opts or {}
    local tex = makeTexture(spriteName, texW or 128, texH or 256, opts.offX, opts.offY, opts.origW, opts.origH)
    local flagSet = {}
    for i = 1, #(flags or {}) do flagSet[flags[i]] = true end
    local props = { has = function(_, flag) return flagSet[flag] == true end }
    local recorded = opts.recordedDirs
    local sprite = {
        getName = function() return spriteName end,
        getProperties = function() return props end,
        getTextureForCurrentFrame = function(_, dir, obj)
            if recorded then recorded[spriteName] = { dir = dir, obj = obj } end
            return tex
        end,
    }
    local obj = {
        getObjectName = function() return objName or "IsoObject" end,
        getSprite = function() return sprite end,
        getTextureName = function() return spriteName end,
    }
    if opts.dir ~= nil then obj.getDir = function() return opts.dir end end
    return obj
end

local function makeArrayList(items)
    local list = items or {}
    return { size = function() return #list end, get = function(_, idx) return list[idx + 1] end }
end

local function makeSquare(opts)
    local objs = opts.objects or {}
    local light = opts.light or { r = 0.85, g = 0.80, b = 0.72 }
    local lightObj = {
        getR = function() return light.r end,
        getG = function() return light.g end,
        getB = function() return light.b end,
    }
    return {
        getX = function() return opts.x or 0 end,
        getY = function() return opts.y or 0 end,
        getZ = function() return opts.z or 0 end,
        isOutside = function() return opts.outside ~= false end,
        getRoom = function() return opts.room end,
        getLightInfo = function() return lightObj end,
        getFloor = function() return opts.floor end,
        getWall = function(_, isNorth)
            if isNorth then return opts.wallN end
            return opts.wallW
        end,
        getTree = function() return opts.tree end,
        getObjects = function() return makeArrayList(objs) end,
    }
end

local function makeMockPanel()
    local calls = { rects = {}, quads = {}, textures = {}, stencils = 0, clears = 0 }
    return {
        calls = calls,
        drawRect = function(_, x, y, w, h, a, r, g, b)
            calls.rects[#calls.rects + 1] = { x = x, y = y, w = w, h = h, a = a, r = r, g = g, b = b }
        end,
        drawTextureAllPoint = function(_, tex, x1,y1, x2,y2, x3,y3, x4,y4, r,g,b,a)
            calls.quads[#calls.quads + 1] = { tex = tex, x1 = x1, y1 = y1, x2 = x2, y2 = y2, x3 = x3, y3 = y3, x4 = x4, y4 = y4, r = r, g = g, b = b, a = a }
        end,
        drawTextureScaled = function(_, tex, x, y, w, h, a, r, g, b)
            calls.textures[#calls.textures + 1] = { tex = tex, x = x, y = y, w = w, h = h, a = a, r = r, g = g, b = b }
        end,
        setStencilRect = function() calls.stencils = calls.stencils + 1 end,
        clearStencilRect = function() calls.clears = calls.clears + 1 end,
    }
end

local function countTex(panel, name)
    local n = 0
    for i = 1, #panel.calls.textures do
        local d = panel.calls.textures[i]
        if d.tex and d.tex.getName and d.tex:getName() == name then n = n + 1 end
    end
    return n
end

local function findQuad(panel, name)
    for i = 1, #panel.calls.quads do
        local q = panel.calls.quads[i]
        if q.tex and q.tex.getName and q.tex:getName() == name then return q, i end
    end
    return nil, nil
end

local function setupISUIStubs()
    local function makeISStub(name)
        local cls = { Type = name }
        cls.__index = cls
        function cls:derive(childName)
            local child = { Type = childName }
            child.__index = child
            return setmetatable(child, { __index = self })
        end
        function cls:new(x, y, w, h)
            return setmetatable({ x = x or 0, y = y or 0, width = w or 100, height = h or 100 }, self)
        end
        return cls
    end
    local isuiModules = {
        "ISUI/ISUIElement", "ISUI/ISPanel", "ISUI/ISButton", "ISUI/ISLabel",
        "ISUI/ISTickBox", "ISUI/ISCollapsableWindow", "ISUI/ISScrollingListBox",
        "ISUI/ISTextEntryBox", "ISUI/ISComboBox", "ISUI/ISRichTextPanel",
        "ISUI/ISResizeableButton", "ISUI/ISScrollBar", "ISUI/ISPanelJoypad",
    }
    for i = 1, #isuiModules do
        local modPath = isuiModules[i]
        local shortName = modPath:match("ISUI/(.+)$")
        local stub = makeISStub(shortName)
        _G[shortName] = stub
        package.preload[modPath] = function() return stub end
    end
    _G.ISResizableButton = _G.ISResizeableButton
    package.loaders[#package.loaders + 1] = function(modName)
        local shortName = tostring(modName or ""):match("^ISUI/(.+)$")
        if shortName then
            return function()
                local stub = _G[shortName] or makeISStub(shortName)
                _G[shortName] = stub
                return stub
            end
        end
        return nil
    end
end

T.suite("social_conversation.conversation_backdrop_environment", function()
    T.test("rule_based_4wall_stage_isolation_dedup_unshear_anchor_lock_and_zero_alloc", function()
        T.addPackagePaths()

        local fakeNowMs, currentHour, currentRain = 10000, 17.5, 0.0
        local gridQueries, getTextureCalls = 0, 0
        local recordedDirs, squaresByKey = {}, {}

        local function sqKey(x, y, z) return tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z) end
        local cell = {
            getGridSquare = function(_, x, y, z)
                gridQueries = gridQueries + 1
                return squaresByKey[sqKey(x, y, z)]
            end,
        }
        local playerPos, npcPos = { x = 100, y = 200, z = 0 }, { x = 120, y = 200, z = 0 }
        local fakePlayer = {
            getCurrentSquare = function() return squaresByKey[sqKey(playerPos.x, playerPos.y, playerPos.z)] end,
            getCell = function() return cell end,
        }
        local liveNpc = {
            getCurrentSquare = function() return squaresByKey[sqKey(npcPos.x, npcPos.y, npcPos.z)] end,
            getCell = function() return cell end,
        }

        _G.Core = { getTileScale = function() return 2 end }
        _G.IsoDirections = { N = "N", S = "S", E = "E", W = "W" }
        _G.IsoFlagType = {
            solidfloor = "solidfloor", water = "water", WallN = "WallN", WallW = "WallW", WallNW = "WallNW", WallSE = "WallSE",
            WallOverlay = "WallOverlay", FloorOverlay = "FloorOverlay", attachedFloor = "attachedFloor",
            attachedCeiling = "attachedCeiling", attachedSurface = "attachedSurface", invisible = "invisible",
            attachedN = "attachedN", attachedS = "attachedS", attachedE = "attachedE", attachedW = "attachedW",
            attachedNW = "attachedNW", attachedSE = "attachedSE",
            cutN = "cutN", cutW = "cutW", windowN = "windowN", windowW = "windowW", WindowN = "WindowN",
            WindowW = "WindowW", doorN = "doorN", doorW = "doorW", DoorWallN = "DoorWallN", DoorWallW = "DoorWallW",
            vegitation = "vegitation",
        }
        _G.getTimeInMillis = function() return fakeNowMs end
        _G.getCell = function() return cell end
        _G.getSpecificPlayer = function() return fakePlayer end
        _G.getPlayer = function() return fakePlayer end
        _G.getGameTime = function()
            return { getTimeOfDay = function() return currentHour end, getHour = function() return math.floor(currentHour) end, getMinutes = function() return 30 end, getWorldAgeHours = function() return 48 end }
        end
        _G.getClimateManager = function()
            return {
                getRainIntensity = function() return currentRain end, getSnowIntensity = function() return 0 end,
                getFogIntensity = function() return 0 end, getWindIntensity = function() return 0.1 end,
                getTemperature = function() return 18 end, getPrecipitationIntensity = function() return currentRain end,
                isRaining = function() return currentRain > 0.05 end, isSnowing = function() return false end,
                getSeasonName = function() return "Summer" end,
            }
        end
        _G.getTexture = function(path) getTextureCalls = getTextureCalls + 1; return makeTexture(tostring(path), 640, 360) end

        setupISUIStubs()
        _G.UIFont = { Small = "Small", Medium = "Medium", Large = "Large" }
        _G.getText = function(k) return tostring(k or "") end
        _G.getCore = function() return { getScreenWidth = function() return 1920 end, getScreenHeight = function() return 1080 end, getOptionFontSize = function() return 1 end } end
        _G.getTextManager = function() return { MeasureStringX = function(_, _, s) return #tostring(s or "") * 7 end, MeasureStringY = function() return 14 end, getFontHeight = function() return 16 end } end

        -- Outdoor street next to an adjacent indoor substation room (cabinet MUST NOT bleed outdoors!)
        local roadFloor = makeIsoObject("floors_exterior_street_01_16", { "solidfloor" }, 126, 64, "IsoObject", { offX = 0, offY = 192, origW = 128, origH = 256, dir = "S", recordedDirs = recordedDirs })
        local grassFloor = makeIsoObject("blends_natural_01_0", { "solidfloor" }, 126, 64, "IsoObject", { offX = 0, offY = 192, origW = 128, origH = 256 })
        local extWallN = makeIsoObject("substation_wall_n", { "WallN" }, 64, 224, "IsoObject", { offX = 64, offY = 0, origW = 128, origH = 256 })
        local oakTree = makeIsoObject("e_americanholly_1_0", { "vegitation" }, 46, 76, "Tree", { offX = 38, offY = 161, origW = 128, origH = 256, dir = "E", recordedDirs = recordedDirs })
        local attachedDecal = makeIsoObject("misc_industrial_01_42", { "attachedN" }, 128, 128, "IsoObject")
        local floatingWallSign = makeIsoObject("industry_01_14", {}, 50, 53, "IsoObject", { offX = 11, offY = 76, origW = 128, origH = 256 })
        local partialCornerBlend = makeIsoObject("blends_street_01_97", { "solidfloor" }, 126, 36, "IsoObject", { offX = 0, offY = 192, origW = 128, origH = 256 })
        local cutoutCornerBlend = makeIsoObject("blends_street_01_2", { "solidfloor" }, 126, 64, "IsoObject", { offX = 0, offY = 192, origW = 128, origH = 256 })
        local weedClutter = makeIsoObject("e_newgrass_1_2", { "vegitation" }, 64, 64, "IsoObject")
        local zombieTransient = makeIsoObject("zombie_body_sprite", { "vegitation" }, 64, 128, "Zombie")

        local subRoom = { getName = function() return "substation_main" end }
        local otherRoom = { getName = function() return "bathroom" end }
        local subFloor = makeIsoObject("floors_concrete_01", { "solidfloor" }, 126, 64, "IsoObject", { offX = 0, offY = 192, origW = 128, origH = 256 })
        -- Real Tiles2x geometry: ox=0, tw=66 -> WallW (left half!) even if flagged WallN
        local realWallW = makeIsoObject("walls_commercial_01_0", { "WallN" }, 66, 227, "IsoObject", { offX = 0, offY = 0, origW = 128, origH = 256 })
        local cornerWallNW = makeIsoObject("walls_corner_nw_0", { "WallNW" }, 128, 256, "IsoObject", { offX = 0, offY = 0, origW = 128, origH = 256 })
        local subWindow = makeIsoObject("fixtures_windows_01_8", { "windowW" }, 39, 94, "IsoObject", { offX = 14, offY = 53, origW = 128, origH = 256 })
        local subDoor = makeIsoObject("fixtures_doors_01_1", { "doorN" }, 50, 179, "IsoObject", { offX = 68, offY = 44, origW = 128, origH = 256 })
        local subCabinet = makeIsoObject("industrial_cabinet_01", {}, 63, 128, "IsoObject", { offX = 33, offY = 112, origW = 128, origH = 256 })
        local halfTreadmill = makeIsoObject("recreational_sports_01_4", {}, 70, 96, "IsoObject", { offX = 28, offY = 144, origW = 128, origH = 256 })
        halfTreadmill:getSprite().getSpriteGrid = function()
            return { getWidth = function() return 2 end, getHeight = function() return 1 end, getSpriteCount = function() return 2 end }
        end
        local garageWallCutout = makeIsoObject("walls_garage_01_0", { "WallN" }, 66, 226, "IsoObject", { offX = 0, offY = 0, origW = 128, origH = 256 })
        local outdoorCrate = makeIsoObject("carpentry_01_16", {}, 110, 123, "IsoObject", { offX = 8, offY = 131, origW = 128, origH = 256 })
        local chainFence = makeIsoObject("fencing_01_56", {}, 66, 200, "IsoObject", { offX = 58, offY = 26, origW = 128, origH = 256 })
        local fenceGate = makeIsoObject("fixtures_doors_fences_01_4", { "doorN" }, 50, 179, "IsoObject", { offX = 68, offY = 44, origW = 128, origH = 256 })
        local waterTile = makeIsoObject("blends_natural_02_0", { "solidfloor", "water" }, 126, 64, "IsoObject", { offX = 0, offY = 192, origW = 128, origH = 256 })
        local bathroomWall = makeIsoObject("walls_interior_bathroom_0", { "WallW" }, 66, 226, "IsoObject", { offX = 0, offY = 0, origW = 128, origH = 256 })

        squaresByKey[sqKey(100, 200, 0)] = makeSquare({
            x = 100, y = 200, z = 0, outside = true, light = { r = 0.80, g = 0.78, b = 0.76 },
            floor = partialCornerBlend, objects = { cutoutCornerBlend, roadFloor, attachedDecal, floatingWallSign, weedClutter, zombieTransient, outdoorCrate, chainFence, fenceGate },
        })
        squaresByKey[sqKey(101, 198, 0)] = makeSquare({
            x = 101, y = 198, z = 0, outside = true, floor = grassFloor, wallN = extWallN, tree = oakTree,
        })
        -- Indoor room sitting right beside outdoor anchor (x=100, y=197): exterior wall MAY be read, indoor cabinet MUST NOT bleed!
        squaresByKey[sqKey(100, 197, 0)] = makeSquare({
            x = 100, y = 197, z = 0, outside = false, room = subRoom,
            floor = subFloor, wallW = realWallW, objects = { subWindow, subDoor, subCabinet },
        })

        -- Outdoor shoreline square at (150, 200, 0)
        squaresByKey[sqKey(150, 200, 0)] = makeSquare({ x = 150, y = 200, z = 0, outside = true, floor = grassFloor })
        squaresByKey[sqKey(150, 198, 0)] = makeSquare({ x = 150, y = 198, z = 0, outside = true, floor = waterTile })

        -- Indoor substation at (120, 200, 0)
        squaresByKey[sqKey(120, 200, 0)] = makeSquare({
            x = 120, y = 200, z = 0, outside = false, room = subRoom, light = { r = 0.0, g = 0.0, b = 0.0 },
            floor = subFloor, wallW = realWallW, objects = { subFloor, realWallW, cornerWallNW, garageWallCutout, subWindow, subDoor, subCabinet, halfTreadmill },
        })
        squaresByKey[sqKey(119, 200, 0)] = makeSquare({
            x = 119, y = 200, z = 0, outside = false, room = otherRoom, wallW = bathroomWall, objects = { bathroomWall },
        })
        squaresByKey[sqKey(130, 200, 0)] = makeSquare({ x = 130, y = 200, z = 0, outside = true, floor = grassFloor })

        local Environment = require("PsychopatzCore/World/PsychopatzEnvironment")
        Environment.Invalidate()
        local Settings = require("PsychopatzCore/UI/Conversation/PsychopatzConversationSettings")
        local Backgrounds = require("PsychopatzCore/UI/Conversation/PsychopatzConversationBackgrounds")
        local Sampler = require("PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop_Sampler")
        local Backdrop = require("PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop")

        Settings.SetStaticBackdropMode(false, false)
        T.equal(PsychopatzCore.InGameSettings.definitions.PsychopatzConversation.window.scrollableSections, true, "scrollableSections enabled")

        -- 1. Outdoor street: strict isolation, zero duplication, coherent road+verge corridor, locked squad anchor
        local squadState = Backdrop.NewState()
        Backdrop.Configure(squadState, { backgroundID = "auto", lockAnchor = true, halfU = Backdrop.STAGE_HALF_U, halfV = Backdrop.STAGE_HALF_V })
        Backdrop.Refresh(squadState, { mode = "nearby", sceneMode = "squad" }, true)
        T.equal(squadState.snapshot.role, "street", "classifies paved outdoor scene with walls as street")
        T.equal(squadState.hasLockedSnapshot, true, "squad locks anchor snapshot")
        T.equal(#squadState.snapshot.props, 1, "outdoor keeps outdoor crate prop (no indoor cabinet bleed)")
        T.equal(squadState.snapshot.props[1].key, "carpentry_01_16", "outdoor prop is strictly the outdoor crate")
        T.equal(#squadState.snapshot.exteriorWalls, 1, "reads adjacent building exterior wall shell")
        T.equal(#squadState.snapshot.exteriorWindows, 1, "reads adjacent building exterior window")
        T.equal(#squadState.snapshot.exteriorDoors, 1, "reads adjacent building exterior door (gate excluded)")
        T.equal(#squadState.snapshot.fences, 2, "collects chainlink fence and routes fence gate into fences")
        T.equal(squadState.snapshot.fences[1].kind, "chainlink", "classifies fencing_01_56 as chainlink")
        T.equal(#squadState.snapshot.foliage, 1, "separates grass tufts into foliage bucket (not trees or props)")
        T.equal(recordedDirs["floors_exterior_street_01_16"].dir, "S", "passes obj:getDir() for floor")
        T.equal(recordedDirs["e_americanholly_1_0"].dir, "E", "passes obj:getDir() for tree")
        -- Verify wall-to-wall horizon-to-foreground road+verge corridor (19x9 = 171 quads, center=road, edges=grass)
        local fq, fs = squadState.snapshot.floorQuads, Sampler.FLOOR_QUAD_STRIDE
        T.equal(squadState.snapshot.floorQuadCount, 171, "builds full 19x9 wall-to-wall floor corridor")
        T.equal(fq[1]:getName(), "blends_natural_01_0", "outer shoulder uses grass verge")
        T.equal(fq[9 * fs + 1]:getName(), "floors_exterior_street_01_16", "center lane uses primary road floor")

        local panel = makeMockPanel()
        Backdrop.Draw(panel, squadState, 0, 0, 1050, 280, 1.0, { bottomOffset = 74, paused = true })
        -- Verify resized draw calls stay valid across wide & compact dimensions
        local widePanel, compactPanel = makeMockPanel(), makeMockPanel()
        Backdrop.Draw(widePanel, squadState, 0, 0, 1280, 360, 1.0, { bottomOffset = 74, paused = true })
        Backdrop.Draw(compactPanel, squadState, 0, 0, 640, 200, 1.0, { bottomOffset = 74, paused = true })
        T.truthy(#widePanel.calls.quads > 0 and #compactPanel.calls.quads > 0, "resized wide and compact views render floor & walls")
        T.equal(countTex(panel, "e_americanholly_1_0"), 1, "draws unique oak tree EXACTLY ONCE (no cloning!)")
        T.equal(countTex(panel, "carpentry_01_16"), 1, "draws outdoor crate alongside tree (no elseif suppression)")
        T.equal(countTex(panel, "e_newgrass_1_2"), 1, "draws low grass tuft in foliage layer")
        T.truthy(findQuad(panel, "walls_commercial_01_0") ~= nil, "draws adjacent exterior building facade outdoors")
        T.truthy(findQuad(panel, "fixtures_windows_01_8") ~= nil, "draws exterior window on building facade")
        T.truthy(findQuad(panel, "fixtures_doors_01_1") ~= nil, "draws exterior door on building facade")
        T.equal(countTex(panel, "industrial_cabinet_01"), 0, "never draws indoor cabinet outdoors")
        T.equal(countTex(panel, "misc_industrial_01_42"), 0, "excludes attachedN wall decals/signs")
        T.equal(countTex(panel, "industry_01_14"), 0, "excludes floating wall-mounted sign via oy+th/oh geometry")
        T.equal(squadState.snapshot.floors[1].key, "floors_exterior_street_01_16", "rejects partial/cutout blends_street tiles in favor of solid floors_*")
        T.equal(countTex(panel, "zombie_body_sprite"), 0, "excludes transient zombies")

        -- 1b. Outdoor shoreline: detects water without replacing dry anchor floor
        local shoreState = Backdrop.NewState()
        local shoreAnchor = { getCurrentSquare = function() return squaresByKey[sqKey(150, 200, 0)] end, getCell = function() return cell end }
        Backdrop.Configure(shoreState, { backgroundID = "auto", anchor = shoreAnchor, lockAnchor = true })
        Backdrop.Refresh(shoreState, { mode = "nearby" }, true)
        T.equal(shoreState.snapshot.hasWater, true, "detects nearby water tile")
        T.equal(shoreState.snapshot.role, "shoreline", "classifies waterside open area as shoreline")
        T.equal(shoreState.snapshot.floors[1].key, "blends_natural_01_0", "keeps dry grass as walkable anchor floor")

        -- Moving player 30 tiles MUST NOT re-sample locked squad backdrop
        playerPos.x = 130
        fakeNowMs = fakeNowMs + 3000
        local qBefore = gridQueries
        Backdrop.Refresh(squadState, { mode = "nearby", sceneMode = "squad" }, false)
        T.equal(gridQueries, qBefore, "locked squad performs zero grid queries on player move")
        T.equal(squadState.snapshot.anchorX, 100, "locked squad stays at trigger coordinates")

        -- Zero per-frame allocations
        local noopPanel = { drawRect = function() end, drawTextureAllPoint = function() end, drawTextureScaled = function() end, setStencilRect = function() end, clearStencilRect = function() end }
        local opts = { panX = 12, bottomOffset = 74, paused = true }
        collectgarbage("collect")
        collectgarbage("stop")
        local memBefore = 0
        for i = 1, 201 do
            Backdrop.Draw(noopPanel, squadState, 0, 0, 1050, 280, 1.0, opts)
            if i == 1 then memBefore = collectgarbage("count") end
        end
        local memAfter = collectgarbage("count")
        collectgarbage("restart")
        T.equal(memAfter - memBefore, 0, "Backdrop.Draw allocates zero bytes across 200 frames")

        -- 2. Live indoor utility room: infers WallW from ox, rejects WallNW, deduplicates cabinet, tracks NPC
        local liveState = Backdrop.NewState()
        Backdrop.Configure(liveState, { backgroundID = "auto", anchor = liveNpc, lockAnchor = false })
        Backdrop.Refresh(liveState, { mode = "nearby", character = liveNpc }, true)
        T.equal(liveState.snapshot.anchorX, 120, "live NPC tracks NPC tile, not player")
        T.equal(liveState.snapshot.role, "utility", "classifies substation as utility")
        T.equal(liveState.snapshot.lightR, 0.42, "pitch-black lightInfo lifted to readable night floor")
        T.equal(#liveState.snapshot.walls, 1, "rejects WallNW corner sprite; keeps single clean wall")
        T.equal(#liveState.snapshot.windows, 1, "splits window into windows list")
        T.equal(#liveState.snapshot.doors, 1, "splits door into doors list")
        T.equal(liveState.snapshot.walls[1].isNorth, false, "infers WallW from real packed ox=0 geometry")
        local indoorPanel = makeMockPanel()
        Backdrop.Draw(indoorPanel, liveState, 0, 0, 1050, 280, 1.0, { bottomOffset = 74, paused = true })
        T.truthy(findQuad(indoorPanel, "walls_commercial_01_0") ~= nil, "renders 4 flat un-sheared wall panels")
        T.truthy(findQuad(indoorPanel, "fixtures_windows_01_8") ~= nil, "renders mid-wall window")
        T.truthy(findQuad(indoorPanel, "fixtures_doors_01_1") ~= nil, "renders baseboard-flush door")
        T.equal(findQuad(indoorPanel, "walls_corner_nw_0"), nil, "never draws skewed WallNW corner sprite")
        T.equal(findQuad(indoorPanel, "walls_garage_01_0"), nil, "excludes garage/cutout wall from solid back-wall panels")
        T.equal(findQuad(indoorPanel, "walls_interior_bathroom_0"), nil, "excludes adjacent room")
        T.equal(countTex(indoorPanel, "industrial_cabinet_01"), 1, "renders unique cabinet EXACTLY ONCE")
        T.equal(countTex(indoorPanel, "recreational_sports_01_4"), 0, "excludes multi-tile SpriteGrid halves (treadmill/sofa)")

        playerPos.x = 100; fakeNowMs = fakeNowMs + 3000
        Backdrop.Refresh(liveState, { mode = "nearby", character = liveNpc }, false)
        T.equal(liveState.snapshot.anchorX, 120, "player move does not move live NPC backdrop")
        npcPos.x = 130; fakeNowMs = fakeNowMs + 3000
        Backdrop.Refresh(liveState, { mode = "nearby", character = liveNpc }, false)
        T.equal(liveState.snapshot.anchorX, 130, "NPC move >= 3 tiles updates live backdrop")

        -- 3. Performance Mode, radio remote, custom registered backdrop, cached getTexture
        Settings.SetStaticBackdropMode(true, false); fakeNowMs = fakeNowMs + 100
        local qPerf = gridQueries
        Backdrop.Refresh(squadState, { mode = "nearby" }, false)
        T.equal(squadState.resolvedMode, "static", "Performance Mode switches immediately")
        T.equal(gridQueries, qPerf, "Performance Mode performs zero grid queries")
        Settings.SetStaticBackdropMode(false, false); fakeNowMs = fakeNowMs + 100
        Backdrop.Refresh(squadState, { mode = "nearby" }, false)
        T.equal(squadState.resolvedMode, "environment", "disabling Performance Mode restores stage")

        local radioState = Backdrop.NewState(); local qRadio = gridQueries
        Backdrop.Refresh(radioState, { mode = "radio" }, true)
        T.equal(radioState.exposure, "remote", "radio resolves remote exposure")
        T.equal(gridQueries, qRadio, "radio skips world sampling")

        Backgrounds.Register("custom_bunker", { texture = "media/ui/custom_bunker.png", tint = { r = 0.8, g = 0.9, b = 0.85 } })
        local customState = Backdrop.NewState()
        Backdrop.Configure(customState, { backgroundID = "custom_bunker" })
        Backdrop.Refresh(customState, { mode = "nearby" }, true)
        T.equal(customState.resolvedMode, "static", "custom backdrop overrides live stage")
        local beforeRepeat = getTextureCalls
        Backdrop.Refresh(customState, { mode = "nearby" }, true)
        T.equal(getTextureCalls, beforeRepeat, "caches resolved static texture")
    end)
end)

return T.finish("social_conversation.conversation_backdrop_environment")
