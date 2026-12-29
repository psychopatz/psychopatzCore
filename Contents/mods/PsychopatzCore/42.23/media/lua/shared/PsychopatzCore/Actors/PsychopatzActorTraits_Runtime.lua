-- Runtime generation & presentation helpers for PsychopatzCore.ActorTraits.
-- Cohesive internal slice loaded by PsychopatzActorTraits.lua.
-- Kahlua2-safe Lua 5.1 (PC_Util.sort with static comparator, zero hot-path closures).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local DEFAULT_ICON = "media/ui/Traits/trait_generic.png"

local function compareByLabel(a, b)
    return tostring(a.label or "") < tostring(b.label or "")
end

local function humanize(value)
    local text = tostring(value or "")
    text = string.gsub(text, "^core_", "")
    text = string.gsub(text, "^pnc_", "")
    text = string.gsub(text, "^dt_", "")
    text = string.gsub(text, "_", " ")
    local words = {}
    for w in string.gmatch(text, "%S+") do
        words[#words + 1] = string.upper(string.sub(w, 1, 1)) .. string.lower(string.sub(w, 2))
    end
    return #words > 0 and table.concat(words, " ") or tostring(value or "")
end

local function tr(key, fallback)
    if type(getText) == "function" and type(key) == "string" and key ~= "" then
        local ok, value = pcall(getText, key)
        if ok and value and value ~= "" and value ~= key then
            return tostring(value)
        end
    end
    return tostring(fallback or "")
end

local function stableHash(text)
    local hash = 5381
    text = tostring(text or "")
    for i = 1, #text do
        hash = ((hash * 33) + string.byte(text, i)) % 2147483647
    end
    return hash
end

return function(Traits, Internal)
    Internal.Humanize = humanize
    Internal.Tr = tr
    Internal.StableHash = stableHash

    local normalizeID = Internal.NormalizeID

    local function conflictsWithAny(candidateDef, pickedSet)
        local excludes = candidateDef.excludes
        if type(excludes) == "table" then
            for i = 1, #excludes do
                local otherID = Traits.NormalizeID(excludes[i])
                if otherID and pickedSet[otherID] then return true end
            end
        end
        for existingID in pairs(pickedSet) do
            local existingDef = Traits.Definitions[existingID]
            local exList = existingDef and existingDef.excludes or nil
            if type(exList) == "table" then
                for i = 1, #exList do
                    if Traits.NormalizeID(exList[i]) == candidateDef.id then
                        return true
                    end
                end
            end
        end
        return false
    end

    function Traits.List(filter)
        filter = type(filter) == "table" and filter or nil
        local out = {}
        local copyFn = Internal.Copy
        for i = 1, #Traits.Ordered do
            local def = Traits.Definitions[Traits.Ordered[i]]
            if def and Traits.IsEnabled(def, filter and filter.target or nil) then
                local ok = true
                if filter and filter.source and def.source ~= filter.source then ok = false end
                if filter and filter.group and (not def.generation or def.generation.group ~= filter.group) then ok = false end
                if ok then out[#out + 1] = copyFn(def) end
            end
        end
        return out
    end

    function Traits.GetPlayerTraits(player)
        local out = {}
        if not player then return out end
        local coreTraits = PsychopatzCore and PsychopatzCore.Traits or nil
        for i = 1, #Traits.Ordered do
            local def = Traits.Definitions[Traits.Ordered[i]]
            if def and Traits.IsEnabled(def, "player") then
                local has = false
                if coreTraits and type(coreTraits.Has) == "function" then
                    local ok, result = pcall(coreTraits.Has, player, def.id)
                    has = ok and result == true
                elseif type(player.HasTrait) == "function" then
                    local ok, result = pcall(player.HasTrait, player, def.id)
                    has = ok and result == true
                end
                if has then out[#out + 1] = def.id end
            end
        end
        return out
    end

    function Traits.RegisterCatalog(owner, definitions, exclusions, options)
        options = type(options) == "table" and options or {}
        if type(owner) ~= "string" or owner == "" or type(definitions) ~= "table" then
            return false, "invalid_catalog"
        end
        local copyFn = Internal.Copy
        local playerDefs = {}
        for i = 1, #definitions do
            local def = definitions[i]
            if type(def) == "table" then
                if def.requiresMod == nil and options.requiresMod then
                    def.requiresMod = options.requiresMod
                end
                Traits.Register(def, { override = options.override == true })
                local normID = normalizeID(def.id)
                if Traits.IsEnabled(Traits.Definitions[normID], "player")
                    and type(def.resource) == "string" and def.resource ~= ""
                then
                    playerDefs[#playerDefs + 1] = {
                        id = normID, resource = def.resource,
                        uiName = tostring(def.uiName or def.labelKey or def.label or def.id),
                        uiDescription = tostring(def.uiDescription or def.descriptionKey or def.description or def.label or def.id),
                        labelKey = def.labelKey, descriptionKey = def.descriptionKey,
                        cost = tonumber(def.cost) or 0, profession = def.profession == true,
                        hidden = def.hidden == true, appliesTo = copyFn(def.appliesTo),
                    }
                end
            end
        end
        local playerTraits = PsychopatzCore and PsychopatzCore.Traits or nil
        if #playerDefs > 0 and playerTraits and type(playerTraits.RegisterCatalog) == "function" then
            pcall(playerTraits.RegisterCatalog, owner, playerDefs, exclusions or {})
        end
        return true, #definitions
    end

    function Traits.Generate(seed, options)
        options = type(options) == "table" and options or {}
        local allowedGroups = nil
        if type(options.groups) == "table" and #options.groups > 0 then
            allowedGroups = {}
            for i = 1, #options.groups do
                local g = normalizeID(options.groups[i])
                if g then allowedGroups[g] = true end
            end
        end
        local groups = Traits.GetGenerationGroups()
        local picked = {}
        local pickedSet = {}
        for gi = 1, #groups do
            local group = groups[gi]
            if not allowedGroups or allowedGroups[group.id] then
                local candidates = {}
                local totalWeight = tonumber(group.noneWeight) or 0
                for ti = 1, #Traits.Ordered do
                    local def = Traits.Definitions[Traits.Ordered[ti]]
                    if def and Traits.IsEnabled(def, "npc")
                        and def.generation and def.generation.group == group.id
                        and (tonumber(def.generation.weight) or 0) > 0
                        and not conflictsWithAny(def, pickedSet)
                    then
                        candidates[#candidates + 1] = def
                        totalWeight = totalWeight + def.generation.weight
                    end
                end
                if #candidates > 0 and totalWeight > 0 then
                    local roll = stableHash(tostring(seed or "") .. "|trait:" .. group.id) % math.max(1, math.floor(totalWeight))
                    local cursor = tonumber(group.noneWeight) or 0
                    if roll >= cursor then
                        for ci = 1, #candidates do
                            cursor = cursor + candidates[ci].generation.weight
                            if roll < cursor then
                                local chosen = candidates[ci].id
                                picked[#picked + 1] = chosen
                                pickedSet[chosen] = true
                                break
                            end
                        end
                    end
                end
            end
        end
        return picked
    end

    function Traits.ResolvePresentationList(traitIDs)
        if type(traitIDs) ~= "table" then return nil end
        local out = {}
        local seen = {}
        for i = 1, #traitIDs do
            local raw = traitIDs[i]
            if type(raw) == "table" and raw.id and raw.label then
                local norm = Traits.NormalizeID(raw.id) or tostring(raw.id)
                if not seen[norm] then
                    seen[norm] = true
                    out[#out + 1] = {
                        id = norm,
                        label = tostring(raw.label),
                        description = tostring(raw.description or raw.label),
                        iconPath = raw.iconPath or DEFAULT_ICON,
                    }
                end
            else
                local id = Traits.NormalizeID(raw)
                local def = id and Traits.Definitions[id] or nil
                if def and not seen[id] then
                    seen[id] = true
                    out[#out + 1] = {
                        id = id,
                        label = tr(def.labelKey, def.label),
                        description = tr(def.descriptionKey, def.description),
                        iconPath = def.iconPath or DEFAULT_ICON,
                    }
                elseif type(raw) == "string" and raw ~= "" and not seen[raw] then
                    seen[raw] = true
                    out[#out + 1] = {
                        id = raw,
                        label = humanize(raw),
                        description = humanize(raw),
                        iconPath = DEFAULT_ICON,
                    }
                end
            end
        end
        PC_Util.sort(out, compareByLabel)
        return out
    end
end
