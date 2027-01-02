-- Indexer & display-name / representative-icon resolver for PsychopatzItemAutocomplete.
-- Watches MarketSense catalog revisions (auto-refreshing whenever MarketSense
-- auto-registers vanilla or third-party modded items) with ScriptManager fallback,
-- plus a lazy full-script index (EnsureAllScripts) for admin/debug item pickers.
-- Zero OnTick polling, O(bucket) per keystroke, Kahlua2-safe Lua 5.1.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local Index = {}

Index.MAX_TOKEN_BUCKET = 96
Index.MAX_LEN_BUCKET = 96
Index.MAX_ALL_TOKEN_BUCKET = 512
Index.MAX_ALL_LEN_BUCKET = 256
Index.MAX_SCRIPT_ITEMS = 32000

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

local function newEmptyState()
    return {
        sig = nil,
        count = 0,
        byFullType = {},
        byFullTypeLow = {},
        byShortLow = {},
        byModule = {},
        moduleOrder = {},
        byP2 = {},
        byShortP2 = {},
        byTokenP2 = {},
        byTokenLen = {},
        catFirstIcon = {},
        tagFirstIcon = {},
        slotByP1 = nil,
    }
end

local _state = newEmptyState()
local _allState = newEmptyState()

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

local function fetchAllScriptItems()
    local sm = type(getScriptManager) == "function" and getScriptManager() or nil
    if sm and type(sm.getAllItems) == "function" then
        local okAll, list = pcall(sm.getAllItems, sm)
        if okAll and list and type(list.size) == "function" then
            return list, sm
        end
    end
    if type(getAllItems) == "function" then
        local okAll, list = pcall(getAllItems)
        if okAll and list and type(list.size) == "function" then
            return list, sm
        end
    end
    return nil, sm
end

local function enrichRecordIdentifiers(rec)
    local ft = tostring(rec.fullType or "")
    local modName = string.match(ft, "^([^%.]+)%.") or "Base"
    local shortName = string.gsub(ft, "^[^%.]+%.", "")
    rec.fullLow = string.lower(ft)
    rec.modName = modName
    rec.modLow = string.lower(modName)
    rec.shortName = shortName
    rec.shortLow = string.lower(shortName)
    rec.shortNorm = Index.NormalizeTerm(shortName)
    rec.searchText = rec.norm .. " " .. rec.shortNorm .. " " .. rec.shortLow
        .. " " .. rec.fullLow .. " " .. string.lower(tostring(rec.sourceModId or ""))
    return rec
end

local function pushBucket(map, key, val, cap)
    if type(key) ~= "string" or #key < 1 then return end
    local bucket = map[key]
    if not bucket then
        bucket = {}
        map[key] = bucket
    end
    if not cap or #bucket < cap then
        bucket[#bucket + 1] = val
    end
end

local function indexTokens(text, rec, byTokenP2, byTokenLen, tokCap, lenCap, seenTok)
    for tok in string.gmatch(text, "[%w]+") do
        if #tok >= 2 and not seenTok[tok] then
            seenTok[tok] = true
            local tp2 = string.sub(tok, 1, 2)
            local bt = byTokenP2[tp2]
            if not bt then bt = {}; byTokenP2[tp2] = bt end
            if #bt < tokCap or tok == rec.norm or tok == rec.shortLow then
                bt[#bt + 1] = rec
            end
            if #tok >= 3 then
                local lk = string.sub(tok, 1, 1) .. ":" .. tostring(#tok)
                local bl = byTokenLen[lk]
                if not bl then bl = {}; byTokenLen[lk] = bl end
                if #bl < lenCap then bl[#bl + 1] = { tok = tok, rec = rec } end
            end
        end
    end
end

local function indexItemRow(rec, target, isAllScripts)
    enrichRecordIdentifiers(rec)
    local norm = rec.norm
    local maxNorm = isAllScripts and 80 or 44
    if (#norm < 2 or #norm > maxNorm) and not isAllScripts then return end
    if #norm < 2 and #rec.shortLow < 2 then return end

    target.byFullType[rec.fullType] = rec
    target.byFullTypeLow[rec.fullLow] = rec
    pushBucket(target.byShortLow, rec.shortLow, rec, nil)
    if not target.byModule[rec.modLow] then
        target.moduleOrder[#target.moduleOrder + 1] = rec.modLow
    end
    pushBucket(target.byModule, rec.modLow, rec, nil)

    if #norm >= 2 then
        pushBucket(target.byP2, string.sub(norm, 1, 2), rec, nil)
    end
    if #rec.shortLow >= 2 then
        pushBucket(target.byShortP2, string.sub(rec.shortLow, 1, 2), rec, nil)
    end
    if isAllScripts and #rec.shortNorm >= 2 and string.sub(rec.shortNorm, 1, 2) ~= string.sub(norm, 1, 2) then
        pushBucket(target.byP2, string.sub(rec.shortNorm, 1, 2), rec, nil)
    end

    local tokCap = isAllScripts and Index.MAX_ALL_TOKEN_BUCKET or Index.MAX_TOKEN_BUCKET
    local lenCap = isAllScripts and Index.MAX_ALL_LEN_BUCKET or Index.MAX_LEN_BUCKET
    local seenTok = {}
    if #norm >= 2 then
        indexTokens(norm, rec, target.byTokenP2, target.byTokenLen, tokCap, lenCap, seenTok)
    end
    if isAllScripts then
        if #rec.shortNorm >= 2 and rec.shortNorm ~= norm then
            indexTokens(rec.shortNorm, rec, target.byTokenP2, target.byTokenLen, tokCap, lenCap, seenTok)
        end
        if #rec.shortLow >= 2 and not seenTok[rec.shortLow] then
            seenTok[rec.shortLow] = true
            pushBucket(target.byTokenP2, string.sub(rec.shortLow, 1, 2), rec, tokCap)
        end
    end
end

local function compareModuleName(a, b)
    if a == "base" and b ~= "base" then return true end
    if b == "base" and a ~= "base" then return false end
    return tostring(a) < tostring(b)
end

local function resetStateFields(st)
    st.sig = nil
    st.count = 0
    st.byFullType = {}
    st.byFullTypeLow = {}
    st.byShortLow = {}
    st.byModule = {}
    st.moduleOrder = {}
    st.byP2 = {}
    st.byShortP2 = {}
    st.byTokenP2 = {}
    st.byTokenLen = {}
    st.catFirstIcon = {}
    st.tagFirstIcon = {}
end

function Index.Invalidate()
    resetStateFields(_state)
    resetStateFields(_allState)
    return true
end

local function scriptItemModID(si, fullType, modName, msEntry)
    if type(msEntry) == "table" then
        local msMod = msEntry.sourceModId or msEntry.origin
        if type(msMod) == "string" and msMod ~= "" then return msMod end
    end
    if si and type(si.getModID) == "function" then
        local okM, mid = pcall(si.getModID, si)
        if okM and type(mid) == "string" and mid ~= "" then
            return (mid == "pz-vanilla" or mid == "Base") and "Vanilla" or mid
        end
    end
    if WorldDictionary and type(WorldDictionary.getItemModID) == "function" then
        local okW, wid = pcall(WorldDictionary.getItemModID, fullType)
        if okW and type(wid) == "string" and wid ~= "" then
            return (wid == "pz-vanilla" or wid == "Base") and "Vanilla" or wid
        end
    end
    return (modName == "Base") and "Vanilla" or modName
end

local function buildFromScriptList(list, itemsMap, isAllScripts)
    local sz = tonumber(list:size()) or 0
    local target = newEmptyState()
    local count = 0
    for i = 0, math.min(sz, Index.MAX_SCRIPT_ITEMS) - 1 do
        local si = list:get(i)
        if si and type(si.getFullName) == "function" then
            local obsolete = false
            if type(si.getObsolete) == "function" then
                local okO, ob = pcall(si.getObsolete, si)
                obsolete = okO and ob == true
            end
            if not obsolete then
                local ft = tostring(si:getFullName() or "")
                if ft ~= "" and not target.byFullType[ft] then
                    local msEntry = type(itemsMap) == "table" and itemsMap[ft] or nil
                    local rawDn = type(si.getDisplayName) == "function" and tostring(si:getDisplayName() or "") or ""
                    local dn = (rawDn ~= "" and rawDn ~= ft) and cleanLabel(rawDn)
                        or resolveDisplayName(ft, msEntry, nil)
                    local norm = Index.NormalizeTerm(dn)
                    if #norm >= 2 or isAllScripts then
                        local modName = string.match(ft, "^([^%.]+)%.") or "Base"
                        local sourceMod = scriptItemModID(si, ft, modName, msEntry)
                        local cat = (type(msEntry) == "table" and msEntry.category)
                            or (type(si.getDisplayCategory) == "function" and tostring(si:getDisplayCategory() or ""))
                            or ""
                        local rec = {
                            fullType = ft,
                            label = dn ~= "" and dn or humanizeTypeName(ft),
                            norm = norm,
                            category = tostring(cat or ""),
                            subcategory = type(msEntry) == "table" and tostring(msEntry.subcategory or "") or "",
                            sourceModId = sourceMod,
                            sourceModName = type(msEntry) == "table" and msEntry.sourceModName and tostring(msEntry.sourceModName) or nil,
                            isModded = (sourceMod ~= "Vanilla" and sourceMod ~= "Base" and sourceMod ~= ""),
                            price = type(msEntry) == "table" and tonumber(msEntry.price) or nil,
                        }
                        indexItemRow(rec, target, isAllScripts)
                        count = count + 1
                    end
                end
            end
        end
    end
    PC_Util.sort(target.moduleOrder, compareModuleName)
    target.count = count
    return target, sz
end

local function buildFromMarketSense(itemsMap, scriptMgr, isAllScripts)
    local target = newEmptyState()
    local count = 0
    for fullType, entry in pairs(itemsMap) do
        if type(fullType) == "string" and fullType ~= "" and type(entry) == "table" then
            local blocked = (not isAllScripts) and (
                entry.blacklisted == true or entry.policyBlocked == true
                or (type(entry.availability) == "table" and entry.availability.obtainable == false)
            )
            if not blocked then
                local label = resolveDisplayName(fullType, entry, scriptMgr)
                local norm = Index.NormalizeTerm(label)
                if #norm >= 2 or isAllScripts then
                    local modId = tostring(entry.sourceModId or entry.origin or entry.moduleName or "Vanilla")
                    local rec = {
                        fullType = fullType,
                        label = label,
                        norm = norm,
                        category = tostring(entry.category or ""),
                        subcategory = tostring(entry.subcategory or ""),
                        sourceModId = modId,
                        sourceModName = entry.sourceModName and tostring(entry.sourceModName) or nil,
                        isModded = (modId ~= "Vanilla" and modId ~= "Base" and modId ~= ""),
                        price = tonumber(entry.price),
                    }
                    indexItemRow(rec, target, isAllScripts)
                    if rec.category ~= "" and not target.catFirstIcon[rec.category] then
                        target.catFirstIcon[rec.category] = fullType
                    end
                    local tList = entry.expandedTags or entry.tags
                    if type(tList) == "table" then
                        for ti = 1, #tList do
                            local tk = tostring(tList[ti] or "")
                            if tk ~= "" and not target.tagFirstIcon[tk] then
                                target.tagFirstIcon[tk] = fullType
                            end
                        end
                    end
                    count = count + 1
                end
            end
        end
    end
    PC_Util.sort(target.moduleOrder, compareModuleName)
    target.count = count
    return target
end

local function assignState(dst, src, sig)
    dst.sig = sig
    dst.count = src.count
    dst.byFullType = src.byFullType
    dst.byFullTypeLow = src.byFullTypeLow
    dst.byShortLow = src.byShortLow
    dst.byModule = src.byModule
    dst.moduleOrder = src.moduleOrder
    dst.byP2 = src.byP2
    dst.byShortP2 = src.byShortP2
    dst.byTokenP2 = src.byTokenP2
    dst.byTokenLen = src.byTokenLen
    dst.catFirstIcon = src.catFirstIcon
    dst.tagFirstIcon = src.tagFirstIcon
    return dst
end

function Index.Ensure()
    local sig, itemsMap = catalogSignature()
    if not sig then
        local list = fetchAllScriptItems()
        if not list then return _state end
        local smSig = "sm:" .. tostring(tonumber(list:size()) or 0)
        if _state.sig == smSig and _state.count > 0 then return _state end
        local built = buildFromScriptList(list, nil, false)
        return assignState(_state, built, smSig)
    end
    if _state.sig == sig and _state.count > 0 then return _state end
    local scriptMgr = type(getScriptManager) == "function" and getScriptManager() or nil
    local built = buildFromMarketSense(itemsMap, scriptMgr, false)
    return assignState(_state, built, sig)
end

-- Full-script index for admin spawners & debug pickers: includes every non-obsolete
-- ScriptManager item (vanilla + all loaded mods + unobtainable/blacklisted items),
-- enriched with MarketSense metadata when available.
function Index.EnsureAllScripts()
    local msSig, itemsMap = catalogSignature()
    local list, scriptMgr = fetchAllScriptItems()
    if list then
        local sz = tonumber(list:size()) or 0
        local allSig = "all:sm:" .. tostring(sz) .. ":" .. tostring(msSig or "none")
        if _allState.sig == allSig and _allState.count > 0 then return _allState end
        local built = buildFromScriptList(list, itemsMap, true)
        return assignState(_allState, built, allSig)
    end
    if msSig and type(itemsMap) == "table" then
        local allSig = "all:" .. msSig
        if _allState.sig == allSig and _allState.count > 0 then return _allState end
        local built = buildFromMarketSense(itemsMap, scriptMgr, true)
        return assignState(_allState, built, allSig)
    end
    return _allState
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
