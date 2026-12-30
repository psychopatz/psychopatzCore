-- Indexer & display-name / representative-icon resolver for PsychopatzItemAutocomplete.
-- Watches MarketSense catalog revisions (auto-refreshing whenever MarketSense
-- auto-registers vanilla or third-party modded items) with ScriptManager fallback.
-- Zero OnTick polling, O(bucket) per keystroke, Kahlua2-safe Lua 5.1; <= 255 LOC.

local Index = {}

Index.MAX_TOKEN_BUCKET = 96
Index.MAX_LEN_BUCKET = 96

local CATEGORY_ICON_DEFAULTS = {
    Food = "Base.Apple",
    Medical = "Base.Bandage",
    Weapon = "Base.HuntingKnife",
    Tool = "Base.Hammer",
    Clothing = "Base.Jacket_ArmyCamoGreen",
    Container = "Base.Bag_DuffelBag",
    Resource = "Base.Plank",
    Literature = "Base.Book",
    Electronics = "Base.RadioBlack",
    Building = "Base.NailsBox",
    Liquid = "Base.WaterBottleFull",
    Misc = "Base.Matches",
}

local SLOT_ICON_DEFAULTS = {
    seafood = "Base.Salmon",
    canned_food = "Base.TinnedBeans",
    meat = "Base.Steak",
    produce = "Base.Apple",
    dairy = "Base.Cheese",
    bakery = "Base.Bread",
    snacks = "Base.Crisps",
    coffee = "Base.Coffee2",
    candy = "Base.Lollipop",
    water = "Base.WaterBottleFull",
    fuel = "Base.PetrolCan",
    alcohol = "Base.WhiskeyFull",
    bandages = "Base.Bandage",
    antibiotics = "Base.Antibiotics",
    painkillers = "Base.Pills",
    firearms = "Base.Pistol",
    shotgun = "Base.Shotgun",
    ammo = "Base.Bullets9mm",
    shells = "Base.ShotgunShells",
    axe = "Base.Axe",
    crowbar = "Base.Crowbar",
    sledgehammer = "Base.Sledgehammer",
    carpentry = "Base.Hammer",
    mechanics = "Base.Wrench",
    fishing = "Base.FishingRod",
    bags = "Base.Bag_ALICEpack",
    coolers = "Base.Cooler",
    cigarettes = "Base.Cigarettes",
    gen_mag = "Base.ElectronicsMag4",
    comms = "Base.WalkieTalkie2",
    flashlights = "Base.Torch",
}

local _slotsMod = nil
function Index.GetCommerceSlots()
    if _slotsMod ~= nil then return _slotsMod or nil end
    local ok, mod = pcall(require, "PsychopatzCore/Definitions/Lexicons/TradeCommerceSlots_EN")
    _slotsMod = (ok and type(mod) == "table") and mod or false
    return _slotsMod or nil
end

local _state = {
    sig = nil,
    count = 0,
    byFullType = {},
    byP2 = {},
    byTokenP2 = {},
    byTokenLen = {},
    catFirstIcon = {},
    tagFirstIcon = {},
    slotByP1 = nil,
}

function Index.NormalizeTerm(s)
    local t = tostring(s or "")
    t = string.gsub(t, "_", " ")
    t = string.gsub(t, "(%l)(%u)", "%1 %2")
    t = string.lower(t)
    t = string.gsub(t, "[^%w%s]", " ")
    t = string.gsub(t, "%s+", " ")
    t = string.gsub(t, "^%s+", "")
    t = string.gsub(t, "%s+$", "")
    return t
end

local function humanizeTypeName(fullType)
    local short = string.gsub(tostring(fullType or ""), "^[^%.]+%.", "")
    short = string.gsub(short, "_", " ")
    short = string.gsub(short, "(%l)(%u)", "%1 %2")
    short = string.gsub(short, "%s+", " ")
    short = string.gsub(short, "^%s+", "")
    short = string.gsub(short, "%s+$", "")
    return short
end

local function cleanLabel(dn)
    if string.find(dn, "_", 1, true) ~= nil
        or (string.find(dn, " ", 1, true) == nil and string.match(dn, "%l%u") ~= nil)
    then
        return humanizeTypeName(dn)
    end
    return dn
end

local function resolveDisplayName(fullType, entry, scriptMgr)
    if type(entry) == "table" then
        local dn = entry.displayName or entry.name
        if type(dn) == "string" and dn ~= "" and dn ~= fullType then return cleanLabel(dn) end
    end
    if scriptMgr and type(scriptMgr.FindItem) == "function" then
        local okF, si = pcall(scriptMgr.FindItem, scriptMgr, fullType)
        if okF and si and type(si.getDisplayName) == "function" then
            local okD, dn = pcall(si.getDisplayName, si)
            if okD and type(dn) == "string" and dn ~= "" and dn ~= fullType then return cleanLabel(dn) end
        end
    end
    return humanizeTypeName(fullType)
end

local function catalogSignature()
    local ms = _G.MarketSense
    local reg = ms and ms.ItemsRegistry or nil
    local catalog = reg and reg.state and reg.state.catalog or nil
    if type(catalog) ~= "table" or type(catalog.items) ~= "table" then return nil, nil end
    local apiRev = (type(ms.GetCatalogRevision) == "function" and tonumber(ms.GetCatalogRevision())) or 0
    local cfgRev = tonumber(ms.Config and ms.Config.ItemRegistryRevision) or 0
    local catRev = tonumber(catalog.revision) or 0
    local total = tonumber(catalog.total) or 0
    local hash = tostring(catalog.activeModsHash or "")
    local gen = tostring(catalog.generatedAt or "")
    return string.format("ms:%d:%d:%d:%d:%s:%s", apiRev, cfgRev, catRev, total, hash, gen), catalog.items
end

local function indexItemRow(rec, byP2, byTokenP2, byTokenLen)
    local norm = rec.norm
    if #norm < 2 or #norm > 44 then return end
    local p2 = string.sub(norm, 1, 2)
    local b2 = byP2[p2]
    if not b2 then b2 = {}; byP2[p2] = b2 end
    b2[#b2 + 1] = rec

    local seenTok = {}
    for tok in string.gmatch(norm, "[%w]+") do
        if #tok >= 3 and not seenTok[tok] then
            seenTok[tok] = true
            local tp2 = string.sub(tok, 1, 2)
            local bt = byTokenP2[tp2]
            if not bt then bt = {}; byTokenP2[tp2] = bt end
            if #bt < Index.MAX_TOKEN_BUCKET or tok == norm then bt[#bt + 1] = rec end
            local lk = string.sub(tok, 1, 1) .. ":" .. tostring(#tok)
            local bl = byTokenLen[lk]
            if not bl then bl = {}; byTokenLen[lk] = bl end
            if #bl < Index.MAX_LEN_BUCKET then bl[#bl + 1] = { tok = tok, rec = rec } end
        end
    end
end

function Index.Invalidate()
    _state.sig = nil
    _state.count = 0
    _state.byFullType = {}
    _state.byP2 = {}
    _state.byTokenP2 = {}
    _state.byTokenLen = {}
    _state.catFirstIcon = {}
    _state.tagFirstIcon = {}
    return true
end

function Index.Ensure()
    local sig, itemsMap = catalogSignature()
    if not sig then
        local sm = type(getScriptManager) == "function" and getScriptManager() or nil
        if not sm or type(sm.getAllItems) ~= "function" then return _state end
        local okAll, list = pcall(sm.getAllItems, sm)
        if not okAll or not list or type(list.size) ~= "function" then return _state end
        local sz = tonumber(list:size()) or 0
        local smSig = "sm:" .. tostring(sz)
        if _state.sig == smSig and _state.count > 0 then return _state end
        local byFT, byP2, byTokP2, byTokLen, catIcon, tagIcon = {}, {}, {}, {}, {}, {}
        local count = 0
        for i = 0, math.min(sz, 8000) - 1 do
            local si = list:get(i)
            if si and type(si.getFullName) == "function" then
                local ft = tostring(si:getFullName() or "")
                local dn = type(si.getDisplayName) == "function" and tostring(si:getDisplayName() or "") or humanizeTypeName(ft)
                local norm = Index.NormalizeTerm(dn)
                if ft ~= "" and #norm >= 2 and not byFT[ft] then
                    local modName = string.match(ft, "^([^%.]+)%.") or "Base"
                    local rec = {
                        fullType = ft, label = dn, norm = norm,
                        category = type(si.getDisplayCategory) == "function" and tostring(si:getDisplayCategory() or "") or "",
                        sourceModId = (modName == "Base") and "Vanilla" or modName,
                        isModded = (modName ~= "Base"),
                    }
                    byFT[ft] = rec
                    indexItemRow(rec, byP2, byTokP2, byTokLen)
                    count = count + 1
                end
            end
        end
        _state.sig, _state.count = smSig, count
        _state.byFullType, _state.byP2, _state.byTokenP2, _state.byTokenLen = byFT, byP2, byTokP2, byTokLen
        _state.catFirstIcon, _state.tagFirstIcon = catIcon, tagIcon
        return _state
    end

    if _state.sig == sig and _state.count > 0 then return _state end

    local scriptMgr = type(getScriptManager) == "function" and getScriptManager() or nil
    local byFT, byP2, byTokP2, byTokLen, catIcon, tagIcon = {}, {}, {}, {}, {}, {}
    local count = 0

    for fullType, entry in pairs(itemsMap) do
        if type(fullType) == "string" and fullType ~= "" and type(entry) == "table" then
            local blocked = entry.blacklisted == true or entry.policyBlocked == true
                or (type(entry.availability) == "table" and entry.availability.obtainable == false)
            if not blocked then
                local label = resolveDisplayName(fullType, entry, scriptMgr)
                local norm = Index.NormalizeTerm(label)
                if #norm >= 2 then
                    local modId = tostring(entry.sourceModId or entry.origin or entry.moduleName or "Vanilla")
                    local rec = {
                        fullType = fullType, label = label, norm = norm,
                        category = tostring(entry.category or ""),
                        subcategory = tostring(entry.subcategory or ""),
                        sourceModId = modId,
                        sourceModName = entry.sourceModName and tostring(entry.sourceModName) or nil,
                        isModded = (modId ~= "Vanilla" and modId ~= "Base" and modId ~= ""),
                        price = tonumber(entry.price),
                    }
                    byFT[fullType] = rec
                    indexItemRow(rec, byP2, byTokP2, byTokLen)
                    if rec.category ~= "" and not catIcon[rec.category] then catIcon[rec.category] = fullType end
                    local tList = entry.expandedTags or entry.tags
                    if type(tList) == "table" then
                        for ti = 1, #tList do
                            local tk = tostring(tList[ti] or "")
                            if tk ~= "" and not tagIcon[tk] then tagIcon[tk] = fullType end
                        end
                    end
                    count = count + 1
                end
            end
        end
    end

    _state.sig, _state.count = sig, count
    _state.byFullType, _state.byP2, _state.byTokenP2, _state.byTokenLen = byFT, byP2, byTokP2, byTokLen
    _state.catFirstIcon, _state.tagFirstIcon = catIcon, tagIcon
    return _state
end

function Index.ResolveSlotIcon(slot)
    if type(slot) ~= "table" then return nil end
    local idx = Index.Ensure()
    local defFt = SLOT_ICON_DEFAULTS[tostring(slot.id or "")]
    if defFt and (idx.byFullType[defFt] or idx.count == 0) then return defFt end
    if slot.tag and idx.tagFirstIcon[slot.tag] then return idx.tagFirstIcon[slot.tag] end
    if type(slot.anyTag) == "table" then
        for i = 1, #slot.anyTag do
            if idx.tagFirstIcon[slot.anyTag[i]] then return idx.tagFirstIcon[slot.anyTag[i]] end
        end
    end
    if slot.cat and idx.catFirstIcon[slot.cat] then return idx.catFirstIcon[slot.cat] end
    return CATEGORY_ICON_DEFAULTS[tostring(slot.cat or "")] or defFt
end

function Index.EnsureSlotByP1()
    if _state.slotByP1 ~= nil then return _state.slotByP1 end
    local byP1 = {}
    local slots = Index.GetCommerceSlots()
    local list = slots and slots.ALL_ALIASES or nil
    if type(list) == "table" then
        for i = 1, #list do
            local term = list[i]
            if type(term) == "string" and #term >= 2 then
                local p1 = string.sub(term, 1, 1)
                local b = byP1[p1]
                if not b then b = {}; byP1[p1] = b end
                b[#b + 1] = term
            end
        end
    end
    _state.slotByP1 = byP1
    return byP1
end

return Index
