-- Complete Build 42 vanilla sprite-family catalog (all 282 Tiles2x.pack families).
-- Maps every family deterministically to one of 4 zero-hallucination tiers:
--   "arch"        - walls, roofs, doors, windows, stairs, escalators, fences, railings
--   "planar"      - flat real vanilla textures un-sheared straight-on (signs, art, posters)
--   "natural"     - organic/vertical real textures grounded upright (trees, foliage, poles)
--   "hero:<kind>" - straight 2D front-elevation archetype (zero diamond-tilted cubes!)
--   "exclude"     - decals, overlays, *_on lit duplicates, depth maps, floor-only rugs
-- Zero per-frame allocations, Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Conversation = PsychopatzCore.Conversation
local Catalog = Conversation.BackdropCatalog or {}
Conversation.BackdropCatalog = Catalog

local lower, match = string.lower, string.match

local FAMILIES = {
    -- === ARCHITECTURE (handled by Architecture / Exterior modules) ===
    walls_burnt = "arch", walls_burnt_roofs = "arch", walls_commercial = "arch",
    walls_detailing = "arch", walls_exterior_house = "arch", walls_exterior_house_low = "arch",
    walls_exterior_roofs = "arch", walls_exterior_roofs_30 = "arch", walls_exterior_roofs_30_burnt = "arch",
    walls_exterior_wooden = "arch", walls_garage = "arch", walls_interior_bathroom = "arch",
    walls_interior_cutaways = "arch", walls_interior_detailing = "arch",
    walls_interior_detailing_bathroom = "arch", walls_interior_house = "arch",
    walls_logs = "arch", walls_special = "arch",
    roofs = "arch", roofs_30 = "arch", roofs_accents = "arch", roofs_accents_30 = "arch",
    roofs_burnt = "arch", roofs_burnt_30 = "arch", roofs_shallow = "arch",
    e_roof_snow = "arch", e_roof_snow_30 = "arch",
    fixtures_doors = "arch", fixtures_doors_fences = "arch", fixtures_doors_frames = "arch",
    fixtures_windows = "arch", fixtures_windows_church = "arch", fixtures_windows_detailing = "arch",
    fixtures_windows_metal = "arch", fixtures_windows_white = "arch", fixtures_windows_wood = "arch",
    fixtures_railings = "arch", fixtures_stairs = "arch", fixtures_escalators = "arch",
    fixtures_counters = "arch",
    fencing = "arch", fencing_burnt = "arch", fencing_damaged = "arch",
    floors_burnt = "arch", floors_exterior_street = "arch", floors_interior_tilesandwood = "arch",
    blends_natural = "arch", street_curbs_01_diag = "arch",

    -- === PLANAR REAL TEXTURES (un-sheared straight-on with drawTextureAllPoint) ===
    walls_decoration = "planar", signs_one_off = "planar", ["signs_one-off"] = "planar",
    signs_church = "planar", signs_miscbrands = "planar", signs_billboards = "planar",
    ["signs_one-off_lights"] = "planar", advertising = "planar", papernotices = "planar",
    constructedobjects_signs = "planar", location_shop_mall_signs = "planar",
    location_shop_accessories_genericsigns = "planar", street_roadsigns = "planar",
    fixtures_windows_curtains = "planar",

    -- === NATURAL & VERTICAL REAL TEXTURES (grounded upright) ===
    e_americanholly = "natural", e_americanlinden = "natural", e_canadianhemlock = "natural",
    e_carolinasilverbell = "natural", e_cockspurhawthorn = "natural", e_dogwood = "natural",
    e_easternredbud = "natural", e_newgrass = "natural", e_redmaple = "natural",
    e_riverbirch = "natural", e_virginiapine = "natural", e_yellowwood = "natural",
    f_bushes = "natural", f_flowerbed = "natural", d_plants = "natural",
    vegetation_drying = "natural", vegetation_farm = "natural", vegetation_farming = "natural",
    vegetation_foliage = "natural", vegetation_gardening = "natural",
    vegetation_indoor = "natural", vegetation_ornamental = "natural",
    boulders = "natural", crafting_ore = "natural", foraging = "natural",
    lighting_outdoor = "natural", electricity_pylon = "natural", radio_tower = "natural",

    -- === STRAIGHT 2D HERO ELEVATIONS (zero diamond-tilted cubes across ALL vanilla sheets!) ===
    furniture_seating_indoor = "hero:chair",
    furniture_seating_outdoor = "hero:bench",
    furniture_bedding = "hero:bed",
    furniture_shelving = "hero:bookshelf",
    furniture_storage = "hero:cabinet",
    furniture_tables_high = "hero:table_high",
    furniture_tables_low = "hero:table_low",
    desks = "hero:desk",
    office = "hero:desk",
    appliances_com = "hero:vending",
    appliances_cooking = "hero:stove",
    appliances_laundry = "hero:washer",
    appliances_misc = "hero:generator",
    appliances_radio = "hero:speaker",
    appliances_refrigeration = "hero:fridge",
    appliances_television = "hero:tv",
    fixtures_bathroom = "hero:toilet",
    fixtures_sinks = "hero:sink",
    fixtures_fireplaces = "hero:stove",
    lighting_indoor = "hero:floor_lamp",
    trashcontainers = "hero:concrete_bin",
    street_decoration = "hero:bollard",
    rooftop_furniture = "hero:machinery",
    water_tank = "hero:water_tank",
    carpentry = "hero:crate",
    constructedobjects = "hero:crate",
    construction = "hero:pallet",
    crafted = "hero:crate",
    crafted_skins_drying = "hero:display_rack",
    camping = "hero:tent",
    TileIndieStoneTentBackLeft = "hero:tent",
    TileIndieStoneTentBackRight = "hero:tent",
    TileIndieStoneTentFrontLeft = "hero:tent",
    TileIndieStoneTentFrontRight = "hero:tent",
    farm = "hero:hay_bale",
    industry = "hero:machinery",
    industry_bunker = "hero:locker",
    industry_railroad = "hero:machinery",
    industry_trucks = "hero:dumpster",
    damaged_objects = "hero:crate",
    recreational = "hero:vending",
    recreational_sports = "hero:display_rack",
    security = "hero:locker",
    steamboat = "hero:bench",
    underground = "hero:machinery",
    stashes = "hero:crate",
    books_misc = "hero:cardboard_box", ["books&misc"] = "hero:cardboard_box",
    food = "hero:cardboard_box", clothing = "hero:display_rack", weapons = "hero:locker",
    location_barn = "hero:hay_bale",
    location_business_bank = "hero:atm",
    location_business_distillery = "hero:barrel",
    location_business_machinery = "hero:machinery",
    location_business_office_generic = "hero:desk",
    location_community_cemetary = "hero:tombstone",
    location_community_church_small = "hero:pew",
    location_community_medical = "hero:bed",
    location_community_park = "hero:bench",
    location_community_police = "hero:desk",
    location_community_school = "hero:locker",
    location_entertainment_gallery = "hero:planter",
    location_entertainment_theatre = "hero:chair",
    location_farm_accesories = "hero:hay_bale",
    location_hospitality_sunstarmotel = "hero:bed",
    location_military_generic = "hero:crate",
    location_military_knox = "hero:locker",
    location_military_tent = "hero:tent",
    location_restaurant_bar = "hero:bench",
    location_restaurant_bar_smutz = "hero:bench",
    location_restaurant_diner = "hero:table_high",
    location_restaurant_generic = "hero:table_high",
    location_restaurant_pie = "hero:display_rack",
    location_restaurant_pileocrepe = "hero:table_high",
    location_restaurant_pizzawhirled = "hero:table_high",
    location_restaurant_seahorse = "hero:table_high",
    location_restaurant_spiffos = "hero:table_high",
    location_services_beauty = "hero:chair",
    location_sewer = "hero:machinery",
    location_shop_accessories = "hero:display_rack",
    location_shop_bargNclothes = "hero:display_rack",
    location_shop_fossoil = "hero:gas_pump",
    location_shop_gas2go = "hero:gas_pump",
    location_shop_generic = "hero:display_rack",
    location_shop_greenes = "hero:display_rack",
    location_shop_mall = "hero:planter",
    location_shop_zippee = "hero:vending",
    location_trailer = "hero:cabinet",

    -- === EXPLICIT EXCLUSIONS (decals, overlays, depth maps, lit duplicates, floor-only) ===
    Fire = "exclude", Giblet = "exclude", Rain = "exclude", RainSplash = "exclude", Smoke = "exclude",
    rain1 = "exclude", rain2 = "exclude", rain3 = "exclude", rain4 = "exclude", rain5 = "exclude",
    TileThuztorSymbolDisease = "exclude", TileThuztorSymbolPIXEL = "exclude",
    TileThuztorSymbolPests = "exclude", TileThuztorSymbolWaterDrop = "exclude",
    animaltracks_large = "exclude", blends_grassoverlays = "exclude",
    blood_floor_large = "exclude", blood_floor_med = "exclude", blood_floor_small = "exclude",
    brokenglass = "exclude", d_floorleaves = "exclude", d_generic = "exclude",
    d_streetcracks = "exclude", d_trash = "natural", d_wallcracks = "exclude", dropshadow = "exclude",
    e_newgrass_1_depth = "exclude", e_newsnow_ground = "exclude", f_wallvines = "exclude",
    fixtures_overlay_counters = "exclude", floors_rugs = "exclude", rugs_animals = "exclude",
    location_community_school_overlays = "exclude", location_community_school_overlays_black = "exclude",
    object_snow_overlay = "exclude", overlay_blood_fence = "exclude", overlay_blood_wall = "exclude",
    overlay_graffiti_wall = "exclude", overlay_grime_wall = "exclude", overlay_messages_wall = "exclude",
    preset_depthmaps = "exclude", trash = "natural", ["trash&junk"] = "natural", trash_walls = "exclude",
    vegetation_farming_dead = "exclude", vegetation_farming_dying = "exclude",
    vegetation_farming_trampled = "exclude", vegetation_farming_unhealthy = "exclude",
    vegetation_gardening_dead = "exclude", vegetation_gardening_dying = "exclude",
    vegetation_gardening_trampled = "exclude", vegetation_gardening_unhealthy = "exclude",
    z_templates_letterboard = "exclude", z_templates_wallcutaways = "exclude",
}

local MATERIAL_TINTS = {
    wood = { 1.04, 0.96, 0.86 }, metal = { 0.90, 0.96, 1.04 }, steel = { 0.90, 0.96, 1.04 },
    iron = { 0.82, 0.84, 0.88 }, concrete = { 0.96, 0.96, 0.96 }, stone = { 0.94, 0.93, 0.90 },
    brick = { 1.12, 0.84, 0.78 }, plastic = { 1.00, 1.04, 1.06 }, fabric = { 1.04, 0.96, 0.94 },
    cardboard = { 1.08, 0.96, 0.78 }, glass = { 0.88, 1.02, 1.10 }, ceramic = { 1.06, 1.06, 1.06 },
}

-- Extract canonical Tiles2x family name ("furniture_seating_outdoor_01_20" -> "furniture_seating_outdoor").
function Catalog.ExtractFamily(key)
    if type(key) ~= "string" or key == "" then return nil end
    local pref = match(key, "^(.*)_%d+$") or key
    if FAMILIES[pref] then return pref end
    local fam = match(pref, "^(.*)_%d+[a-z]?$") or pref
    return fam
end

function Catalog.Lookup(key)
    if type(key) ~= "string" or key == "" then return nil end
    local fam = Catalog.ExtractFamily(key)
    if not fam then return nil end
    local direct = FAMILIES[fam]
    if direct then return direct, fam end
    local lf = lower(fam)
    if lf:sub(-3) == "_on" then return "exclude", fam end
    local ci = FAMILIES[lf]
    if ci then return ci, fam end
    return nil, fam
end

-- Exact sprite-index overrides for multi-purpose sheets (street_decoration, trashcontainers, location_community_park).
function Catalog.ClassifyIndexOverride(key)
    if type(key) ~= "string" or key == "" then return nil end
    local lk = lower(key)
    local tcIdx = tonumber(match(lk, "trashcontainers_01_(%d+)"))
    if tcIdx ~= nil then
        if tcIdx >= 8 and tcIdx <= 15 then return "dumpster" end
        if tcIdx >= 16 and tcIdx <= 23 then return "concrete_bin" end
        return "trash_bin"
    end
    local sdIdx = tonumber(match(lk, "street_decoration_01_(%d+)"))
    if sdIdx ~= nil then
        if sdIdx >= 8 and sdIdx <= 11 then return "concrete_bin" end
        if sdIdx >= 18 and sdIdx <= 21 then return "mailbox" end
        if sdIdx >= 26 and sdIdx <= 29 then return "hydrant" end
        if sdIdx >= 12 and sdIdx <= 16 then return "bollard" end
    end
    local pkIdx = tonumber(match(lk, "location_community_park_01_(%d+)"))
    if pkIdx ~= nil then
        if pkIdx >= 16 and pkIdx <= 23 then return "planter" end
        if pkIdx >= 40 and pkIdx <= 52 then return "bench" end
    end
    local liIdx = tonumber(match(lk, "lighting_indoor_01_(%d+)"))
    if liIdx ~= nil then
        -- _0..7 are wall switches, _16..23 are wall sconces (never floor lamps!).
        if liIdx <= 7 or (liIdx >= 16 and liIdx <= 23) then return false end
    end
    return nil
end

local VARIANT_PALETTE = {
    { 1.00, 1.00, 1.00 }, -- neutral
    { 1.08, 0.94, 0.88 }, -- warm oak / cream / muted red
    { 0.90, 0.96, 1.08 }, -- cool steel / slate blue
    { 0.92, 1.04, 0.92 }, -- sage / muted green
    { 1.04, 1.00, 0.86 }, -- birch / tan / warm beige
    { 0.84, 0.84, 0.86 }, -- charcoal / dark walnut
}

function Catalog.MaterialTint(pr, key)
    local r, g, b = 1.0, 1.0, 1.0
    if pr and type(pr.get) == "function" then
        local mat = pr:get("Material")
        if type(mat) == "string" and mat ~= "" then
            local t = MATERIAL_TINTS[lower(mat)]
            if t then r, g, b = t[1], t[2], t[3] end
        end
    end
    if type(key) == "string" then
        local idx = tonumber(match(key, "_(%d+)$"))
        if idx ~= nil then
            local v = VARIANT_PALETTE[(math.floor(idx / 4) % #VARIANT_PALETTE) + 1]
            r, g, b = r * v[1], g * v[2], b * v[3]
        end
    end
    return r, g, b
end

Catalog.FAMILIES = FAMILIES
return Catalog
