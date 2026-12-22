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
        local modExtTile = makeIsoObject("mod_custom_shelf_ext_0", { "IsGridExtensionTile" }, 80, 128, "IsoObject", { offX = 24, offY = 112, origW = 128, origH = 256 })
        local function attachMeta(obj, meta)
            local pr = obj:getSprite():getProperties()
            pr.get = function(_, k) return meta[k] end
        end
        local modShelfA = makeIsoObject("mod_furniture_01_28", {}, 80, 128, "IsoObject", { offX = 24, offY = 112, origW = 128, origH = 256 })
        local modShelfB = makeIsoObject("mod_furniture_01_29", {}, 80, 128, "IsoObject", { offX = 24, offY = 112, origW = 128, origH = 256 })
        attachMeta(modShelfA, { GroupName = "Fancy", CustomName = "Bookcase", Facing = "S" })
        attachMeta(modShelfB, { GroupName = "Fancy", CustomName = "Bookcase", Facing = "S" })
        local chairA = makeIsoObject("furniture_seating_01_4", {}, 64, 110, "IsoObject", { offX = 32, offY = 136, origW = 128, origH = 256 })
        local chairB = makeIsoObject("furniture_seating_01_4", {}, 64, 110, "IsoObject", { offX = 32, offY = 136, origW = 128, origH = 256 })
        attachMeta(chairA, { GroupName = "Oak", CustomName = "Chair", Facing = "S" })
        attachMeta(chairB, { GroupName = "Oak", CustomName = "Chair", Facing = "S" })
        local garageWallCutout = makeIsoObject("walls_garage_01_0", { "WallN" }, 66, 226, "IsoObject", { offX = 0, offY = 0, origW = 128, origH = 256 })
        local outdoorCrate = makeIsoObject("carpentry_01_16", {}, 110, 123, "IsoObject", { offX = 8, offY = 131, origW = 128, origH = 256 })
        local chainFence = makeIsoObject("fencing_01_24", {}, 66, 129, "IsoObject", { offX = 58, offY = 96, origW = 128, origH = 256 })
        local streetLamp = makeIsoObject("lighting_outdoor_01_8", {}, 36, 196, "IsoObject", { offX = 46, offY = 36, origW = 128, origH = 256 })
        local curbTube = makeIsoObject("street_decoration_01_32", {}, 84, 42, "IsoObject", { offX = 22, offY = 192, origW = 128, origH = 256 })
        local boulderObj = makeIsoObject("boulders_0", {}, 72, 60, "IsoObject", { offX = 28, offY = 186, origW = 128, origH = 256 })
        local counterObj = makeIsoObject("fixtures_counters_01_0", {}, 80, 96, "IsoObject", { offX = 24, offY = 152, origW = 128, origH = 256 })
        local counterOverlay = makeIsoObject("fixtures_overlay_counters_01_0", {}, 80, 64, "IsoObject", { offX = 24, offY = 160, origW = 128, origH = 256 })
        local stairsSlice = makeIsoObject("fixtures_stairs_01_0", {}, 128, 148, "Stairs", { offX = 0, offY = 107, origW = 128, origH = 256 })
        local wallPainting = makeIsoObject("walls_decoration_02_0", { "attachedN", "WallOverlay" }, 29, 58, "IsoObject", { offX = 94, offY = 30, origW = 128, origH = 256 })
        local wallPaintingOn = makeIsoObject("walls_decoration_01_on_0", { "attachedN", "WallOverlay" }, 29, 58, "IsoObject", { offX = 94, offY = 30, origW = 128, origH = 256 })
        local scatterLeaves = makeIsoObject("f_bushes_1_60", { "vegitation" }, 93, 91, "IsoObject", { offX = 13, offY = 124, origW = 128, origH = 256 })
        local fenceGate = makeIsoObject("fixtures_doors_fences_01_4", { "doorN" }, 50, 179, "IsoObject", { offX = 68, offY = 44, origW = 128, origH = 256 })
        local hedgeTile = makeIsoObject("f_bushes_2_4", { "vegitation" }, 108, 122, "IsoObject", { offX = 5, offY = 126, origW = 128, origH = 256 })
        local waterTile = makeIsoObject("blends_natural_02_0", { "solidfloor", "water" }, 126, 64, "IsoObject", { offX = 0, offY = 192, origW = 128, origH = 256 })
        local bathroomWall = makeIsoObject("walls_interior_bathroom_0", { "WallW" }, 66, 226, "IsoObject", { offX = 0, offY = 0, origW = 128, origH = 256 })

        squaresByKey[sqKey(100, 200, 0)] = makeSquare({
            x = 100, y = 200, z = 0, outside = true, light = { r = 0.80, g = 0.78, b = 0.76 },
            floor = partialCornerBlend, objects = { cutoutCornerBlend, roadFloor, attachedDecal, floatingWallSign, weedClutter, zombieTransient, outdoorCrate, chainFence, fenceGate, hedgeTile, streetLamp },
        })
        squaresByKey[sqKey(101, 198, 0)] = makeSquare({
            x = 101, y = 198, z = 0, outside = true, floor = grassFloor, wallN = extWallN, tree = oakTree, objects = { curbTube, boulderObj, scatterLeaves },
        })
        -- Indoor room sitting right beside outdoor anchor (x=100, y=197): exterior wall MAY be read, indoor cabinet MUST NOT bleed!
        squaresByKey[sqKey(100, 197, 0)] = makeSquare({
            x = 100, y = 197, z = 0, outside = false, room = subRoom,
            floor = subFloor, wallW = realWallW, objects = { subWindow, subDoor, subCabinet },
        })

        -- Outdoor shoreline square at (150, 200, 0)
        squaresByKey[sqKey(150, 200, 0)] = makeSquare({ x = 150, y = 200, z = 0, outside = true, floor = grassFloor })
        squaresByKey[sqKey(150, 198, 0)] = makeSquare({ x = 150, y = 198, z = 0, outside = true, floor = waterTile })

        -- Indoor substation at (120, 200, 0) + adjacent square (121, 200, 0) holding un-gridded sibling shelf & identical chair
        squaresByKey[sqKey(120, 200, 0)] = makeSquare({
            x = 120, y = 200, z = 0, outside = false, room = subRoom, light = { r = 0.0, g = 0.0, b = 0.0 },
            floor = subFloor, wallW = realWallW, objects = { subFloor, realWallW, cornerWallNW, garageWallCutout, subWindow, subDoor, subCabinet, halfTreadmill, modExtTile, modShelfA, chairA, counterObj },
        })
        squaresByKey[sqKey(121, 200, 0)] = makeSquare({
            x = 121, y = 200, z = 0, outside = false, room = subRoom, floor = subFloor, objects = { modShelfB, chairB, counterOverlay, stairsSlice, wallPainting, wallPaintingOn },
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
        T.equal(squadState.snapshot.fences[1].kind, "chainlink", "classifies fencing_01_24 as chainlink")
        T.equal(squadState.snapshot.fences[1].isGate, false, "prefers solid fence panel over gate in slot 1")
        T.truthy(squadState.snapshot.fences[1].heightRatio > 0.40 and squadState.snapshot.fences[1].heightRatio < 0.65, "computes low height ratio dynamically from fencing_01_24 (h=129)")
        -- Verify fixtures_doors_fences_01_16 ALONE (exact user screenshot case) is chainlink, NOT wood!
        local gateOnlyObj = makeIsoObject("fixtures_doors_fences_01_16", { "doorN" }, 64, 123, "Door", { offX = 60, offY = 103, origW = 128, origH = 256 })
        squaresByKey[sqKey(170, 200, 0)] = makeSquare({ x = 170, y = 200, z = 0, outside = true, floor = grassFloor, objects = { gateOnlyObj, hedgeTile } })
        local gateOnlySnap = Sampler.SamplePatch(squaresByKey[sqKey(170, 200, 0)], cell, 3, 3, 180, nil, false)
        T.equal(gateOnlySnap.fences[1].kind, "chainlink", "classifies fixtures_doors_fences_01_16 gate as chainlink (never wood)")
        -- Verify tall chainlink > low chainlink dynamically, plus security/mesh/balustrade/sandbag/white_wood/snowy hedge
        local tallChain = makeIsoObject("fencing_01_56", {}, 66, 200, "IsoObject", { offX = 58, offY = 26, origW = 128, origH = 256 })
        squaresByKey[sqKey(172, 200, 0)] = makeSquare({ x = 172, y = 200, z = 0, outside = true, floor = grassFloor, objects = { gateOnlyObj, tallChain } })
        local tallSnap = Sampler.SamplePatch(squaresByKey[sqKey(172, 200, 0)], cell, 3, 3, 180, nil, false)
        T.equal(tallSnap.fences[1].isGate, false, "solid tall chainlink panel overrides gate in slot 1")
        T.truthy(tallSnap.fences[1].heightRatio > gateOnlySnap.fences[1].heightRatio + 0.25, "tall chainlink heightRatio exceeds low chainlink dynamically")
        local snowHedge = makeIsoObject("f_bushes_2_14", { "vegitation" }, 108, 124, "IsoObject", { offX = 5, offY = 126, origW = 128, origH = 256 })
        local balFence = makeIsoObject("fencing_01_104", {}, 81, 111, "IsoObject", { offX = 24, offY = 121, origW = 128, origH = 256 })
        squaresByKey[sqKey(174, 200, 0)] = makeSquare({ x = 174, y = 200, z = 0, outside = true, floor = grassFloor, objects = { balFence, snowHedge } })
        local balSnap = Sampler.SamplePatch(squaresByKey[sqKey(174, 200, 0)], cell, 3, 3, 180, nil, false)
        T.equal(balSnap.fences[1].kind, "balustrade", "classifies fencing_01_104 as balustrade")
        T.equal(balSnap.hedgeSnow, true, "detects snowy hedge f_bushes_2_14")
        local secFence = makeIsoObject("fencing_01_48", {}, 94, 231, "IsoObject", { offX = 16, offY = 2, origW = 128, origH = 256 })
        local meshBarbed = makeIsoObject("fencing_01_88", {}, 73, 191, "IsoObject", { offX = 28, offY = 21, origW = 128, origH = 256 })
        local ranchFence = makeIsoObject("fencing_01_16", {}, 64, 94, "IsoObject", { offX = 60, offY = 118, origW = 128, origH = 256 })
        local whiteGate = makeIsoObject("fixtures_doors_fences_01_8", { "doorN" }, 66, 105, "Door", { offX = 60, offY = 122, origW = 128, origH = 256 })
        squaresByKey[sqKey(176, 200, 0)] = makeSquare({ x = 176, y = 200, z = 0, outside = true, floor = grassFloor, objects = { secFence } })
        squaresByKey[sqKey(186, 200, 0)] = makeSquare({ x = 186, y = 200, z = 0, outside = true, floor = grassFloor, objects = { whiteGate } })
        squaresByKey[sqKey(196, 200, 0)] = makeSquare({ x = 196, y = 200, z = 0, outside = true, floor = grassFloor, objects = { meshBarbed } })
        squaresByKey[sqKey(206, 200, 0)] = makeSquare({ x = 206, y = 200, z = 0, outside = true, floor = grassFloor, objects = { ranchFence } })
        T.equal(Sampler.SamplePatch(squaresByKey[sqKey(176, 200, 0)], cell, 3, 3, 180, nil, false).fences[1].kind, "security", "classifies fencing_01_48 as barbed security fence")
        T.equal(Sampler.SamplePatch(squaresByKey[sqKey(186, 200, 0)], cell, 3, 3, 180, nil, false).fences[1].kind, "white_wood", "classifies fixtures_doors_fences_01_8 as white_wood")
        T.equal(Sampler.SamplePatch(squaresByKey[sqKey(196, 200, 0)], cell, 3, 3, 180, nil, false).fences[1].kind, "mesh_barbed", "accepts north-edge mesh_barbed fence (bot/oh=0.828)")
        T.equal(Sampler.SamplePatch(squaresByKey[sqKey(206, 200, 0)], cell, 3, 3, 180, nil, false).fences[1].kind, "ranch", "accepts north-edge low ranch fence (bot/oh=0.828)")
        -- Verify vegetation_ornamental_01_4 (flagless box hedge cube!) flattens into hedge layer (never isolated prop/foliage).
        local voHedgeLow = makeIsoObject("vegetation_ornamental_01_4", {}, 108, 124, "IsoObject", { offX = 8, offY = 124, origW = 128, origH = 256 })
        local voGnome = makeIsoObject("vegetation_ornamental_01_48", {}, 54, 92, "IsoObject", { offX = 36, offY = 156, origW = 128, origH = 256 })
        local scatterDecal = makeIsoObject("f_bushes_1_40", { "vegitation" }, 76, 62, "IsoObject", { offX = 24, offY = 160, origW = 128, origH = 256 })
        squaresByKey[sqKey(220, 200, 0)] = makeSquare({ x = 220, y = 200, z = 0, outside = true, floor = grassFloor, objects = { voHedgeLow, voGnome, scatterDecal } })
        local voSnap = Sampler.SamplePatch(squaresByKey[sqKey(220, 200, 0)], cell, 3, 3, 180, nil, false)
        T.equal(voSnap.hasHedge, true, "routes flagless vegetation_ornamental_01_4 hedge cube into flat hedge border")
        T.equal(#voSnap.foliage, 0, "keeps ornamental hedge and f_bushes_1_40 leaf scatter out of foliage")
        T.equal(#voSnap.props, 1, "keeps garden gnome prop while excluding hedge cube from props")
        T.equal(voSnap.props[1].key, "vegetation_ornamental_01_48", "garden gnome stays a grounded prop")
        T.equal(#squadState.snapshot.poles, 1, "classifies tall streetlamp into poles list")
        T.equal(squadState.snapshot.poles[1].kind, "lamp", "marks lighting_outdoor_01_8 as lamp")
        T.equal(#squadState.snapshot.groundDecor, 2, "routes curb tube and boulder into low groundDecor")
        T.equal(squadState.snapshot.hasHedge, true, "detects trimmed box hedge (f_bushes_2_4) as continuous border")
        T.equal(#squadState.snapshot.foliage, 1, "keeps hedge and scattered leaves out of foliage bucket")
        T.equal(recordedDirs["floors_exterior_street_01_16"].dir, "S", "passes obj:getDir() for floor")
        T.equal(recordedDirs["e_americanholly_1_0"].dir, "E", "passes obj:getDir() for tree")
        -- Verify wall-to-wall horizon-to-foreground road+verge corridor (19x12 = 228 quads, center=road, edges=grass)
        local fq, fs = squadState.snapshot.floorQuads, Sampler.FLOOR_QUAD_STRIDE
        T.equal(squadState.snapshot.floorQuadCount, 228, "builds full 19x12 wall-to-wall floor corridor")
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
        T.equal(squadState.snapshot.props[1].heroKind, "crate", "classifies wooden crate as flat 2D hero prop")
        T.equal(countTex(panel, "carpentry_01_16"), 0, "replaces diamond-tilted crate sprite with straight 2D front elevation")
        T.equal(countTex(panel, "e_newgrass_1_2"), 1, "draws low grass tuft in foliage layer")
        T.truthy(findQuad(panel, "walls_commercial_01_0") ~= nil, "draws adjacent exterior building facade outdoors")
        T.equal(#squadState.snapshot.exteriorWindows, 1, "samples exterior window on building facade")
        T.equal(#squadState.snapshot.exteriorDoors, 1, "samples exterior door on building facade")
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
        -- Verify pier/dock surrounded by water on both sides spans full horizon (waterSide == 0)
        squaresByKey[sqKey(149, 199, 0)] = makeSquare({ x = 149, y = 199, z = 0, outside = true, floor = waterTile })
        squaresByKey[sqKey(151, 199, 0)] = makeSquare({ x = 151, y = 199, z = 0, outside = true, floor = waterTile })
        squaresByKey[sqKey(152, 201, 0)] = makeSquare({ x = 152, y = 201, z = 0, outside = true, floor = waterTile })
        squaresByKey[sqKey(148, 201, 0)] = makeSquare({ x = 148, y = 201, z = 0, outside = true, floor = waterTile })
        local pierSnap = Sampler.SamplePatch(squaresByKey[sqKey(150, 200, 0)], cell, 3, 3, 180, nil, false)
        T.equal(pierSnap.waterSide, 0, "balanced pier water spans smoothly edge-to-edge (no rigid vertical cut)")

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
        T.equal(findQuad(indoorPanel, "fixtures_windows_01_8"), nil, "draws straight aligned window frame+skybox (no skewed/detached quad)")
        T.equal(findQuad(indoorPanel, "fixtures_doors_01_1"), nil, "draws straight baseboard-flush door (no skewed/open-angle quad)")
        T.truthy(#indoorPanel.calls.rects >= 20, "renders crisp straight architectural door, window frame, skybox & mullions")
        -- Also verify IsoDoor/IsoWindow objects WITHOUT property flags are detected cleanly.
        local flaglessDoor = makeIsoObject("custom_mod_door_0", {}, 50, 179, "Door", { offX = 68, offY = 44, origW = 128, origH = 256 })
        local flaglessWin = makeIsoObject("custom_mod_window_0", {}, 39, 94, "Window", { offX = 14, offY = 53, origW = 128, origH = 256 })
        squaresByKey[sqKey(122, 200, 0)] = makeSquare({ x = 122, y = 200, z = 0, outside = false, room = subRoom, floor = subFloor, objects = { flaglessDoor, flaglessWin } })
        local flaglessSnap = Sampler.SamplePatch(squaresByKey[sqKey(122, 200, 0)], cell, 3, 3, 180, nil, false)
        local foundFlaglessDoor, foundFlaglessWin = false, false
        for i = 1, #flaglessSnap.doors do if flaglessSnap.doors[i].key == "custom_mod_door_0" then foundFlaglessDoor = true end end
        for i = 1, #flaglessSnap.windows do if flaglessSnap.windows[i].key == "custom_mod_window_0" then foundFlaglessWin = true end end
        T.equal(foundFlaglessDoor, true, "detects IsoDoor via objectName even without doorN/W flag")
        T.equal(foundFlaglessWin, true, "detects IsoWindow via objectName even without windowN/W flag")
        T.equal(findQuad(indoorPanel, "walls_corner_nw_0"), nil, "never draws skewed WallNW corner sprite")
        T.equal(findQuad(indoorPanel, "walls_garage_01_0"), nil, "excludes garage/cutout wall from solid back-wall panels")
        T.equal(findQuad(indoorPanel, "walls_interior_bathroom_0"), nil, "excludes adjacent room")
        T.equal(countTex(indoorPanel, "industrial_cabinet_01"), 0, "replaces diamond-tilted cabinet sprite with straight 2D front elevation")
        local foundCabHero = false
        for i = 1, #liveState.snapshot.props do if liveState.snapshot.props[i].heroKind == "cabinet" then foundCabHero = true end end
        T.equal(foundCabHero, true, "classifies industrial_cabinet_01 as flat 2D cabinet elevation")
        T.equal(countTex(indoorPanel, "recreational_sports_01_4"), 0, "excludes multi-tile SpriteGrid halves (treadmill/sofa)")
        T.equal(countTex(indoorPanel, "mod_custom_shelf_ext_0"), 0, "excludes modded IsGridExtensionTile parts")
        T.equal(countTex(indoorPanel, "mod_furniture_01_28"), 0, "excludes un-gridded sequential sibling shelf half A")
        T.equal(countTex(indoorPanel, "mod_furniture_01_29"), 0, "excludes un-gridded sequential sibling shelf half B")
        T.equal(countTex(indoorPanel, "furniture_seating_01_4"), 1, "keeps identical standalone chairs (same sprite index)")
        T.equal(liveState.snapshot.hasCounter, true, "detects fixtures_counters_01_* as continuous back-wall counter")
        T.equal(liveState.snapshot.hasStairs, true, "detects fixtures_stairs_01_0 as grounded staircase")
        T.equal(countTex(indoorPanel, "fixtures_stairs_01_0"), 0, "keeps stair slice out of floating wing props")
        T.equal(#liveState.snapshot.wallArt, 1, "captures real walls_decoration_* indoor painting before overlay exclusion")
        T.equal(liveState.snapshot.wallArt[1].key, "walls_decoration_02_0", "excludes walls_decoration_*_on_* variant")
        T.truthy(findQuad(indoorPanel, "walls_decoration_02_0") ~= nil, "un-shears isometric painting straight-on with drawTextureAllPoint")
        T.equal(countTex(indoorPanel, "walls_decoration_02_0"), 0, "does not draw skewed painting via drawTextureScaled")
        T.equal(countTex(indoorPanel, "fixtures_counters_01_0"), 0, "does not float isolated counter cube in wings")
        T.equal(countTex(indoorPanel, "fixtures_overlay_counters_01_0"), 0, "excludes counter overlay decals")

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

        -- 4. Modular split APIs: interior ambient glow detection, seasonal palette, debug snapshot dumper
        local Taxonomy = PsychopatzCore.Conversation.BackdropTaxonomy
        local Ext = PsychopatzCore.Conversation.BackdropExterior
        T.equal(Taxonomy.DetectInteriorLightSource("LightSwitch", "lighting_indoor_01_0"), "lamp", "detects indoor lamp light source")
        T.equal(Taxonomy.DetectInteriorLightSource("Fireplace", "appliances_cooking_01_0"), "fire", "detects indoor fireplace glow")
        T.equal(Taxonomy.DetectInteriorLightSource("Television", "appliances_television_01_0"), "tv", "detects indoor TV glow")
        local ar, ag = Ext.SeasonFoliageRGB("Autumn", 1, 1, 1, false)
        local spr, spg = Ext.SeasonFoliageRGB("Spring", 1, 1, 1, false)
        T.truthy(ar > ag, "autumn foliage shifts warm amber (r > g)")
        T.truthy(spg > spr, "spring foliage shifts vibrant green (g > r)")
        local dbg = Backdrop.FormatSnapshotDebug(squadState)
        T.truthy(type(dbg) == "string" and dbg:find("role=street", 1, true) ~= nil and dbg:find("fence=chainlink", 1, true) ~= nil, "FormatSnapshotDebug returns compact diagnostic line")
        -- 5. ComputeProportions, property-first Hoppable fence, live lit-state, RegisterRule
        local realTs, hr, elev, pl = Taxonomy.ComputeProportions(110, 123, 8, 131, 128, 256, false)
        T.equal(realTs, 2, "ComputeProportions derives realTs=2 from ow=128")
        T.truthy(hr > 0.44 and hr < 0.54, "subtracts iso top depth from crate height ratio")
        T.equal(pl, "ground", "marks grounded crate as ground placement")
        local _, _, elevWall, plWall = Taxonomy.ComputeProportions(50, 53, 11, 76, 128, 256, false)
        T.equal(plWall, "wall", "marks floating wall sign as wall placement")
        T.truthy(elevWall > 0.35, "computes positive wall elevation ratio")
        local hopPr = { has = function(_, f) return f == "HoppableN" end, get = function(_, k) if k == "Material" then return "Iron" end return nil end }
        T.equal(Taxonomy.IsFenceKey("mymod_custom_01_3", hopPr), true, "property-first HoppableN detects modded fence")
        T.equal(Taxonomy.ClassifyFenceStyle("mymod_custom_01_3", hopPr), "iron", "property-first Material classifies modded iron fence")
        local offLamp = { isActivated = function() return false end }
        local onLamp = { isActivated = function() return true end }
        T.equal(Taxonomy.DetectInteriorLightSource("LightSwitch", "lighting_indoor_01_0", offLamp), nil, "respects switched-off lamp state")
        T.equal(Taxonomy.DetectInteriorLightSource("LightSwitch", "lighting_indoor_01_0", onLamp), "lamp", "respects switched-on lamp state")
        Taxonomy.RegisterRule("hero", "custom_mod_crate", "crate")
        T.equal(Taxonomy.ClassifyHeroProp("custom_mod_crate_9", nil), "crate", "RegisterRule extends hero prop taxonomy")
        -- 6. New residential flat 2D elevations & shared floor depth projection curve
        T.equal(Taxonomy.ClassifyHeroProp("furniture_bedding_01_1", nil), "bed", "classifies bed as flat 2D elevation")
        T.equal(Taxonomy.ClassifyHeroProp("vegetation_ornamental_01_16", nil), nil, "excludes ornamental flowerbed from bed elevation")
        T.equal(Taxonomy.ClassifyHeroProp("mod_flowerbed_0", nil), nil, "excludes flowerbed substring from bed elevation")
        T.equal(Taxonomy.ClassifyHeroProp("fixtures_bathroom_01_0", nil), "toilet", "classifies toilet as flat 2D elevation")
        T.equal(Taxonomy.ClassifyHeroProp("fixtures_sinks_01_4", nil), "sink", "classifies sink as flat 2D elevation")
        T.equal(Taxonomy.ClassifyHeroProp("lighting_indoor_01_56", nil), "floor_lamp", "classifies real Build 42 indoor floor lamp as flat 2D elevation")
        T.equal(Taxonomy.ClassifyHeroProp("lighting_indoor_01_0", nil), nil, "excludes indoor wall switch from floor_lamp")
        T.equal(Taxonomy.ClassifyHeroProp("lighting_outdoor_01_8", nil), nil, "excludes outdoor lamp from indoor floor_lamp")
        local pSeam = Backdrop.GetFloorSeamY(squadState, 10, 960, 260, 74)
        local py0 = Backdrop.ProjectDepthY(squadState.layout, 10, 0.0)
        local pyMid = Backdrop.ProjectDepthY(squadState.layout, 10, 0.5)
        local py1 = Backdrop.ProjectDepthY(squadState.layout, 10, 1.0)
        T.truthy(py0 >= pSeam + 2 and py0 < pyMid and pyMid < py1 and py1 <= 10 + squadState.layout.playH - 2, "ProjectDepthY is monotonic within floor plane")
        -- 7. Complete 282-family vanilla catalog + multi-tile park bench/concrete bin recovery
        local Catalog = PsychopatzCore.Conversation.BackdropCatalog
        T.equal(Taxonomy.ClassifyHeroProp("trashcontainers_01_16", nil), "concrete_bin", "classifies concrete park trash bin")
        T.equal(Taxonomy.ClassifyHeroProp("trashcontainers_01_10", nil), "dumpster", "classifies dumpster")
        T.equal(Taxonomy.ClassifyHeroProp("street_decoration_01_8", nil), "concrete_bin", "classifies street concrete bin")
        T.equal(Taxonomy.ClassifyHeroProp("furniture_seating_outdoor_01_20", nil), "bench", "classifies park bench")
        T.equal(Taxonomy.IsPlanarSignKey("street_roadsigns_01_0"), true, "marks road signs as planar un-sheared")
        T.equal(Catalog.Lookup("object_snow_overlay_01_0"), "exclude", "excludes snow overlay decal")
        local benchGrid = { getWidth = function() return 2 end, getHeight = function() return 1 end }
        local benchObj1 = makeIsoObject("furniture_seating_outdoor_01_20", {}, 97, 72, "IsoObject", { offX = 15, offY = 178, origW = 128, origH = 256 })
        benchObj1:getSprite().getSpriteGrid = function() return benchGrid end
        local benchObj2 = makeIsoObject("furniture_seating_outdoor_01_21", {}, 99, 74, "IsoObject", { offX = 9, offY = 174, origW = 128, origH = 256 })
        benchObj2:getSprite().getSpriteGrid = function() return benchGrid end
        local binObj = makeIsoObject("trashcontainers_01_16", {}, 59, 88, "IsoObject", { offX = 34, offY = 151, origW = 128, origH = 256 })
        local parkFloor = makeIsoObject("floors_exterior_tilesandstone_01_0", { "solidfloor" }, 126, 64, "IsoObject", { offX = 0, offY = 192, origW = 128, origH = 256 })
        local parkSq1 = makeSquare({ x = 240, y = 200, z = 0, outside = true, floor = parkFloor, objects = { benchObj1, binObj } })
        local parkSq2 = makeSquare({ x = 241, y = 200, z = 0, outside = true, floor = parkFloor, objects = { benchObj2 } })
        squaresByKey[sqKey(240, 200, 0)] = parkSq1
        squaresByKey[sqKey(241, 200, 0)] = parkSq2
        local parkSnap = Sampler.SamplePatch(parkSq1, cell, 3, 3, 180, nil, false)
        local benchCount, binCount, benchSpan = 0, 0, 0
        for i = 1, #parkSnap.props do
            if parkSnap.props[i].heroKind == "bench" then benchCount = benchCount + 1; benchSpan = parkSnap.props[i].spanTiles end
            if parkSnap.props[i].heroKind == "concrete_bin" then binCount = binCount + 1 end
        end
        T.equal(benchCount, 1, "emits multi-tile SpriteGrid park bench ONCE (no drop, no duplicate)")
        T.equal(benchSpan, 2, "preserves logical spanTiles=2 width on park bench")
        T.equal(binCount, 1, "emits concrete outdoor trash bin as straight 2D concrete_bin")
        -- Exercise DrawForeground directly on a 2+ prop scene (catches lexical ordering bugs like ensureLayout!).
        local fgState = Backdrop.NewState()
        fgState.resolvedMode, fgState.snapshot = "environment", parkSnap
        local fgPanel = { rects = {}, drawRect = function(s) s.rects[#s.rects + 1] = true end }
        Backdrop.DrawForeground(fgPanel, fgState, 0, 0, 960, 260, 1.0, { bottomOffset = 74, panX = 0 })
        T.truthy(#fgPanel.rects > 0, "DrawForeground renders foreground corner prop cleanly without nil error")
        -- 8. Unified Schema, Roofing styles, vertical mount tiers & 2-story house probe
        local Schema = PsychopatzCore.Conversation.BackdropSchema
        local Roofing = PsychopatzCore.Conversation.BackdropRoofing
        local Mounts = PsychopatzCore.Conversation.BackdropPropsMounts
        T.equal(Schema.ClassifyTier(0.70, 96, 2), "HIGH_WALL_CAB", "routes elev>0.62 to HIGH_WALL_CAB")
        T.equal(Schema.ClassifyTier(0.48, 80, 2), "MID_WALL_MOUNT", "routes elev 0.36..0.62 to MID_WALL_MOUNT")
        T.equal(Schema.ClassifyTier(0.24, 60, 2), "SURFACE_TOP", "routes elev 0.14..0.36 to SURFACE_TOP")
        T.equal(Schema.ClassifyTier(0.05, 172, 2), "TALL_STANDING", "routes fridge-height ground sprite to TALL_STANDING")
        T.equal(Mounts.ClassifyMount("fixtures_counters_01_18", "HIGH_WALL_CAB"), "upper_cab", "classifies upper kitchen cabinet")
        T.equal(Mounts.ClassifyMount("appliances_cooking_01_69", "HIGH_WALL_CAB"), "range_hood", "classifies range hood")
        T.equal(Mounts.ClassifyMount("appliances_cooking_01_24", "SURFACE_TOP"), "microwave", "classifies countertop microwave")
        T.equal(Roofing.ClassifyArchType("garage warehouse", true, "walls_commercial_01_0"), "garage", "detects garage/warehouse archType")
        T.equal(Roofing.ClassifyArchType("livingroom kitchen", false, "walls_exterior_house_01_0"), "house", "detects residential house archType")
        local rStyle, rPal = Roofing.ClassifyRoofStyle("roofs_02_0", "house", false)
        T.equal(rStyle, "gable", "selects gable roof for house")
        T.equal(rPal, "brown", "selects brown shingle palette for roofs_02")
        local fStyle = Roofing.ClassifyRoofStyle("roofs_05_0", "commercial", false)
        T.equal(fStyle, "flat_parapet", "selects flat_parapet roof for commercial")
        -- 9. Dynamic Z-floor probe (skyscraper stories=6, elevated z=3, basement z=-1, power, parked vehicle)
        local SamplerWorld = PsychopatzCore.Conversation.BackdropSamplerWorld
        local skySnap = Sampler.NewSnapshot()
        local skyCell = {
            getMaxFloors = function() return 32 end,
            getGridSquare = function(_, x, y, z)
                if z >= 0 and z <= 5 then
                    return makeSquare({ x = x, y = y, z = z, outside = false, wallN = makeIsoObject("walls_commercial_01_0", { "WallN" }, 66, 227) })
                end
                return nil
            end,
        }
        SamplerWorld.ProbeBuildingProfile(skySnap, skyCell:getGridSquare(0, 0, 0), skyCell, 0, 0, 0)
        T.equal(skySnap.building.stories, 6, "probes 6-story skyscraper dynamically")
        T.equal(skySnap.building.hasRoofVisible, false, "hides cramped roof on towering skyscraper")
        local vehSq = makeSquare({ x = 5, y = 5, z = 0, outside = true })
        vehSq.getVehicleContainer = function() return { getScript = function() return { getName = function() return "StepVan" end } end } end
        SamplerWorld.SampleVehicle(skySnap, vehSq, -1)
        T.equal(skySnap.hasVehicle, true, "detects nearby parked vehicle")
        T.equal(skySnap.vehicleKind, "van", "classifies StepVan as van silhouette")
        local cR1, cG1 = PsychopatzCore.Conversation.BackdropCatalog.MaterialTint(nil, "furniture_seating_indoor_01_0")
        local cR2, cG2 = PsychopatzCore.Conversation.BackdropCatalog.MaterialTint(nil, "furniture_seating_indoor_01_4")
        T.truthy(cR1 ~= cR2 or cG1 ~= cG2, "applies distinct deterministic variant tint across sheet indices")
        -- 10. Garbage piles (FloorOverlay!), full foliage types & direct sq:getWindow(north) capture
        T.equal(Taxonomy.IsGroundDecorKey("d_trash_1_0"), "garbage", "classifies d_trash garbage pile as groundDecor garbage")
        T.equal(Taxonomy.IsGroundDecorKey("trash&junk_01_0"), "garbage", "classifies trash&junk pile as groundDecor garbage")
        T.equal(Taxonomy.IsFoliageKey("vegetation_indoor_01_0"), true, "recognizes indoor/potted vegetation")
        local garbObj = makeIsoObject("d_trash_1_0", { "FloorOverlay" }, 113, 39, "IsoObject", { offX = 6, offY = 198, origW = 128, origH = 256 })
        local bushOvObj = makeIsoObject("f_bushes_1_0", { "FloorOverlay" }, 40, 66, "IsoObject", { offX = 44, offY = 174, origW = 128, origH = 256 })
        local curbSq = makeSquare({ x = 260, y = 200, z = 0, outside = true, floor = parkFloor, objects = { garbObj, bushOvObj } })
        local garbSnap = Sampler.SamplePatch(curbSq, cell, 3, 3, 180, nil, false)
        T.truthy(#garbSnap.groundDecor >= 1 and garbSnap.groundDecor[1].kind == "garbage", "captures FloorOverlay garbage pile")
        T.truthy(#garbSnap.foliage >= 1, "captures FloorOverlay bush/foliage")
        local directWinObj = makeIsoObject("fixtures_windows_01_1", { "attachedN" }, 39, 93, "Window", { offX = 73, offY = 54, origW = 128, origH = 256 })
        local winRoomSq = makeSquare({ x = 270, y = 200, z = 0, outside = false, room = subRoom, floor = subFloor, objects = {} })
        winRoomSq.getWindow = function(s, arg)
            T.equal(arg, nil, "calls Build 42 IsoGridSquare:getWindow() with 0 args")
            return directWinObj
        end
        local winSnap = Sampler.SamplePatch(winRoomSq, cell, 3, 3, 180, nil, false)
        T.equal(#winSnap.windows, 1, "captures window via direct sq:getWindow() even with attachedN flag")
        -- 11. Reuses real Core electricity authority (VanillaEventObserver / WorldEventAdapter) + local generator fallback
        local Observer = require("PsychopatzCore/WorldEvents/PsychopatzVanillaEventObserver")
        local Adapter = require("PsychopatzCore/WorldEvents/PsychopatzPZWorldEventAdapter")
        Observer.SetUtilityState("electricity", { known = true, on = true, cutoffEmitted = false, changedAt = 0 })
        T.equal(SamplerWorld.ProbeElectricity(nil), true, "reuses real VanillaEventObserver cached electricity state")
        Observer.SetUtilityState("electricity", { known = true, on = false, cutoffEmitted = true, changedAt = 1 })
        local prevWorld, prevSb = _G.getWorld, _G.getSandboxOptions
        _G.getWorld = function() return { isHydroPowerOn = function() return false end } end
        _G.getSandboxOptions = function() return { doesPowerGridExist = function() return false end } end
        local offGenSq = { haveElectricity = function() return false end }
        local onGenSq = { haveElectricity = function() return true end }
        T.equal(Adapter.ReadUtilityAuthority().power.on, false, "real WorldEventAdapter reports grid off")
        T.equal(SamplerWorld.ProbeElectricity(offGenSq), false, "reports dark when Core grid authority is off and no generator")
        T.equal(SamplerWorld.ProbeElectricity(onGenSq), true, "falls back to local generator power when Core grid is off")
        _G.getWorld, _G.getSandboxOptions = prevWorld, prevSb
        -- 12. Mailboxes & bollards are NOT classified as giant utility poles
        T.equal(Taxonomy.IsPoleOrLampKey("street_decoration_01_18", 40, 87, 2), false, "keeps mailbox out of tall pole tier")
        T.equal(Taxonomy.IsPoleOrLampKey("street_decoration_01_16", 18, 93, 2), false, "keeps bollard out of tall pole tier")
        T.equal(Taxonomy.IsPoleOrLampKey("street_decoration_01_0", 42, 154, 2), true, "keeps real street sign in tall pole tier")
        -- 13. Absolute screen-space quad offset & bottom-edge floor coverage (no silver void band!)
        local offX, offY = 120, 85
        local absPanel = makeMockPanel()
        absPanel.getAbsoluteX = function() return offX end
        absPanel.getAbsoluteY = function() return offY end
        local zeroPanel = makeMockPanel()
        zeroPanel.getAbsoluteX = function() return 0 end
        zeroPanel.getAbsoluteY = function() return 0 end
        local covState = Backdrop.NewState()
        covState.resolvedMode, covState.snapshot = "environment", garbSnap
        T.equal(garbSnap.floorQuadCount, 228, "builds 12x19 floor corridor (ry=10..-1) covering horizon and foreground")
        Backdrop.Draw(zeroPanel, covState, 3, 25, 1016, 360, 1.0, { bottomOffset = 74, paused = true })
        Backdrop.Draw(absPanel, covState, 3, 25, 1016, 360, 1.0, { bottomOffset = 74, paused = true })
        T.truthy(#zeroPanel.calls.quads > 0, "draws floor quads")
        T.equal(#absPanel.calls.quads, #zeroPanel.calls.quads, "matches quad count regardless of panel screen position")
        local q0, qA = zeroPanel.calls.quads[1], absPanel.calls.quads[1]
        T.truthy(math.abs((qA.x1 - q0.x1) - offX) < 0.01 and math.abs((qA.y1 - q0.y1) - offY) < 0.01, "offsets quad vertices by getAbsoluteX/Y for UIElement.DrawTexture")
        local playBotY = 25 + 360 - 74
        local maxFrontY = -1e9
        for i = 1, #zeroPanel.calls.quads do
            local q = zeroPanel.calls.quads[i]
            if q.y2 > maxFrontY then maxFrontY = q.y2 end
        end
        T.truthy(maxFrontY > playBotY, "retains foreground floor quads crossing the viewport bottom edge")
    end)
end)

return T.finish("social_conversation.conversation_backdrop_environment")
