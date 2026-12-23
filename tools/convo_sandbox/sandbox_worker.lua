-- Isolated Lua 5.1 sandbox worker for convo_sandbox.
-- Auto-discovers 42.xx + common self-registering Dialogue / ConvoEngine packs
-- across PsychopatzCore, ProjectHoomans, and DynamicTrading with zero manifests.
-- Runs strictly in memory under kahlua51_guard.lua; never writes to save files.

local SCRIPT_DIR = debug.getinfo(1, "S").source:match("^@(.*/)") or "./"
local CORE_REPO = os.getenv("CONVO_SANDBOX_CORE_REPO") or (SCRIPT_DIR .. "../..")
local WORKSHOP = os.getenv("CONVO_SANDBOX_WORKSHOP") or (CORE_REPO .. "/..")

package.path = SCRIPT_DIR .. "?.lua;" .. CORE_REPO .. "/?.lua;" .. package.path
local json = require "json_codec"

-- Keep stdout strictly reserved for JSONL RPC; redirect mod print() to stderr.
print = function(...)
    local args = { ... }
    local parts = {}
    for i = 1, select("#", ...) do
        parts[i] = tostring(args[i])
    end
    io.stderr:write(table.concat(parts, "\t") .. "\n")
    io.stderr:flush()
end

-- Kahlua2 safety guard (catches bare table.sort, etc.)
pcall(require, "tools.test_kernel.lua.kahlua51_guard")

local function newestRuntime(modDir)
    local h = io.popen(string.format('ls -1 %q 2>/dev/null', modDir), "r")
    if not h then return "42.23" end
    local best, bestMajor, bestMinor = nil, -1, -1
    for line in h:lines() do
        local maj, min = line:match("^(%d+)%.(%d+)$")
        if maj then
            maj, min = tonumber(maj), tonumber(min)
            if maj > bestMajor or (maj == bestMajor and min > bestMinor) then
                best, bestMajor, bestMinor = line, maj, min
            end
        end
    end
    h:close()
    return best or "42.23"
end

local function listSharedLua(baseRoots, relDir, skipCompat)
    local seen, out = {}, {}
    for i = 1, #baseRoots do
        local target = baseRoots[i] .. relDir
        local h = io.popen(string.format('find %q -type f -name "*.lua" 2>/dev/null | sort', target), "r")
        if h then
            local prefixLen = #baseRoots[i]
            for full in h:lines() do
                local rel = full:sub(prefixLen + 1)
                if not (skipCompat and rel:find("/Compat/", 1, true)) then
                    local mod = rel:gsub("%.lua$", "")
                    if not seen[mod] then
                        seen[mod] = true
                        out[#out + 1] = mod
                    end
                end
            end
            h:close()
        end
    end
    table.sort(out, function(a, b) return tostring(a) < tostring(b) end)
    return out
end

-- Minimal PZ globals required by shared Lua packs.
getText = getText or function(k) return tostring(k or "") end
getTextOrNull = getTextOrNull or function() return nil end
isClient = isClient or function() return true end
isServer = isServer or function() return true end
isDebugEnabled = isDebugEnabled or function() return false end
ZombRand = ZombRand or function(a, b)
    if b then return a end
    return 0
end
Events = Events or setmetatable({}, {
    __index = function(t, k)
        local e = { Add = function() end, Remove = function() end }
        t[k] = e
        return e
    end,
})

local coreMod = CORE_REPO .. "/Contents/mods/PsychopatzCore"
local phMod = WORKSHOP .. "/ProjectHoomans/Contents/mods/ProjectHoomans"
local dtMod = WORKSHOP .. "/DynamicTrading/Contents/mods/DTCommon"
local coreRT = newestRuntime(coreMod)
local phRT = newestRuntime(phMod)
local dtRT = newestRuntime(dtMod)

local coreRoots = {
    coreMod .. "/" .. coreRT .. "/media/lua/shared/",
    coreMod .. "/common/media/lua/shared/",
}
local phRoots = {
    phMod .. "/" .. phRT .. "/media/lua/shared/",
    phMod .. "/common/media/lua/shared/",
}
local dtRoots = {
    dtMod .. "/" .. dtRT .. "/media/lua/shared/",
    dtMod .. "/common/media/lua/shared/",
}

local function addRootPaths(roots)
    for i = #roots, 1, -1 do
        local pat = roots[i] .. "?.lua"
        if not package.path:find(pat, 1, true) then
            package.path = pat .. ";" .. package.path
        end
    end
end
addRootPaths(dtRoots)
addRootPaths(phRoots)
addRootPaths(coreRoots)

local loadedSummary = {}
local Dialogue, Stories, Catalog, Lexicon, BackstoryGen, ReactionPools
local Semantics, Autocomplete, TopicRegistry, SemanticParser, QualityAudit
local loadedModules = {}

local function clearLoadedModules()
    for i = 1, #loadedModules do
        package.loaded[loadedModules[i]] = nil
    end
    loadedModules = {}
    for _, key in ipairs({
        "PsychopatzCore/ConvoEngine/Dialogue",
        "PsychopatzCore/ConvoEngine/DialogueStories",
        "PsychopatzCore/ConvoEngine/DialogueQualityAudit",
        "PsychopatzCore/ConvoEngine/TopicRegistry",
        "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic",
        "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticAutocomplete",
        "DTCommon/Conversation/Pack",
        "PNC/ConvoEngine/Registry",
        "PNC/ConvoEngine/PNC_SemanticCatalog",
        "PNC/ConvoEngine/PNC_CoreSemanticPack",
        "PNC/ConvoEngine/Dialogue/ResponseCatalog",
        "PNC/ConvoEngine/Lexicon",
        "PNC/ConvoEngine/Dialogue/BackstoryEphemeralGenerator",
        "PNC/ConvoEngine/Social/Reaction_Pools",
    }) do
        package.loaded[key] = nil
    end
    for modName in pairs(package.loaded) do
        if type(modName) == "string" and (
            modName:find("^PsychopatzCore/ConvoEngine/NLU/")
            or modName:find("^PsychopatzCore/ConvoEngine/Social/")
            or modName:find("^PNC/ConvoEngine/SemanticCatalog/")
            or modName:find("^PNC/ConvoEngine/Intents/")
            or modName:find("^PNC/ConvoEngine/Social/Catalog")
            or modName:find("^DTCommon/Conversation/Topics/")
            or modName == "PsychopatzCore/ConvoEngine/Foundation"
        ) then
            package.loaded[modName] = nil
        end
    end
    if PsychopatzCore and PsychopatzCore.ConvoEngine then
        PsychopatzCore.ConvoEngine.Dialogue = nil
        PsychopatzCore.ConvoEngine.DialogueStories = nil
        PsychopatzCore.ConvoEngine.DialogueQualityAudit = nil
        PsychopatzCore.ConvoEngine.TopicRegistry = nil
        PsychopatzCore.ConvoEngine.NLU = nil
    end
    if DTCommon then
        DTCommon.ConversationPack = nil
    end
    if PNC and PNC.ConvoEngine then
        PNC.ConvoEngine.Catalog = nil
        PNC.ConvoEngine.CoreSemanticPack = nil
        PNC.ConvoEngine.ResponseCatalog = nil
        PNC.ConvoEngine.SocialReactions = nil
    end
end

local function countMapKeys(tbl)
    if type(tbl) ~= "table" then return 0 end
    local n = 0
    for _ in pairs(tbl) do n = n + 1 end
    return n
end

local function loadAllPacks(isReload)
    if isReload then
        clearLoadedModules()
    end
    local summary = {
        coreRuntime = coreRT,
        phRuntime = phRT,
        dtRuntime = dtRT,
        packs = 0,
        pools = 0,
        stories = 0,
        nlu = { loaded = false, concepts = 0, patterns = 0, speechActs = 0, datasets = 0, version = 0 },
        loadErrors = {},
        diagnostics = { errors = {}, warnings = {}, storyErrors = {}, storyWarnings = {} },
    }
    local function safeRequire(mod)
        loadedModules[#loadedModules + 1] = mod
        local ok, err = pcall(require, mod)
        if not ok then
            summary.loadErrors[#summary.loadErrors + 1] = mod .. ": " .. tostring(err):sub(1, 140)
        end
        return ok
    end

    -- Auto-load Core foundations and self-registering Dialogue packs.
    for _, dir in ipairs({
        "PsychopatzCore/ConvoEngine/Patterns",
        "PsychopatzCore/ConvoEngine/Beat",
        "PsychopatzCore/ConvoEngine/Behavior",
        "PsychopatzCore/ConvoEngine/UI",
    }) do
        for _, m in ipairs(listSharedLua(coreRoots, dir, false)) do safeRequire(m) end
    end
    for _, dir in ipairs({
        "PNC/ConvoEngine/Behavior",
        "PNC/ConvoEngine/Packs",
        "PNC/ConvoEngine/UI/Dialogue",
    }) do
        for _, m in ipairs(listSharedLua(phRoots, dir, false)) do safeRequire(m) end
    end

    local okDlg, d = pcall(require, "PsychopatzCore/ConvoEngine/Dialogue")
    Dialogue = okDlg and d or nil
    local okSt, s = pcall(require, "PsychopatzCore/ConvoEngine/DialogueStories")
    Stories = okSt and s or nil
    local okReg, phReg = pcall(require, "PNC/ConvoEngine/Registry")
    if okReg and type(phReg) == "table" and type(phReg.SyncCoreFoundation) == "function" then
        pcall(phReg.SyncCoreFoundation)
    end

    for _, m in ipairs(listSharedLua(coreRoots, "PsychopatzCore/Dialogue", true)) do
        if safeRequire(m) then summary.packs = summary.packs + 1 end
    end
    for _, m in ipairs(listSharedLua(phRoots, "PNC/Dialogue", true)) do
        if safeRequire(m) then summary.packs = summary.packs + 1 end
    end
    for _, m in ipairs(listSharedLua(dtRoots, "DTCommon/Dialogue", true)) do
        if safeRequire(m) then summary.packs = summary.packs + 1 end
    end

    local okCat, c = pcall(require, "PNC/ConvoEngine/Dialogue/ResponseCatalog")
    Catalog = okCat and c or nil
    local okLex, l = pcall(require, "PNC/ConvoEngine/Lexicon")
    Lexicon = okLex and l or nil
    local okGen, g = pcall(require, "PNC/ConvoEngine/Dialogue/BackstoryEphemeralGenerator")
    BackstoryGen = okGen and g or nil
    local okRP, rp = pcall(require, "PNC/ConvoEngine/Social/Reaction_Pools")
    ReactionPools = okRP and rp or nil
    local okQA, qa = pcall(require, "PsychopatzCore/ConvoEngine/DialogueQualityAudit")
    QualityAudit = okQA and qa or nil

    -- Real live NLU + Autocomplete + SemanticCatalog + CoreSemanticPack (1:1 parity).
    -- Match PZ mod load order: PsychopatzCore (NLU + TopicRegistry) before ProjectHoomans/DT catalogs.
    Semantics, Autocomplete, TopicRegistry, SemanticParser = nil, nil, nil, nil
    if safeRequire("PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic") then
        Semantics = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU or nil
        if Semantics then
            Autocomplete = Semantics.Autocomplete
            SemanticParser = Semantics.Parser
        end
    end
    safeRequire("PsychopatzCore/ConvoEngine/Foundation")
    if safeRequire("PsychopatzCore/ConvoEngine/TopicRegistry") then
        TopicRegistry = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.TopicRegistry or nil
    end
    safeRequire("PNC/ConvoEngine/PNC_SemanticCatalog")
    safeRequire("PNC/ConvoEngine/PNC_CoreSemanticPack")
    -- Invoke real DTCommon ConversationPack installer so DT topics, utterances & keywords register into TopicRegistry.
    local okDTP, dtPack = pcall(require, "DTCommon/Conversation/Pack")
    if okDTP and type(dtPack) == "table" and type(dtPack.Register) == "function" then
        local okReg = pcall(dtPack.Register, { quiet = true, force = isReload == true })
        if okReg then summary.packs = summary.packs + 1 end
    end
    if Autocomplete and type(Autocomplete.ResetCache) == "function" then
        pcall(Autocomplete.ResetCache)
    end
    if Semantics and Semantics.Registry then
        local reg = Semantics.Registry
        local ic = Semantics.IntentClassifier
        summary.nlu = {
            loaded = (Autocomplete ~= nil and type(Autocomplete.Suggest) == "function"),
            version = Autocomplete and Autocomplete.VERSION or 0,
            concepts = countMapKeys(reg.Concepts or reg.concepts),
            patterns = countMapKeys(reg.Patterns or reg.patterns),
            speechActs = countMapKeys(reg.SpeechActs or reg.speechActs),
            datasets = (ic and type(ic.DatasetOrder) == "table") and #ic.DatasetOrder or 0,
            revision = type(reg.GetRevision) == "function" and reg.GetRevision() or 0,
            conflicts = type(reg.Conflicts) == "table" and #reg.Conflicts or 0,
            sources = (Autocomplete and type(Autocomplete.ListSources) == "function") and Autocomplete.ListSources() or {},
        }
    end

    if Dialogue and type(Dialogue._pools) == "table" then
        local n = 0
        for _ in pairs(Dialogue._pools) do n = n + 1 end
        summary.pools = n
    end
    if Stories and type(Stories._stories) == "table" then
        local n = 0
        for _ in pairs(Stories._stories) do n = n + 1 end
        summary.stories = n
    end
    if Dialogue and type(Dialogue._diagnostics) == "table" then
        summary.diagnostics.errors = Dialogue._diagnostics.errors or {}
        summary.diagnostics.warnings = Dialogue._diagnostics.warnings or {}
    end
    if Stories and type(Stories._diagnostics) == "table" then
        summary.diagnostics.storyErrors = Stories._diagnostics.errors or {}
        summary.diagnostics.storyWarnings = Stories._diagnostics.warnings or {}
    end
    loadedSummary = summary
    return summary
end

loadAllPacks(false)

-- In-memory sandbox state (strictly detached from disk).
local function deepCopy(v, seen)
    if type(v) ~= "table" then return v end
    seen = seen or {}
    if seen[v] then return seen[v] end
    local out = {}
    seen[v] = out
    for k, item in pairs(v) do out[deepCopy(k, seen)] = deepCopy(item, seen) end
    return out
end

local originalSnapshot = nil
local state = { meta = {}, world = {}, player = {}, npcs = {} }
local ctxOverridesByNPC = {}
local tokOverridesByNPC = {}
local activeStoriesByNPC = {}
local historyByNPC = {}
local turnByNPC = {}

local function primaryBond(npc)
    local rels = type(npc.relationships) == "table" and npc.relationships or {}
    local p = state.player or {}
    local keys = {}
    if p.uuid then keys[#keys + 1] = "player:char:" .. tostring(p.uuid) end
    if p.username then keys[#keys + 1] = "player:user:" .. tostring(p.username) end
    for i = 1, #keys do
        if type(rels[keys[i]]) == "table" then return rels[keys[i]], keys[i] end
    end
    for k, v in pairs(rels) do
        if type(v) == "table" then return v, k end
    end
    return { approval = 0, respect = 0, familiarity = 0 }, "player:sandbox"
end

local function computeStance(npc, bond)
    if npc.stance and npc.stance ~= "neutral" then return npc.stance end
    local approval = tonumber(bond and bond.approval) or 0
    if Dialogue and type(Dialogue.ResolveStance) == "function" then
        return Dialogue.ResolveStance({
            approval = approval,
            archetype = npc.archetypeID,
            relBond = npc.relBond or (type(bond and bond.bond) == "table" and bond.bond.kind or nil),
            bondClass = npc.bondClass or (type(bond and bond.bond) == "table" and bond.bond.class or nil),
            isEstranged = npc.isEstranged == true,
        })
    end
    if npc.archetypeID == "looter" and approval < 20 then return "negative" end
    if approval >= 25 then return "positive" end
    if approval <= -20 then return "negative" end
    return "neutral"
end

local function resolveHometown(npc)
    if npc.hometown and npc.hometown ~= "" then return npc.hometown end
    if BackstoryGen and type(BackstoryGen.Generate) == "function" then
        local ok, prof = pcall(BackstoryGen.Generate, npc)
        if ok and type(prof) == "table" and prof.hometown then
            return prof.hometown
        end
    end
    return "Kentucky"
end

local function sortedSetKeys(set)
    local out = {}
    for k in pairs(set) do out[#out + 1] = tostring(k) end
    table.sort(out, function(a, b) return a < b end)
    return out
end

local FIELD_GROUPS = {
    -- Relationship
    relTier = "Relationship", relationshipTier = "Relationship", relBond = "Relationship",
    bondClass = "Relationship", bondKind = "Relationship", isEstranged = "Relationship",
    relationQuadrant = "Relationship", isFirstMeet = "Relationship",
    isColonist = "Relationship", isCompanion = "Relationship", sameFaction = "Relationship",
    topAnchorType = "Relationship", identityTrust = "Relationship", isCrossGroup = "Relationship",
    familiarity = "Relationship", effectiveFamiliarity = "Relationship", trust = "Relationship",
    approval = "Relationship", hasMate = "Relationship", hasBondedGroupKin = "Relationship",
    hasPendingRequest = "Relationship", hasPlayerName = "Relationship", revealName = "Relationship",
    -- Mood & Needs
    mood = "Mood & Needs", annoyance = "Mood & Needs", annoyed = "Mood & Needs",
    fed_up = "Mood & Needs", tired = "Mood & Needs", hungry = "Mood & Needs",
    needType = "Mood & Needs", needUrgency = "Mood & Needs",
    emotionType = "Mood & Needs", emotionUrgency = "Mood & Needs",
    activity = "Mood & Needs", stateSitting = "Mood & Needs", stateSleeping = "Mood & Needs",
    stateWorking = "Mood & Needs", busy = "Mood & Needs",
    stance = "Mood & Needs", socialStyle = "Mood & Needs", voiceRegister = "Mood & Needs",
    traits = "Mood & Needs", notTraits = "Mood & Needs", playerTraits = "Mood & Needs",
    -- Personality
    personalitySociability = "Personality", personalityLoyalty = "Personality",
    personalityAggression = "Personality", personalityCompassion = "Personality",
    personalityBravery = "Personality", personalityMaterialism = "Personality",
    personalityForgiveness = "Personality",
    -- Combat & Medical
    injured = "Combat & Medical", speakerInjured = "Combat & Medical", healthState = "Combat & Medical",
    combatStyle = "Combat & Medical", combatWeaponFamily = "Combat & Medical",
    combatWeaponNamed = "Combat & Medical", combatWoundType = "Combat & Medical",
    combatHitZone = "Combat & Medical", combatSkillBand = "Combat & Medical",
    combatTagTeamStomp = "Combat & Medical", combatReactionRole = "Combat & Medical",
    bandageStatus = "Combat & Medical", downedAudience = "Combat & Medical",
    downedNeed = "Combat & Medical", downedVitalityPhase = "Combat & Medical",
    hordePhase = "Combat & Medical",
    -- World & Time
    timeOfDay = "World & Time", isNightOrDusk = "World & Time", milestoneStage = "World & Time",
    raining = "World & Time", foggy = "World & Time", snowing = "World & Time",
    wind = "World & Time", hot = "World & Time", cold = "World & Time",
    placeInSettlement = "World & Time", baseEstablished = "World & Time",
    envTopic = "World & Time", env = "World & Time",
    -- Channel & Routing
    channel = "Channel & Routing", channelMedium = "Channel & Routing",
    signalQuality = "Channel & Routing", channelSignalQuality = "Channel & Routing",
    signal = "Channel & Routing", role = "Channel & Routing", kind = "Channel & Routing",
    action = "Channel & Routing", topic = "Channel & Routing", previousTopic = "Channel & Routing",
    eventType = "Channel & Routing", commandID = "Channel & Routing", commandOutcome = "Channel & Routing",
    interjectionKind = "Channel & Routing", subject = "Channel & Routing", route = "Channel & Routing",
    reasonClass = "Channel & Routing", rejectReason = "Channel & Routing",
    giftDisposition = "Channel & Routing", giftVariant = "Channel & Routing",
    epistemicProvenance = "Channel & Routing", firsthand = "Channel & Routing",
    alreadyDisclosed = "Channel & Routing", repeated = "Channel & Routing",
    askCount = "Channel & Routing", didTrade = "Channel & Routing",
    refused = "Channel & Routing", truthful = "Channel & Routing",
    knows = "Channel & Routing", missing = "Channel & Routing",
}

local SET_FIELDS = {
    traits = true, notTraits = true, playerTraits = true,
    knows = true, missing = true, env = true,
}

local NUMBER_FIELDS = {
    askCount = true, familiarity = true, effectiveFamiliarity = true,
    trust = true, approval = true,
}

local function timeOfDayFromHour(hr)
    hr = tonumber(hr) or 12
    if hr >= 5 and hr < 8 then return "dawn" end
    if hr >= 8 and hr < 12 then return "morning" end
    if hr >= 12 and hr < 18 then return "afternoon" end
    if hr >= 18 and hr < 21 then return "dusk" end
    return "night"
end

local function buildDynamicCatalog()
    local poolIDs = {}
    local enumSets = {
        action = {}, combatStyle = {}, combatWeaponFamily = {}, combatWoundType = {},
        hordePhase = {}, activity = {}, mood = {}, interjectionKind = {}, relBond = {},
        milestoneStage = {}, downedNeed = {}, downedVitalityPhase = {}, needType = {},
        needUrgency = {}, eventType = {}, voiceRegister = {}, healthState = {},
    }
    local rolesByPool = {}
    local fieldMeta = {}
    local fieldsByPool = {}
    local tokensByPool = {}
    local allTokensSet = {}

    if Dialogue and type(Dialogue._pools) == "table" then
        for pid, pool in pairs(Dialogue._pools) do
            poolIDs[#poolIDs + 1] = pid
            local rset, fset, tset = {}, {}, {}
            for _, v in ipairs(pool.variants or pool.sortedAll or {}) do
                local w = v.when
                if type(w) == "table" then
                    for field, set in pairs(enumSets) do
                        local val = w[field]
                        if type(val) == "string" then
                            set[val] = true
                        elseif type(val) == "table" then
                            for _, item in ipairs(val) do
                                if type(item) == "string" then set[item] = true end
                            end
                        end
                    end
                    for k, val in pairs(w) do
                        if k == "requiresTokens" and type(val) == "table" then
                            for _, tok in ipairs(val) do
                                if type(tok) == "string" and tok ~= "" then
                                    tset[tok] = true
                                    allTokensSet[tok] = true
                                end
                            end
                        else
                            fset[k] = true
                            local m = fieldMeta[k]
                            if not m then
                                m = { types = {}, vals = {}, pools = {}, minVal = nil, maxVal = nil }
                                fieldMeta[k] = m
                            end
                            m.types[type(val)] = true
                            m.pools[pid] = true
                            if type(val) == "string" then
                                m.vals[val] = true
                            elseif type(val) == "number" then
                                if m.minVal == nil or val < m.minVal then m.minVal = val end
                                if m.maxVal == nil or val > m.maxVal then m.maxVal = val end
                            elseif type(val) == "table" then
                                for tk, tv in pairs(val) do
                                    if type(tk) == "number" and type(tv) == "string" then
                                        m.vals[tv] = true
                                    elseif type(tk) == "string" and (tk == "min" or tk == "max") and type(tv) == "number" then
                                        if m.minVal == nil or tv < m.minVal then m.minVal = tv end
                                        if m.maxVal == nil or tv > m.maxVal then m.maxVal = tv end
                                    elseif type(tk) == "string" then
                                        m.vals[tk] = true
                                    end
                                end
                            end
                        end
                    end
                    local cr = w.combatReactionRole
                    if type(cr) == "string" then
                        rset[cr] = true
                    elseif type(cr) == "table" then
                        for _, item in ipairs(cr) do
                            if type(item) == "string" then rset[item] = true end
                        end
                    end
                end
            end
            local rlist = sortedSetKeys(rset)
            if #rlist > 0 then rolesByPool[pid] = rlist end
            local flist = sortedSetKeys(fset)
            if #flist > 0 then fieldsByPool[pid] = flist end
            local tlist = sortedSetKeys(tset)
            if #tlist > 0 then tokensByPool[pid] = tlist end
        end
    end
    table.sort(poolIDs, function(a, b) return a < b end)
    local enums = {}
    for k, set in pairs(enumSets) do enums[k] = sortedSetKeys(set) end

    local schemaKeys = sortedSetKeys(fieldMeta)
    local schema = {}
    for i = 1, #schemaKeys do
        local key = schemaKeys[i]
        local m = fieldMeta[key]
        local opts = sortedSetKeys(m.vals)
        local pcount = 0
        for _ in pairs(m.pools) do pcount = pcount + 1 end
        local kind = "string"
        if SET_FIELDS[key] then
            kind = "set"
        elseif NUMBER_FIELDS[key] or (m.types["number"] and not m.types["string"]) then
            kind = "number"
        elseif m.types["boolean"] and not m.types["string"] and not m.types["table"] then
            kind = "bool"
        elseif #opts > 0 and #opts <= 60 then
            kind = "enum"
        end
        schema[#schema + 1] = {
            key = key,
            group = FIELD_GROUPS[key] or "Discovered",
            kind = kind,
            options = (#opts <= 250) and opts or {},
            optionCount = #opts,
            poolCount = pcount,
            min = m.minVal,
            max = m.maxVal,
        }
    end
    return {
        poolCount = #poolIDs,
        pools = poolIDs,
        enums = enums,
        rolesByPool = rolesByPool,
        schema = schema,
        fieldsByPool = fieldsByPool,
        tokensByPool = tokensByPool,
        allTokens = sortedSetKeys(allTokensSet),
        eventPresets = {
            { id = "zombie_kill_witnessed", label = "Player Killed Zombie", pool = "semantic.combat.kill.witness.practical", role = "witness" },
            { id = "zombie_kill_self", label = "NPC Killed Zombie", pool = "semantic.combat.kill.killer.practical", role = "killer" },
            { id = "zombie_horde_detected", label = "Horde Started", pool = "semantic.combat.horde", eventType = "zombie_horde_detected", hordePhase = "started" },
            { id = "combat_awareness", label = "Zombies Nearby", pool = "semantic.combat.ally_warn.callout.zombie", eventType = "combat_awareness" },
            { id = "witnessed_teammate_hurt", label = "Teammate Hurt", pool = "semantic.medical.distress.teammate" },
            { id = "incapacitated_call", label = "NPC Downed Call", pool = "semantic.medical.distress.call" },
            { id = "player_assaulted_npc", label = "Friendly Fire Push", pool = "semantic.combat.assault.friendly_fire", assaultKind = "friendly_push" },
            { id = "world_looter_toll", label = "Looter Toll Demand", pool = "semantic.world.toll.demand" },
            { id = "combat_flee", label = "Combat Flee", pool = "semantic.combat.flee" },
            { id = "combat_surrender", label = "Combat Surrender", pool = "semantic.combat.surrender" },
            { id = "house_alarm", label = "House Alarm", pool = "semantic.world.alarm.react", role = "house_alarm_open" },
            { id = "power_shutoff", label = "Power Shutoff", pool = "semantic.world.utility.outage", role = "power_shutoff_open" },
            { id = "water_shutoff", label = "Water Shutoff", pool = "semantic.world.utility.outage", role = "water_shutoff_open" },
            { id = "world_weather_beat", label = "Weather / Rain", pool = "semantic.world.weather.rain" },
            { id = "chopper_shelter", label = "Chopper Overhead", pool = "semantic.ambient.chopper_shelter.enter" },
            { id = "ambient_stranger_encounter", label = "Stranger Encounter", pool = "semantic.social.stranger.encounter" },
            { id = "group_interjection", label = "Group Interjection", pool = "group.interjection", interjectionKind = "chime_in" },
            { id = "ambient_group_banter", label = "Group Banter", pool = "semantic.banter.group" },
            { id = "chronology_milestone_beat", label = "Time Milestone", pool = "semantic.world.chronology.milestone" },
            { id = "emote_clap", label = "Player Emote: Clap", pool = "semantic.emote.reply", action = "clap" },
            { id = "emote_wave", label = "Player Emote: Wave", pool = "semantic.emote.reply", action = "wavehi" },
            { id = "emote_salute", label = "Player Emote: Salute", pool = "semantic.emote.reply", action = "salute" },
        },
    }
end

local function buildContext(npc, overrides)
    local bond = primaryBond(npc)
    local approval = tonumber(bond.approval) or 0
    local stance = computeStance(npc, bond)
    local traits = type(npc.traits) == "table" and deepCopy(npc.traits) or {}
    local role = tostring(npc.role or npc.archetypeID or "survivor")
    local socialRole = (stance == "positive") and "friendly" or ((stance == "negative") and "guarded" or "neutral")
    local hometown = resolveHometown(npc)
    local w = state.world or {}
    local p = state.player or {}
    local pNeeds = type(p.needs) == "table" and p.needs or {}
    local nNeeds = type(npc.needs) == "table" and npc.needs or {}
    local playerName = p.displayName or "Survivor"
    local tod = tonumber(w.timeOfDay)
    local todEnum = type(w.timeOfDay) == "string" and w.timeOfDay or timeOfDayFromHour(tod or (w.isNight and 22.0 or 12.0))
    local isNight = w.isNight == true or (tod ~= nil and (tod >= 20 or tod < 6)) or todEnum == "night"
    local weather = tostring(w.weather or "clear")
    local nearbyZ = tonumber(w.nearbyZombies) or 0
    local groupSz = tonumber(w.groupSize) or 1
    local mood = npc.mood or "calm"
    local relBond = npc.relBond or (type(bond.bond) == "table" and bond.bond.kind or nil)
    local bondClass = npc.bondClass or (type(bond.bond) == "table" and bond.bond.class or nil)
    local ctx = {
        npcID = npc.id,
        role = role,
        archetype = npc.archetypeID,
        socialRole = socialRole,
        socialStyle = npc.socialStyle or "neutral",
        stance = stance,
        mood = mood,
        traits = traits,
        injured = npc.injured == true,
        healthState = npc.healthState or (npc.injured and "injured" or nil),
        activity = npc.activity,
        stateSitting = npc.stateSitting == true,
        stateSleeping = npc.stateSleeping == true,
        stateWorking = npc.stateWorking == true or npc.activity == "working",
        busy = npc.busy == true,
        combatStyle = npc.combatStyle,
        combatWeaponFamily = npc.combatWeaponFamily,
        combatWoundType = npc.combatWoundType,
        voiceRegister = npc.voiceRegister,
        relBond = relBond,
        bondClass = bondClass,
        isEstranged = npc.isEstranged == true,
        approval = approval,
        familiarity = tonumber(bond.familiarity) or 0,
        respect = tonumber(bond.respect) or 0,
        isNightOrDusk = isNight,
        timeOfDay = todEnum,
        hour = tod or (isNight and 22.0 or 12.0),
        day = tonumber(w.day) or math.floor((tonumber(w.worldAgeHours) or 48) / 24),
        powerOn = w.power ~= false,
        waterOn = w.water ~= false,
        weather = weather,
        raining = w.raining == true or weather == "rain" or weather == "storm",
        foggy = w.foggy == true or weather == "fog",
        snowing = w.snowing == true or weather == "snow",
        wind = w.wind == true or weather == "storm",
        hot = w.hot == true,
        cold = w.cold == true,
        placeInSettlement = w.placeInSettlement == true,
        worldAgeHours = tonumber(w.worldAgeHours) or 48,
        nearbyZombies = nearbyZ,
        hordePhase = (w.hordePhase and w.hordePhase ~= "" and w.hordePhase ~= "none") and w.hordePhase or nil,
        groupSize = groupSz,
        hasBondedGroupKin = w.hasBondedGroupKin == true,
        interjectionKind = npc.interjectionKind,
        moodCheerful = (mood == "cheerful"),
        annoyed = (mood == "annoyed" or mood == "fed_up"),
        npcAnnoyed = (mood == "annoyed" or mood == "fed_up"),
        fed_up = (mood == "fed_up"),
        npcFedUp = (mood == "fed_up"),
        tired = (mood == "tired" or (tonumber(nNeeds.fatigue) or 0) >= 0.7),
        milestoneStage = w.milestoneStage,
        playerHunger = tonumber(pNeeds.hunger) or 0,
        playerThirst = tonumber(pNeeds.thirst) or 0,
        playerFatigue = tonumber(pNeeds.fatigue) or 0,
        action = p.lastEmote,
    }
    -- Reuse real Dialogue.ProjectPersonalityContext so personality* bands match live play 1:1.
    if Dialogue and type(Dialogue.ProjectPersonalityContext) == "function" and type(npc.personality) == "table" then
        Dialogue.ProjectPersonalityContext(npc.personality, ctx)
    end
    -- Apply dynamic per-NPC ctx.* overrides (tri-state: unset vs true/false/value).
    local npcCtx = ctxOverridesByNPC[npc.id]
    if type(npcCtx) == "table" then
        for k, v in pairs(npcCtx) do
            ctx[k] = v
        end
    end
    if type(overrides) == "table" then
        for k, v in pairs(overrides) do
            if v ~= nil and v ~= "" then ctx[k] = v end
        end
    end
    local tokens = {
        ["speaker.name"] = npc.name or npc.id,
        ["npc.name"] = npc.name or npc.id,
        ["listener.name"] = playerName,
        ["player.name"] = playerName,
        ["npc.hometown"] = hometown,
        ["floor.speaker_name"] = npc.name or npc.id,
        ["count"] = tostring(nearbyZ > 0 and nearbyZ or 1),
    }
    local npcTok = tokOverridesByNPC[npc.id]
    if type(npcTok) == "table" then
        for k, v in pairs(npcTok) do
            tokens[k] = v
        end
    end
    ctx.tokens = tokens
    return ctx, tokens, bond, stance, hometown
end

local function classifyUtterance(text)
    local low = tostring(text or ""):lower()
    if low:find("bye") or low:find("later") or low:find("see ya") or low:find("gotta go") or low:find("leave") then
        return "semantic.social.farewell.depart", "farewell"
    end
    if low:find("name") or low:find("who are you") then
        return "semantic.question.identity", "identity"
    end
    if low:find("where.*from") or low:find("hometown") or low:find("live before") then
        return "semantic.question.backstory", "backstory"
    end
    if low:find("thank") or low:find("appreciate") or low:find("cheers") then
        return "semantic.thanks", "thanks"
    end
    if low:find("sorry") or low:find("apolog") or low:find("my bad") then
        return "semantic.apology", "apology"
    end
    if low:find("hurt") or low:find("injur") or low:find("bleed") or low:find("wound") or low:find("how are you") or low:find("okay") then
        return "semantic.social.checkin", "wellbeing"
    end
    if low:find("follow") or low:find("come with") or low:find("stay close") then
        return "command.follow.redundant", "command_follow"
    end
    if low:find("danger") or low:find("zombie") or low:find("walker") or low:find("horde") or low:find("run") then
        return "semantic.conversation.safety", "safety"
    end
    if low:find("rumor") or low:find("news") or low:find("hear anything") or low:find("gossip") then
        return "semantic.social.npc_exchange.gossip", "gossip"
    end
    if low:find("trade") or low:find("sell") or low:find("buy") or low:find("supplies") then
        return "semantic.social.world_loot", "trade"
    end
    if low:find("hello") or low:find("hi") or low:find("hey") or low:find("morning") or low:find("sup") then
        return "semantic.social.street", "greeting"
    end
    return "semantic.social.stranger.encounter", "encounter"
end

local SEMANTIC_INTENT_POOLS = {
    FAREWELL = { "semantic.social.farewell.depart", "farewell" },
    GREET = { "semantic.social.street", "greet" },
    THANK = { "semantic.thanks", "thanks" },
    APOLOGIZE = { "semantic.apology", "apology" },
    COMPLIMENT = { "semantic.social.street", "compliment" },
    INSULT = { "semantic.social.street", "insult" },
    THREATEN = { "semantic.conversation.safety", "threaten" },
    ASK_WELLBEING = { "semantic.social.checkin", "wellbeing" },
    TRADE = { "semantic.social.world_loot", "trade" },
    GOSSIP = { "semantic.social.npc_exchange.gossip", "gossip" },
    FOLLOW = { "command.follow.redundant", "command_follow" },
    GIVE = { "semantic.social.world_loot", "gift" },
}

local function parseWithLiveNLU(text, npc, ctx)
    if not SemanticParser or type(SemanticParser.ParseCandidates) ~= "function" then return nil end
    if not tostring(text or ""):match("%S") then return nil end
    local participants = {}
    if npc then
        local nm = tostring(npc.name or npc.id or "")
        local first = nm:match("^(%S+)") or nm
        if nm ~= "" then
            participants[#participants + 1] = { id = npc.id, name = nm, fullName = nm, firstName = first }
        end
    end
    local okP, bundle = pcall(SemanticParser.ParseCandidates, tostring(text), {
        groupParticipants = participants,
        capabilities = { "hoomans.social" },
        context = ctx,
        maxCandidates = 2,
        enableSurfaceRecovery = false,
    })
    if not okP or type(bundle) ~= "table" or type(bundle.selected) ~= "table" then return nil end
    local sel = bundle.selected
    local ir = type(sel.ir) == "table" and sel.ir or {}
    return {
        confidence = tonumber(sel.confidence) or 0,
        intent = ir.intent,
        speechAct = ir.speechAct,
        action = ir.action,
        topic = ir.topic,
        patternID = sel.patternID,
    }
end

local function routeParsedUtterance(parsed, text)
    if type(parsed) == "table" then
        local pat = tostring(parsed.patternID or ""):lower()
        local act = tostring(parsed.action or ""):upper()
        local intent = tostring(parsed.intent or ""):upper()
        local sa = tostring(parsed.speechAct or ""):upper()
        if pat:find("backstory") or pat:find("hometown") or pat:find("origin") then
            return "semantic.question.backstory", "backstory"
        end
        if pat:find("identity") or pat:find("name") or pat:find("surname") or pat:find("nickname") or pat:find("faction") then
            return "semantic.question.identity", "identity"
        end
        if pat:find("wellbeing") or pat:find("injury") or pat:find("hurt") then
            return "semantic.social.checkin", "wellbeing"
        end
        if pat:find("farewell") or sa == "FAREWELL" or intent == "FAREWELL" then
            return "semantic.social.farewell.depart", "farewell"
        end
        if SEMANTIC_INTENT_POOLS[act] then
            return SEMANTIC_INTENT_POOLS[act][1], SEMANTIC_INTENT_POOLS[act][2]
        end
        if SEMANTIC_INTENT_POOLS[sa] then
            return SEMANTIC_INTENT_POOLS[sa][1], SEMANTIC_INTENT_POOLS[sa][2]
        end
        if SEMANTIC_INTENT_POOLS[intent] then
            return SEMANTIC_INTENT_POOLS[intent][1], SEMANTIC_INTENT_POOLS[intent][2]
        end
    end
    return classifyUtterance(text)
end

local function selectReply(npc, text, wantExplain, opts)
    opts = type(opts) == "table" and opts or {}
    local overrides = type(opts.overrides) == "table" and opts.overrides or nil
    local ctx, tokens, bond, stance = buildContext(npc, overrides)
    local poolID, intent, parsed
    if opts.poolID and opts.poolID ~= "" then
        poolID, intent = tostring(opts.poolID), tostring(opts.eventType or "direct_pool")
    elseif opts.eventType and opts.eventType ~= "" then
        local resolved = nil
        if ReactionPools and type(ReactionPools.PoolFor) == "function" then
            local okR, rp = pcall(ReactionPools.PoolFor, { eventType = opts.eventType, context = ctx })
            if okR and type(rp) == "string" and rp ~= "" then resolved = rp end
        end
        poolID = resolved or tostring(opts.eventType)
        intent = tostring(opts.eventType)
    else
        parsed = parseWithLiveNLU(text, npc, ctx)
        poolID, intent = routeParsedUtterance(parsed, text)
    end
    local turn = (turnByNPC[npc.id] or 0) + 1
    turnByNPC[npc.id] = turn
    local salt = tostring(npc.id) .. ":" .. tostring(turn) .. ":" .. tostring(text or intent)

    local candidates = { poolID }
    if not opts.strictPool then
        candidates[#candidates + 1] = "semantic.social.street"
        candidates[#candidates + 1] = "semantic.social.stranger.encounter"
        candidates[#candidates + 1] = "semantic.social.npc_exchange.chat"
    end
    local replyText, variantID, chosenPool, source = nil, nil, nil, "none"
    local skippedPools = {}
    for i = 1, #candidates do
        local pid = candidates[i]
        local hasPool = Dialogue and type(Dialogue.HasPool) == "function" and Dialogue.HasPool(pid)
        if hasPool then
            local t, vid = Dialogue.Select(pid, ctx, tokens, salt)
            if type(t) == "string" and t ~= "" then
                replyText, variantID, chosenPool, source = t, vid, pid, "Dialogue.Select"
                break
            else
                skippedPools[#skippedPools + 1] = { pool = pid, reason = "no_matching_variant" }
            end
        elseif i == 1 then
            skippedPools[#skippedPools + 1] = { pool = pid, reason = "pool_not_found" }
        end
        if not replyText and Catalog and type(Catalog.Select) == "function" then
            local sel = Catalog.Select(pid, ctx, salt)
            if type(sel) == "table" and (sel.text or sel.fallback) then
                replyText = sel.text or sel.fallback
                variantID = sel.id
                chosenPool = pid
                source = "ResponseCatalog.Select"
                break
            end
        end
    end

    local explain = nil
    if wantExplain and Dialogue and type(Dialogue.Explain) == "function" and chosenPool then
        local okEx, ex = pcall(Dialogue.Explain, chosenPool, ctx, tokens)
        if okEx and type(ex) == "table" then
            explain = {
                poolID = ex.poolID or chosenPool,
                stance = ex.stance or stance,
                skippedPools = skippedPools,
                matched = ex.matched or {},
                rejected = ex.rejected or {},
            }
        end
    end

    if replyText and Lexicon and type(Lexicon.Expand) == "function" then
        local ok, expanded = pcall(Lexicon.Expand, replyText, ctx, tokens, { salt = salt })
        if ok and type(expanded) == "string" and expanded ~= "" then
            replyText = expanded
        end
    end
    if not replyText then
        replyText = "..."
        source = "fallback"
    end

    historyByNPC[npc.id] = historyByNPC[npc.id] or {}
    local hist = historyByNPC[npc.id]
    hist[#hist + 1] = { player = text, npc = replyText, pool = chosenPool, variant = variantID }
    if #hist > 30 then table.remove(hist, 1) end

    return {
        npcId = npc.id,
        npcName = npc.name or npc.id,
        reply = replyText,
        trace = {
            intent = intent,
            requestedPool = poolID,
            chosenPool = chosenPool,
            variant = variantID,
            source = source,
            stance = stance,
            mood = ctx.mood,
            approval = tonumber(bond.approval) or 0,
            turn = turn,
            parse = parsed,
        },
        parse = parsed,
        explain = explain,
    }
end

local function parseScalar(raw)
    if raw == "true" then return true end
    if raw == "false" then return false end
    if raw == "nil" or raw == "null" then return nil end
    local n = tonumber(raw)
    if n ~= nil then return n end
    return raw
end

local function applySet(npcId, path, rawVal)
    local scope, field = tostring(path or ""):match("^([%w_]+)%.(.+)$")
    if not scope or not field then return false, "use scope.field (npc.*, player.*, world.*, bond.*)" end
    local val = parseScalar(rawVal)
    if scope == "ctx" then
        ctxOverridesByNPC[npcId] = ctxOverridesByNPC[npcId] or {}
        if SET_FIELDS[field] and type(rawVal) == "string" then
            local list = {}
            for item in rawVal:gmatch("[^,]+") do
                local t = item:match("^%s*(.-)%s*$")
                if t ~= "" then list[#list + 1] = t end
            end
            ctxOverridesByNPC[npcId][field] = (#list > 0) and list or nil
            return true, { path = path, value = ctxOverridesByNPC[npcId][field] }
        end
        ctxOverridesByNPC[npcId][field] = val
        return true, { path = path, value = val }
    elseif scope == "tok" then
        tokOverridesByNPC[npcId] = tokOverridesByNPC[npcId] or {}
        if rawVal == nil or rawVal == "" or rawVal == "nil" or rawVal == "null" then
            tokOverridesByNPC[npcId][field] = nil
            return true, { path = path, value = nil }
        end
        tokOverridesByNPC[npcId][field] = tostring(rawVal)
        return true, { path = path, value = tostring(rawVal) }
    elseif scope == "world" then
        state.world[field] = val
        return true, { path = path, value = val }
    elseif scope == "player" then
        if field:sub(1, 6) == "needs." then
            state.player.needs = state.player.needs or {}
            state.player.needs[field:sub(7)] = val
        else
            state.player[field] = val
        end
        return true, { path = path, value = val }
    elseif scope == "npc" then
        local npc = state.npcs[npcId]
        if not npc then return false, "unknown npc" end
        if field == "traits+" then
            npc.traits = npc.traits or {}
            npc.traits[#npc.traits + 1] = tostring(rawVal)
        elseif field == "traits-" then
            if type(npc.traits) == "table" then
                for i = #npc.traits, 1, -1 do
                    if npc.traits[i] == tostring(rawVal) then table.remove(npc.traits, i) end
                end
            end
        elseif field:sub(1, 6) == "needs." then
            npc.needs = npc.needs or {}
            npc.needs[field:sub(7)] = val
        else
            npc[field] = val
        end
        return true, { path = path, value = val }
    elseif scope == "bond" then
        local npc = state.npcs[npcId]
        if not npc then return false, "unknown npc" end
        local bond, bkey = primaryBond(npc)
        npc.relationships = npc.relationships or {}
        npc.relationships[bkey] = bond
        bond[field] = val
        return true, { path = path, value = val }
    end
    return false, "unknown scope: " .. tostring(scope)
end

local function applyUnset(npcId, path)
    local scope, field = tostring(path or ""):match("^([%w_]+)%.(.+)$")
    if not scope or not field then return false, "use scope.field" end
    if scope == "ctx" then
        if ctxOverridesByNPC[npcId] then ctxOverridesByNPC[npcId][field] = nil end
        return true, { path = path }
    elseif scope == "tok" then
        if tokOverridesByNPC[npcId] then tokOverridesByNPC[npcId][field] = nil end
        return true, { path = path }
    elseif scope == "npc" then
        local npc = state.npcs[npcId]
        local orig = originalSnapshot and originalSnapshot.npcs and originalSnapshot.npcs[npcId]
        if npc then npc[field] = orig and deepCopy(orig[field]) or nil end
        return true, { path = path }
    elseif scope == "world" then
        local orig = originalSnapshot and originalSnapshot.world
        state.world[field] = orig and deepCopy(orig[field]) or nil
        return true, { path = path }
    end
    return false, "cannot unset scope: " .. tostring(scope)
end

local function buildPlayerAdapter(p)
    local raw = (type(p) == "table" and type(p.inventoryItems) == "table") and p.inventoryItems or {}
    if #raw == 0 and type(p) == "table" and type(p.inventorySample) == "table" then
        raw = p.inventorySample
    end
    local items = {}
    for i = 1, #raw do
        local label = tostring(raw[i] or "")
        if label ~= "" then
            items[#items + 1] = {
                getDisplayName = function() return label end,
                getName = function() return label end,
            }
        end
    end
    local list = {
        size = function() return #items end,
        get = function(_self, idx) return items[(tonumber(idx) or 0) + 1] end,
    }
    local inv = {
        getItems = function() return list end,
    }
    return {
        getInventory = function() return inv end,
    }
end

local function runAutocomplete(npc, text, limit, extraOpts)
    if not Autocomplete or type(Autocomplete.Suggest) ~= "function" then
        return { available = false, error = "autocomplete_unavailable", items = {} }
    end
    local ctx = npc and buildContext(npc) or {}
    local participants = {}
    if npc then
        local nm = tostring(npc.name or npc.id or "")
        local first = nm:match("^(%S+)") or nm
        if nm ~= "" then
            participants[#participants + 1] = {
                id = npc.id,
                name = nm,
                fullName = nm,
                firstName = first,
            }
        end
    end
    local activeSuggestions = nil
    if TopicRegistry and type(TopicRegistry.BuildSuggestions) == "function" then
        local okSug, rows = pcall(TopicRegistry.BuildSuggestions, ctx)
        if okSug and type(rows) == "table" and #rows > 0 then
            activeSuggestions = {}
            for i = 1, #rows do
                local r = rows[i]
                if type(r) == "table" and type(r.utterance) == "string" and r.utterance ~= "" then
                    activeSuggestions[#activeSuggestions + 1] = r.utterance
                end
            end
            if #activeSuggestions == 0 then activeSuggestions = nil end
        end
    end
    local caps = (type(extraOpts) == "table" and type(extraOpts.capabilities) == "table")
        and extraOpts.capabilities or { "hoomans.social" }
    local opts = {
        limit = tonumber(limit) or Autocomplete.DEFAULT_LIMIT or 4,
        groupParticipants = participants,
        activeSuggestions = activeSuggestions,
        context = ctx,
        capabilities = caps,
        player = buildPlayerAdapter(state and state.player or nil),
    }
    local ok, items = pcall(Autocomplete.Suggest, tostring(text or ""), opts)
    if not ok then
        return { available = false, error = tostring(items), items = {} }
    end
    if type(items) == "table" and type(Autocomplete.FormatChipTitle) == "function" then
        for i = 1, #items do
            local it = items[i]
            if type(it) == "table" then
                it.chipTitle = Autocomplete.FormatChipTitle(it, text)
            end
        end
    end
    local parse = nil
    if SemanticParser and type(SemanticParser.ParseCandidates) == "function" and tostring(text or ""):match("%S") then
        local okP, bundle = pcall(SemanticParser.ParseCandidates, tostring(text or ""), {
            groupParticipants = participants,
            capabilities = caps,
            context = ctx,
            maxCandidates = 2,
            enableSurfaceRecovery = false,
        })
        if okP and type(bundle) == "table" and type(bundle.selected) == "table" then
            local sel = bundle.selected
            local ir = type(sel.ir) == "table" and sel.ir or {}
            parse = {
                confidence = tonumber(sel.confidence) or 0,
                intent = ir.intent,
                speechAct = ir.speechAct,
                action = ir.action,
                patternID = sel.patternID,
            }
        end
    end
    return {
        available = true,
        version = Autocomplete.VERSION,
        items = items or {},
        parse = parse,
        inventoryCount = (state and state.player and type(state.player.inventoryItems) == "table") and #state.player.inventoryItems or 0,
        activeSuggestionCount = activeSuggestions and #activeSuggestions or 0,
    }
end

local function synthesizeVariantContext(when)
    local ctx, tokens = {}, {}
    if type(when) ~= "table" then return ctx, tokens end
    for k, val in pairs(when) do
        if k == "requiresTokens" and type(val) == "table" then
            for _, tname in ipairs(val) do
                if type(tname) == "string" and tname ~= "" then
                    tokens[tname] = "SAMPLE_" .. tname
                end
            end
        elseif k == "traits" or k == "playerTraits" or k == "knows" or k == "env" then
            ctx[k] = (type(val) == "table") and deepCopy(val) or { val }
        elseif k == "notTraits" or k == "missing" then
            -- Leave unset so negative constraints pass cleanly.
        elseif k == "minFamiliarity" then
            ctx.familiarity = tonumber(val) or 0
            ctx.effectiveFamiliarity = tonumber(val) or 0
        elseif k == "maxFamiliarity" then
            ctx.familiarity = math.max(0, (tonumber(val) or 0))
            ctx.effectiveFamiliarity = math.max(0, (tonumber(val) or 0))
        elseif k == "minTrust" then
            ctx.trust = tonumber(val) or 0
        elseif k == "maxTrust" then
            ctx.trust = tonumber(val) or 0
        elseif k == "minApproval" then
            ctx.approval = tonumber(val) or 0
        elseif k == "maxApproval" then
            ctx.approval = tonumber(val) or 0
        elseif k == "minAskCount" then
            ctx.askCount = tonumber(val) or 0
        elseif k == "maxAskCount" then
            ctx.askCount = tonumber(val) or 0
        elseif type(val) == "boolean" or type(val) == "number" or type(val) == "string" then
            ctx[k] = val
        elseif type(val) == "table" and val[1] ~= nil then
            ctx[k] = val[1]
        end
    end
    ctx.tokens = tokens
    return ctx, tokens
end

local function extractLeftoverTokens(line)
    local out = {}
    if type(line) ~= "string" then return out end
    for tok in line:gmatch("{([%w_%.%-]+)}") do
        out[#out + 1] = tok
    end
    return out
end

local function sweepPool(poolID, npc)
    local pool = Dialogue and Dialogue._pools and Dialogue._pools[poolID] or nil
    if not pool then return { poolID = poolID, error = "pool_not_found" } end
    if pool.dirty and Dialogue.Explain then pcall(Dialogue.Explain, poolID, {}, {}) end
    local variants = (pool.sortedAll and #pool.sortedAll > 0) and pool.sortedAll or (pool.variants or {})
    local hit, shadowed, issues = {}, {}, {}
    local baseCtx = npc and buildContext(npc) or {}
    for _, v in ipairs(variants) do
        local synCtx, synTok = synthesizeVariantContext(v.when)
        -- Merge non-conflicting baseline fields so stance/etc. are sane.
        for bk, bv in pairs(baseCtx) do
            if synCtx[bk] == nil and bk ~= "tokens" then synCtx[bk] = bv end
        end
        -- Respect explicit negative conditions from v.when.
        if type(v.when) == "table" then
            if type(v.when.notTraits) == "table" then synCtx.traits = {} end
            if type(v.when.missing) == "table" then synCtx.knows = {} end
        end
        synCtx.tokens = synTok
        local ex = Dialogue.Explain(poolID, synCtx, synTok)
        local line, chosenID = Dialogue.Select(poolID, synCtx, synTok, 1)
        if type(line) == "string" and Lexicon and type(Lexicon.Expand) == "function" then
            local okE, exp = pcall(Lexicon.Expand, line, synCtx, synTok, { salt = 1 })
            if okE and type(exp) == "string" and exp ~= "" then line = exp end
        end
        local topMatched = (ex.matched and ex.matched[1]) and ex.matched[1].id or nil
        local selfMatched = false
        for _, m in ipairs(ex.matched or {}) do
            if m.id == v.id then selfMatched = true break end
        end
        local selfReason = nil
        if not selfMatched then
            for _, r in ipairs(ex.rejected or {}) do
                if r.id == v.id then selfReason = r.reason break end
            end
        end
        local leftover = extractLeftoverTokens(line)
        if #leftover > 0 then
            issues[#issues + 1] = { variant = v.id, kind = "unresolved_token", tokens = leftover }
        end
        local entry = {
            id = v.id,
            tier = v.tier,
            autoScore = v.autoScore,
            lineCount = type(v.lines) == "table" and #v.lines or 0,
            chosenID = chosenID,
            topMatched = topMatched,
            sample = line and tostring(line):sub(1, 90) or nil,
        }
        if not selfMatched then
            entry.reason = selfReason or "unmatched_self_ctx"
            shadowed[#shadowed + 1] = entry
        elseif topMatched and topMatched ~= v.id then
            entry.reason = "shadowed_by:" .. tostring(topMatched)
            shadowed[#shadowed + 1] = entry
        else
            hit[#hit + 1] = entry
        end
    end
    local fbLine, fbID = Dialogue.Select(poolID, {}, {}, 1)
    return {
        poolID = poolID,
        variantCount = #variants,
        hitCount = #hit,
        shadowedCount = #shadowed,
        hit = hit,
        shadowed = shadowed,
        issues = issues,
        fallbackID = fbID,
        fallbackSample = fbLine and tostring(fbLine):sub(1, 90) or nil,
    }
end

local OPTIONAL_NO_FALLBACK_POOLS = {
    ["actor.context.hook"] = true,
    ["actor.intro.volunteer.nickname"] = true,
    ["actor.intro.volunteer.role"] = true,
    ["chronology.milestone.react"] = true,
    ["faction.intro.role_clause"] = true,
    ["semantic.affordance.strategy"] = true,
    ["semantic.combat.horde.ack"] = true,
    ["semantic.emote.player"] = true,
}

local function checkProseLint(s, variantID, findings)
    if s:find(",%.") or s:find("%.,") or s:find(",,") then
        findings[#findings + 1] = { kind = "double_punct", variant = variantID, sample = s:sub(1, 60) }
    end
    local noEllipsis = s:gsub("%.%.%.", "")
    if noEllipsis:find("%.%.") then
        findings[#findings + 1] = { kind = "double_dot", variant = variantID, sample = s:sub(1, 60) }
    end
    if s:find("  +") then
        findings[#findings + 1] = { kind = "double_space", variant = variantID, sample = s:sub(1, 60) }
    end
    local _, oCurly = s:gsub("{", "")
    local _, cCurly = s:gsub("}", "")
    if oCurly ~= cCurly then
        findings[#findings + 1] = { kind = "unbalanced_brace", variant = variantID, sample = s:sub(1, 60) }
    end
end

local function auditPool(poolID)
    local pool = Dialogue and Dialogue._pools and Dialogue._pools[poolID] or nil
    if not pool then return { poolID = poolID, error = "pool_not_found" } end
    if pool.dirty and Dialogue.Explain then pcall(Dialogue.Explain, poolID, {}, {}) end
    local variants = (pool.sortedAll and #pool.sortedAll > 0) and pool.sortedAll or (pool.variants or {})
    local findings, info = {}, {}
    local hasFallback = false
    local seenLines = {}
    local knownWhen = {}
    for k in pairs(FIELD_GROUPS) do knownWhen[k] = true end
    for _, extra in ipairs({
        "requiresTokens", "minFamiliarity", "maxFamiliarity",
        "minTrust", "maxTrust", "minApproval", "maxApproval",
        "minAskCount", "maxAskCount", "minAnnoyance", "maxAnnoyance",
        "minPatience", "maxPatience", "minStamina", "maxStamina",
        "notStance", "notMood", "notActivity", "notRole",
    }) do knownWhen[extra] = true end

    for _, v in ipairs(variants) do
        local isEmptyWhen = (type(v.when) ~= "table") or (next(v.when) == nil)
        if v.tier == "fallback" or isEmptyWhen then hasFallback = true end
        local lines = type(v.lines) == "table" and v.lines or {}
        if #lines == 0 then
            findings[#findings + 1] = { kind = "empty_variant", variant = v.id }
        end
        for li, raw in ipairs(lines) do
            local txt = (type(raw) == "table") and (raw.text or raw.line) or raw
            local s = tostring(txt or ""):match("^%s*(.-)%s*$")
            if s == "" then
                findings[#findings + 1] = { kind = "empty_line", variant = v.id, index = li }
            else
                checkProseLint(s, v.id, findings)
                local key = s:lower()
                if seenLines[key] then
                    findings[#findings + 1] = { kind = "duplicate_line", variant = v.id, dupOf = seenLines[key] }
                else
                    seenLines[key] = v.id
                end
            end
        end
        if type(v.when) == "table" then
            for wk in pairs(v.when) do
                if not knownWhen[wk] then
                    findings[#findings + 1] = { kind = "unknown_when_key", variant = v.id, key = tostring(wk) }
                end
            end
        end
    end
    if not hasFallback then
        if OPTIONAL_NO_FALLBACK_POOLS[poolID] then
            info[#info + 1] = { kind = "optional_no_fallback" }
        else
            findings[#findings + 1] = { kind = "no_fallback_variant" }
        end
    end
    local qualityScore = nil
    if QualityAudit and type(QualityAudit.ScorePool) == "function" then
        local okQ, q = pcall(QualityAudit.ScorePool, poolID)
        if okQ and type(q) == "table" then
            qualityScore = { score = q.score, distinct = q.distinct, issues = q.issues }
        end
    end
    return {
        poolID = poolID,
        variantCount = #variants,
        findingCount = #findings,
        infoCount = #info,
        findings = findings,
        info = info,
        quality = qualityScore,
    }
end

local function auditAllPools()
    local ids = {}
    for pid in pairs((Dialogue and Dialogue._pools) or {}) do ids[#ids + 1] = pid end
    table.sort(ids, function(a, b) return tostring(a) < tostring(b) end)
    local byKind, flagged = {}, {}
    local totalFindings, totalInfo = 0, 0
    for _, pid in ipairs(ids) do
        local r = auditPool(pid)
        totalInfo = totalInfo + (r.infoCount or 0)
        if r.findingCount and r.findingCount > 0 then
            totalFindings = totalFindings + r.findingCount
            flagged[#flagged + 1] = { poolID = pid, findingCount = r.findingCount, findings = r.findings }
            for _, f in ipairs(r.findings) do
                byKind[f.kind] = (byKind[f.kind] or 0) + 1
            end
        end
    end
    return {
        poolCount = #ids,
        flaggedPools = #flagged,
        totalFindings = totalFindings,
        totalInfo = totalInfo,
        byKind = byKind,
        topFlagged = (function()
            table.sort(flagged, function(a, b)
                if a.findingCount ~= b.findingCount then return a.findingCount > b.findingCount end
                return a.poolID < b.poolID
            end)
            local out = {}
            for i = 1, math.min(25, #flagged) do out[i] = flagged[i] end
            return out
        end)(),
    }
end

local function serializeStoryChoices(choices)
    local out = {}
    if type(choices) ~= "table" then return out end
    for i = 1, #choices do
        local ch = choices[i]
        if type(ch) == "table" then
            out[#out + 1] = {
                index = i,
                id = ch.id,
                label = ch.label or ch.text or ch.id,
                say = (type(ch.say) == "table") and ch.say[1] or ch.say,
            }
        end
    end
    return out
end

local function listStories()
    local ids = {}
    if Stories and type(Stories._stories) == "table" then
        for id in pairs(Stories._stories) do ids[#ids + 1] = tostring(id) end
    end
    table.sort(ids, function(a, b) return a < b end)
    local out = {}
    for _, id in ipairs(ids) do
        local s = Stories._stories[id]
        out[#out + 1] = {
            id = id,
            title = s and s.title or id,
            openingPoolID = s and s.openingPoolID or nil,
            choiceCount = (s and type(s.choices) == "table") and #s.choices or 0,
        }
    end
    return out
end

local function expandLine(text, ctx, tokens, salt)
    if type(text) == "string" and text ~= "" and Lexicon and type(Lexicon.Expand) == "function" then
        local ok, exp = pcall(Lexicon.Expand, text, ctx, tokens, { salt = salt or 1 })
        if ok and type(exp) == "string" and exp ~= "" then return exp end
    end
    return tostring(text or "")
end

local function openStory(npc, storyID)
    if not Stories or type(Stories.Open) ~= "function" then
        return nil, "stories_unavailable"
    end
    local ctx, tokens = buildContext(npc)
    local opened, err = Stories.Open(storyID, ctx)
    if not opened then return nil, err or "open_failed" end
    activeStoriesByNPC[npc.id] = {
        storyID = storyID,
        choices = opened.choices or {},
        depth = 0,
    }
    return {
        storyID = opened.storyID or storyID,
        opening = expandLine(opened.opening, ctx, tokens, 1),
        variantID = opened.variantID,
        choices = serializeStoryChoices(opened.choices),
        depth = 0,
        done = (type(opened.choices) ~= "table" or #opened.choices == 0),
    }
end

local function chooseStoryOption(npc, choiceIDOrIndex)
    local active = activeStoriesByNPC[npc.id]
    if not active then return nil, "no_active_story" end
    local node = nil
    local asNum = tonumber(choiceIDOrIndex)
    if asNum and active.choices[asNum] then
        node = active.choices[asNum]
    else
        for _, ch in ipairs(active.choices or {}) do
            if ch.id == choiceIDOrIndex then node = ch break end
        end
    end
    if not node then return nil, "choice_not_found" end
    local ctx, tokens = buildContext(npc)
    local res, err = Stories.ResolveChoice(active.storyID, node, ctx)
    if not res then return nil, err or "resolve_failed" end
    active.depth = (active.depth or 0) + 1
    active.choices = (not res.done and type(res.choices) == "table") and res.choices or {}
    if res.done then activeStoriesByNPC[npc.id] = nil end
    return {
        storyID = res.storyID,
        choiceID = res.choiceID,
        playerSay = expandLine(res.playerSay, ctx, tokens, active.depth),
        reply = expandLine(res.reply, ctx, tokens, active.depth),
        variantID = res.variantID,
        endingID = res.endingID,
        effects = res.effects,
        action = res.action,
        choices = serializeStoryChoices(res.choices),
        depth = active.depth,
        done = res.done == true,
    }
end

local function compactNPCState(npc)
    local bond = primaryBond(npc)
    return {
        id = npc.id,
        name = npc.name,
        archetypeID = npc.archetypeID,
        role = npc.role,
        gender = npc.gender,
        age = npc.age,
        hometown = resolveHometown(npc),
        factionID = npc.factionID,
        socialStyle = npc.socialStyle,
        stance = computeStance(npc, bond),
        mood = npc.mood,
        injured = npc.injured == true,
        traits = npc.traits or {},
        bond = bond,
        needs = npc.needs or {},
        turns = turnByNPC[npc.id] or 0,
    }
end

local function respond(tbl)
    io.stdout:write(json.encode(tbl) .. "\n")
    io.stdout:flush()
end

for line in io.stdin:lines() do
    local okReq, req = pcall(json.decode, line)
    if not okReq or type(req) ~= "table" then
        respond({ ok = false, error = "invalid_json" })
    else
        local cmd = tostring(req.cmd or "")
        if cmd == "INIT" then
            originalSnapshot = deepCopy(req.snapshot or {})
            state = deepCopy(originalSnapshot)
            ctxOverridesByNPC = {}
            tokOverridesByNPC = {}
            activeStoriesByNPC = {}
            historyByNPC = {}
            turnByNPC = {}
            if Autocomplete and type(Autocomplete.ResetCache) == "function" then
                pcall(Autocomplete.ResetCache)
            end
            respond({ ok = true, loaded = loadedSummary, meta = state.meta })
        elseif cmd == "RESET" then
            state = deepCopy(originalSnapshot or {})
            ctxOverridesByNPC = {}
            tokOverridesByNPC = {}
            activeStoriesByNPC = {}
            historyByNPC = {}
            turnByNPC = {}
            if Autocomplete and type(Autocomplete.ResetCache) == "function" then
                pcall(Autocomplete.ResetCache)
            end
            respond({ ok = true, reset = true })
        elseif cmd == "STATE" then
            local npc = req.npcId and state.npcs[req.npcId] or nil
            local effCtx, effTok = nil, nil
            if npc then effCtx, effTok = buildContext(npc) end
            respond({
                ok = true,
                meta = state.meta,
                world = state.world,
                player = state.player,
                npc = npc and compactNPCState(npc) or nil,
                ctxOverrides = (req.npcId and ctxOverridesByNPC[req.npcId]) or {},
                tokOverrides = (req.npcId and tokOverridesByNPC[req.npcId]) or {},
                effectiveContext = effCtx,
                effectiveTokens = effTok,
            })
        elseif cmd == "UNSET" then
            local okU, result = applyUnset(req.npcId, req.path)
            if okU then respond({ ok = true, unset = result }) else respond({ ok = false, error = result }) end
        elseif cmd == "SET" then
            local okSet, result = applySet(req.npcId, req.path, req.value)
            if okSet then
                respond({ ok = true, updated = result })
            else
                respond({ ok = false, error = result })
            end
        elseif cmd == "RELOAD" then
            local summary = loadAllPacks(true)
            respond({ ok = true, loaded = summary })
        elseif cmd == "CATALOG" then
            respond({ ok = true, catalog = buildDynamicCatalog() })
        elseif cmd == "EVENT" then
            local npc = req.npcId and state.npcs[req.npcId] or nil
            if not npc then
                respond({ ok = false, error = "npc_not_found" })
            else
                local opts = {
                    poolID = req.poolID,
                    eventType = req.eventType,
                    overrides = req.overrides,
                    strictPool = req.strictPool == true,
                }
                local label = req.label or req.eventType or req.poolID or "event"
                respond({ ok = true, result = selectReply(npc, "[" .. tostring(label) .. "]", req.explain == true, opts) })
            end
        elseif cmd == "AUTOCOMPLETE" then
            local npc = req.npcId and state.npcs[req.npcId] or nil
            respond({ ok = true, autocomplete = runAutocomplete(npc, req.text or "", req.limit, req) })
        elseif cmd == "AUDIT_POOL" then
            if req.poolID and req.poolID ~= "" then
                respond({ ok = true, audit = auditPool(tostring(req.poolID)) })
            else
                respond({ ok = true, audit = auditAllPools() })
            end
        elseif cmd == "LIST_STORIES" then
            respond({ ok = true, stories = listStories() })
        elseif cmd == "STORY_OPEN" then
            local npc = req.npcId and state.npcs[req.npcId] or nil
            if not npc then
                respond({ ok = false, error = "npc_not_found" })
            else
                local opened, err = openStory(npc, tostring(req.storyID or ""))
                if opened then respond({ ok = true, story = opened }) else respond({ ok = false, error = err }) end
            end
        elseif cmd == "STORY_CHOOSE" then
            local npc = req.npcId and state.npcs[req.npcId] or nil
            if not npc then
                respond({ ok = false, error = "npc_not_found" })
            else
                local step, err = chooseStoryOption(npc, req.choiceID or req.index)
                if step then respond({ ok = true, story = step }) else respond({ ok = false, error = err }) end
            end
        elseif cmd == "SWEEP_POOL" then
            local npc = req.npcId and state.npcs[req.npcId] or nil
            respond({ ok = true, sweep = sweepPool(tostring(req.poolID or ""), npc) })
        elseif cmd == "SAY" then
            local npc = req.npcId and state.npcs[req.npcId] or nil
            if not npc then
                respond({ ok = false, error = "npc_not_found" })
            else
                local opts = {
                    poolID = req.poolID,
                    overrides = req.overrides,
                }
                respond({ ok = true, result = selectReply(npc, req.text or "", req.explain == true, opts) })
            end
        elseif cmd == "QUIT" then
            respond({ ok = true, bye = true })
            break
        else
            respond({ ok = false, error = "unknown_cmd:" .. cmd })
        end
    end
end
