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
    dtMod .. "/" .. dtRT .. "/media/lua/client/",
    dtMod .. "/common/media/lua/client/",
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
addRootPaths({
    coreMod .. "/" .. coreRT .. "/media/lua/client/",
    coreMod .. "/common/media/lua/client/",
})

-- Measure exact compiled lexicons boot RAM (pinned <= 1.60 MB / 1638.4 KB in --stress-soak)
-- before loading the 1,010+ Dialogue packs and save snapshot.
collectgarbage("collect")
local preLexRamKB = collectgarbage("count")
pcall(require, "PsychopatzCore/Definitions/Lexicons/LoadBuiltins")
pcall(require, "PsychopatzCore/Definitions/SurfaceLexicons/LoadBuiltins")
pcall(require, "PsychopatzCore/Definitions/Lexicons/AffectLexicon_EN")
collectgarbage("collect")
local lexiconBootRamKB = math.max(0, collectgarbage("count") - preLexRamKB)
local okPCU, PC_Util_Mod = pcall(require, "PsychopatzCore/Collections/PC_Util")
PC_Util_Mod = (okPCU and type(PC_Util_Mod) == "table") and PC_Util_Mod or nil
local function cmpTopAxes(a, b)
    if a.dev ~= b.dev then return a.dev > b.dev end
    return a.axis < b.axis
end

local loadedSummary = {}
local Dialogue, Stories, Catalog, Lexicon, BackstoryGen, ReactionPools
local Semantics, Autocomplete, TopicRegistry, SemanticParser, QualityAudit
local DialogueRouter, DialogueState, DialoguePolicy, LocalResponse
local DialogueSuggestions, SwitchAndFarewell, SocialEventDefs, SocialBonds, SocialLines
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
        "PsychopatzCore/ConvoEngine/DialogueRouter",
        "PsychopatzCore/ConvoEngine/DialogueState",
        "PsychopatzCore/ConvoEngine/TopicRegistry",
        "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic",
        "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticAutocomplete",
        "PsychopatzCore/Actors/PsychopatzSocialBonds",
        "PsychopatzCore/Actors/PsychopatzDisclosureTraits",
        "PsychopatzCore/Actors/PsychopatzActorPersonality",
        "PsychopatzCore/Actors/PsychopatzFeeling",
        "PsychopatzCore/Actors/PsychopatzSocialInquiry",
        "PsychopatzCore/Actors/PsychopatzSocialConsequences",
        "PsychopatzCore/ConvoEngine/Topics/CoreSocialInquiry",
        "PsychopatzCore/ConvoEngine/PsychopatzConvoHooks",
        "PsychopatzCore/ConvoEngine/PsychopatzConvoAtmosphere",
        "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory",
        "PsychopatzCore/Dialogue/Social/social_inquiry",
        "PsychopatzCore/Conversation/PsychopatzConversationSocialLines",
        "DTCommon/Conversation/Pack",
        "DTCommon/Conversation/DTCommon_SocialInquiryAdapter",
        "DTCommon/DTCommon_SemanticPack",
        "PNC/ConvoEngine/Registry",
        "PNC/ConvoEngine/Social/PNC_SocialInquiryAdapter",
        "PNC/ConvoEngine/PNC_SemanticCatalog",
        "PNC/ConvoEngine/PNC_CoreSemanticPack",
        "PNC/ConvoEngine/Topics/RootChoices",
        "PNC/ConvoEngine/Dialogue/ResponseCatalog",
        "PNC/ConvoEngine/Dialogue/LocalResponse",
        "PNC/ConvoEngine/Dialogue/Policy",
        "PNC/ConvoEngine/Dialogue/Suggestions",
        "PNC/ConvoEngine/Dialogue/ConversationSwitchAndFarewell",
        "PsychopatzCore/ConvoEngine/SurfaceLexicon",
        "PNC/ConvoEngine/Dialogue/BackstoryEphemeralGenerator",
        "PNC/ConvoEngine/Social/Reaction_Pools",
        "PNC/Core/Relationships/PNC_SocialEventDefinitions",
    }) do
        package.loaded[key] = nil
    end
    for modName in pairs(package.loaded) do
        if type(modName) == "string" and (
            modName:find("^PsychopatzCore/ConvoEngine/NLU/")
            or modName:find("^PsychopatzCore/ConvoEngine/Social/")
            or modName:find("^PNC/ConvoEngine/SemanticCatalog/")
            or modName:find("^PNC/ConvoEngine/Dialogue/")
            or modName:find("^PNC/ConvoEngine/Topics/")
            or modName:find("^PNC/ConvoEngine/Intents/")
            or modName:find("^PNC/ConvoEngine/Social/")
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
        PsychopatzCore.ConvoEngine.DialogueRouter = nil
        PsychopatzCore.ConvoEngine.DialogueState = nil
        PsychopatzCore.ConvoEngine.TopicRegistry = nil
        PsychopatzCore.ConvoEngine.CoreSocialInquiry = nil
        PsychopatzCore.ConvoEngine.NLU = nil
    end
    if PsychopatzCore then
        PsychopatzCore.SocialInquiry = nil
    end
    if DTCommon then
        DTCommon.ConversationPack = nil
        DTCommon.SemanticPack = nil
    end
    if PNC and PNC.ConvoEngine then
        PNC.ConvoEngine.Catalog = nil
        PNC.ConvoEngine.CoreSemanticPack = nil
        PNC.ConvoEngine.RootChoices = nil
        PNC.ConvoEngine.ResponseCatalog = nil
        PNC.ConvoEngine.LocalResponse = nil
        PNC.ConvoEngine.DialoguePolicy = nil
        PNC.ConvoEngine.DialogueSuggestions = nil
        PNC.ConvoEngine.ConversationSwitchAndFarewell = nil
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
    local okLex, l = pcall(require, "PsychopatzCore/ConvoEngine/SurfaceLexicon")
    Lexicon = okLex and l or nil
    local okGen, g = pcall(require, "PNC/ConvoEngine/Dialogue/BackstoryEphemeralGenerator")
    BackstoryGen = okGen and g or nil
    local okRP, rp = pcall(require, "PNC/ConvoEngine/Social/Reaction_Pools")
    ReactionPools = okRP and rp or nil
    local okQA, qa = pcall(require, "PsychopatzCore/ConvoEngine/DialogueQualityAudit")
    QualityAudit = okQA and qa or nil

    -- Real live NLU + Autocomplete + SemanticCatalog + CoreSemanticPack + Router + Policy + Suggestions (1:1 parity).
    -- Match PZ mod load order: PsychopatzCore (NLU + TopicRegistry) before ProjectHoomans/DT catalogs.
    Semantics, Autocomplete, TopicRegistry, SemanticParser = nil, nil, nil, nil
    DialogueRouter, DialogueState, DialoguePolicy, LocalResponse = nil, nil, nil, nil
    DialogueSuggestions, SwitchAndFarewell, SocialEventDefs, SocialBonds, SocialLines = nil, nil, nil, nil, nil
    if safeRequire("PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic") then
        Semantics = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU or nil
        if Semantics then
            Autocomplete = Semantics.Autocomplete
            SemanticParser = Semantics.Parser
        end
        safeRequire("PsychopatzCore/Definitions/Intents/SocialIntents_EN")
    end
    safeRequire("PsychopatzCore/ConvoEngine/Foundation")
    if safeRequire("PsychopatzCore/ConvoEngine/TopicRegistry") then
        TopicRegistry = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.TopicRegistry or nil
    end
    local okDR, dr = pcall(require, "PsychopatzCore/ConvoEngine/DialogueRouter")
    DialogueRouter = okDR and dr or nil
    local okDS, ds = pcall(require, "PsychopatzCore/ConvoEngine/DialogueState")
    DialogueState = okDS and ds or nil
    local okSB, sb = pcall(require, "PsychopatzCore/Actors/PsychopatzSocialBonds")
    SocialBonds = okSB and sb or nil
    local okSL, sl = pcall(require, "PsychopatzCore/Conversation/PsychopatzConversationSocialLines")
    SocialLines = okSL and sl or nil
    safeRequire("PNC/ConvoEngine/PNC_SemanticCatalog")
    safeRequire("PNC/ConvoEngine/PNC_CoreSemanticPack")
    local okLR, lr = pcall(require, "PNC/ConvoEngine/Dialogue/LocalResponse")
    LocalResponse = okLR and lr or nil
    local okPol, pol = pcall(require, "PNC/ConvoEngine/Dialogue/Policy")
    DialoguePolicy = okPol and pol or nil
    local okSug, sug = pcall(require, "PNC/ConvoEngine/Dialogue/Suggestions")
    DialogueSuggestions = okSug and sug or nil
    local okSw, sw = pcall(require, "PNC/ConvoEngine/Dialogue/ConversationSwitchAndFarewell")
    SwitchAndFarewell = okSw and sw or nil
    local okSED, sed = pcall(require, "PNC/Core/Relationships/PNC_SocialEventDefinitions")
    SocialEventDefs = okSED and sed or nil
    -- Invoke real ProjectHoomans RootChoices & DTCommon ConversationPack installers
    -- so EVERY mod's landing buttons, utterances & keywords register into TopicRegistry.
    local okPHR, phRoot = pcall(require, "PNC/ConvoEngine/Topics/RootChoices")
    if okPHR and type(phRoot) == "table" and type(phRoot.Register) == "function" then
        local okReg = pcall(phRoot.Register, { force = isReload == true })
        if okReg then summary.packs = summary.packs + 1 end
    end
    local okDTP, dtPack = pcall(require, "DTCommon/Conversation/Pack")
    if okDTP and type(dtPack) == "table" and type(dtPack.Register) == "function" then
        local okReg = pcall(dtPack.Register, { quiet = true, force = isReload == true })
        if okReg then summary.packs = summary.packs + 1 end
    end
    local okDTS, dtSem = pcall(require, "DTCommon/DTCommon_SemanticPack")
    if okDTS and type(dtSem) == "table" and type(dtSem.Init) == "function" then
        pcall(dtSem.Init)
    end
    pcall(require, "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticIntentClassifier")
    pcall(require, "PsychopatzCore/Definitions/Intents/SocialIntents_EN")
    pcall(require, "PsychopatzCore/Definitions/Intents/Packs/LoadPacks_EN")
    pcall(require, "PNC/ConvoEngine/Intents/IntentDataset_EN")
    pcall(require, "PNC/ConvoEngine/Intents/Packs/LoadPacks_EN")
    pcall(require, "DTCommon/Conversation/IntentDataset_EN")
    pcall(require, "DTCommon/Conversation/Packs/LoadPacks_EN")
    pcall(require, "PsychopatzCore/ConvoEngine/TurnPipeline")
    pcall(require, "PNC/ConvoEngine/Facts/PHFactProviders")
    pcall(require, "DTCommon/Conversation/DTFactProviders")
    pcall(require, "DTCommon/DTCommon_TraderArchetypes")
    pcall(require, "DTCommon/Conversation/DTCommon_TraderConvoTopics")
    pcall(require, "DTCommon/Conversation/DTCommon_TraderConvoStockQA")
    pcall(require, "PsychopatzCore/Actors/PsychopatzDisclosureTraits")
    pcall(require, "PsychopatzCore/Actors/PsychopatzActorPersonality")
    pcall(require, "PsychopatzCore/Actors/PsychopatzSocialInquiry")
    pcall(require, "PsychopatzCore/Actors/PsychopatzSocialConsequences")
    pcall(require, "PsychopatzCore/Dialogue/Social/social_inquiry")
    pcall(require, "PsychopatzCore/ConvoEngine/PsychopatzConvoHooks")
    pcall(require, "PsychopatzCore/ConvoEngine/PsychopatzConvoAtmosphere")
    pcall(require, "PsychopatzCore/ConvoEngine/MixedInitiative")
    pcall(require, "PsychopatzCore/ConvoEngine/AmbientCircleRunner")
    pcall(require, "PsychopatzCore/Actors/PsychopatzSocialPromises")
    pcall(require, "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge")
    pcall(require, "PsychopatzCore/WorldKnowledge/PsychopatzBroadcastDigest")
    pcall(require, "PsychopatzCore/ConvoEngine/ConvoRuntimeReset")
    pcall(require, "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory")
    pcall(require, "PsychopatzCore/ConvoEngine/Topics/CoreSocialInquiry")
    pcall(require, "PsychopatzCore/Actors/PsychopatzActorDeparture")
    pcall(require, "PsychopatzCore/ConvoEngine/Topics/CoreDepartureTopics")
    pcall(require, "PsychopatzCore/Dialogue/Social/actor_departure")
    pcall(require, "DTCommon/Conversation/DTCommon_SocialInquiryAdapter")
    pcall(require, "PNC/ConvoEngine/Social/PNC_SocialInquiryAdapter")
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
pcall(require, "PsychopatzCore/Definitions/Lexicons/LoadBuiltins")
pcall(require, "PsychopatzCore/Definitions/SurfaceLexicons/LoadBuiltins")
pcall(require, "PsychopatzCore/ConvoEngine/NLU/Social/ProfanityPragmatics")
pcall(require, "PsychopatzCore/ConvoEngine/NLU/Social/SurvivalSlangAnnotator")
pcall(require, "PsychopatzCore/ConvoEngine/NLU/Social/HumanLexiconAnnotator")
collectgarbage("collect")
local workerBootRamKB = collectgarbage("count")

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
local sessionsByNPC = {}
local historyByNPC = {}
local turnByNPC = {}

local function isPlayerTargetKey(k)
    local s = tostring(k or "")
    return s:sub(1, 7) == "player:"
end

local function countNpcOnlyBonds(npc)
    local rels = type(npc and npc.relationships) == "table" and npc.relationships or {}
    local n = 0
    for k, v in pairs(rels) do
        if type(v) == "table" and not isPlayerTargetKey(k) then
            n = n + 1
        end
    end
    return n
end

local function primaryBond(npc)
    npc.relationships = type(npc.relationships) == "table" and npc.relationships or {}
    local rels = npc.relationships
    npc.social = type(npc.social) == "table" and npc.social or { relationships = rels, memoryBank = {} }
    npc.social.relationships = rels
    npc.social.memoryBank = type(npc.social.memoryBank) == "table" and npc.social.memoryBank or {}

    local p = state.player or {}
    local keys = {}
    if p.accountKey and p.uuid then
        keys[#keys + 1] = "player:" .. tostring(p.accountKey) .. ":" .. tostring(p.uuid)
    end
    if p.uuid then keys[#keys + 1] = "player:char:" .. tostring(p.uuid) end
    if p.username then keys[#keys + 1] = "player:user:" .. tostring(p.username) end
    keys[#keys + 1] = "player:local"
    keys[#keys + 1] = "player:sandbox"
    for i = 1, #keys do
        if type(rels[keys[i]]) == "table" then
            rels[keys[i]].targetKey = rels[keys[i]].targetKey or keys[i]
            return rels[keys[i]], keys[i]
        end
    end
    -- Strictly restrict fallback to player:* keys; NEVER bleed npc:* family/friend bonds into player speech.
    local playerKeys = {}
    for k, v in pairs(rels) do
        if type(v) == "table" and isPlayerTargetKey(k) then
            playerKeys[#playerKeys + 1] = tostring(k)
        end
    end
    if #playerKeys > 0 then
        table.sort(playerKeys, function(a, b) return a < b end)
        rels[playerKeys[1]].targetKey = rels[playerKeys[1]].targetKey or playerKeys[1]
        return rels[playerKeys[1]], playerKeys[1]
    end
    local fallbackKey = keys[1] or "player:sandbox"
    local created = { approval = 0, respect = 0, familiarity = 0, hostilityCount = 0, targetKey = fallbackKey }
    rels[fallbackKey] = created
    return created, fallbackKey
end

local function normalizeOwnerFilter(raw)
    if raw == nil then return nil end
    local s = tostring(raw):lower():match("^%s*(.-)%s*$")
    if s == "" or s == "all" or s == "*" then return nil end
    if s == "core" or s == "psychopatzcore" then return "PsychopatzCore" end
    if s == "hoomans" or s == "ph" or s == "projecthoomans" then return "ProjectHoomans" end
    if s == "dt" or s == "dtcommon" or s == "dynamictrading" then return "DynamicTrading" end
    return tostring(raw)
end

local function poolOwner(poolID)
    local pool = Dialogue and Dialogue._pools and Dialogue._pools[poolID] or nil
    local vars = pool and pool.variants or nil
    if type(vars) == "table" and type(vars[1]) == "table" and vars[1].owner then
        return tostring(vars[1].owner)
    end
    local pid = tostring(poolID or "")
    if pid:sub(1, 3) == "dt." then return "DynamicTrading" end
    if pid:sub(1, 6) == "actor." or pid:sub(1, 7) == "social." then return "PsychopatzCore" end
    return "ProjectHoomans"
end

local function computeStance(npc, bond, extraOpts)
    local opts = type(extraOpts) == "table" and extraOpts or {}
    local bondObj = type(bond) == "table" and bond or nil
    local _, bondKey = primaryBond(npc)
    local w = state.world or {}
    local worldAgeHours = tonumber(w.worldAgeHours) or 48
    local Feeling = PsychopatzCore and PsychopatzCore.Feeling or nil
    local SessMem = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.ConvoSessionMemory or nil
    local gist = opts.gist or (SessMem and type(SessMem.GetGist) == "function" and SessMem.GetGist(npc.id, bondKey)) or nil
    local pad = opts.pad
    if not pad and Feeling and type(Feeling.GetPAD) == "function" then
        local curPad, hasActive = Feeling.GetPAD(npc, bondKey, {
            actorID = npc.id, relationship = bondObj, worldAgeHours = worldAgeHours,
        }, worldAgeHours)
        if hasActive then pad = curPad end
    end
    if Feeling and type(Feeling.ProjectCoherentState) == "function" then
        local sess = sessionsByNPC[npc.id]
        local proj = Feeling.ProjectCoherentState(pad, gist, bondObj, bondObj and bondObj.bond or nil, npc, {
            stance = (npc.stance and npc.stance ~= "neutral") and npc.stance or opts.stance,
            approval = tonumber(bondObj and bondObj.approval) or 0,
            respect = tonumber(bondObj and bondObj.respect) or 0,
            familiarity = tonumber(bondObj and bondObj.familiarity) or 0,
            hostilityCount = tonumber(bondObj and bondObj.hostilityCount) or (sess and sess.hostilityCount) or 0,
            archetype = npc.archetypeID,
            role = npc.role or npc.archetypeID,
            isTrader = npc.isTrader == true,
            hostile = npc.hostile == true or opts.hostile == true,
            truce = sess and sess.ceasefireActive == true or false,
            route = opts.route,
            feeling = opts.feeling,
            feelingFamily = opts.feelingFamily,
            feelingIntensity = opts.feelingIntensity,
            relBond = npc.relBond or (bondObj and (type(bondObj.bond) == "table" and bondObj.bond.kind or bondObj.kind) or nil),
            bondClass = npc.bondClass or (bondObj and (type(bondObj.bond) == "table" and bondObj.bond.class or bondObj.class) or nil),
            isEstranged = npc.isEstranged == true,
        })
        return proj.stance, proj
    end
    if npc.stance and npc.stance ~= "neutral" then return npc.stance, nil end
    local approval = tonumber(bondObj and bondObj.approval) or 0
    if approval >= 25 then return "positive", nil end
    if approval <= -20 then return "negative", nil end
    return "neutral", nil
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
    hostile = "Relationship",
    -- Mood & Needs
    mood = "Mood & Needs", annoyance = "Mood & Needs", annoyed = "Mood & Needs",
    fed_up = "Mood & Needs", tired = "Mood & Needs", hungry = "Mood & Needs",
    hostilityCount = "Mood & Needs", insultCount = "Mood & Needs",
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
    bandageStatus = "Combat & Medical", medicalBandageStatus = "Combat & Medical",
    downedAudience = "Combat & Medical",
    downedNeed = "Combat & Medical", downedVitalityPhase = "Combat & Medical",
    hordePhase = "Combat & Medical", assaultKind = "Combat & Medical",
    friendlyPushTier = "Combat & Medical", lootCategory = "Combat & Medical",
    leaderGrief = "Combat & Medical",
    -- World & Time
    timeOfDay = "World & Time", isNightOrDusk = "World & Time", milestoneStage = "World & Time",
    raining = "World & Time", foggy = "World & Time", snowing = "World & Time",
    wind = "World & Time", hot = "World & Time", cold = "World & Time",
    placeInSettlement = "World & Time", baseEstablished = "World & Time",
    worldFoodCrisis = "World & Time",
    envTopic = "World & Time", env = "World & Time",
    -- Channel & Routing
    channel = "Channel & Routing", channelMedium = "Channel & Routing",
    signalQuality = "Channel & Routing", channelSignalQuality = "Channel & Routing",
    signal = "Channel & Routing", nearbyLive = "Channel & Routing",
    role = "Channel & Routing", kind = "Channel & Routing",
    action = "Channel & Routing", topic = "Channel & Routing", previousTopic = "Channel & Routing",
    eventType = "Channel & Routing", commandID = "Channel & Routing", commandOutcome = "Channel & Routing",
    interjectionKind = "Channel & Routing", subject = "Channel & Routing", route = "Channel & Routing",
    reasonClass = "Channel & Routing", rejectReason = "Channel & Routing",
    giftDisposition = "Channel & Routing", giftVariant = "Channel & Routing",
    farewellSpeaker = "Channel & Routing",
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
    trust = true, approval = true, hostilityCount = true, insultCount = true,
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
    local bond, bondKey = primaryBond(npc)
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
    local pinnedMood = (npc._moodPinned == true and type(npc.mood) == "string" and npc.mood ~= "") and npc.mood or nil
    local mood = pinnedMood or "calm"
    local relBond = npc.relBond or (type(bond.bond) == "table" and bond.bond.kind or bond.kind)
    local bondClass = npc.bondClass or (type(bond.bond) == "table" and bond.bond.class or bond.class)
    local bondKind = npc.bondKind or (type(bond.bond) == "table" and bond.bond.kind or bond.kind)
    local isEstranged = npc.isEstranged == true or (type(bond.bond) == "table" and bond.bond.estranged == true)
    local worldAgeHours = tonumber(w.worldAgeHours) or 48
    local SessMem = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.ConvoSessionMemory or nil
    if not SessMem then
        local okSM, loadedSM = pcall(require, "PsychopatzCore/ConvoEngine/ConvoSessionMemory")
        if okSM and type(loadedSM) == "table" then SessMem = loadedSM end
    end
    local gist = (SessMem and type(SessMem.GetGist) == "function") and SessMem.GetGist(npc.id, bondKey) or nil
    local ctx = {
        npcID = npc.id,
        actorID = npc.id,
        targetKey = bondKey,
        role = role,
        archetype = npc.archetypeID,
        socialRole = socialRole,
        socialStyle = npc.socialStyle or "neutral",
        stance = stance,
        mood = pinnedMood,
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
        bondKind = bondKind,
        bondClass = bondClass,
        bond = type(bond.bond) == "table" and bond.bond or nil,
        isEstranged = isEstranged,
        approval = approval,
        familiarity = tonumber(bond.familiarity) or 0,
        respect = tonumber(bond.respect) or 0,
        hostilityCount = tonumber(bond.hostilityCount) or 0,
        relationship = bond,
        gist = gist,
        isNightOrDusk = isNight,
        timeOfDay = todEnum,
        hour = tod or (isNight and 22.0 or 12.0),
        day = tonumber(w.day) or math.floor(worldAgeHours / 24),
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
        worldAgeHours = worldAgeHours,
        nearbyZombies = nearbyZ,
        hordePhase = (w.hordePhase and w.hordePhase ~= "" and w.hordePhase ~= "none") and w.hordePhase or nil,
        groupSize = groupSz,
        hasBondedGroupKin = w.hasBondedGroupKin == true,
        interjectionKind = npc.interjectionKind,
        tired = (mood == "tired" or (tonumber(nNeeds.fatigue) or 0) >= 0.7),
        milestoneStage = w.milestoneStage,
        playerHunger = tonumber(pNeeds.hunger) or 0,
        playerThirst = tonumber(pNeeds.thirst) or 0,
        playerFatigue = tonumber(pNeeds.fatigue) or 0,
        action = p.lastEmote,
    }
    -- Apply canonical Core ActorPersonality bands (handles 0..100 axes, role nudges, traits, and cadence).
    local ActorPersCtx = PsychopatzCore and PsychopatzCore.ActorPersonality or nil
    if ActorPersCtx and type(ActorPersCtx.ApplyToDialogueContext) == "function" then
        ActorPersCtx.ApplyToDialogueContext(ctx, npc, { mood = mood })
    elseif Dialogue and type(Dialogue.ProjectPersonalityContext) == "function" and type(npc.personality) == "table" then
        local normP = {}
        for pk, pv in pairs(npc.personality) do
            normP[pk] = (type(pv) == "number" and pv > 1) and (pv / 100.0) or pv
        end
        Dialogue.ProjectPersonalityContext(normP, ctx)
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
    local Feeling = PsychopatzCore and PsychopatzCore.Feeling or nil
    if not Feeling then
        local okF, loadedF = pcall(require, "PsychopatzCore/Actors/PsychopatzFeeling")
        if okF and type(loadedF) == "table" then Feeling = loadedF end
    end
    if Feeling and type(Feeling.Resolve) == "function" then
        local resolved = Feeling.Resolve(npc, ctx, {
            targetKey = bondKey,
            worldAgeHours = worldAgeHours,
            gist = gist,
            overrideFeeling = (type(ctx.feeling) == "string" and ctx.feeling ~= "") and ctx.feeling or nil,
            overrideIntensity = ctx.feelingIntensity,
        })
        Feeling.ApplyToDialogueContext(ctx, resolved)
        ctx.feelingTrace = Feeling.FormatTrace(resolved)
        if resolved and resolved.stance then
            stance = resolved.stance
            ctx.stance = resolved.stance
        end
    end
    mood = ctx.mood or ctx.legacyMood or "calm"
    ctx.mood = mood
    ctx.moodCheerful = (mood == "cheerful")
    ctx.annoyed = (mood == "annoyed" or mood == "fed_up")
    ctx.npcAnnoyed = ctx.annoyed
    ctx.fed_up = (mood == "fed_up")
    ctx.npcFedUp = ctx.fed_up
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

local openStory, chooseStoryOption, compactNPCState, buildPlayerAdapter

local function classifyRoleProfile(npc, ctx, bond, sess)
    local rawRole = tostring(ctx.role or npc.role or npc.archetypeID or "survivor"):lower()
    local arch = tostring(npc.archetypeID or ""):lower()
    local approval = tonumber(bond and bond.approval) or 0
    local stance = tostring(ctx.stance or computeStance(npc, bond))
    local isTrader = (rawRole == "trader" or arch == "trader" or npc.isTrader == true or ctx.isTrader == true)
    local isBandit = (rawRole == "bandit" or rawRole == "raider" or arch == "bandit" or arch == "raider")
    local isLooter = (rawRole == "looter" or arch == "looter")
    local isCompanion = (npc.isCompanion == true or npc.isPlayerCompanion == true or rawRole == "companion")
    local isColonist = (npc.colonist == true or rawRole == "colonist")
    local isGuard = (rawRole == "guard" or rawRole == "soldier" or arch == "guard")
    local isMedic = (rawRole == "medic" or rawRole == "doctor" or arch == "medic")
    local isLeader = (rawRole == "leader" or arch == "leader")
    local isFarmer = (rawRole == "farmer" or rawRole == "cook" or arch == "farmer")
    local truce = (sess and sess.ceasefireActive == true)
    local isHostile = (not truce) and (
        (npc.hostile == true or ctx.hostile == true)
        or (isBandit and approval < 20)
        or (isLooter and (approval < 10 or stance == "negative"))
        or (approval <= -35)
    )
    local effectiveRole = rawRole
    if isTrader then effectiveRole = "trader"
    elseif isBandit then effectiveRole = "bandit"
    elseif isLooter then effectiveRole = "looter"
    elseif isGuard then effectiveRole = "guard"
    elseif isMedic then effectiveRole = "medic"
    elseif isLeader then effectiveRole = "leader"
    elseif isFarmer then effectiveRole = "farmer"
    elseif isCompanion then effectiveRole = "companion"
    elseif isColonist then effectiveRole = "colonist"
    elseif effectiveRole == "" or effectiveRole == "resident" or effectiveRole == "general" then
        effectiveRole = (arch ~= "" and arch ~= "general") and arch or "settler"
    end
    local route = "full_conversation"
    if isHostile then
        route = "hostile_inline"
    elseif isTrader then
        route = "trader_conversation"
    end
    local caps = { "hoomans.social" }
    local isRadio = (tostring(ctx and ctx.channel or "") == "radio") or (tostring(ctx and ctx.surface or "") == "radio")
    if isTrader then
        caps[#caps + 1] = "dt.trade"
        caps[#caps + 1] = "trade"
        if not isRadio then
            caps[#caps + 1] = "physicalTrade"
        else
            caps[#caps + 1] = "remoteSummon"
        end
    end
    if isCompanion or isColonist then
        caps[#caps + 1] = "companion.orders"
    end
    if isHostile then
        caps[#caps + 1] = "hostile"
    end
    return {
        role = effectiveRole,
        archetype = arch ~= "" and arch or effectiveRole,
        isTrader = isTrader,
        isHostile = isHostile,
        isBandit = isBandit,
        isLooter = isLooter,
        isGuard = isGuard,
        isCompanion = isCompanion,
        isColonist = isColonist,
        route = route,
        capabilities = caps,
    }
end

local function getOrCreateSession(npc, reset)
    if not npc or not npc.id then return nil end
    local existing = sessionsByNPC[npc.id]
    if existing and not reset then
        return existing
    end
    local router = nil
    if DialogueRouter and type(DialogueRouter.New) == "function" then
        router = DialogueRouter.New({
            policy = DialoguePolicy,
            candidateParser = SemanticParser and SemanticParser.ParseCandidates or nil,
            candidateSelector = DialoguePolicy and DialoguePolicy.SelectCandidate or nil,
        })
    end
    local bond = primaryBond(npc)
    local fam = tonumber(bond and bond.familiarity) or 0
    local sess = {
        npcId = npc.id,
        router = router,
        state = router and router.state or (DialogueState and DialogueState.New and DialogueState.New() or {}),
        open = true,
        closedReason = nil,
        hostilityCount = tonumber(bond and bond.hostilityCount) or 0,
        insultCount = 0,
        identityKnown = (fam >= 20 or npc.isCompanion == true or npc.colonist == true),
        lastResult = nil,
        lastMessages = {},
        lastReply = nil,
        turnCount = 0,
        askCounts = {},
    }
    sessionsByNPC[npc.id] = sess
    if reset then
        activeStoriesByNPC[npc.id] = nil
    end
    return sess
end

local function buildRuntimeContext(npc, overrides, sess)
    local ctx, tokens, bond, stance, hometown = buildContext(npc, overrides)
    local profile = classifyRoleProfile(npc, ctx, bond, sess)
    local p = state.player or {}
    local playerName = p.displayName or "Survivor"
    local playerFirst = tostring(playerName):match("^(%S+)") or playerName

    ctx.role = profile.role
    ctx.actorRole = profile.role
    ctx.npcType = profile.role
    ctx.npcName = npc.name or npc.id
    ctx.npcFullName = npc.name or npc.id
    ctx.npcHometown = hometown
    ctx.npcRecord = npc
    ctx.playerName = playerName
    ctx.playerFirstName = playerFirst
    ctx.playerAddressName = playerFirst
    ctx.surface = ctx.surface or ((ctx.channel == "radio") and "radio" or "full")
    ctx.channel = (ctx.surface == "radio") and "radio" or (ctx.channel or "in_person")
    ctx.conversationMode = (ctx.channel == "radio") and "radio" or "in_person"
    ctx.mode = ctx.conversationMode
    ctx.nearbyLive = (ctx.nearbyLive == true or ctx.channelNearbyLive == true)
    ctx.hostile = profile.isHostile
    ctx.isTrader = profile.isTrader
    ctx.isCompanion = profile.isCompanion
    ctx.isColonist = profile.isColonist
    ctx.actorAuthority = {
        eligible = profile.isCompanion == true,
        companion = profile.isCompanion == true,
        owned = profile.isCompanion == true,
        status = (profile.isCompanion == true) and "commandable" or "not_commandable",
    }
    ctx.traderID = profile.isTrader and tostring(npc.traderID or npc.id) or nil
    ctx.actorID = npc.id
    ctx.actor = npc
    ctx.speakerActor = npc
    ctx.socialState = npc.social
    ctx.roster = state.npcs or {}
    ctx.targetKey = ctx.targetKey or (bond and bond.targetKey) or ((state.player and state.player.uuid) or "player:sandbox")
    ctx.playerKey = ctx.playerKey or ctx.targetKey
    ctx.worldAgeHours = tonumber((state.world and state.world.worldAgeHours) or ctx.worldAgeHours) or 48
    ctx.world = state.world or {}
    if state.world then
        if state.world.power ~= nil then ctx.powerOn = state.world.power end
        if state.world.water ~= nil then ctx.waterOn = state.world.water end
        if state.world.day ~= nil then ctx.day = tonumber(state.world.day) end
    end
    local Atmo = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.ConvoAtmosphere or nil
    if Atmo and type(Atmo.ApplyToDialogueContext) == "function" then
        if sess and type(sess.patience) ~= "table" and type(Atmo.NewPatience) == "function" then
            sess.patience = Atmo.NewPatience(npc, ctx)
        end
        local w = state.world or {}
        Atmo.ApplyToDialogueContext(ctx, {
            worldAgeHours = w.worldAgeHours,
            power = w.power,
            water = w.water,
            snowing = ctx.snowing,
            cold = ctx.cold,
        }, sess and sess.patience or nil)
    end
    ctx.socialInquiryEnv = { actorsByID = state.npcs or {} }
    if sess then
        local WM = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.WorkingMemory or nil
        if WM and type(sess.workingMemory) ~= "table" and type(WM.New) == "function" then
            sess.workingMemory = WM.New()
        end
        ctx.workingMemory = sess.workingMemory
        ctx.activeConvoHook = sess.activeConvoHook
        ctx.discoveredPeers = sess.discoveredPeers
        ctx.activeInquiryPeer = sess.activeInquiryPeer
    end
    ctx.capabilities = profile.capabilities
    ctx.relationship = bond
    ctx.relationshipState = profile.isHostile and "hostile"
        or ((stance == "positive") and "friendly" or ((stance == "negative") and "unfriendly" or "neutral"))
    ctx.identityState = (sess and sess.identityKnown == true) and "known" or "unknown"
    ctx.identityNameKnown = (sess and sess.identityKnown == true)
    ctx.identityKnown = ctx.identityNameKnown
    ctx.knowsName = ctx.identityNameKnown
    ctx.semanticContextState = (sess and sess.state) or nil
    ctx.pendingIdentityExchange = (sess and sess.state and sess.state.pendingIdentityExchange) or nil
    ctx.activeHubID = (sess and sess.activeHubID) or nil
    ctx.isFirstMeet = not (sess and sess.identityKnown == true) and (tonumber(bond.familiarity) or 0) < 5
    ctx.hostilityCount = (sess and sess.hostilityCount) or 0
    ctx.insultCount = (sess and sess.insultCount) or 0
    ctx.npcFedUp = (ctx.fed_up == true or ctx.npcFedUp == true or ctx.mood == "fed_up")
    ctx.fed_up = ctx.npcFedUp
    ctx.npcAnnoyed = (ctx.annoyed == true or ctx.npcAnnoyed == true or ctx.mood == "annoyed" or ctx.mood == "fed_up")
    ctx.annoyed = ctx.npcAnnoyed
    if profile.route == "hostile_inline" or (type(ctx.gist) == "table" and ctx.gist.unresolvedOffense ~= nil)
        or (tonumber(ctx.padV) ~= nil and tonumber(ctx.padV) <= -20)
    then
        stance = "negative"
        ctx.stance = "negative"
    end
    ctx.currentTopic = (sess and sess.state and sess.state.currentTopic) or ctx.currentTopic
    ctx.previousTopic = (sess and sess.state and sess.state.previousTopic) or ctx.previousTopic
    ctx.turnCount = (sess and tonumber(sess.turnCount)) or 0
    ctx.lastIntent = (sess and sess.lastResult and sess.lastResult.ir and sess.lastResult.ir.intent) or nil
    ctx.lastBranch = (sess and sess.lastResult and sess.lastResult.decision and sess.lastResult.decision.branch) or nil
    if sess and type(sess.askCounts) == "table" and ctx.askCount == nil then
        local tKey = tostring(ctx.currentTopic or "")
        if tKey ~= "" and sess.askCounts[tKey] then
            ctx.askCount = sess.askCounts[tKey]
        end
    end
    ctx.worldContext = {
        timeBand = ctx.timeOfDay,
        time = { band = ctx.timeOfDay, hour = ctx.hour },
        weather = { raining = ctx.raining, foggy = ctx.foggy, snowing = ctx.snowing },
        environment = { indoors = ctx.indoors == true },
    }
    ctx.dialogueSituation = {
        npc = {
            healthState = ctx.healthState or (ctx.injured and "injured" or "healthy"),
            activity = { id = ctx.activity, busy = ctx.busy == true },
            needs = npc.needs or {},
            emotion = { highest = ctx.mood },
            hostility = { mode = profile.isHostile and "hostile" or "neutral", attackPlayers = profile.isHostile },
        },
        roles = { hostile = profile.isHostile, trader = profile.isTrader, companion = profile.isCompanion, colonist = profile.isColonist },
        social = { attitude = stance, style = ctx.socialStyle, role = profile.role },
        activeBehavior = profile.isHostile and "hostile" or "idle",
    }
    ctx.socialContext = {
        tacticalHostility = { mode = profile.isHostile and "hostile" or "neutral" },
        conversationAudience = { audience = profile.isHostile and "hostile" or (profile.isTrader and "trader" or "neutral") },
    }
    -- Re-apply explicit ctx overrides last so Fields-tab pins always win.
    local npcCtx = ctxOverridesByNPC[npc.id]
    if type(npcCtx) == "table" then
        for k, v in pairs(npcCtx) do ctx[k] = v end
    end
    if type(overrides) == "table" then
        for k, v in pairs(overrides) do
            if v ~= nil and v ~= "" then ctx[k] = v end
        end
    end
    local EpiRef = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.EpistemicReference or nil
    if not EpiRef then
        local okER, loadedER = pcall(require, "PsychopatzCore/ConvoEngine/EpistemicReference")
        if okER and type(loadedER) == "table" then EpiRef = loadedER end
    end
    ctx.speakerActor = npc
    ctx.speakerGender = npc.gender
    ctx.gender = npc.gender
    ctx.isFemale = (npc.isFemale == true or npc.female == true or string.lower(tostring(npc.gender or "")) == "female")
    ctx.listenerActor = p
    if EpiRef and type(EpiRef.HydrateTurnTokens) == "function" then
        EpiRef.HydrateTurnTokens(ctx, tokens)
    end
    local npcTok = tokOverridesByNPC[npc.id]
    if type(npcTok) == "table" then
        for k, v in pairs(npcTok) do tokens[k] = v end
    end
    ctx.tokens = tokens
    return ctx, tokens, bond, stance, profile
end

local function resolveDynamicFarewell(npc, ctx, tokens, salt)
    local actor = {
        id = npc.id,
        name = npc.name or npc.id,
        npcType = ctx.role,
        isTrader = ctx.isTrader == true,
        isHostile = ctx.hostile == true,
        isCompanion = ctx.isCompanion == true,
        colonist = ctx.isColonist == true,
        age = npc.age,
        traits = npc.traits,
    }
    local partner = {
        id = (state.player and state.player.uuid) or "player:sandbox",
        name = ctx.playerFirstName or ctx.playerName or "Survivor",
        firstName = ctx.playerFirstName or "Survivor",
    }
    if SwitchAndFarewell and type(SwitchAndFarewell.ResolveFarewell) == "function" then
        local okF, fw = pcall(SwitchAndFarewell.ResolveFarewell, actor, partner, ctx, salt)
        if okF and type(fw) == "table" and fw.playerLine ~= "" and fw.npcReply ~= "" then
            return fw.playerLine, fw.npcReply, "actor.farewell"
        end
    end
    if SocialLines and type(SocialLines.ResolveFarewell) == "function" then
        local okS, fw = pcall(SocialLines.ResolveFarewell, ctx, salt)
        if okS and type(fw) == "table" and fw.npcReply ~= "" then
            return fw.playerLine or "Stay safe.", fw.npcReply, "actor.farewell"
        end
    end
    local pLine = (Dialogue and Dialogue.Select("actor.farewell.player", ctx, tokens, tostring(salt) .. ":p")) or "Gotta go."
    local nLine = (Dialogue and Dialogue.Select("actor.farewell.npc", ctx, tokens, tostring(salt) .. ":r")) or "Stay safe out there."
    return pLine, nLine, "actor.farewell"
end

local function buildLiveChoices(npc, sess)
    if not npc then return {} end
    sess = sess or getOrCreateSession(npc, false)
    local ctx, tokens, bond, stance, profile = buildRuntimeContext(npc, nil, sess)
    local choices = {}
    local seenLabels = {}
    local function push(ch)
        if type(ch) ~= "table" then return end
        local lbl = tostring(ch.label or ch.utterance or ch.id or "")
        if lbl == "" then return end
        local key = lbl:lower()
        if seenLabels[key] then return end
        seenLabels[key] = true
        choices[#choices + 1] = ch
    end

    local function pickSpokenDisplay(label, utterance, kind)
        if kind == "ui_utility" or kind == "story_cancel" or kind == "reopen" then
            return tostring(label or utterance or "")
        end
        local l = (type(label) == "string") and label or ""
        local u = (type(utterance) == "string") and utterance or ""
        if l ~= "" and l:match("^%b[]%s+.+") then
            return l
        end
        if u ~= "" then
            return u
        end
        return l
    end

    -- 0. Active Core SurfaceStack branch on session takes exclusive focus (1:1 with live UI).
    if type(sess.activeBranch) == "table" and type(sess.activeBranch.choices) == "table" then
        local br = sess.activeBranch
        for i, bc in ipairs(br.choices) do
            if type(bc) == "table" then
                local lbl = tostring(bc.label or bc.text or bc.id or ("Option " .. i))
                push({
                    id = tostring(bc.id or ("branch_opt_" .. i)),
                    kind = tostring(bc.kind or "action"),
                    band = "exclusive_branch",
                    label = lbl,
                    utterance = tostring(bc.utterance or lbl),
                    source = "SurfaceStack:" .. tostring(br.id or "branch"),
                    variant = bc.variant or "default",
                })
            end
        end
        if br.allowBack ~= false and br.mandatory ~= true then
            push({
                id = tostring(br.backID or "branch_backout"),
                kind = br.backLog == true and "action" or "ui_utility",
                band = "exclusive_branch",
                isBackout = true,
                label = tostring(br.backLabel or "Back to topics"),
                source = "SurfaceStack",
                variant = "muted",
            })
        end
        return choices
    end

    -- 1. Active DialogueStories branch choices take exclusive focus (matching live UI).
    local activeStory = activeStoriesByNPC[npc.id]
    if activeStory and type(activeStory.choices) == "table" and #activeStory.choices > 0 then
        for i, sc in ipairs(activeStory.choices) do
            local utt = (type(sc.say) == "table") and sc.say[1] or sc.say
            local scKind = tostring(sc.kind or "story_choice")
            local lbl = pickSpokenDisplay(sc.label or sc.text, utt, scKind)
            if lbl == "" then lbl = tostring(sc.id or ("Option " .. i)) end
            push({
                id = "story_choice:" .. tostring(sc.id or i),
                kind = scKind,
                band = "exclusive_story",
                storyID = activeStory.storyID,
                choiceID = sc.id or i,
                index = i,
                label = lbl,
                utterance = utt,
                source = "DialogueStories:" .. tostring(activeStory.storyID),
                variant = "story",
            })
        end
        if activeStory.mandatory ~= true and activeStory.allowBack ~= false then
            push({
                id = "story_cancel",
                kind = "ui_utility",
                band = "exclusive_story",
                isBackout = true,
                label = tostring(activeStory.backLabel or "Back to topics"),
                source = "DialogueStories",
                variant = "muted",
            })
        end
        return choices
    end

    -- 2. Closed conversation offers a clean Re-Open action.
    if sess.open == false then
        push({
            id = "reopen",
            kind = "ui_utility",
            band = "closed",
            label = "Start Conversation Again",
            source = "SessionLifecycle",
            variant = "accent",
        })
        return choices
    end

    -- 2b. Pending Identity Exchange takes exclusive focus (matches live game
    --     StaticProvider_Identity: [Truth] / [Bluff] / [Refuse] + Back to topics).
    if not profile.isHostile and ctx.pendingIdentityExchange and not ctx.identityNameKnown
        and DialogueSuggestions and type(DialogueSuggestions.Build) == "function"
    then
        local okId, projId = pcall(DialogueSuggestions.Build, sess.lastResult or {}, ctx, sess.lastMessages or {})
        local idList = okId and type(projId) == "table"
            and ((type(projId.visible) == "table" and #projId.visible > 0) and projId.visible or (projId.candidates or {}))
            or {}
        for i = 1, #idList do
            local c = idList[i]
            local ext = type(c) == "table" and type(c.frame) == "table" and type(c.frame.extensions) == "table"
                and c.frame.extensions or nil
            if type(c) == "table" and c.enabled ~= false and ext and ext.identityChoice ~= nil then
                local disp = type(c.display) == "table" and c.display or {}
                local cKind = tostring(c.kind or disp.kind or "identity_reply")
                local rawLbl = disp.label or disp.labelFallback or ""
                local utt = tostring(disp.utterance or disp.utteranceFallback or rawLbl or "")
                local lbl = pickSpokenDisplay(rawLbl, utt, cKind)
                if lbl ~= "" then
                    push({
                        id = tostring(c.id or ("id_opt_" .. i)),
                        kind = "identity_reply",
                        band = "exclusive_identity",
                        label = lbl,
                        utterance = utt,
                        frame = c.frame,
                        source = "PNC.IdentityExchange",
                        variant = (ext.identityChoice == "refuse") and "muted" or "default",
                    })
                end
            end
        end
        if #choices == 0 then
            local pFirst = tostring(ctx.playerFirstName or "Survivor")
            push({
                id = "identity.claim.truth",
                kind = "identity_reply",
                band = "exclusive_identity",
                label = "[Truth] I'm " .. pFirst .. ".",
                utterance = "I'm " .. pFirst .. ".",
                frame = { extensions = { identityChoice = "truth", identityClaimMode = "truth" } },
                source = "PNC.IdentityExchange",
                variant = "default",
            })
            push({
                id = "identity.claim.bluff",
                kind = "identity_reply",
                band = "exclusive_identity",
                label = "[Bluff] Call me Jack.",
                utterance = "Call me Jack.",
                frame = { extensions = { identityChoice = "bluff", identityClaimMode = "alias" } },
                source = "PNC.IdentityExchange",
                variant = "default",
            })
            push({
                id = "identity.claim.refuse",
                kind = "identity_reply",
                band = "exclusive_identity",
                label = "[Refuse] Doesn't matter who I am.",
                utterance = "Doesn't matter who I am.",
                frame = { extensions = { identityChoice = "refuse" } },
                source = "PNC.IdentityExchange",
                variant = "muted",
            })
        end
        push({
            id = "hub_back",
            kind = "ui_utility",
            band = "exclusive_identity",
            label = "Back to topics",
            source = "PNC.IdentityExchange",
            variant = "muted",
        })
        return choices
    end

    -- 2c. Active "Tell me about yourself." sub-hub (nickname/surname/faction/backstory).
    if not profile.isHostile and sess.activeHubID == "about_you" then
        local isRecruited = profile.isCompanion == true or ctx.isColonist == true or ctx.recruited == true
        push({ id = "question.identity_nickname", kind = "utterance", band = "hub_about_you", label = "What do people call you?", utterance = "What do people call you?", source = "AboutYouHub", variant = "default" })
        push({ id = "question.identity_surname", kind = "utterance", band = "hub_about_you", label = "What's your surname?", utterance = "What's your surname?", source = "AboutYouHub", variant = "default" })
        if not isRecruited and ctx.factionKnown ~= true then
            push({ id = "question.identity_faction", kind = "utterance", band = "hub_about_you", label = "Who are you with?", utterance = "Who are you with?", source = "AboutYouHub", variant = "default" })
        end
        push({ id = "ask_backstory", kind = "utterance", band = "hub_about_you", label = "Where are you from?", utterance = "Where are you from?", source = "AboutYouHub", variant = "default" })
        push({ id = "hub_back", kind = "ui_utility", band = "hub_about_you", label = "Back to topics", source = "AboutYouHub", variant = "muted" })
        return choices
    end

    -- =========================================================================
    -- 3-Band Deterministic Root Bar Layout (prevents turn-to-turn jumping):
    --   Band 1: Immediate turn reactions (max 2) + discovered peer follow-ups
    --   Band 2: Stable core topics (Trader topics / What's up? / Identity or
    --           Tell me about yourself / Who else is with you? / Companion cmds)
    --   Band 3: Trust/role-gated DialogueStories + always-last Farewell
    -- =========================================================================

    local ABOUT_YOU_FACETS = {
        ["question.identity_nickname"] = true,
        ["question.identity_surname"] = true,
        ["question.identity_faction"] = true,
    }
    local CORE_ROOT_IDS = {
        ["question.whats_up"] = true,
        ["hub.whats_up"] = true,
        ["landing.whats_up"] = true,
        ["whats_up"] = true,
        ["question.identity"] = true,
        ["hub.about_you"] = true,
        ["about_you"] = true,
    }

    -- Band 0.5: Active unresolved grievance -> surface repair/de-escalation chips first
    -- and suppress cheerful chitchat pills ("What's up?", "I hear you.", "Tell me about yourself.").
    local hasGrievance = TopicRegistry and type(TopicRegistry.HasUnresolvedGrievance) == "function"
        and TopicRegistry.HasUnresolvedGrievance(ctx) or false
    if hasGrievance and type(TopicRegistry.BuildGrievanceRepairChoices) == "function" then
        local repairRows = TopicRegistry.BuildGrievanceRepairChoices(ctx)
        for i = 1, #repairRows do
            local rr = repairRows[i]
            push({
                id = tostring(rr.id or ("repair_" .. i)),
                kind = "repair",
                band = "band1_repair",
                label = tostring(rr.label or rr.text or ""),
                utterance = tostring(rr.utterance or rr.label or ""),
                semanticFrame = rr.semanticFrame,
                source = "Core.GrievanceRepair",
                variant = tostring(rr.variant or "warning"),
            })
        end
    end

    -- Band 1a: Discovered-peer social inquiry follow-up chips.
    local coreSocialInq = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.CoreSocialInquiry or nil
    if not profile.isHostile and coreSocialInq and type(coreSocialInq.BuildFollowUpChoices) == "function" then
        local peerChoices = coreSocialInq.BuildFollowUpChoices(ctx)
        for i = 1, #peerChoices do
            local pc = peerChoices[i]
            local pcKind = tostring(pc.kind or "topic")
            push({
                id = tostring(pc.id or ("peer_inquiry:" .. i)),
                kind = pcKind,
                band = "band1_peers",
                topicID = pc.topicID,
                label = tostring(pc.label or pc.text or pc.utterance or ""),
                utterance = pc.utterance,
                source = "CoreSocialInquiry",
                variant = pcKind == "ui_utility" and "muted" or "chip",
            })
        end
    end

    -- Band 1b: Up to 2 context-specific turn reactions from PNC.DialogueSuggestions
    -- (never leaking AboutYou facets onto root and never evicting Band 2 core topics).
    local hasWhatsUpInSuggestions = false
    if not profile.isHostile and DialogueSuggestions and type(DialogueSuggestions.Build) == "function" then
        local okS, proj = pcall(DialogueSuggestions.Build, sess.lastResult or {}, ctx, sess.lastMessages or {})
        if okS and type(proj) == "table" then
            local list = (type(proj.visible) == "table" and #proj.visible > 0) and proj.visible or (proj.candidates or {})
            local reactionCount = 0
            for i = 1, #list do
                local c = list[i]
                if type(c) == "table" and c.enabled ~= false then
                    local cid = tostring(c.id or ("sug_" .. i))
                    if cid == "question.whats_up" or cid == "hub.whats_up" then hasWhatsUpInSuggestions = true end
                    local disp = type(c.display) == "table" and c.display or {}
                    local cKind = tostring(c.kind or disp.kind or "suggestion")
                    local rawLbl = disp.label or disp.labelFallback or ""
                    local utt = tostring(disp.utterance or disp.utteranceFallback or rawLbl or "")
                    local lbl = pickSpokenDisplay(rawLbl, utt, cKind)
                    local lowLbl = string.lower(lbl)
                    local isCoreDuplicate = CORE_ROOT_IDS[cid] or lowLbl == "what's up?" or lowLbl == "tell me about yourself." or lowLbl == "who are you?"
                    local hideCheerful = hasGrievance and TopicRegistry
                        and type(TopicRegistry.IsCheerfulChitchatRow) == "function"
                        and TopicRegistry.IsCheerfulChitchatRow({ id = cid, label = lbl, text = utt, band = "band1_reaction" })
                    if not ABOUT_YOU_FACETS[cid] and not isCoreDuplicate and not hideCheerful and reactionCount < 2 then
                        if lbl == "" then lbl = cid end
                        if lbl ~= "" then
                            push({
                                id = cid,
                                kind = cKind,
                                band = "band1_reaction",
                                label = lbl,
                                utterance = utt,
                                frame = c.frame,
                                semanticFrame = c.semanticFrame,
                                source = "PNC.DialogueSuggestions",
                                variant = "default",
                            })
                            reactionCount = reactionCount + 1
                        end
                    end
                end
            end
        end
    end

    -- Band 2a: Trader topics from TopicRegistry (owner = "DynamicTrading").
    if not profile.isHostile and profile.isTrader and TopicRegistry and type(TopicRegistry.BuildChoices) == "function" then
        local okTC, tChoices = pcall(TopicRegistry.BuildChoices, "DynamicTrading", ctx)
        if okTC and type(tChoices) == "table" then
            for i = 1, math.min(6, #tChoices) do
                local tc = tChoices[i]
                local tcKind = tostring(tc.kind or ((tc.log == false) and "ui_utility" or "topic"))
                local rawLbl = tostring(tc.label or tc.text or tc.utterance or tc.id or "")
                local utt = tostring(tc.utterance or rawLbl)
                local lbl = pickSpokenDisplay(rawLbl, utt, tcKind)
                push({
                    id = "topic:" .. tostring(tc.topicID or tc.id or i),
                    kind = tcKind,
                    band = "band2_trader",
                    topicID = tc.topicID or tc.id,
                    label = lbl,
                    utterance = utt,
                    semanticFrame = tc.semanticFrame,
                    source = "TopicRegistry:DynamicTrading",
                    variant = "trader",
                })
            end
        end
    end

    -- Band 2b: Stable non-hostile core check-in & About You hub entry (suppressed while unresolved grievance active).
    if not profile.isHostile and not profile.isTrader and not hasGrievance then
        if hasWhatsUpInSuggestions or true then
            push({
                id = "question.whats_up",
                kind = "suggestion",
                band = "band2_core",
                label = "What's up?",
                utterance = "What's up?",
                source = "PNC.DialogueSuggestions",
                variant = "default",
            })
        end
        if ctx.identityNameKnown == true then
            push({
                id = "hub.about_you",
                kind = "hub_open",
                band = "band2_core",
                label = "Tell me about yourself.",
                utterance = "Tell me about yourself.",
                source = "AboutYouHub",
                variant = "default",
            })
        end
    end

    -- Band 2c & Band 3: Single-source-of-truth ProjectHoomans root choices
    -- (hostile ceasefire/de-escalation, Who are you?, Who else is with you?,
    -- companion orders, trust-gated DialogueStories, and always-last Farewell).
    if TopicRegistry and type(TopicRegistry.BuildChoices) == "function" then
        ctx.phraseSalt = "fw:" .. tostring(npc.id) .. ":" .. tostring(sess.turnCount or 0)
        local okPH, phChoices = pcall(TopicRegistry.BuildChoices, "ProjectHoomans", ctx)
        if okPH and type(phChoices) == "table" then
            local storyRows = {}
            local farewellRows = {}
            for i = 1, #phChoices do
                local rc = phChoices[i]
                local rcID = tostring(rc.id or rc.topicID or ("ph_" .. i))
                -- "Where are you from?" lives inside the About You hub when name is known.
                if rcID ~= "ask_backstory" then
                    local rcKind = tostring(rc.kind or (rc.isFarewell and "farewell") or (rc.storyID and "story_open") or ((rc.log == false) and "ui_utility") or "utterance")
                    local rawLbl = tostring(
                        rc.label
                        or (type(rc.text) == "table" and (rc.text.text or rc.text.fallback))
                        or rc.text
                        or rc.utterance
                        or rc.id
                        or ""
                    )
                    local utt = tostring(rc.utterance or rawLbl)
                    local lbl = pickSpokenDisplay(rawLbl, utt, rcKind)
                    local row = {
                        id = rcID,
                        kind = rcKind,
                        band = (rcKind == "farewell" or rc.isFarewell) and "band3_farewell"
                            or ((rcKind == "story_open" or rc.storyID) and "band3_story" or "band2_core"),
                        topicID = rc.topicID,
                        storyID = rc.storyID,
                        label = lbl,
                        utterance = utt,
                        semanticFrame = rc.semanticFrame,
                        source = "TopicRegistry:ProjectHoomans",
                        variant = tostring(rc.variant or (rc.isFarewell and "danger") or (rc.storyID and "story") or "default"),
                    }
                    if rcKind == "farewell" or rc.isFarewell then
                        farewellRows[#farewellRows + 1] = row
                    elseif rcKind == "story_open" or rc.storyID then
                        storyRows[#storyRows + 1] = row
                    else
                        push(row)
                    end
                end
            end
            for i = 1, #storyRows do push(storyRows[i]) end
            for i = 1, #farewellRows do push(farewellRows[i]) end
        end
    end
    return choices
end

local function applySocialConsequences(npc, sess, bond, branch, ir, rawText, ctx)
    local _, bondKey = primaryBond(npc)
    local deltas = nil
    local function addDelta(app, resp, fam)
        bond.approval = math.max(-100, math.min(100, (tonumber(bond.approval) or 0) + (app or 0)))
        bond.respect = math.max(-100, math.min(100, (tonumber(bond.respect) or 0) + (resp or 0)))
        bond.familiarity = math.max(0, math.min(100, (tonumber(bond.familiarity) or 0) + (fam or 0)))
        npc.stance = nil
        deltas = { approval = app or 0, respect = resp or 0, familiarity = fam or 0 }
    end

    if branch == "QUESTION_RECEIVED" and ir and ir.subject == "IDENTITY" then
        if sess.identityKnown ~= true then
            if sess.state and not sess.state.pendingIdentityExchange then
                sess.state.pendingIdentityExchange = { kind = "PLAYER_NAME", requestedAt = sess.turnCount or 1 }
            end
            addDelta(0, 0, 1)
        end
        return deltas, nil
    elseif branch == "IDENTITY_CLAIM_RECEIVED" then
        if sess.state then sess.state.pendingIdentityExchange = nil end
        sess.identityKnown = true
        addDelta(1, 0, 3)
        return deltas, nil
    end

    local tp = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.TurnPipeline or nil
    if not tp then
        local okTP, loadedTP = pcall(require, "PsychopatzCore/ConvoEngine/TurnPipeline")
        if okTP and type(loadedTP) == "table" then tp = loadedTP end
    end
    if tp and type(tp.ApplyInteractiveSocialTurn) == "function" then
        local w = state.world or {}
        local res = tp.ApplyInteractiveSocialTurn({
            actor = npc,
            actorID = npc.id,
            targetKey = bondKey,
            socialState = npc.social,
            relationship = bond,
            bond = bond and bond.bond or nil,
            bondClass = ctx and ctx.bondClass or nil,
            bondKind = ctx and ctx.bondKind or nil,
            isEstranged = ctx and ctx.isEstranged == true or false,
            ir = ir,
            branch = branch,
            rawText = rawText,
            channelMedium = (ctx and (ctx.channel or ctx.channelMedium)) or "in_person",
            worldAgeHours = tonumber(w.worldAgeHours) or 48,
            turnCount = sess.turnCount or 0,
            patienceLevel = ctx and ctx.patienceLevel or nil,
            fedUp = ctx and ctx.fed_up == true or false,
            applyStatMutation = true,
        })
        if type(res) == "table" then
            npc.stance = nil
            sess.hostilityCount = tonumber(bond.hostilityCount) or (tonumber(res.hostilityCount) or 0)
            if res.reconciled == true then
                npc.hostile = false
                sess.hostilityCount = 0
            end
            if res.actID == "INSULT" or res.actID == "VILE_HARASSMENT" then
                sess.insultCount = (sess.insultCount or 0) + 1
            end
            if res.actID == "THREATEN" and (sess.hostilityCount >= 2 or (tonumber(bond.approval) or 0) <= -20) then
                npc.hostile = true
            end
            return res.deltas, res
        end
    end
    return deltas, nil
end

local function buildAuditContext(npc, ctx, tokens, bond, bondKey, profile, chosenPool, variantID, choices)
    local tier, isFallback, matchedWhen = nil, false, nil
    local topRejected = {}
    if chosenPool and Dialogue and Dialogue._pools and Dialogue._pools[chosenPool] then
        local pool = Dialogue._pools[chosenPool]
        local vars = (pool.sortedAll and #pool.sortedAll > 0) and pool.sortedAll or (pool.variants or {})
        for i = 1, #vars do
            local v = vars[i]
            if v.id == variantID then
                tier = v.tier or "normal"
                local emptyWhen = (type(v.when) ~= "table") or (next(v.when) == nil)
                isFallback = (tier == "fallback" or emptyWhen)
                matchedWhen = v.when
                break
            end
        end
        if type(Dialogue.Explain) == "function" then
            local okEx, ex = pcall(Dialogue.Explain, chosenPool, ctx, tokens)
            if okEx and type(ex) == "table" and type(ex.rejected) == "table" then
                for i = 1, math.min(3, #ex.rejected) do
                    local r = ex.rejected[i]
                    topRejected[#topRejected + 1] = {
                        id = r.id,
                        tier = r.tier,
                        autoScore = r.autoScore,
                        reason = r.reason,
                    }
                end
            end
        end
    end
    local nextChoices = {}
    for i = 1, #(choices or {}) do
        local c = choices[i]
        nextChoices[#nextChoices + 1] = {
            id = c.id,
            kind = c.kind,
            source = c.source,
            label = c.label,
            utterance = c.utterance,
            enabled = c.enabled ~= false,
        }
    end
    return {
        situation = {
            npcId = npc.id,
            npcName = npc.name or npc.id,
            role = profile.role,
            archetype = profile.archetype,
            mood = ctx.mood or npc.mood or "calm",
            injured = ctx.injured == true,
            traits = npc.traits or {},
            stance = ctx.stance or "neutral",
            approval = tonumber(bond and bond.approval) or 0,
            respect = tonumber(bond and bond.respect) or 0,
            familiarity = tonumber(bond and bond.familiarity) or 0,
            bondTargetKey = tostring(bondKey or (bond and bond.targetKey) or "player:sandbox"),
            bondKind = ctx.relBond,
            bondClass = ctx.bondClass,
            isolatedNpcBondCount = countNpcOnlyBonds(npc),
            knowsName = ctx.identityNameKnown == true,
            channel = ctx.channel or "in_person",
            surface = ctx.surface or "full",
            nearbyLive = ctx.nearbyLive == true,
            isCompanion = profile.isCompanion == true,
            isTrader = profile.isTrader == true,
            isHostile = profile.isHostile == true,
            isColonist = profile.isColonist == true,
            world = {
                weather = ctx.weather,
                timeOfDay = ctx.timeOfDay,
                isNight = ctx.isNightOrDusk == true,
                nearbyZombies = ctx.nearbyZombies or 0,
                hordePhase = ctx.hordePhase,
                groupSize = ctx.groupSize or 1,
                powerOn = ctx.powerOn ~= false,
                waterOn = ctx.waterOn ~= false,
            },
        },
        selection = {
            chosenPool = chosenPool,
            owner = chosenPool and poolOwner(chosenPool) or nil,
            variant = variantID,
            tier = tier,
            isFallback = isFallback,
            matchedWhen = matchedWhen,
            topRejected = topRejected,
        },
        nextChoices = nextChoices,
        choiceDiagnostics = (opts and opts.auditContext == true and TopicRegistry
            and type(TopicRegistry.ExplainChoices) == "function")
            and TopicRegistry.ExplainChoices("ProjectHoomans", ctx, { liveComposer = false })
            or nil,
    }
end

local function openSession(npc, opts)
    local sess = getOrCreateSession(npc, true)
    local ctx, tokens, bond, stance, profile = buildRuntimeContext(npc, opts and opts.overrides or nil, sess)
    local _, bondKey = primaryBond(npc)
    local actor = {
        id = npc.id,
        name = npc.name or npc.id,
        npcType = profile.role,
        isTrader = profile.isTrader,
        isHostile = profile.isHostile,
        isCompanion = profile.isCompanion,
        colonist = profile.isColonist,
        age = npc.age,
        traits = npc.traits,
    }
    local partner = {
        id = (state.player and state.player.uuid) or "player:sandbox",
        name = ctx.playerFirstName or ctx.playerName or "Survivor",
        firstName = ctx.playerFirstName or "Survivor",
    }
    local salt = "open:" .. tostring(npc.id) .. ":" .. tostring(ctx.timeOfDay or "day")
    local replyText, poolID, variantID = nil, "actor.opening.lead", nil
    local source = "ConversationSwitchAndFarewell.ResolveOpeningLine"

    if SwitchAndFarewell and type(SwitchAndFarewell.ResolveOpeningLine) == "function" then
        local okO, txt, pid, var = pcall(SwitchAndFarewell.ResolveOpeningLine, sess, actor, partner, ctx, salt)
        if okO and type(txt) == "string" and txt ~= "" then
            replyText = txt
            poolID = pid or "actor.opening.lead"
            variantID = type(var) == "table" and var.id or nil
        end
    end
    if not replyText and Dialogue and type(Dialogue.Select) == "function" then
        local t, vid = Dialogue.Select("actor.opening.lead", ctx, tokens, salt)
        if type(t) == "string" and t ~= "" then
            replyText, variantID, source = t, vid, "Dialogue.Select"
        end
    end
    replyText = replyText or "Hey. What do you need?"
    if Lexicon and type(Lexicon.Expand) == "function" then
        local okE, exp = pcall(Lexicon.Expand, replyText, ctx, tokens, { salt = salt })
        if okE and type(exp) == "string" and exp ~= "" then replyText = exp end
    end

    sess.lastMessages = { { speaker = "npc", text = replyText, poolID = poolID } }
    sess.lastReply = replyText
    local choices = buildLiveChoices(npc, sess)
    local auditCtx = (opts and opts.auditContext == true)
        and buildAuditContext(npc, ctx, tokens, bond, bondKey, profile, poolID, variantID, choices)
        or nil
    return {
        npcId = npc.id,
        npcName = npc.name or npc.id,
        reply = replyText,
        route = profile.route,
        roleProfile = profile,
        open = true,
        choices = choices,
        npc = compactNPCState(npc),
        auditContext = auditCtx,
        trace = {
            intent = "OPEN_CONVERSATION",
            branch = "CONVERSATION_OPENED",
            route = profile.route,
            requestedPool = poolID,
            chosenPool = poolID,
            variant = variantID,
            source = source,
            stance = stance,
            mood = ctx.mood or ctx.legacyMood or "calm",
            legacyMood = ctx.legacyMood or ctx.mood or "calm",
            feeling = ctx.feeling or "calm",
            feelingFamily = ctx.feelingFamily or "baseline",
            feelingIntensity = ctx.feelingIntensity or "mild",
            feelingTrace = ctx.feelingTrace,
            pad = ctx.pad,
            gist = ctx.gist,
            approval = tonumber(bond.approval) or 0,
            respect = tonumber(bond.respect) or 0,
            familiarity = tonumber(bond.familiarity) or 0,
            turn = 0,
        },
    }
end

local function selectReply(npc, text, wantExplain, opts)
    opts = type(opts) == "table" and opts or {}
    local sess = getOrCreateSession(npc, false)
    local overrides = type(opts.overrides) == "table" and opts.overrides or nil
    local ctx, tokens, bond, stance, profile = buildRuntimeContext(npc, overrides, sess)
    local turn = (turnByNPC[npc.id] or 0) + 1
    turnByNPC[npc.id] = turn
    sess.turnCount = turn
    local salt = tostring(npc.id) .. ":" .. tostring(turn) .. ":" .. tostring(text or opts.eventType or opts.poolID or "turn")

    -- Path A: Direct pool or semantic event trigger (Events tab / CLI --event / --pool).
    local WMMod = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.WorkingMemory or nil
    if not (opts.poolID and opts.poolID ~= "") and not (opts.eventType and opts.eventType ~= "")
        and WMMod and type(WMMod.AnswerBeatFollowUp) == "function" and state.workingMemory
    then
        local beatAns = WMMod.AnswerBeatFollowUp(state.workingMemory, text or "", { now = 1000 })
        if beatAns then
            return {
                npcName = npc.name or npc.id,
                reply = beatAns.text,
                route = "beat_followup",
                branch = beatAns.kind,
                intent = beatAns.intent,
                subject = beatAns.subject,
                confidence = 0.95,
                source = "WorkingMemory+Dialogue",
                rawText = text or "",
            }
        end
    end
    if (opts.poolID and opts.poolID ~= "") or (opts.eventType and opts.eventType ~= "") then
        local poolID, intent
        if opts.poolID and opts.poolID ~= "" then
            poolID, intent = tostring(opts.poolID), tostring(opts.eventType or "direct_pool")
        else
            local resolved = nil
            if ReactionPools and type(ReactionPools.PoolFor) == "function" then
                local okR, rp = pcall(ReactionPools.PoolFor, { eventType = opts.eventType, context = ctx })
                if okR and type(rp) == "string" and rp ~= "" then resolved = rp end
            end
            poolID = resolved or tostring(opts.eventType)
            intent = tostring(opts.eventType)
        end
        local candidates = { poolID }
        if not opts.strictPool then
            candidates[#candidates + 1] = "semantic.social.street"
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
                    replyText, variantID, chosenPool, source = sel.text or sel.fallback, sel.id, pid, "ResponseCatalog.Select"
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
            if ok and type(expanded) == "string" and expanded ~= "" then replyText = expanded end
        end
        replyText = replyText or "..."
        return {
            npcId = npc.id,
            npcName = npc.name or npc.id,
            reply = replyText,
            choices = buildLiveChoices(npc, sess),
            npc = compactNPCState(npc),
            trace = {
                intent = intent,
                branch = "EVENT_TRIGGER",
                requestedPool = poolID,
                chosenPool = chosenPool,
                variant = variantID,
                source = source,
                stance = stance,
                mood = ctx.mood,
                approval = tonumber(bond.approval) or 0,
                respect = tonumber(bond.respect) or 0,
                turn = turn,
            },
            explain = explain,
        }
    end

    -- Path B: Real live conversation pipeline (DialogueRouter -> DialoguePolicy -> LocalResponse / TopicRegistry).
    local reopened = false
    if sess.open == false then
        sess.open = true
        sess.closedReason = nil
        reopened = true
    end
    local participants = {}
    local nm = tostring(npc.name or npc.id or "")
    local first = nm:match("^(%S+)") or nm
    if nm ~= "" then
        participants[#participants + 1] = { id = npc.id, name = nm, fullName = nm, firstName = first }
    end
    -- Mirror injected beat from state.workingMemory into sess.workingMemory
    -- so TurnPipeline & core.perception_threat see the exact same beat state.
    if type(state.workingMemory) == "table" and type(sess.workingMemory) == "table"
        and state.workingMemory.lastBeatEventType ~= nil
        and sess.workingMemory.lastBeatEventType == nil
    then
        sess.workingMemory.lastBeatEventType = state.workingMemory.lastBeatEventType
        sess.workingMemory.lastThreatCount = state.workingMemory.lastThreatCount
        sess.workingMemory.lastThreatBearing = state.workingMemory.lastThreatBearing
        sess.workingMemory.lastBeatSpeakerID = state.workingMemory.lastBeatSpeakerID
        sess.workingMemory.lastBeatAt = state.workingMemory.lastBeatAt
        sess.workingMemory.lastPlace = state.workingMemory.lastPlace
        sess.workingMemory.recentBeat = {
            eventType = state.workingMemory.lastBeatEventType,
            threatCount = state.workingMemory.lastThreatCount,
            bearing = state.workingMemory.lastThreatBearing,
            at = state.workingMemory.lastBeatAt,
        }
    end
    local routerOpts = {
        capabilities = profile.capabilities,
        groupParticipants = participants,
        context = ctx,
        maxCandidates = 3,
        enableSurfaceRecovery = false,
        dialogueState = {
            inCombat = (ctx.inCombat == true)
                or (sess.workingMemory and (sess.workingMemory.lastBeatEventType == "spatial_contact"
                    or sess.workingMemory.lastBeatEventType == "door_breach"
                    or sess.workingMemory.lastBeatEventType == "horde"))
                or false,
            recentBeatType = sess.workingMemory and sess.workingMemory.lastBeatEventType or nil,
            actorRole = profile.role or ctx.role,
            npcInjured = (ctx.injured == true or ctx.isInjured == true),
            channelMedium = ctx.channelMedium or "face_to_face",
            actor = npc,
            approval = tonumber(bond and bond.approval) or 0,
            respect = tonumber(bond and bond.respect) or 0,
            familiarity = tonumber(bond and bond.familiarity) or 0,
            bondClass = ctx.bondClass,
            isEstranged = ctx.isEstranged == true,
            feeling = ctx.feeling,
            feelingFamily = ctx.feelingFamily,
            pad = ctx.pad,
            gist = ctx.gist,
            stance = stance,
        },
    }

    local routerRes = nil
    local WM = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.WorkingMemory or nil
    local preResolved = nil
    local effectiveText = tostring(text or "")
    local qudResolution = nil
    if WM and type(WM.PreResolve) == "function" and effectiveText ~= "" then
        preResolved = WM.PreResolve(sess.workingMemory, effectiveText, ctx)
        if type(preResolved) == "table" and type(preResolved.rewrittenText) == "string" and preResolved.rewrittenText ~= "" then
            effectiveText = preResolved.rewrittenText
        end
    end
    if WM and type(sess.workingMemory) == "table" and effectiveText ~= "" and not preResolved then
        if type(WM.ResolveQUD) == "function" then
            qudResolution = WM.ResolveQUD(sess.workingMemory, effectiveText)
        end
        if not qudResolution and type(WM.DecayQUD) == "function" then
            WM.DecayQUD(sess.workingMemory)
        end
    end
    if sess.router and type(sess.router.Process) == "function" then
        local normInput = effectiveText:lower():gsub("^%s+", ""):gsub("%s+$", "")
        if normInput ~= "" then
            sess.askCounts = sess.askCounts or {}
            local prior = tonumber(sess.askCounts[normInput]) or 0
            if prior == 0 then
                sess.askCountKeys = (sess.askCountKeys or 0) + 1
                if sess.askCountKeys > 48 then
                    sess.askCounts = {}
                    sess.askCountKeys = 1
                end
            end
            sess.askCounts[normInput] = prior + 1
            if ctx.askCount == nil then
                ctx.askCount = prior + 1
            end
        end
        local okR, res = pcall(sess.router.Process, sess.router, effectiveText, ctx, routerOpts)
        if okR and type(res) == "table" then routerRes = res end
        if type(qudResolution) == "table" and type(routerRes) == "table" and type(routerRes.ir) == "table"
            and type(sess.router.Decide) == "function"
        then
            routerRes.ir.intent = qudResolution.intent or routerRes.ir.intent
            routerRes.ir.speechAct = qudResolution.speechAct or routerRes.ir.speechAct
            routerRes.ir.subject = qudResolution.subject or routerRes.ir.subject
            if qudResolution.topic then routerRes.ir.topic = qudResolution.topic end
            if qudResolution.action then routerRes.ir.action = qudResolution.action end
            routerRes.ir.confidence = math.max(tonumber(routerRes.ir.confidence) or 0, 0.85)
            routerRes.ir.confidenceBand = "high"
            routerRes.ir.diagnostics = type(routerRes.ir.diagnostics) == "table" and routerRes.ir.diagnostics or {}
            routerRes.ir.diagnostics.noMatch = false
            routerRes.ir.diagnostics.recommendedRoute = "DIRECT"
            local okD, dec = pcall(sess.router.Decide, sess.router, routerRes.ir, ctx, routerOpts)
            if okD and type(dec) == "table" then routerRes.decision = dec end
        end
        if type(opts.semanticFrame) == "table" and type(routerRes) == "table" and type(routerRes.ir) == "table"
            and type(sess.router.Decide) == "function"
        then
            local sf = opts.semanticFrame
            if sf.intent then routerRes.ir.intent = sf.intent end
            if sf.speechAct then routerRes.ir.speechAct = sf.speechAct end
            if sf.action then routerRes.ir.action = sf.action end
            if sf.topic then routerRes.ir.topic = sf.topic end
            if sf.subject then routerRes.ir.subject = sf.subject end
            routerRes.ir.confidence = math.max(tonumber(routerRes.ir.confidence) or 0, 0.95)
            routerRes.ir.confidenceBand = "high"
            routerRes.ir.diagnostics = type(routerRes.ir.diagnostics) == "table" and routerRes.ir.diagnostics or {}
            routerRes.ir.diagnostics.noMatch = false
            routerRes.ir.diagnostics.recommendedRoute = "DIRECT"
            local okD, dec = pcall(sess.router.Decide, sess.router, routerRes.ir, ctx, routerOpts)
            if okD and type(dec) == "table" then routerRes.decision = dec end
        end
    end
    local ir = routerRes and routerRes.ir or nil
    local decision = routerRes and routerRes.decision or {}
    local resp = type(decision.response) == "table" and decision.response or {}
    local branch = tostring(decision.branch or "UNKNOWN")
    local reason = tostring(decision.diagnostics and decision.diagnostics.reason or "")
    local parsed = nil
    if type(ir) == "table" then
        parsed = {
            confidence = tonumber(ir.confidence) or 0,
            intent = ir.intent,
            speechAct = ir.speechAct,
            action = ir.action,
            topic = ir.topic,
            subject = ir.subject,
            patternID = ir.provenance and ir.provenance.pattern or nil,
            parser = (ir.provenance and ir.provenance.parser)
                or (ir.diagnostics and ir.diagnostics.parser)
                or nil,
            pass = (ir.diagnostics and ir.diagnostics.selectedPass)
                or (ir.provenance and ir.provenance.matchKind)
                or nil,
            affectKind = (ir.extensions and ir.extensions.affectKind) or nil,
        }
    end

    local lexTrace = nil
    if type(ir) == "table" and type(ir.slots) == "table" and ir.slots.insultKind ~= nil then
        local function slotVal(s)
            if type(s) == "table" then return s.value end
            return s
        end
        lexTrace = {
            canonical = slotVal(ir.slots.insultTerm) or (ir.slots.insultKind and slotVal(ir.slots.insultKind)) or nil,
            form = slotVal(ir.slots.insultForm),
            kind = slotVal(ir.slots.insultKind),
            severity = slotVal(ir.slots.insultSeverity),
            mirrorable = slotVal(ir.slots.insultMirrorable) == true,
        }
    end
    local replyText = resp.text or resp.fallback
    local chosenPool = resp.sourcePoolID or resp.responsePool or resp.poolID or resp.templateID
    local variantID = resp.id or resp.templateID
    local source = "DialoguePolicy+LocalResponse"
    local closed = decision.closeConversation == true
    local closedReason = closed and "farewell" or nil
    local openedStoryID = nil

    -- Evaluate spoken gift offers directly against mock player.inv when player.inv was set.
    if state and state.player and state.player._explicitInv == true then
        local okG, GiftOffer = pcall(require, "PsychopatzCore/Actors/PsychopatzGiftOffer")
        if okG and type(GiftOffer) == "table" and type(GiftOffer.EvaluateTurn) == "function" then
            local eval = GiftOffer.EvaluateTurn(effectiveText, ir, buildPlayerAdapter(state.player), ctx.channelMedium or "in_person", {
                parser = SemanticParser,
                actor = npc,
                actorID = npc.id,
                targetKey = ctx.targetKey,
                pad = ctx.pad,
                rawText = effectiveText,
                bypassCache = true,
            })
            if type(eval) == "table" and eval.handled == true then
                replyText = eval.reply or replyText
                branch = eval.branch or branch
                chosenPool = "gift_offer:" .. tostring(eval.status or "handled")
                variantID = eval.status
                source = "PsychopatzGiftOffer.EvaluateTurn"
            end
        end
    end

    -- Check in-character social.action.out_of_scope when trader/radio receives a physical companion order.
    if (profile.isTrader or (ctx.channel == "radio" and not profile.isCompanion)) and source == "DialoguePolicy+LocalResponse" then
        local okDTR, DTReal = pcall(require, "DTCommon/Conversation/DTCommon_TraderConvoPolicy_Realization")
        if okDTR and type(DTReal) == "table" and type(DTReal.ResolveOutOfScope) == "function" then
            local hydCtx, hydTok = DTReal.HydrateTraderContext(ctx.traderID or npc.id, ctx, ctx.channel, ctx.role, ctx.approval)
            local oos = DTReal.ResolveOutOfScope(ctx.traderID or npc.id, ir, effectiveText, hydCtx, hydTok, ctx.signalInfo)
            if type(oos) == "table" and type(oos.text) == "string" and oos.text ~= "" then
                replyText = oos.text
                branch = oos.branch or "ACTION_OUT_OF_SCOPE"
                chosenPool = oos.poolID or "social.action.out_of_scope"
                variantID = oos.variantID
                source = "DTCommon_TraderConvoPolicy_Realization.OutOfScope"
                if type(routerRes) == "table" and type(routerRes.decision) == "table" then
                    routerRes.decision.branch = branch
                end
            end
        end
    end

    -- Check real TopicRegistry dispatch (DTCommon trader topics, CoreSocialInquiry, domain topics, story openers).
    if TopicRegistry and type(TopicRegistry.Dispatch) == "function" and type(ir) == "table" then
        local isTopicPattern = type(parsed and parsed.patternID) == "string" and parsed.patternID:find("^pattern%.topic%.") ~= nil
        local hasPeerContext = (type(sess.discoveredPeers) == "table" and #sess.discoveredPeers > 0)
            or (type(sess.activeInquiryPeer) == "table")
            or (type(sess.activeConvoHook) == "table")
        local isCaravanGuard = (ctx.traderRole == "guard" or ctx.traderRole == "caravan_guard" or ctx.role == "caravan_guard")
        local shouldTryTopic = profile.isTrader or isCaravanGuard or isTopicPattern or (opts.topicID ~= nil) or hasPeerContext or (preResolved ~= nil)
        if shouldTryTopic then
            local topicIR = deepCopy(ir)
            if not topicIR.rawText then topicIR.rawText = effectiveText end
            if opts.topicID and not topicIR.topic then topicIR.topic = opts.topicID end
            local okTD, tRes = pcall(TopicRegistry.Dispatch, topicIR, ctx, {})
            if okTD and type(tRes) == "table" and type(tRes.text) == "string" and tRes.text ~= "" then
                replyText = tRes.text
                branch = tostring(tRes.branch or branch)
                chosenPool = tostring(tRes.poolID or ("topic:" .. tostring(opts.topicID or topicIR.topic or "dispatch")))
                variantID = tRes.storyID or tRes.branch
                source = "TopicRegistry.Dispatch"
                if type(ctx.discoveredPeers) == "table" then sess.discoveredPeers = ctx.discoveredPeers end
                sess.activeInquiryPeer = ctx.activeInquiryPeer
                if type(routerRes) == "table" and type(routerRes.decision) == "table" then
                    routerRes.decision.branch = branch
                end
                if type(routerRes) == "table" and type(routerRes.ir) == "table" and not routerRes.ir.topic then
                    routerRes.ir.topic = topicIR.topic or opts.topicID
                end
                if tRes.storyID and type(tRes.storySession) == "table" then
                    openedStoryID = tRes.storyID
                    activeStoriesByNPC[npc.id] = {
                        storyID = tRes.storyID,
                        choices = tRes.storySession.choices or tRes.choices or {},
                        depth = 0,
                    }
                end
            end
        end
    end

    -- Graceful partial-intent recovery (ONLY when main pipeline landed on ASK_CLARIFICATION).
    local RerankerMod = Semantics and Semantics.DialogueStateReranker or nil
    local oodGuarded = (RerankerMod and type(RerankerMod.IsOodActionGuard) == "function"
        and RerankerMod.IsOodActionGuard(string.lower(tostring(text or ""))) == true)
    if branch == "ASK_CLARIFICATION" and not oodGuarded and WM and type(WM.RecoverPartial) == "function" then
        local rec = WM.RecoverPartial(sess.workingMemory, tostring(text or ""), ctx)
        if type(rec) == "table" and type(rec.text) == "string" and rec.text ~= "" then
            replyText = rec.text
            branch = tostring(rec.branch or branch)
            chosenPool = "working_memory:" .. tostring(rec.kind or "partial")
            variantID = rec.kind
            source = "WorkingMemory.RecoverPartial"
            if type(ctx.activeInquiryPeer) == "table" then
                sess.activeInquiryPeer = ctx.activeInquiryPeer
            end
            if type(routerRes) == "table" and type(routerRes.decision) == "table" then
                routerRes.decision.branch = branch
            end
            if type(parsed) == "table" then
                if rec.intent then parsed.intent = rec.intent end
                if rec.subject then parsed.subject = rec.subject end
                if (tonumber(parsed.confidence) or 0) <= 0 then parsed.confidence = 0.72 end
            end
        end
    end

    -- Record compact turn metadata into 4-turn RAM-only working memory.
    if WM and type(WM.PushQUD) == "function" and type(sess.workingMemory) == "table" then
        local subjU = type(ir) == "table" and string.upper(tostring(ir.subject or "")) or ""
        if branch == "IDENTITY_CLAIM_RECEIVED" then
            WM.PushQUD(sess.workingMemory, { kind = "IDENTITY_CLAIM", ttlTurns = 2 })
        elseif branch == "WELLBEING_CHECK" or subjU == "WELLBEING" or subjU == "NPC_HEALTH_STATE" then
            WM.PushQUD(sess.workingMemory, { kind = "HEALTH_CHECK", ttlTurns = 2 })
        elseif branch == "PROPOSAL_OFFERED" then
            WM.PushQUD(sess.workingMemory, { kind = "PROPOSAL", topic = ir and ir.topic or nil, ttlTurns = 2 })
        end
    end
    if WM and type(WM.RecordTurn) == "function" and type(sess.workingMemory) == "table" then
        local recPeer = ctx.activeInquiryPeer or (type(ctx.discoveredPeers) == "table" and #ctx.discoveredPeers == 1 and ctx.discoveredPeers[1]) or nil
        WM.RecordTurn(sess.workingMemory, {
            intent = parsed and parsed.intent or (ir and ir.intent),
            branch = branch,
            topic = (ir and ir.topic) or opts.topicID or (preResolved and preResolved.topic),
            peerID = recPeer and recPeer.actorID or (preResolved and preResolved.targetActorID),
            peerName = recPeer and recPeer.name or (preResolved and preResolved.peerName),
            item = preResolved and preResolved.item or nil,
        })
    end

    -- Apply unified Core social consequences + PAD + ConversationGist & re-check escalation cutoff.
    local deltas, socialRes = applySocialConsequences(npc, sess, bond, branch, ir, text, ctx)
    if type(socialRes) == "table" then
        ctx.socialTurnResult = socialRes
        if type(socialRes.feeling) == "table" then
            ctx.feeling = socialRes.feeling.feeling
            ctx.feelingFamily = socialRes.feeling.feelingFamily
            ctx.feelingIntensity = socialRes.feeling.feelingIntensity
            ctx.secondaryFeeling = socialRes.feeling.secondaryFeeling
            ctx.pad = socialRes.pad
            ctx.padV = socialRes.pad and socialRes.pad.v or ctx.padV
            ctx.padA = socialRes.pad and socialRes.pad.a or ctx.padA
            ctx.padD = socialRes.pad and socialRes.pad.d or ctx.padD
            ctx.legacyMood = socialRes.legacyMood
            if npc._moodPinned ~= true then ctx.mood = socialRes.legacyMood end
            local FeelingMod = PsychopatzCore and PsychopatzCore.Feeling or nil
            if FeelingMod and type(FeelingMod.FormatTrace) == "function" then
                ctx.feelingTrace = FeelingMod.FormatTrace(socialRes.feeling)
            end
        end
        if type(socialRes.gist) == "table" then ctx.gist = socialRes.gist end
        if socialRes.escalationAction then ctx.escalationAction = socialRes.escalationAction end
        if socialRes.closeConversation == true then
            closed = true
            closedReason = socialRes.closedReason or "deescalated"
        end
    end
    local escalationAction = type(socialRes) == "table" and socialRes.escalationAction or nil
    local shouldHostileCutoff = (type(socialRes) == "table")
        and (socialRes.hostileCutoff == true)
        or (socialRes == nil and (sess.hostilityCount >= 3 or (tonumber(bond.approval) or 0) <= -40))
    if (branch == "HOSTILE_REMARK_RECEIVED" or branch == "THREAT_RECEIVED") and shouldHostileCutoff then
        closed = true
        closedReason = (socialRes and socialRes.escalationExit) or "hostile_cutoff"
        local fedCtx, fedTok = buildRuntimeContext(npc, overrides, sess)
        local cutoffPool = "semantic.hostile_remark"
        if socialRes and socialRes.actID == "HATE_SPEECH" then
            cutoffPool = "social.act.hate_speech"
        elseif socialRes and socialRes.actID == "VILE_HARASSMENT" then
            cutoffPool = "social.act.vile_harassment"
        elseif branch == "THREAT_RECEIVED" then
            cutoffPool = "semantic.threat"
        end
        local fedLine, fedVid = Dialogue and Dialogue.Select(cutoffPool, fedCtx, fedTok, salt .. ":fed")
        if type(fedLine) == "string" and fedLine ~= "" then
            replyText, chosenPool, variantID = fedLine, cutoffPool, fedVid
        end
    end

    if closed and closedReason == "farewell" and (not replyText or replyText == "") then
        local _, fwNpc, fwPool = resolveDynamicFarewell(npc, ctx, tokens, salt)
        replyText, chosenPool, source = fwNpc, fwPool, "ConversationSwitchAndFarewell"
    end

    if closed then
        sess.open = false
        sess.closedReason = closedReason or "closed"
    end

    if replyText and Lexicon and type(Lexicon.Expand) == "function" then
        local okE, expanded = pcall(Lexicon.Expand, replyText, ctx, tokens, { salt = salt })
        if okE and type(expanded) == "string" and expanded ~= "" then
            replyText = expanded
        end
    end
    if not replyText or replyText == "" then
        replyText = "..."
        source = "fallback"
    end

    local explain = nil
    if wantExplain and Dialogue and type(Dialogue.Explain) == "function" and chosenPool and Dialogue.HasPool(chosenPool) then
        local okEx, ex = pcall(Dialogue.Explain, chosenPool, ctx, tokens)
        if okEx and type(ex) == "table" then
            explain = {
                poolID = ex.poolID or chosenPool,
                stance = ex.stance or stance,
                matched = ex.matched or {},
                rejected = ex.rejected or {},
            }
        end
    end

    sess.lastResult = routerRes
    sess.lastReply = replyText
    sess.lastMessages[#sess.lastMessages + 1] = { speaker = "player", text = tostring(text or "") }
    sess.lastMessages[#sess.lastMessages + 1] = { speaker = "npc", text = replyText, poolID = chosenPool }
    while #sess.lastMessages > 20 do table.remove(sess.lastMessages, 1) end

    historyByNPC[npc.id] = historyByNPC[npc.id] or {}
    local hist = historyByNPC[npc.id]
    hist[#hist + 1] = { player = text, npc = replyText, pool = chosenPool, variant = variantID, branch = branch }
    local tp = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.TurnPipeline or nil
    if tp and type(tp.PostDecision) == "function" then
        local post = tp.PostDecision(text, ir or parsed, { branch = branch, reason = reason }, sess and sess.workingMemory or state.workingMemory, ctx, replyText)
        if post and type(post.reply) == "string" and post.reply ~= "" then
            replyText = post.reply
            if type(post.grievanceGate) == "table" and post.grievanceGate.intercepted then
                branch = post.grievanceGate.branch or "GRIEVANCE_INTERRUPTION"
                chosenPool = post.grievanceGate.poolID or chosenPool
                variantID = post.grievanceGate.variantID or variantID
                source = "MicroPlanner.GrievanceGate"
            elseif post.conflictPoolID then
                branch = post.conflictBranch or branch
                chosenPool = post.conflictPoolID
                variantID = post.conflictVariantID or variantID
                source = "Core.SocialDefaultRouter"
            elseif post.apologyPoolID then
                chosenPool = post.apologyPoolID
                variantID = post.apologyVariantID or variantID
                source = "TurnPipeline.SocialApology"
            elseif type(post.positiveGist) == "table" and post.positiveGist.applied then
                chosenPool = post.positiveGist.poolID or chosenPool
                variantID = post.positiveGist.variantID or variantID
                source = "MicroPlanner.PositiveGist"
            elseif type(post.aliasContradiction) == "table" then
                branch = "ALIAS_CONTRADICTION"
                chosenPool = "social.promise.alias_contradiction"
                source = "TurnPipeline.SocialPromises"
            elseif type(post.promiseFulfilled) == "table" then
                branch = "PROMISE_FULFILLED"
                chosenPool = "social.promise.fulfilled"
                source = "TurnPipeline.SocialPromises"
            elseif type(post.worldCoherenceReply) == "string" and post.worldCoherenceReply ~= "" then
                chosenPool = "core.social.world_coherence"
                variantID = tostring(ctx.lastWorldCoherence or "world_coherence")
                source = "TurnPipeline.WorldCoherence"
            elseif type(post.factReply) == "string" and post.factReply ~= "" then
                if type(ctx.lastSurvivalAffordance) == "table" then
                    branch = "SURVIVAL_AFFORDANCE"
                    chosenPool = "core.social.survival_affordance"
                    variantID = post.fallbackResult and post.fallbackResult.variantID or ("causal_" .. tostring(ctx.lastSurvivalAffordance.condition or ctx.lastSurvivalAffordance.need))
                    source = "TurnPipeline.CausalSurvival"
                    parsed = type(parsed) == "table" and parsed or {}
                    parsed.intent = "SURVIVAL_AFFORDANCE"
                    parsed.confidence = math.max(tonumber(parsed.confidence) or 0, 0.72)
                else
                    branch = (type(ctx.lastBroadcastPropagation) == "table") and "BROADCAST_PROPAGATED" or "BROADCAST_INTEL"
                    chosenPool = "core.world_events_intel"
                    source = "TurnPipeline.BroadcastIntel"
                end
            elseif type(post.fallbackResult) == "table" then
                branch = post.fallbackResult.branch or branch
                chosenPool = post.fallbackResult.poolID or chosenPool
                variantID = post.fallbackResult.variantID or variantID
                source = post.fallbackResult.source or source
            end
            if type(ctx.lastBroadcastPropagation) == "table" or type(post.aliasContradiction) == "table" or type(post.promiseFulfilled) == "table" then
                local FeelingMod = PsychopatzCore and PsychopatzCore.Feeling or nil
                local SessMem = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.ConvoSessionMemory or nil
                local wNow = tonumber(ctx.worldAgeHours or (state.world and state.world.worldAgeHours)) or 48
                if SessMem and type(SessMem.GetGist) == "function" then
                    ctx.gist = SessMem.GetGist(npc.id, ctx.targetKey)
                end
                if FeelingMod and type(FeelingMod.Resolve) == "function" then
                    local rf = FeelingMod.Resolve(npc, {
                        actor = npc, actorID = npc.id, targetKey = ctx.targetKey,
                        worldAgeHours = wNow, gist = ctx.gist, relationship = bond,
                    })
                    if type(rf) == "table" then
                        ctx.feeling = rf.feeling
                        ctx.feelingFamily = rf.feelingFamily
                        ctx.feelingIntensity = rf.feelingIntensity
                        ctx.pad = rf.pad
                        ctx.padV = rf.pad and rf.pad.v or ctx.padV
                        ctx.padA = rf.pad and rf.pad.a or ctx.padA
                        ctx.padD = rf.pad and rf.pad.d or ctx.padD
                        ctx.legacyMood = rf.legacyMood
                        if npc._moodPinned ~= true then ctx.mood = rf.legacyMood end
                    end
                end
            end
            if post.revoicedFallback == true then
                source = tostring(source) .. "+MicroPlanner.Revoice"
            end
            if post.closeConversation == true then
                closed = true
                closedReason = closedReason or "deescalated"
                sess.open = false
                sess.closedReason = closedReason
            end
            sess.lastReply = replyText
            if #sess.lastMessages > 0 then sess.lastMessages[#sess.lastMessages].text = replyText end
            if #hist > 0 then
                hist[#hist].npc = replyText
                hist[#hist].pool = chosenPool
                hist[#hist].variant = variantID
                hist[#hist].branch = branch
            end
        end
        if post and type(post.fallbackResult) == "table" then
            local fb = post.fallbackResult
            branch = fb.branch or branch
            chosenPool = fb.poolID or chosenPool
            variantID = fb.variantID or variantID
            source = fb.source or source
            parsed = type(parsed) == "table" and parsed or {}
            parsed.parser = fb.kind or "affective_fallback"
            parsed.affectKind = fb.affectKind or fb.need
            parsed.intent = (fb.kind == "survival_affordance") and "SURVIVAL_AFFORDANCE" or "AFFECT"
            parsed.subject = string.upper(tostring(fb.affectKind or fb.need or ""))
            parsed.confidence = 0.72
        end
    end

    if #hist > 30 then table.remove(hist, 1) end

    local newStance, coherentProj = computeStance(npc, bond, {
        pad = ctx.pad,
        gist = ctx.gist,
        feeling = ctx.feeling,
        feelingFamily = ctx.feelingFamily,
        feelingIntensity = ctx.feelingIntensity,
        route = profile.route,
        hostile = npc.hostile == true or profile.isHostile == true,
    })
    if type(coherentProj) == "table" then
        ctx.stance = coherentProj.stance
        ctx.legacyMood = coherentProj.legacyMood
        if npc._moodPinned ~= true then ctx.mood = coherentProj.legacyMood end
        if coherentProj.route == "hostile_inline" then profile.route = "hostile_inline" end
    end
    local choices = (opts.skipChoices == true) and {} or buildLiveChoices(npc, sess)
    local _, bondKey = primaryBond(npc)
    local auditCtx = (opts.auditContext == true or wantExplain == true)
        and buildAuditContext(npc, ctx, tokens, bond, bondKey, profile, chosenPool, variantID, choices)
        or nil

    return {
        npcId = npc.id,
        npcName = npc.name or npc.id,
        reply = replyText,
        closed = closed,
        closedReason = closedReason,
        escalationAction = escalationAction,
        reopened = reopened,
        deltas = deltas,
        openedStoryID = openedStoryID,
        choices = choices,
        npc = (opts.skipChoices == true) and nil or compactNPCState(npc, ctx, profile, bond, bondKey, newStance),
        auditContext = auditCtx,
        trace = {
            intent = parsed and (parsed.speechAct or parsed.intent) or branch,
            branch = branch,
            reason = reason,
            route = profile.route,
            requestedPool = chosenPool,
            chosenPool = chosenPool,
            variant = variantID,
            source = source,
            stance = newStance,
            mood = ctx.mood or ctx.legacyMood or "calm",
            legacyMood = ctx.legacyMood or ctx.mood or "calm",
            feeling = ctx.feeling,
            feelingFamily = ctx.feelingFamily,
            feelingIntensity = ctx.feelingIntensity,
            feelingTrace = ctx.feelingTrace,
            pad = ctx.pad,
            gist = ctx.gist,
            vocative = ctx.resolvedVocative or tokens["listener.vocative"],
            vocativeUsedName = ctx.vocativeUsedName == true,
            speakerKinRole = ctx.speakerKinRole,
            bondProfile = (type(socialRes) == "table" and socialRes.bondProfile) or ctx.bondProfile,
            sharedHistory = tokens["bond.shared_history"],
            roleLeverage = tokens["speaker.role_leverage"],
            profanityStyle = ctx.profanityStyle,
            warmth = ctx.warmth,
            verbosity = ctx.verbosity,
            approval = tonumber(bond.approval) or 0,
            respect = tonumber(bond.respect) or 0,
            familiarity = tonumber(bond.familiarity) or 0,
            hostilityCount = sess.hostilityCount or 0,
            deltas = deltas,
            closed = closed,
            closedReason = closedReason,
            escalationAction = escalationAction,
            apologyOutcome = type(socialRes) == "table" and type(socialRes.apologyEvaluation) == "table"
                and socialRes.apologyEvaluation.outcome or nil,
            turn = turn,
            parse = parsed,
            lex = lexTrace,
        },
        parse = parsed,
        explain = explain,
    }
end

local function endSession(npc, opts)
    local sess = getOrCreateSession(npc, false)
    local ctx, tokens, bond, stance, profile = buildRuntimeContext(npc, opts and opts.overrides or nil, sess)
    local salt = "end:" .. tostring(npc.id) .. ":" .. tostring((sess.turnCount or 0) + 1)
    local playerLine, npcReply, poolID = resolveDynamicFarewell(npc, ctx, tokens, salt)
    if Lexicon and type(Lexicon.Expand) == "function" then
        local ok1, p1 = pcall(Lexicon.Expand, playerLine, ctx, tokens, { salt = salt .. ":p" })
        if ok1 and type(p1) == "string" and p1 ~= "" then playerLine = p1 end
        local ok2, n1 = pcall(Lexicon.Expand, npcReply, ctx, tokens, { salt = salt .. ":r" })
        if ok2 and type(n1) == "string" and n1 ~= "" then npcReply = n1 end
    end
    sess.open = false
    sess.closedReason = "farewell"
    activeStoriesByNPC[npc.id] = nil
    local WM = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.WorkingMemory or nil
    if WM and type(WM.Clear) == "function" and type(sess.workingMemory) == "table" then
        WM.Clear(sess.workingMemory)
    end
    local choices = buildLiveChoices(npc, sess)
    return {
        npcId = npc.id,
        npcName = npc.name or npc.id,
        playerSay = playerLine,
        reply = npcReply,
        closed = true,
        closedReason = "farewell",
        choices = choices,
        npc = compactNPCState(npc),
        trace = {
            intent = "FAREWELL",
            branch = "FAREWELL_ACKNOWLEDGED",
            route = profile.route,
            chosenPool = poolID,
            source = "ConversationSwitchAndFarewell.ResolveFarewell",
            stance = stance,
            mood = ctx.mood,
            approval = tonumber(bond.approval) or 0,
            respect = tonumber(bond.respect) or 0,
            closed = true,
            closedReason = "farewell",
        },
    }
end

local function clickChoice(npc, choice, wantExplain)
    choice = type(choice) == "table" and choice or {}
    local kind = tostring(choice.kind or "utterance")
    local sess = getOrCreateSession(npc, false)

    if kind == "reopen" or choice.id == "reopen" then
        return openSession(npc)
    end
    if kind == "farewell" or choice.id == "goodbye" then
        return endSession(npc)
    end
    if kind == "story_cancel" or choice.id == "story_cancel"
        or choice.id == "hub_back" or choice.id == "core.social_inquiry.back"
    then
        activeStoriesByNPC[npc.id] = nil
        sess.activeHubID = nil
        sess.activeInquiryPeer = nil
        if sess.state then sess.state.pendingIdentityExchange = nil end
        return {
            npcId = npc.id,
            npcName = npc.name or npc.id,
            systemNote = "Returned to conversation topics.",
            choices = buildLiveChoices(npc, sess),
            npc = compactNPCState(npc),
        }
    end
    if kind == "hub_open" or choice.id == "hub.about_you" then
        sess.activeHubID = "about_you"
        local ctx, _, bond, _, profile = buildRuntimeContext(npc, nil, sess)
        local coherentStance, coherentProj = computeStance(npc, bond, {
            pad = ctx.pad,
            gist = ctx.gist,
            feeling = ctx.feeling,
            feelingFamily = ctx.feelingFamily,
            feelingIntensity = ctx.feelingIntensity,
            route = profile.route,
            hostile = npc.hostile == true or profile.isHostile == true,
        })
        if type(coherentProj) == "table" then
            ctx.stance = coherentProj.stance
            ctx.legacyMood = coherentProj.legacyMood
            if npc._moodPinned ~= true then ctx.mood = coherentProj.legacyMood end
        end
        local hubReply = (coherentStance == "negative" or profile.role == "bandit")
            and "Keep it quick - what do you want to know?"
            or "Sure. What do you want to know?"
        return {
            npcId = npc.id,
            npcName = npc.name or npc.id,
            playerSay = choice.utterance or choice.label,
            reply = hubReply,
            choices = buildLiveChoices(npc, sess),
            npc = compactNPCState(npc),
            trace = {
                intent = "NAVIGATE",
                branch = "ABOUT_YOU_HUB_OPENED",
                route = (coherentProj and coherentProj.route) or profile.route,
                chosenPool = "hub.about_you",
                source = "AboutYouHub",
                stance = coherentStance,
                mood = ctx.mood or ctx.legacyMood or "calm",
                legacyMood = ctx.legacyMood or ctx.mood or "calm",
                feeling = ctx.feeling or "calm",
                feelingFamily = ctx.feelingFamily or "baseline",
                feelingIntensity = ctx.feelingIntensity or "mild",
                pad = ctx.pad,
                gist = ctx.gist,
                approval = tonumber(bond.approval) or 0,
                respect = tonumber(bond.respect) or 0,
                familiarity = tonumber(bond.familiarity) or 0,
            },
        }
    end
    if kind == "identity_reply" or (type(choice.frame) == "table" and type(choice.frame.extensions) == "table" and choice.frame.extensions.identityChoice) then
        local ext = (type(choice.frame) == "table" and type(choice.frame.extensions) == "table") and choice.frame.extensions or {}
        local idChoice = tostring(ext.identityChoice or "")
        local ctx, _, bond, stance, profile = buildRuntimeContext(npc, nil, sess)
        if sess.state then sess.state.pendingIdentityExchange = nil end
        local first = tostring(npc.name or npc.id):match("^(%S+)") or tostring(npc.name or "Stranger")
        local replyText
        if idChoice == "refuse" or tostring(choice.id or ""):find("refuse", 1, true) then
            replyText = "Fair enough. Keep your name to yourself then - I'll keep mine."
        else
            sess.identityKnown = true
            bond.familiarity = math.min(100, (tonumber(bond.familiarity) or 0) + 3)
            if profile.role == "bandit" then
                replyText = "Name's " .. first .. ". Keep your hands where I can see them and we'll get along."
            elseif stance == "positive" then
                replyText = "Good to meet you. I'm " .. first .. "."
            else
                replyText = "Name's " .. first .. ". Good to put a face to a name."
            end
        end
        return {
            npcId = npc.id,
            npcName = npc.name or npc.id,
            playerSay = choice.utterance or choice.label,
            reply = replyText,
            choices = buildLiveChoices(npc, sess),
            npc = compactNPCState(npc),
            trace = {
                intent = (idChoice == "refuse") and "REFUSE" or "INFORM",
                branch = (idChoice == "refuse") and "IDENTITY_REFUSED" or "IDENTITY_CLAIM_RECEIVED",
                route = profile.route,
                chosenPool = "core.identity.exchange",
                source = "PNC.IdentityExchange",
                stance = stance,
                mood = ctx.mood,
                approval = tonumber(bond.approval) or 0,
                respect = tonumber(bond.respect) or 0,
            },
        }
    end
    if type(choice.frame) == "table"
        and (choice.frame.navigationExchange == true
            or choice.frame.kind == "semantic_group_click_frame"
            or tostring(choice.frame.intent or "") == "NAVIGATE")
    then
        local ctx, tokens, bond, stance, profile = buildRuntimeContext(npc, nil, sess)
        local navReply = "Go ahead - what do you need?"
        if Dialogue and Dialogue.HasPool("work_orders.member.status") then
            local line = Dialogue.Select("work_orders.member.status", ctx, tokens, "nav:" .. tostring(npc.id))
            if type(line) == "string" and line ~= "" then navReply = line end
        end
        local nextChoices = buildLiveChoices(npc, sess)
        local _, bondKey = primaryBond(npc)
        return {
            npcId = npc.id,
            npcName = npc.name or npc.id,
            reply = navReply,
            choices = nextChoices,
            npc = compactNPCState(npc),
            auditContext = (choice.auditContext == true)
                and buildAuditContext(npc, ctx, tokens, bond, bondKey, profile, "work_orders.member.status", nil, nextChoices)
                or nil,
            trace = {
                intent = "NAVIGATE",
                branch = "SEMANTIC_NAVIGATION_RECEIVED",
                route = profile.route,
                chosenPool = "work_orders.member.status",
                source = "SemanticNavigationFrame",
                stance = stance,
                mood = ctx.mood,
                approval = tonumber(bond.approval) or 0,
                respect = tonumber(bond.respect) or 0,
            },
        }
    end
    if kind == "story_open" and choice.storyID then
        local opened, err = openStory(npc, tostring(choice.storyID))
        if not opened then return nil, err end
        return {
            npcId = npc.id,
            npcName = npc.name or npc.id,
            playerSay = choice.label,
            reply = opened.opening,
            story = opened,
            choices = buildLiveChoices(npc, sess),
            npc = compactNPCState(npc),
            trace = {
                intent = "STORY_OPEN",
                branch = "DIALOGUE_STORY",
                chosenPool = opened.storyID,
                variant = opened.variantID,
                source = "DialogueStories.Open",
                stance = computeStance(npc, primaryBond(npc)),
                mood = npc.mood or "calm",
                approval = tonumber(primaryBond(npc).approval) or 0,
            },
        }
    end
    if kind == "story_choice" then
        local step, err = chooseStoryOption(npc, choice.choiceID or choice.index)
        if not step then return nil, err end
        local bond = primaryBond(npc)
        if type(step.effects) == "table" then
            if tonumber(step.effects.approval) then
                bond.approval = math.max(-100, math.min(100, (tonumber(bond.approval) or 0) + tonumber(step.effects.approval)))
                npc.stance = nil
            end
            if tonumber(step.effects.respect) then
                bond.respect = math.max(-100, math.min(100, (tonumber(bond.respect) or 0) + tonumber(step.effects.respect)))
            end
            if tonumber(step.effects.familiarity) then
                bond.familiarity = math.max(0, math.min(100, (tonumber(bond.familiarity) or 0) + tonumber(step.effects.familiarity)))
            end
        end
        return {
            npcId = npc.id,
            npcName = npc.name or npc.id,
            playerSay = step.playerSay or choice.label,
            reply = step.reply,
            story = step,
            deltas = step.effects,
            choices = buildLiveChoices(npc, sess),
            npc = compactNPCState(npc),
            trace = {
                intent = "STORY_CHOICE",
                branch = step.done and "DIALOGUE_STORY_DONE" or "DIALOGUE_STORY_STEP",
                chosenPool = step.storyID,
                variant = step.variantID or step.endingID,
                source = "DialogueStories.ResolveChoice",
                stance = computeStance(npc, bond),
                mood = npc.mood or "calm",
                approval = tonumber(bond.approval) or 0,
                respect = tonumber(bond.respect) or 0,
            },
        }
    end
    if kind == "ceasefire" then
        local ctx, tokens, bond, stance, profile = buildRuntimeContext(npc, nil, sess)
        local accepted = (tonumber(bond.approval) or 0) >= -30 or (tonumber(bond.respect) or 0) >= 10
        local poolID = accepted and "social.ceasefire.accepted" or "social.ceasefire.rejected"
        local fallback = accepted
            and "Alright - weapons down. Don't make me regret holding fire."
            or "Too late for talking. Back off!"
        local line, vid = nil, nil
        if Dialogue and type(Dialogue.Select) == "function" and Dialogue.HasPool(poolID) then
            line, vid = Dialogue.Select(poolID, ctx, tokens, "ceasefire:" .. tostring(npc.id))
        end
        if accepted then
            npc.hostile = false
            npc.mood = "calm"
            sess.ceasefireActive = true
            sess.hostilityCount = 0
            if (tonumber(bond.approval) or 0) < -10 then bond.approval = -10 end
            npc.stance = nil
        end
        return {
            npcId = npc.id,
            npcName = npc.name or npc.id,
            playerSay = choice.utterance or choice.label or "Hold fire, let's talk.",
            reply = line or fallback,
            choices = buildLiveChoices(npc, sess),
            npc = compactNPCState(npc),
            trace = {
                intent = "CEASEFIRE",
                branch = accepted and "CEASEFIRE_ACCEPTED" or "CEASEFIRE_REJECTED",
                route = profile.route,
                chosenPool = poolID,
                variant = vid,
                source = "PNC.Conversation.HandleCeasefireResult",
                stance = computeStance(npc, bond),
                mood = npc.mood or "calm",
                approval = tonumber(bond.approval) or 0,
                respect = tonumber(bond.respect) or 0,
            },
        }
    end

    -- Default: topic / suggestion / utterance -> submit directly through live SAY pipeline!
    local utterance = tostring(choice.utterance or choice.label or "")
    local res = selectReply(npc, utterance, wantExplain, {
        topicID = choice.topicID,
        semanticFrame = choice.semanticFrame,
        auditContext = (wantExplain == true) or (choice.auditContext == true),
    })
    res.playerSay = utterance
    res.buttonLabel = choice.label
    return res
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
        elseif field == "inv" or field == "inventory" or field == "inventoryItems" then
            local parsedInv = {}
            if type(rawVal) == "table" then
                parsedInv = rawVal
            else
                local specStr = tostring(rawVal or "")
                specStr = (specStr:gsub("^%s+", ""):gsub("%s+$", ""))
                if specStr ~= "" and specStr ~= "empty" and specStr ~= "none" and specStr ~= "nil" then
                    if specStr:sub(1, 1) == "[" then
                        local okJ, arr = pcall(jsonDecode, specStr)
                        if okJ and type(arr) == "table" then parsedInv = arr end
                    else
                        for entry in specStr:gmatch("[^,]+") do
                            local seg = (entry:gsub("^%s+", ""):gsub("%s+$", ""))
                            if seg ~= "" then
                                local parts = {}
                                for p in seg:gmatch("[^:]+") do parts[#parts + 1] = (p:gsub("^%s+", ""):gsub("%s+$", "")) end
                                local rawName = parts[1] or ""
                                local qty = math.max(1, math.floor(tonumber(parts[2]) or 1))
                                local flags = string.lower(table.concat(parts, ":", 3))
                                if rawName ~= "" then
                                    local hasModule = rawName:find(".", 1, true) ~= nil
                                    local ft = hasModule and rawName or ("Base." .. (rawName:gsub("%s+", "")))
                                    local name = hasModule and (rawName:gsub("^[^%.]+%.", ""):gsub("(%l)(%u)", "%1 %2")) or rawName
                                    local isRotten = flags:find("rotten", 1, true) ~= nil or flags:find("stale", 1, true) ~= nil
                                    local isPoison = flags:find("poison", 1, true) ~= nil
                                    local isTainted = flags:find("tainted", 1, true) ~= nil
                                    local nl = string.lower(name)
                                    local isFood = flags:find("food", 1, true) ~= nil or isRotten
                                        or nl:find("apple", 1, true) ~= nil or nl:find("bean", 1, true) ~= nil
                                        or nl:find("food", 1, true) ~= nil or nl:find("berry", 1, true) ~= nil
                                    local cat = flags:find("medical", 1, true) and "Medical"
                                        or (flags:find("ammo", 1, true) or nl:find("bullet", 1, true) or nl:find("shell", 1, true)) and "Ammo"
                                        or (isFood and "Food" or "Item")
                                    for _ = 1, qty do
                                        parsedInv[#parsedInv + 1] = {
                                            name = name,
                                            displayName = name,
                                            fullType = ft,
                                            category = cat,
                                            isFood = isFood,
                                            isRotten = isRotten,
                                            isPoison = isPoison,
                                            isTaintedWater = isTainted,
                                        }
                                    end
                                end
                            end
                        end
                    end
                end
            end
            state.player.inventoryItems = parsedInv
            state.player._explicitInv = true
            return true, { path = path, value = #parsedInv }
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
        elseif field == "traits" and type(rawVal) == "string" then
            local list = {}
            if rawVal ~= "" and rawVal ~= "none" and rawVal ~= "nil" then
                for item in rawVal:gmatch("[^,]+") do
                    local t = item:match("^%s*(.-)%s*$")
                    if t ~= "" then list[#list + 1] = t end
                end
            end
            npc.traits = list
        elseif field == "bond" then
            local bkeyRaw = string.lower(tostring(rawVal or "none"))
            local bond, bkey = primaryBond(npc)
            npc.relationships = npc.relationships or {}
            npc.relationships[bkey] = bond
            local sess = sessionsByNPC[npcId]
            local p = state.player or {}
            local playerFemale = (p.isFemale == true or p.female == true or string.lower(tostring(p.gender or "")) == "female")
            if bkeyRaw == "" or bkeyRaw == "none" or bkeyRaw == "nil" then
                bond.bond = nil
                bond.kind = nil
                bond.class = nil
                npc.relBond = nil
                npc.bondKind = nil
                npc.bondClass = nil
                npc.isEstranged = false
                npc.sandboxBond = "none"
            elseif bkeyRaw == "mother" or bkeyRaw == "father" then
                -- Direction invariant: on NPC -> Player edge, kind describes what Player is to NPC (son/daughter).
                local childKind = playerFemale and "daughter" or "son"
                bond.bond = { kind = childKind, class = "family", estranged = false }
                bond.knowsName = true
                npc.bondClass = "family"
                npc.bondKind = childKind
                npc.relBond = "child"
                npc.isEstranged = false
                npc.sandboxBond = bkeyRaw
                if bkeyRaw == "mother" then npc.gender, npc.female = "female", true
                else npc.gender, npc.female = "male", false end
                if sess then sess.identityKnown = true end
            elseif bkeyRaw == "sibling" then
                local sibKind = playerFemale and "sister" or "brother"
                bond.bond = { kind = sibKind, class = "family", estranged = false }
                bond.knowsName = true
                npc.bondClass = "family"
                npc.bondKind = sibKind
                npc.relBond = "sibling"
                npc.isEstranged = false
                npc.sandboxBond = "sibling"
                if sess then sess.identityKnown = true end
            elseif bkeyRaw == "spouse" or bkeyRaw == "lover" then
                bond.bond = { kind = bkeyRaw, class = "lover", estranged = false }
                bond.knowsName = true
                npc.bondClass = "lover"
                npc.bondKind = bkeyRaw
                npc.relBond = bkeyRaw
                npc.isEstranged = false
                npc.sandboxBond = bkeyRaw
                if sess then sess.identityKnown = true end
            elseif bkeyRaw == "friend" then
                bond.bond = { kind = "friend", class = "friend", estranged = false }
                bond.knowsName = true
                npc.bondClass = "friend"
                npc.bondKind = "friend"
                npc.relBond = "friend"
                npc.isEstranged = false
                npc.sandboxBond = "friend"
                if sess then sess.identityKnown = true end
            elseif bkeyRaw == "estranged" then
                local childKind = playerFemale and "daughter" or "son"
                bond.bond = { kind = childKind, class = "family", estranged = true }
                bond.knowsName = true
                if (tonumber(bond.approval) or 0) > -30 then bond.approval = -30 end
                npc.bondClass = "family"
                npc.bondKind = childKind
                npc.relBond = "child"
                npc.isEstranged = true
                npc.sandboxBond = "estranged"
                if sess then sess.identityKnown = true end
            elseif bkeyRaw == "member" then
                bond.bond = nil
                bond.knowsName = true
                npc.isCompanion = true
                npc.bondClass = "none"
                npc.bondKind = "squadmate"
                npc.relBond = "member"
                npc.isEstranged = false
                npc.sandboxBond = "member"
                if sess then sess.identityKnown = true end
            else
                return false, "unsupported npc.bond: " .. tostring(rawVal)
            end
            npc.stance = nil
        elseif field:sub(1, 6) == "needs." then
            npc.needs = npc.needs or {}
            npc.needs[field:sub(7)] = val
        else
            npc[field] = val
            if field == "mood" then
                npc._moodPinned = (val ~= nil and val ~= "")
            end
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

function buildPlayerAdapter(p)
    local raw = (type(p) == "table" and type(p.inventoryItems) == "table") and p.inventoryItems or {}
    if #raw == 0 and type(p) == "table" and type(p.inventorySample) == "table" then
        raw = p.inventorySample
    end
    local items = {}
    for i = 1, #raw do
        local entry = raw[i]
        if type(entry) == "table" then
            local label = tostring(entry.displayName or entry.name or "")
            local ft = tostring(entry.fullType or ("Base." .. label:gsub("%s+", "")))
            local cat = tostring(entry.category or (entry.isFood and "Food" or "Item"))
            local isFood = entry.isFood == true or string.lower(cat) == "food"
            local isRotten = entry.isRotten == true
            local isPoison = entry.isPoison == true
            local isTainted = entry.isTaintedWater == true or entry.isTainted == true
            local itemId = entry.id or (1000 + i)
            if label ~= "" then
                items[#items + 1] = {
                    getID = function() return itemId end,
                    getDisplayName = function() return label end,
                    getName = function() return label end,
                    getFullType = function() return ft end,
                    getType = function() return label:gsub("%s+", "") end,
                    getCategory = function() return cat end,
                    getDisplayCategory = function() return cat end,
                    IsFood = function() return isFood end,
                    isRotten = function() return isRotten end,
                    isFresh = function() return not isRotten end,
                    isPoison = function() return isPoison end,
                    isTaintedWater = function() return isTainted end,
                }
            end
        else
            local label = tostring(entry or "")
            if label ~= "" then
                local ft = "Base." .. label:gsub("%s+", "")
                local itemId = 1000 + i
                items[#items + 1] = {
                    getID = function() return itemId end,
                    getDisplayName = function() return label end,
                    getName = function() return label end,
                    getFullType = function() return ft end,
                    getType = function() return label:gsub("%s+", "") end,
                    getCategory = function() return "Item" end,
                    getDisplayCategory = function() return "Item" end,
                    IsFood = function() return false end,
                    isRotten = function() return false end,
                    isFresh = function() return true end,
                    isPoison = function() return false end,
                    isTaintedWater = function() return false end,
                }
            end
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
    local sess = npc and getOrCreateSession(npc, false) or nil
    local ctx, _, _, _, profile = {}, nil, nil, nil, nil
    if npc then
        ctx, _, _, _, profile = buildRuntimeContext(npc, nil, sess)
    end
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
        and extraOpts.capabilities
        or (profile and profile.capabilities)
        or { "hoomans.social" }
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
        elseif type(val) == "table" and (val.min ~= nil or val.max ~= nil) then
            ctx[k] = tonumber(val.min) or tonumber(val.max) or 0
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
    local variants = (pool.variants and #pool.variants > 0) and pool.variants
        or ((pool.sortedAll and #pool.sortedAll > 0) and pool.sortedAll or {})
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
    local variants = (pool.variants and #pool.variants > 0) and pool.variants
        or ((pool.sortedAll and #pool.sortedAll > 0) and pool.sortedAll or {})
    local findings, info = {}, {}
    local hasFallback = false
    local seenLines = {}
    local knownWhen = {}
    for k in pairs(FIELD_GROUPS) do knownWhen[k] = true end
    if Dialogue and type(Dialogue.KnownWhenKeys) == "table" then
        for k in pairs(Dialogue.KnownWhenKeys) do knownWhen[k] = true end
    end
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

local function auditAllPools(ownerFilter)
    local normOwner = normalizeOwnerFilter(ownerFilter)
    local ids = {}
    for pid in pairs((Dialogue and Dialogue._pools) or {}) do
        if not normOwner or poolOwner(pid) == normOwner then
            ids[#ids + 1] = pid
        end
    end
    table.sort(ids, function(a, b) return tostring(a) < tostring(b) end)
    local byKind, flagged = {}, {}
    local totalFindings, totalInfo = 0, 0
    for _, pid in ipairs(ids) do
        local r = auditPool(pid)
        totalInfo = totalInfo + (r.infoCount or 0)
        if r.findingCount and r.findingCount > 0 then
            totalFindings = totalFindings + r.findingCount
            flagged[#flagged + 1] = { poolID = pid, owner = poolOwner(pid), findingCount = r.findingCount, findings = r.findings }
            for _, f in ipairs(r.findings) do
                byKind[f.kind] = (byKind[f.kind] or 0) + 1
            end
        end
    end
    if QualityAudit and type(QualityAudit.AuditSurfaceTemplates) == "function" then
        local sa = QualityAudit.AuditSurfaceTemplates(normOwner)
        if type(sa) == "table" and type(sa.issues) == "table" and #sa.issues > 0 then
            totalFindings = totalFindings + #sa.issues
            byKind["surface_template"] = (byKind["surface_template"] or 0) + #sa.issues
            local sFindings = {}
            for si = 1, #sa.issues do
                sFindings[#sFindings + 1] = { kind = "surface_template", detail = sa.issues[si] }
            end
            flagged[#flagged + 1] = { poolID = "surface.lexicon.audit", owner = normOwner or "all", findingCount = #sa.issues, findings = sFindings }
        end
    end

    -- Phase 5 AmbientCircleRunner & DialogueStories audit:
    -- closed-end leaves, score >= 85, EN+TL overlay parity, valid registered animations.
    local ambientStoryCount, ambientProviderCount = 0, 0
    local okAC, AmbientCircle = pcall(require, "PsychopatzCore/ConvoEngine/AmbientCircleRunner")
    if okAC and type(AmbientCircle) == "table" and type(AmbientCircle.ListStoryProviders) == "function" then
        ambientProviderCount = #(AmbientCircle.ListStoryProviders() or {})
    end
    local okPerf, PerfAnim = pcall(require, "PsychopatzCore/Performance/PsychopatzPerformanceAnimations")
    local tlOverlay = (Dialogue and type(Dialogue._overlays) == "table" and type(Dialogue._overlays.TL) == "table")
        and Dialogue._overlays.TL or {}
    if Stories and type(Stories._stories) == "table" then
        local storyFindings = {}
        local function checkAnim(perf, loc)
            if type(perf) ~= "table" or not (okPerf and type(PerfAnim) == "table" and type(PerfAnim.ResolvePortrait) == "function") then return end
            local animID = perf.bodyAnim or perf.gesture or perf.portraitAnim
            if type(animID) == "string" and animID ~= "" and not PerfAnim.ResolvePortrait(animID) then
                storyFindings[#storyFindings + 1] = { kind = "ambient_unknown_anim", variant = loc, detail = animID }
            end
        end
        local function walkRepliesForTLAndAnim(choices, sid)
            for ci = 1, #(choices or {}) do
                local ch = choices[ci]
                checkAnim(ch.playerPerformance, sid .. ":" .. tostring(ch.id))
                for ri = 1, #(ch.replies or {}) do
                    local r = ch.replies[ri]
                    checkAnim(r.performance, sid .. ":" .. tostring(r.id))
                    local rid = tostring(r.id or "")
                    if rid ~= "" and not string.find(rid, "^sub_") and not string.find(rid, "core%.sub%.") then
                        -- Only enforce TL overlay on story-owned replies (fragments have their own overlays)
                        if (string.find(sid, "^core%.ambient%.") or string.find(sid, "^dt%.caravan%."))
                            and not string.find(rid, "^amb_.*_sub_") and not string.find(rid, "^dt_cb_.*_sub_")
                            and tlOverlay[rid] == nil
                        then
                            storyFindings[#storyFindings + 1] = { kind = "ambient_missing_tl", variant = rid, detail = sid }
                        end
                    end
                    if type(r.choices) == "table" and #r.choices > 0 then
                        -- Nested fragment choices checked for closed-end leaves by QualityAudit
                        for ni = 1, #r.choices do
                            checkAnim(r.choices[ni].playerPerformance, sid .. ":" .. tostring(r.choices[ni].id))
                        end
                    end
                end
            end
        end
        for sid, s in pairs(Stories._stories) do
            local isAmbientStory = (string.find(sid, "^core%.ambient%.") ~= nil)
                or (string.find(sid, "^dt%.caravan%.") ~= nil)
                or (type(s.trigger) == "table" and s.trigger.intent == "AMBIENT_BANTER")
            if isAmbientStory and (not normOwner or s.owner == normOwner) then
                ambientStoryCount = ambientStoryCount + 1
                if QualityAudit and type(QualityAudit.ScoreStory) == "function" then
                    local rep = QualityAudit.ScoreStory(sid)
                    if type(rep) == "table" then
                        if (tonumber(rep.score) or 0) < 85 then
                            storyFindings[#storyFindings + 1] = { kind = "ambient_story_below_floor", variant = sid, detail = tostring(rep.score) }
                        end
                        for ii = 1, #(rep.issues or {}) do
                            if rep.issues[ii].severity == "error" then
                                storyFindings[#storyFindings + 1] = { kind = "ambient_story_error", variant = sid, detail = tostring(rep.issues[ii].kind) }
                            end
                        end
                    end
                end
                local openPool = s.openingPoolID and Dialogue and Dialogue._pools and Dialogue._pools[s.openingPoolID] or nil
                for oi = 1, #(openPool and openPool.variants or {}) do
                    local ov = openPool.variants[oi]
                    checkAnim(ov.performance, sid .. ":" .. tostring(ov.id))
                    if (string.find(sid, "^core%.ambient%.") or string.find(sid, "^dt%.caravan%."))
                        and ov.id and tlOverlay[ov.id] == nil
                    then
                        storyFindings[#storyFindings + 1] = { kind = "ambient_missing_tl", variant = ov.id, detail = sid }
                    end
                end
                walkRepliesForTLAndAnim(s.choices, sid)
            end
        end
        if #storyFindings > 0 then
            totalFindings = totalFindings + #storyFindings
            for fi = 1, #storyFindings do
                local fk = storyFindings[fi].kind
                byKind[fk] = (byKind[fk] or 0) + 1
            end
            flagged[#flagged + 1] = {
                poolID = "ambient.circle.stories",
                owner = normOwner or "all",
                findingCount = #storyFindings,
                findings = storyFindings,
            }
        end
    end

    return {
        ownerFilter = normOwner,
        poolCount = #ids,
        ambientStoryCount = ambientStoryCount,
        ambientProviderCount = ambientProviderCount,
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

local function listStories(ownerFilter)
    local normOwner = normalizeOwnerFilter(ownerFilter)
    local ids = {}
    if Stories and type(Stories._stories) == "table" then
        for id, s in pairs(Stories._stories) do
            local ow = tostring((s and s.owner) or "unknown")
            if not normOwner or ow == normOwner then
                ids[#ids + 1] = tostring(id)
            end
        end
    end
    table.sort(ids, function(a, b) return a < b end)
    local out = {}
    for _, id in ipairs(ids) do
        local s = Stories._stories[id]
        out[#out + 1] = {
            id = id,
            owner = s and s.owner or "unknown",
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

openStory = function(npc, storyID)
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

chooseStoryOption = function(npc, choiceIDOrIndex)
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

compactNPCState = function(npc, preCtx, preProfile, preBond, preBondKey, preStance)
    local bond, bondKey = preBond, preBondKey
    if not bond then bond, bondKey = primaryBond(npc) end
    local ctx = preCtx or buildContext(npc)
    local sess = sessionsByNPC[npc.id]
    local profile = preProfile or classifyRoleProfile(npc, ctx, bond, sess)
    local persMod = PsychopatzCore and PsychopatzCore.ActorPersonality or nil
    local persProf = (persMod and type(persMod.Resolve) == "function")
        and persMod.Resolve(npc, { mood = npc.mood or "calm" }) or nil
    local topAxesText = ""
    if persProf and type(persProf.axes) == "table" then
        local ranked = {}
        for _, ax in ipairs(persMod.AXES or {}) do
            local val = tonumber(persProf.axes[ax]) or 50
            ranked[#ranked + 1] = { axis = ax, val = val, dev = math.abs(val - 50) }
        end
        if PC_Util_Mod and type(PC_Util_Mod.sort) == "function" then
            PC_Util_Mod.sort(ranked, cmpTopAxes)
        end
        local parts = {}
        for i = 1, math.min(2, #ranked) do
            local r = ranked[i]
            if r.dev >= 15 then
                local dir = r.val >= 65 and "High" or "Low"
                local cap = string.upper(string.sub(r.axis, 1, 1)) .. string.sub(r.axis, 2)
                parts[#parts + 1] = dir .. " " .. cap
            end
        end
        topAxesText = table.concat(parts, ", ")
    end
    return {
        id = npc.id,
        name = npc.name,
        archetypeID = npc.archetypeID,
        role = profile.role,
        route = profile.route,
        isTrader = profile.isTrader,
        isHostile = profile.isHostile,
        isCompanion = profile.isCompanion,
        isColonist = profile.isColonist,
        gender = npc.gender,
        age = npc.age,
        hometown = resolveHometown(npc),
        factionID = npc.factionID,
        socialStyle = npc.socialStyle or (persProf and persProf.socialStyle) or "neutral",
        voiceRegister = persProf and persProf.voiceRegister or "guarded",
        verbosity = persProf and persProf.verbosity or "normal",
        profanityStyle = persProf and persProf.profanityStyle or "mild",
        warmth = persProf and persProf.warmth or "steady",
        vocative = ctx.resolvedVocative or (ctx.tokens and ctx.tokens["listener.vocative"]) or nil,
        topPersonality = topAxesText,
        stance = preStance or computeStance(npc, bond),
        mood = ctx.mood or ctx.legacyMood or "calm",
        legacyMood = ctx.legacyMood or ctx.mood or "calm",
        feeling = ctx.feeling or "calm",
        feelingFamily = ctx.feelingFamily or "baseline",
        feelingIntensity = ctx.feelingIntensity or "mild",
        pad = ctx.pad or { v = 0, a = 18, d = 0 },
        gist = ctx.gist,
        injured = npc.injured == true,
        traits = npc.traits or {},
        bond = bond,
        bondTargetKey = bondKey,
        sandboxBond = npc.sandboxBond
            or (npc.isEstranged == true and "estranged")
            or (type(bond.bond) == "table" and bond.bond.kind)
            or (npc.bondKind)
            or (profile.isCompanion and "member")
            or "none",
        isolatedNpcBondCount = countNpcOnlyBonds(npc),
        needs = npc.needs or {},
        turns = turnByNPC[npc.id] or 0,
        sessionOpen = sess and sess.open ~= false or false,
        hostilityCount = tonumber(bond.hostilityCount) or (sess and sess.hostilityCount or 0),
    }
end

local function respond(tbl)
    io.stdout:write(json.encode(tbl) .. "\n")
    io.stdout:flush()
end

local function resetNpcState(npcId)
    if originalSnapshot and originalSnapshot.npcs and originalSnapshot.npcs[npcId] then
        state.npcs[npcId] = deepCopy(originalSnapshot.npcs[npcId])
    end
    state.workingMemory = nil
    ctxOverridesByNPC[npcId] = nil
    tokOverridesByNPC[npcId] = nil
    activeStoriesByNPC[npcId] = nil
    sessionsByNPC[npcId] = nil
    historyByNPC[npcId] = nil
    turnByNPC[npcId] = nil
    local FeelingMod = PsychopatzCore and PsychopatzCore.Feeling or nil
    if FeelingMod and type(FeelingMod.ClearActor) == "function" then
        FeelingMod.ClearActor(npcId)
    end
    local SessMem = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.ConvoSessionMemory or nil
    if SessMem and type(SessMem.ClearActorGist) == "function" then
        SessMem.ClearActorGist(npcId)
    end
    return state.npcs[npcId]
end

for line in io.stdin:lines() do
    local okReq, req = pcall(json.decode, line)
    if not okReq or type(req) ~= "table" then
        respond({ ok = false, error = "invalid_json" })
    else
        local cmd = tostring(req.cmd or "")
        if cmd == "INIT" or cmd == "LOAD_SNAPSHOT" then
            originalSnapshot = deepCopy(req.snapshot or {})
            state = deepCopy(originalSnapshot)
            ctxOverridesByNPC = {}
            tokOverridesByNPC = {}
            activeStoriesByNPC = {}
            sessionsByNPC = {}
            historyByNPC = {}
            turnByNPC = {}
            if PsychopatzCore and PsychopatzCore.ConvoEngine and type(PsychopatzCore.ConvoEngine.ResetAllRuntime) == "function" then
                PsychopatzCore.ConvoEngine.ResetAllRuntime()
            else
                if PsychopatzCore and PsychopatzCore.Feeling and type(PsychopatzCore.Feeling.Reset) == "function" then
                    PsychopatzCore.Feeling.Reset()
                end
                if PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.ConvoSessionMemory
                    and type(PsychopatzCore.ConvoEngine.ConvoSessionMemory.ResetAll) == "function"
                then
                    PsychopatzCore.ConvoEngine.ConvoSessionMemory.ResetAll()
                end
            end
            if PsychopatzCore and PsychopatzCore.WorldKnowledge and type(PsychopatzCore.WorldKnowledge.Reset) == "function" then
                PsychopatzCore.WorldKnowledge.Reset()
            end
            if Autocomplete and type(Autocomplete.ResetCache) == "function" then
                pcall(Autocomplete.ResetCache)
            end
            respond({ ok = true, loaded = loadedSummary, meta = state.meta })
        elseif cmd == "RESET" then
            state = deepCopy(originalSnapshot or {})
            ctxOverridesByNPC = {}
            tokOverridesByNPC = {}
            activeStoriesByNPC = {}
            sessionsByNPC = {}
            historyByNPC = {}
            turnByNPC = {}
            if PsychopatzCore and PsychopatzCore.ConvoEngine and type(PsychopatzCore.ConvoEngine.ResetAllRuntime) == "function" then
                PsychopatzCore.ConvoEngine.ResetAllRuntime()
            else
                if PsychopatzCore and PsychopatzCore.Feeling and type(PsychopatzCore.Feeling.Reset) == "function" then
                    PsychopatzCore.Feeling.Reset()
                end
                if PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.ConvoSessionMemory
                    and type(PsychopatzCore.ConvoEngine.ConvoSessionMemory.ResetAll) == "function"
                then
                    PsychopatzCore.ConvoEngine.ConvoSessionMemory.ResetAll()
                end
            end
            if PsychopatzCore and PsychopatzCore.WorldKnowledge and type(PsychopatzCore.WorldKnowledge.Reset) == "function" then
                PsychopatzCore.WorldKnowledge.Reset()
            end
            if Autocomplete and type(Autocomplete.ResetCache) == "function" then
                pcall(Autocomplete.ResetCache)
            end
            respond({ ok = true, reset = true })
        elseif cmd == "CLEAR_CHAT" then
            local npc = req.npcId and state.npcs[req.npcId] or nil
            if not npc then
                respond({ ok = false, error = "npc_not_found" })
            else
                local _, bondKey = primaryBond(npc)
                historyByNPC[npc.id] = {}
                local sess = sessionsByNPC[npc.id]
                if sess then
                    sess.lastMessages = {}
                end
                local SessMem = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.ConvoSessionMemory or nil
                local keptGist = (SessMem and type(SessMem.ClearChatKeepGist) == "function")
                    and SessMem.ClearChatKeepGist(sess and sess.working or nil, npc.id, bondKey) or nil
                respond({
                    ok = true,
                    cleared = true,
                    npcId = npc.id,
                    gist = keptGist,
                    npc = compactNPCState(npc),
                })
            end
        elseif cmd == "ADVANCE_TIME" then
            local hours = tonumber(req.hours) or 0
            state.world = state.world or {}
            local curHours = tonumber(state.world.worldAgeHours) or 48
            local nextHours = math.max(0, curHours + hours)
            state.world.worldAgeHours = nextHours
            state.world.day = math.floor(nextHours / 24)
            state.world.timeOfDay = nextHours % 24
            local npc = req.npcId and state.npcs[req.npcId] or nil
            respond({
                ok = true,
                worldAgeHours = nextHours,
                day = state.world.day,
                timeOfDay = state.world.timeOfDay,
                npc = npc and compactNPCState(npc) or nil,
            })
        elseif cmd == "APPLY_SOCIAL_ACT" then
            local npc = req.npcId and state.npcs[req.npcId] or nil
            if not npc then
                respond({ ok = false, error = "npc_not_found" })
            else
                local bond, bondKey = primaryBond(npc)
                local w = state.world or {}
                local tp = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.TurnPipeline or nil
                if not tp then
                    local okTP, loadedTP = pcall(require, "PsychopatzCore/ConvoEngine/TurnPipeline")
                    if okTP and type(loadedTP) == "table" then tp = loadedTP end
                end
                local res = tp and type(tp.ApplyInteractiveSocialTurn) == "function" and tp.ApplyInteractiveSocialTurn({
                    actor = npc,
                    actorID = npc.id,
                    targetKey = bondKey,
                    socialState = npc.social,
                    relationship = bond,
                    actID = tostring(req.actID or ""),
                    isPeaceOffering = req.isPeaceOffering == true,
                    rawText = req.rawText,
                    channelMedium = req.channelMedium or "in_person",
                    worldAgeHours = tonumber(w.worldAgeHours) or 48,
                    applyStatMutation = true,
                }) or nil
                local sess = sessionsByNPC[npc.id]
                if sess then sess.hostilityCount = tonumber(bond.hostilityCount) or 0 end
                respond({
                    ok = true,
                    socialResult = res,
                    npc = compactNPCState(npc),
                    choices = buildLiveChoices(npc, sess),
                })
            end
        elseif cmd == "SAMPLE_HYDRATION" then
            local npc = req.npcId and state.npcs[req.npcId] or nil
            if not npc then
                respond({ ok = false, error = "npc_not_found" })
            else
                local turns = math.max(10, math.min(200, tonumber(req.turns) or 40))
                local EpiRef = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.EpistemicReference or nil
                local nameHits = 0
                local roboticHits = 0
                local unexpandedHits = 0
                local lastPronouns = nil
                local targetActor = { id = "npc_peer_dennis", name = "Dennis Cole", gender = "male", role = "guard" }
                for t = 1, turns do
                    local sess = getOrCreateSession(npc, false)
                    sess.turnCount = t
                    local ctx, tokens = buildRuntimeContext(npc, nil, sess)
                    ctx.targetActor = targetActor
                    ctx.identityKnown = true
                    ctx.feeling = "calm"
                    ctx.feelingFamily = "baseline"
                    ctx.feelingIntensity = "mild"
                    local toks, voc, usedName = EpiRef.HydrateTurnTokens(ctx, tokens)
                    if usedName then nameHits = nameHits + 1 end
                    if voc == "Survivor" then roboticHits = roboticHits + 1 end
                    local sampleLine = Dialogue.RenderTokens(
                        "Check on {target.name} - {target.he_she} told {listener.vocative} {speaker.he_she} was fine.",
                        toks
                    )
                    if string.find(sampleLine, "{", 1, true) ~= nil then
                        unexpandedHits = unexpandedHits + 1
                    end
                    lastPronouns = {
                        speaker = toks["speaker.he_she"],
                        listener = toks["listener.he_she"],
                        target = toks["target.he_she"],
                        sample = sampleLine,
                    }
                end
                respond({
                    ok = true,
                    turns = turns,
                    nameHits = nameHits,
                    nameRatePct = math.floor((nameHits / turns) * 1000 + 0.5) / 10,
                    roboticHits = roboticHits,
                    unexpandedHits = unexpandedHits,
                    pronouns = lastPronouns,
                })
            end
        elseif cmd == "BENCH_THOUSAND_NPCS" then
            local totalNpcs = math.max(100, tonumber(req.totalNpcs) or 1000)
            local activeNpcs = math.max(1, math.min(totalNpcs, tonumber(req.activeNpcs) or 50))
            local repeatedInsults = math.max(2, tonumber(req.repeatedInsults) or 10)
            local FeelingMod = PsychopatzCore and PsychopatzCore.Feeling or nil
            local SessMem = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.ConvoSessionMemory or nil
            local PersMod = PsychopatzCore and PsychopatzCore.ActorPersonality or nil
            local tp = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.TurnPipeline or nil

            if FeelingMod and type(FeelingMod.Reset) == "function" then FeelingMod.Reset() end
            if SessMem and type(SessMem.ResetAll) == "function" then SessMem.ResetAll() end
            if PersMod and type(PersMod.ClearCache) == "function" then PersMod.ClearCache() end

            -- Build 1,000 lightweight actor tables (matching actors_hot_b* shape, 0 PAD/cadence save keys).
            local actors = {}
            local keysBefore = {}
            for i = 1, totalNpcs do
                local id = "npc_scale_" .. tostring(i)
                actors[i] = {
                    id = id,
                    actorID = id,
                    name = "Survivor " .. tostring(i),
                    role = (i % 4 == 0) and "guard" or "settler",
                    social = {
                        relationships = { ["player:patz"] = { approval = 0, respect = 0, familiarity = 10, hostilityCount = 0 } },
                        memoryBank = {},
                    },
                }
                local kc = 0
                for _ in pairs(actors[i]) do kc = kc + 1 end
                keysBefore[i] = kc
            end

            -- Warm up lazy module tables once so one-time module loading isn't miscounted as sparse state.
            local warmActor = actors[1]
            tp.ApplyInteractiveSocialTurn({
                actor = warmActor, actorID = warmActor.id, targetKey = "player:patz",
                socialState = warmActor.social, relationship = warmActor.social.relationships["player:patz"],
                actID = "INSULT", worldAgeHours = 47.0,
            })
            warmActor.social.memoryBank = {}
            warmActor.social.relationships["player:patz"] = { approval = 0, respect = 0, familiarity = 10, hostilityCount = 0 }
            if FeelingMod and type(FeelingMod.Reset) == "function" then FeelingMod.Reset() end
            if SessMem and type(SessMem.ResetAll) == "function" then SessMem.ResetAll() end
            if PersMod and type(PersMod.ClearCache) == "function" then PersMod.ClearCache() end

            -- Measure heap strictly around sparse PAD + Gist across 1,000 NPCs
            -- (950 uncontacted resolved read-only + 50 active allocated in sparse PAD + Gist).
            collectgarbage("collect")
            collectgarbage("collect")
            local kbBefore = collectgarbage("count")

            for i = activeNpcs + 1, totalNpcs do
                local a = actors[i]
                if FeelingMod and type(FeelingMod.Resolve) == "function" then
                    FeelingMod.Resolve(a, { actorID = a.id, targetKey = "player:patz", worldAgeHours = 48 })
                end
            end

            for i = 1, activeNpcs do
                local a = actors[i]
                FeelingMod.PushImpulse(a, "player:patz", {
                    actorID = a.id, actID = (i % 2 == 0) and "INSULT" or "VILE_HARASSMENT",
                    worldAgeHours = 48.0 + (i * 0.01),
                })
                SessMem.UpdateGist(a.id, "player:patz", {
                    offense = (i % 2 == 0) and "profanity" or "vile_harassment",
                    severity = (i % 2 == 0) and "moderate" or "severe",
                    worldAgeHours = 48.0 + (i * 0.01),
                })
            end

            -- Evict bounded personality LRU cache so measurement captures strictly PAD + Gist RAM.
            if PersMod and type(PersMod.ClearCache) == "function" then PersMod.ClearCache() end
            collectgarbage("collect")
            collectgarbage("collect")
            local kbAfter = collectgarbage("count")
            local sparseDeltaKB = math.max(0, math.floor((kbAfter - kbBefore) * 100 + 0.5) / 100)

            -- Verify consolidationKey merges repeated insults on actor[1] into exactly 1 grievance row.
            local sampleActor = actors[1]
            local sampleRel = sampleActor.social.relationships["player:patz"]
            for r = 1, repeatedInsults do
                tp.ApplyInteractiveSocialTurn({
                    actor = sampleActor, actorID = sampleActor.id, targetKey = "player:patz",
                    socialState = sampleActor.social, relationship = sampleRel,
                    actID = "VILE_HARASSMENT", worldAgeHours = 50.0 + (r * 0.05),
                })
            end
            local grievanceRows = 0
            local mb = sampleActor.social.memoryBank or {}
            for m = 1, #mb do
                local row = mb[m]
                if type(row) == "table" and tostring(row.consolidationKey or ""):find("^grievance:") then
                    grievanceRows = grievanceRows + 1
                end
            end

            -- Verify 0 new save keys added onto any of the 1,000 actor tables.
            local mutatedActorSchemas = 0
            for i = 1, totalNpcs do
                local kc = 0
                for _ in pairs(actors[i]) do kc = kc + 1 end
                if kc ~= keysBefore[i] then mutatedActorSchemas = mutatedActorSchemas + 1 end
            end

            local padEntries = 0
            if FeelingMod and type(FeelingMod._padOrder) == "table" then padEntries = #FeelingMod._padOrder end
            local gistEntries = (SessMem and type(SessMem.CountGists) == "function") and SessMem.CountGists() or 0

            respond({
                ok = true,
                benchmark = {
                    totalNpcs = totalNpcs,
                    activeNpcs = activeNpcs,
                    uncontactedNpcs = totalNpcs - activeNpcs,
                    padEntries = padEntries,
                    gistEntries = gistEntries,
                    sparseRamKB = sparseDeltaKB,
                    repeatedInsults = repeatedInsults,
                    consolidatedGrievanceRows = grievanceRows,
                    totalMemoryBankRows = #mb,
                    mutatedActorSchemas = mutatedActorSchemas,
                },
            })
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
            -- Evict NLU / Lexicon / Pragmatics / Suggestion modules AND Dialogue submodules
            -- so Reload Lua hot-reloads code edits cleanly with 0 errors.
            local toEvict = {}
            for modName in pairs(package.loaded) do
                if type(modName) == "string" and (
                    string.find(modName, "LexiconRegistry", 1, true)
                    or string.find(modName, "LexiconRegistry_Audit", 1, true)
                    or string.find(modName, "Definitions/Lexicons/", 1, true)
                    or string.find(modName, "ProfanityPragmatics", 1, true)
                    or string.find(modName, "ProfanityPragmatics_Matchers", 1, true)
                    or string.find(modName, "PragmaticRoles", 1, true)
                    or string.find(modName, "PragmaticCoherency", 1, true)
                    or string.find(modName, "PsychopatzSocialNLU", 1, true)
                    or string.find(modName, "PsychopatzSemanticParser", 1, true)
                    or string.find(modName, "GeneratedAffordanceProvider", 1, true)
                    or string.find(modName, "ConvoEngine/Dialogue_Compile", 1, true)
                    or string.find(modName, "ConvoEngine/Dialogue_Match", 1, true)
                    or string.find(modName, "ConvoEngine/Dialogue_Select", 1, true)
                    or string.find(modName, "ConvoEngine/DialogueStories_Compile", 1, true)
                    or string.find(modName, "ConvoEngine/DialogueStories_Runtime", 1, true)
                    or string.find(modName, "ConvoEngine/DialogueStories_Runners", 1, true)
                    or string.find(modName, "Actors/PsychopatzFeeling", 1, true)
                    or string.find(modName, "Actors/PsychopatzActorPersonality", 1, true)
                    or string.find(modName, "ConvoEngine/EpistemicReference", 1, true)
                    or string.find(modName, "ConvoEngine/SurfaceLexicon", 1, true)
                    or string.find(modName, "ConvoEngine/ConvoSessionMemory", 1, true)
                    or string.find(modName, "ConvoEngine/TurnPipeline", 1, true)
                    or string.find(modName, "WorldKnowledge/PsychopatzBroadcastDigest", 1, true)
                    or string.find(modName, "ConvoEngine/ConvoRuntimeReset", 1, true)
                    or string.find(modName, "ConvoEngine/PsychopatzConvoHooks", 1, true)
                    or string.find(modName, "ConvoEngine/MixedInitiative", 1, true)
                    or string.find(modName, "Actors/PsychopatzSocialPromises", 1, true)
                    or string.find(modName, "ConvoEngine/AmbientCircleRunner", 1, true)
                ) then
                    toEvict[#toEvict + 1] = modName
                end
            end
            for i = 1, #toEvict do
                package.loaded[toEvict[i]] = nil
            end
            local summary = loadAllPacks(true)
            local okLR, LexReg = pcall(require, "PsychopatzCore/ConvoEngine/Social/LexiconRegistry")
            if okLR and type(LexReg) == "table" and type(LexReg.ResetDomainForTests) == "function" then
                LexReg.ResetDomainForTests("")
            end
            pcall(require, "PsychopatzCore/Definitions/Lexicons/LoadBuiltins")
            if PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU then
                PsychopatzCore.ConvoEngine.NLU.ProfanityPragmatics = nil
                local okPP, pp = pcall(require, "PsychopatzCore/ConvoEngine/NLU/Social/ProfanityPragmatics")
                if okPP then PsychopatzCore.ConvoEngine.NLU.ProfanityPragmatics = pp end
                package.loaded["PsychopatzCore/ConvoEngine/NLU/Social/SurvivalSlangAnnotator"] = nil
                pcall(require, "PsychopatzCore/ConvoEngine/NLU/Social/SurvivalSlangAnnotator")
pcall(require, "PsychopatzCore/ConvoEngine/NLU/Social/HumanLexiconAnnotator")
                local parser = PsychopatzCore.ConvoEngine.NLU.Parser
                if type(parser) == "table" and type(parser.Internal) == "table"
                    and type(parser.Internal.ClearCache) == "function"
                then
                    parser.Internal.ClearCache()
                end
            end
            sessionsByNPC = {}
            activeStoriesByNPC = {}
            respond({ ok = true, loaded = summary, evicted = #toEvict })
        elseif cmd == "OPEN_SESSION" then
            local npc = req.npcId and state.npcs[req.npcId] or nil
            if not npc then
                respond({ ok = false, error = "npc_not_found" })
            else
                respond({ ok = true, result = openSession(npc, { overrides = req.overrides, auditContext = req.auditContext == true }) })
            end
        elseif cmd == "GET_CHOICES" then
            local npc = req.npcId and state.npcs[req.npcId] or nil
            if not npc then
                respond({ ok = false, error = "npc_not_found" })
            else
                local sess = getOrCreateSession(npc, false)
                respond({ ok = true, choices = buildLiveChoices(npc, sess), npc = compactNPCState(npc) })
            end
        elseif cmd == "CLICK_CHOICE" then
            local npc = req.npcId and state.npcs[req.npcId] or nil
            if not npc then
                respond({ ok = false, error = "npc_not_found" })
            else
                local ch = req.choice or req
                if type(ch) == "table" and req.auditContext == true then ch.auditContext = true end
                local res, err = clickChoice(npc, ch, req.explain == true)
                if res then respond({ ok = true, result = res }) else respond({ ok = false, error = err or "click_failed" }) end
            end
        elseif cmd == "END_SESSION" then
            local npc = req.npcId and state.npcs[req.npcId] or nil
            if not npc then
                respond({ ok = false, error = "npc_not_found" })
            else
                respond({ ok = true, result = endSession(npc, { overrides = req.overrides }) })
            end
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
                    auditContext = req.auditContext == true,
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
                respond({ ok = true, audit = auditAllPools(req.owner) })
            end
        elseif cmd == "PREVIEW_SURFACE" then
            pcall(require, "PsychopatzCore/Definitions/SurfaceLexicons/LoadBuiltins")
            local okS, SL = pcall(require, "PsychopatzCore/ConvoEngine/SurfaceLexicon")
            local poolID = tostring(req.poolID or "")
            local samples = {}
            local tones = {
                { feelingFamily = "baseline", role = "survivor" },
                { feelingFamily = "positive", role = "survivor" },
                { feelingFamily = "vulnerable", role = "survivor" },
                { feelingFamily = "aversive", role = "survivor" },
                { feelingFamily = "baseline", role = "trader" },
            }
            if okS and SL and Dialogue and type(Dialogue.Select) == "function" then
                for i = 1, (tonumber(req.count) or 12) do
                    local t = tones[((i - 1) % #tones) + 1]
                    local ctx = { npcID = "preview_" .. tostring(i), feelingFamily = t.feelingFamily, role = t.role }
                    local line, vid = Dialogue.Select(poolID, ctx, {}, "prev:" .. tostring(i))
                    if type(line) == "string" and line ~= "" then
                        samples[#samples + 1] = { tone = t.feelingFamily .. "/" .. t.role, variant = vid, text = line }
                    end
                end
            end
            respond({ ok = true, poolID = poolID, samples = samples, stats = okS and SL and SL.Stats and SL.Stats() or {} })
        elseif cmd == "AUDIT_SHORTCUTS" then
            local okTR, TopicRegistry = pcall(require, "PsychopatzCore/ConvoEngine/TopicRegistry")
            if not okTR or type(TopicRegistry) ~= "table" or type(TopicRegistry.AuditShortcuts) ~= "function" then
                respond({ ok = false, error = "topic_registry_audit_shortcuts_unavailable" })
            else
                local aud = TopicRegistry.AuditShortcuts({})
                respond({ ok = true, audit = aud })
            end
        elseif cmd == "AUDIT_LEXICON" then
            local okL, LexReg = pcall(require, "PsychopatzCore/ConvoEngine/Social/LexiconRegistry")
            if not okL or type(LexReg) ~= "table" then
                respond({ ok = false, error = "lexicon_registry_unavailable" })
            else
                pcall(require, "PsychopatzCore/Definitions/Lexicons/LoadBuiltins")
                local aud = LexReg.Audit(req.domain or "all")
                aud.domains = LexReg.ListDomains()
                respond({ ok = true, audit = aud })
            end
        elseif cmd == "INSPECT_LEXICON" then
            local okL, LexReg = pcall(require, "PsychopatzCore/ConvoEngine/Social/LexiconRegistry")
            if not okL or type(LexReg) ~= "table" then
                respond({ ok = false, error = "lexicon_registry_unavailable" })
            else
                pcall(require, "PsychopatzCore/Definitions/Lexicons/LoadBuiltins")
                local raw = tostring(req.text or "")
                local domain = tostring(req.domain or "profanity")
                local lang = tostring(req.lang or "EN")
                local tokens = {}
                for w in string.gmatch(raw, "%S+") do tokens[#tokens + 1] = w end
                local m = LexReg.MatchTokens(domain, tokens, lang, raw)
                if req.listEntries == true then
                    local all = LexReg.ListEntries(domain, lang)
                    local out = {}
                    for i = 1, #all do
                        local e = all[i]
                        out[#out + 1] = {
                            canonical = e.canonical,
                            form = e.form,
                            kind = e.kind,
                            severity = e.severity,
                            mirrorable = e.mirrorable == true,
                            aliases = e.aliases,
                            exceptions = e.exceptions,
                            lang = e.lang,
                        }
                    end
                    respond({ ok = true, domain = domain, lang = lang, entries = out })
                elseif m and m.entry then
                    respond({
                        ok = true,
                        matched = true,
                        matchedText = m.matchedText,
                        startIdx = m.startIdx,
                        endIdx = m.endIdx,
                        entry = {
                            canonical = m.entry.canonical,
                            form = m.entry.form,
                            kind = m.entry.kind,
                            severity = m.entry.severity,
                            mirrorable = m.entry.mirrorable == true,
                            aliases = m.entry.aliases,
                            exceptions = m.entry.exceptions,
                            lang = m.entry.lang,
                        },
                    })
                else
                    respond({ ok = true, matched = false, text = raw })
                end
            end
        elseif cmd == "SET_FEELING" then
            local npc = req.npcId and state.npcs[req.npcId] or nil
            local okF, Feeling = pcall(require, "PsychopatzCore/Actors/PsychopatzFeeling")
            if not npc then
                respond({ ok = false, error = "npc_not_found" })
            elseif not okF or type(Feeling) ~= "table" or not Feeling.IsValid(req.feeling) then
                respond({ ok = false, error = "invalid_feeling" })
            else
                local nowH = tonumber(state.world and state.world.worldAgeHours) or 48
                Feeling.RecordStimulus(npc, "*", {
                    actorID = npc.id,
                    feeling = req.feeling,
                    feelingIntensity = req.intensity or "moderate",
                    reason = "convo_sandbox:set_" .. tostring(req.feeling),
                    worldAgeHours = nowH,
                    ttlHours = 4.0,
                })
                local resolved = Feeling.Resolve(npc, { actorID = npc.id, worldAgeHours = nowH })
                respond({
                    ok = true,
                    feeling = resolved.feeling,
                    feelingFamily = resolved.feelingFamily,
                    feelingIntensity = resolved.feelingIntensity,
                    feelingTrace = Feeling.FormatTrace(resolved),
                })
            end
        elseif cmd == "FEELING_AUDIT" then
            if QualityAudit and type(QualityAudit.AuditFeelingCoverage) == "function" then
                local cov = QualityAudit.AuditFeelingCoverage({ owner = req.owner, backlogLimit = req.limit or 12 })
                local opener = QualityAudit.ProbePoolFeelings("feeling.opener")
                respond({
                    ok = true,
                    openerExact = opener and opener.exactHits or 0,
                    coverage = cov,
                })
            else
                respond({ ok = false, error = "quality_audit_unavailable" })
            end
        elseif cmd == "LIST_STORIES" then
            respond({ ok = true, stories = listStories(req.owner) })
        elseif cmd == "EVAL_NLU" then
            local npc = req.npcId and state.npcs[req.npcId] or nil
            if not npc then
                respond({ ok = false, error = "npc_not_found" })
            else
                if req.reset ~= false then
                    openSession(npc, { overrides = req.overrides })
                end
                local function expandEvalPeers(raw)
                    local s = tostring(raw or "")
                    local sess = sessionsByNPC[npc.id]
                    local peers = sess and type(sess.discoveredPeers) == "table" and sess.discoveredPeers or nil
                    if peers then
                        if peers[1] and peers[1].name then
                            s = string.gsub(s, "{peer1}", tostring(peers[1].name))
                        end
                        if peers[2] and peers[2].name then
                            s = string.gsub(s, "{peer2}", tostring(peers[2].name))
                        end
                    end
                    return s
                end
                if type(req.setupTurns) == "table" then
                    for i = 1, #req.setupTurns do
                        selectReply(npc, expandEvalPeers(req.setupTurns[i]), false, { overrides = req.overrides })
                    end
                end
                local res = selectReply(npc, expandEvalPeers(req.text or ""), req.explain == true, {
                    overrides = req.overrides,
                    auditContext = req.auditContext ~= false,
                })
                respond({ ok = true, result = res })
            end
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
        elseif cmd == "INJECT_BEAT" then
            local npc = req.npcId and state.npcs[req.npcId] or nil
            local beatKind = tostring(req.beat or "spatial_contact")
            local presets = {
                spatial_contact = {
                    eventType = "spatial_contact",
                    callout = "Heads up - 2 walkers to your left!",
                    threatBearing = "to your left",
                    threatCount = 2,
                    topic = "threat",
                    location = "to your left",
                },
                door_breach = {
                    eventType = "door_breach",
                    callout = "Watch it - they just broke through the front door!",
                    threatBearing = "at the front door",
                    threatCount = 3,
                    topic = "breach",
                    location = "at the front door",
                },
                house_alarm = {
                    eventType = "house_alarm",
                    callout = "Damn alarm just tripped next door - we need to move!",
                    threatBearing = "next door",
                    threatCount = 1,
                    topic = "alarm",
                    location = "next door",
                },
            }
            local info = presets[beatKind] or presets.spatial_contact
            local WM = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.WorkingMemory or nil
            if not WM then
                local okW, wmMod = pcall(require, "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory")
                WM = (okW and type(wmMod) == "table") and wmMod or nil
            end
            state.workingMemory = state.workingMemory or (WM and WM.New and WM.New() or {})
            if WM and type(WM.RecordBeat) == "function" then
                WM.RecordBeat(state.workingMemory, {
                    eventType = info.eventType,
                    threatBearing = info.threatBearing,
                    threatCount = info.threatCount,
                    topic = info.topic,
                    location = info.location,
                    speakerID = npc and npc.id or "npc_sandbox",
                    at = 1,
                })
            end
            respond({ ok = true, result = info })
        elseif cmd == "STRESS_SAY_BATCH" then
            local npc = req.npcId and state.npcs[req.npcId] or nil
            if not npc then
                respond({ ok = false, error = "npc_not_found" })
            else
                local items = type(req.items) == "table" and req.items or {}
                local rows = {}
                for i = 1, #items do
                    local it = items[i]
                    local txt = type(it) == "table" and tostring(it.text or "") or tostring(it or "")
                    local doReset = (type(it) ~= "table") or (it.reset ~= false)
                    if doReset then
                        npc = resetNpcState(req.npcId) or npc
                        if type(it) == "table" and type(it.sets) == "table" then
                            for sk, sv in pairs(it.sets) do
                                local valStr = (sv == true) and "true" or ((sv == false) and "false" or tostring(sv))
                                applySet(req.npcId, sk, valStr)
                            end
                        end
                        openSession(npc)
                    end
                    local okS, res = pcall(selectReply, npc, txt, false, {
                        overrides = (type(it) == "table" and type(it.overrides) == "table") and it.overrides or nil,
                    })
                    if okS and type(res) == "table" then
                        local tr = type(res.trace) == "table" and res.trace or {}
                        local p = type(res.parse) == "table" and res.parse or (type(tr.parse) == "table" and tr.parse or {})
                        rows[#rows + 1] = {
                            text = txt,
                            reply = tostring(res.reply or ""),
                            branch = tostring(tr.branch or res.branch or ""),
                            reason = tostring(tr.reason or ""),
                            chosenPool = tostring(tr.chosenPool or ""),
                            intent = p.intent or tr.intent,
                            action = p.action,
                            subject = p.subject or res.subject,
                            topic = p.topic,
                            confidence = tonumber(p.confidence) or 0,
                            patternID = p.patternID,
                            parser = p.parser,
                            pass = p.pass,
                            affectKind = p.affectKind,
                            err = nil,
                        }
                    else
                        rows[#rows + 1] = { text = txt, err = tostring(res) }
                    end
                end
                respond({ ok = true, results = rows })
            end
        elseif cmd == "STRESS_SOAK" then
            local npc = req.npcId and state.npcs[req.npcId] or nil
            if not npc then
                respond({ ok = false, error = "npc_not_found" })
            else
                local turnsPerRun = tonumber(req.turns) or 100
                local personas = {
                    { id = "stranger_guarded", sets = { ["npc.isCompanion"] = "false", ["npc.role"] = "survivor", ["bond.approval"] = "-5" } },
                    { id = "companion_warm", sets = { ["npc.isCompanion"] = "true", ["npc.role"] = "survivor", ["bond.approval"] = "45" } },
                    { id = "companion_injured", sets = { ["npc.isCompanion"] = "true", ["npc.injured"] = "true", ["bond.approval"] = "25" } },
                    { id = "trader_merchant", sets = { ["npc.isCompanion"] = "false", ["npc.role"] = "trader", ["bond.approval"] = "10" } },
                    { id = "rival_hostile", sets = { ["npc.isCompanion"] = "false", ["npc.role"] = "bandit", ["bond.approval"] = "-45" } },
                    { id = "family_warm", sets = { ["npc.isCompanion"] = "true", ["npc.role"] = "survivor", ["bond.approval"] = "65" } },
                    { id = "guard_terse", sets = { ["npc.isCompanion"] = "false", ["npc.role"] = "guard", ["bond.approval"] = "0" } },
                    { id = "survivor_afraid", sets = { ["npc.isCompanion"] = "true", ["npc.mood"] = "afraid", ["bond.approval"] = "15" } },
                }
                local channels = { "face_to_face", "inline", "radio" }
                local script = {
                    "hey there",
                    "how long have you been out here?",
                    "are you hurt?",
                    "how much ammo you got?",
                    "what's the situation out there?",
                    "follow me",
                    "wait here",
                    "any chance you could watch the door?",
                    "got anything good for sale?",
                    "seen any other survivors around?",
                    "will we make it through winter?",
                    "hold still, let me patch you up",
                    "don't shoot, i'm friendly",
                    "forget the deadheads, get in the car",
                    "can we take them?",
                    "not a bad shot",
                    "where are you right now?",
                    "thanks for the help",
                    "sorry about earlier",
                    "stay safe out there",
                }
                collectgarbage("collect")
                local workerRamKB = collectgarbage("count")
                local bootRamKB = lexiconBootRamKB
                -- Pre-allocate latency storage so Lua's 2^k array doubling inside the
                -- soak harness does not distort steady-state runtime heap drift.
                local totalPlanned = #personas * #channels * turnsPerRun
                local latencies = {}
                for li = 1, totalPlanned do latencies[li] = 0 end
                local latIdx = 0
                local errors = {}
                local dupes = {}
                local stuckForms = 0
                local stuckQuds = 0
                local maxDriftKB = 0
                local totalTurns = 0
                local FormsMod = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU and PsychopatzCore.ConvoEngine.NLU.ConvoForms or nil
                local WMMod = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.WorkingMemory or nil

                for pi = 1, #personas do
                    local p = personas[pi]
                    for ci = 1, #channels do
                        local ch = channels[ci]
                        npc = resetNpcState(req.npcId) or npc
                        for sk, sv in pairs(p.sets) do applySet(req.npcId, sk, sv) end
                        applySet(req.npcId, "ctx.channelMedium", ch)
                        openSession(npc)
                        -- Warmup one full script cycle so lazy parser/dialogue caches
                        -- settle before measuring steady-state 100-turn heap drift.
                        for w = 1, #script do
                            pcall(selectReply, npc, script[w], false, { skipChoices = true })
                        end
                        collectgarbage("collect")
                        local startKB = collectgarbage("count")
                        local prevReply = nil
                        local prevText = nil
                        for t = 1, turnsPerRun do
                            local txt = script[((t - 1) % #script) + 1]
                            local t0 = os.clock()
                            local okS, res = pcall(selectReply, npc, txt, false, { skipChoices = true })
                            local dtMs = (os.clock() - t0) * 1000.0
                            latIdx = latIdx + 1
                            latencies[latIdx] = dtMs
                            totalTurns = totalTurns + 1
                            if not okS or type(res) ~= "table" then
                                errors[#errors + 1] = p.id .. "/" .. ch .. "#" .. tostring(t) .. ": " .. tostring(res)
                            else
                                local rep = tostring(res.reply or "")
                                if prevReply ~= nil and rep == prevReply and txt ~= prevText and rep ~= "" then
                                    dupes[#dupes + 1] = p.id .. "/" .. ch .. "#" .. tostring(t) .. ": " .. rep
                                end
                                prevReply = rep
                                prevText = txt
                            end
                        end
                        -- Decay any active QUD across 3 non-QUD turns and check stuckness
                        local sess = sessionsByNPC[npc.id]
                        local wm = sess and sess.workingMemory or nil
                        if wm and FormsMod and type(FormsMod.GetActiveForm) == "function" and FormsMod.GetActiveForm(wm) ~= nil then
                            stuckForms = stuckForms + 1
                        end
                        if wm and WMMod and type(WMMod.GetActiveQUD) == "function" then
                            local q = WMMod.GetActiveQUD(wm)
                            if type(q) == "table" and (tonumber(q.ttlTurns) or 0) > 4 then
                                stuckQuds = stuckQuds + 1
                            end
                        end
                        collectgarbage("collect")
                        local endKB = collectgarbage("count")
                        local drift = endKB - startKB
                        if drift > maxDriftKB then maxDriftKB = drift end
                    end
                end
                table.sort(latencies)
                local p50 = latencies[math.max(1, math.floor(#latencies * 0.50))] or 0
                local p95 = latencies[math.max(1, math.floor(#latencies * 0.95))] or 0
                local pMax = latencies[#latencies] or 0
                respond({
                    ok = true,
                    soak = {
                        personas = #personas,
                        channels = #channels,
                        turnsPerRun = turnsPerRun,
                        totalTurns = totalTurns,
                        bootRamKB = math.floor(bootRamKB * 10 + 0.5) / 10,
                        maxDriftKB = math.floor(maxDriftKB * 10 + 0.5) / 10,
                        p50Ms = math.floor(p50 * 1000 + 0.5) / 1000,
                        p95Ms = math.floor(p95 * 1000 + 0.5) / 1000,
                        maxMs = math.floor(pMax * 1000 + 0.5) / 1000,
                        errorCount = #errors,
                        duplicateCount = #dupes,
                        stuckForms = stuckForms,
                        stuckQuds = stuckQuds,
                        errors = errors,
                        duplicates = dupes,
                    },
                })
            end
        elseif cmd == "STRESS_SURFACE" then
            pcall(require, "PsychopatzCore/Definitions/SurfaceLexicons/LoadBuiltins")
            local okS, SL = pcall(require, "PsychopatzCore/ConvoEngine/SurfaceLexicon")
            local families = { "baseline", "positive", "vulnerable", "aversive" }
            local roles = { "survivor", "guard", "trader", "bandit" }
            local styles = { "warm", "neutral", "guarded", "hostile" }
            local bonds = { "none", "friend", "family", "lover", "enmity" }
            local aExceptions = {
                one = true, once = true, useful = true, uniform = true, usual = true,
                university = true, unit = true, european = true, utensil = true, user = true,
            }
            local function checkArticleGlitch(txt)
                local lower = string.lower(txt)
                for nextW in string.gmatch(" " .. lower, "%s+a%s+([aeiou][%a']*)") do
                    if not aExceptions[nextW] then
                        return "a " .. nextW
                    end
                end
                return nil
            end
            local poolsChecked, linesExpanded, maxSlotsSeen = 0, 0, 0
            local issues = {}
            local pools = Dialogue and Dialogue._pools or {}
            local poolIDs = {}
            for pid, pool in pairs(pools) do
                local hasLex = false
                for _, v in ipairs(pool.variants or {}) do
                    for _, lobj in ipairs(v.lines or {}) do
                        local raw = type(lobj) == "table" and lobj.text or lobj
                        if type(raw) == "string" and string.find(raw, "{lex.", 1, true) then
                            hasLex = true
                            local sc = (okS and SL and SL.CountSlots) and SL.CountSlots(raw) or 0
                            if sc > maxSlotsSeen then maxSlotsSeen = sc end
                            if sc > 3 then
                                issues[#issues + 1] = { pool = pid, kind = "too_many_slots", detail = tostring(sc) .. " > 3", sample = raw }
                            end
                        end
                    end
                end
                if hasLex then poolIDs[#poolIDs + 1] = pid end
            end
            table.sort(poolIDs)
            local sampleTokens = {
                ["speaker.name"] = "Lynne",
                ["listener.name"] = "Patz",
                ["listener.vocative"] = "friend",
                ["target.name"] = "Dennis",
                ["scene.location"] = "Muldraugh",
                ["slot.item"] = "bandage",
                ["slot.place"] = "the warehouse",
                ["target.count"] = "3",
                ["state.job"] = "guarding",
            }
            for pi = 1, #poolIDs do
                local pid = poolIDs[pi]
                poolsChecked = poolsChecked + 1
                local idx = 0
                for fi = 1, #families do
                    for ri = 1, #roles do
                        for si = 1, #styles do
                            for bi = 1, #bonds do
                                idx = idx + 1
                                local ctx = {
                                    npcID = "ss_" .. tostring(idx),
                                    feelingFamily = families[fi],
                                    role = roles[ri],
                                    socialStyle = styles[si],
                                    bondClass = bonds[bi],
                                    stance = (styles[si] == "warm") and "positive" or ((styles[si] == "hostile") and "negative" or "neutral"),
                                }
                                local okD, line = pcall(Dialogue.Select, pid, ctx, sampleTokens, "ss:" .. pid .. ":" .. tostring(idx))
                                if okD and type(line) == "string" then
                                    linesExpanded = linesExpanded + 1
                                    local trimmed = (line:gsub("^%s+", ""):gsub("%s+$", ""))
                                    local kind = nil
                                    if trimmed == "" or string.match(trimmed, "^[%p%s]+$") then
                                        kind = "stripped_punctuation_only"
                                    elseif string.match(trimmed, "^%.%s") then
                                        kind = "leading_period"
                                    elseif string.find(trimmed, "{lex.", 1, true) then
                                        kind = "unexpanded_lex"
                                    elseif string.find(trimmed, "  ", 1, true) then
                                        kind = "double_space"
                                    else
                                        local ag = checkArticleGlitch(trimmed)
                                        if ag then kind = "a_vowel:" .. ag end
                                    end
                                    if kind and #issues < 80 then
                                        issues[#issues + 1] = {
                                            pool = pid,
                                            kind = kind,
                                            ctx = families[fi] .. "/" .. roles[ri] .. "/" .. styles[si] .. "/" .. bonds[bi],
                                            sample = trimmed,
                                        }
                                    end
                                end
                            end
                        end
                    end
                end
            end
            local okMP, MP = pcall(require, "PsychopatzCore/ConvoEngine/MicroPlanner")
            local registers = { "warm", "guarded", "tactical", "rough", "mercantile" }
            local profStyles = { "clean", "mild", "rough" }
            local verbosities = { "terse", "normal", "chatty" }
            local cleanBad = {
                damn = true, goddamn = true, hell = true, ass = true, shit = true,
                screw = true, fuck = true, bastard = true, crap = true, bitch = true,
            }
            local function checkDoublePunct(txt)
                if string.find(txt, "!!", 1, true) or string.find(txt, "??", 1, true)
                    or string.find(txt, "!.", 1, true) or string.find(txt, ".!", 1, true)
                    or string.find(txt, "?.", 1, true) or string.find(txt, ".?", 1, true)
                    or string.find(txt, ",,", 1, true) or string.find(txt, ",.", 1, true)
                    or string.find(txt, ".,", 1, true)
                then
                    return "double_punct"
                end
                local strippedEll = string.gsub(txt, "%.%.%.", "")
                if string.find(strippedEll, "..", 1, true) then return "double_period" end
                return nil
            end
            local function checkCleanProfanityLeak(txt)
                for w in string.gmatch(string.lower(txt), "[a-z]+") do
                    if cleanBad[w] then return w end
                end
                return nil
            end
            local compChecked = 0
            if okMP and type(MP) == "table" and type(MP.AssembleReply) == "function" then
                local templates = {
                    { body = "Spotted {lex.threat.walker|a_an} near {slot.echo_target}, {listener.vocative}.", openerKey = "opener.pad", closerKey = "closer.pad", echoTarget = "the pharmacy" },
                    { body = "{lex.threat.walker|cap} pack moving past {slot.echo_target} - grab {lex.supply.ammo|plural}.", openerKey = "opener.plan", closerKey = "closer.plan", echoTarget = "Ekron" },
                    { body = "Wrap that {lex.medical.wound} with {lex.medical.bandage|a_an} before we haul {lex.supply.food}.", openerKey = "opener.pad", closerKey = "closer.role", echoTarget = "your arm" },
                    { body = "Got {lex.supply.gear} packed for {slot.echo_target}, {listener.vocative}.", openerKey = "opener.trade", closerKey = "closer.trade", echoTarget = "Brandenburg" },
                }
                local cIdx = 0
                for ri = 1, #registers do
                    for fi = 1, #families do
                        for pi = 1, #profStyles do
                            for vi = 1, #verbosities do
                                for ti = 1, #templates do
                                    cIdx = cIdx + 1
                                    local tpl = templates[ti]
                                    local cCtx = {
                                        actorID = "comp_" .. tostring(cIdx),
                                        npcID = "comp_" .. tostring(cIdx),
                                        voiceRegister = registers[ri],
                                        feelingFamily = families[fi],
                                        profanityStyle = profStyles[pi],
                                        verbosity = verbosities[vi],
                                        warmth = (registers[ri] == "warm") and "warm" or ((registers[ri] == "rough") and "cold" or "steady"),
                                        role = (registers[ri] == "mercantile") and "trader" or ((registers[ri] == "tactical") and "guard" or "survivor"),
                                        playerFirstName = "Patz",
                                        knowsListenerName = true,
                                    }
                                    local asm = MP.AssembleReply(tpl, cCtx, { ["listener.vocative"] = "Patz" }, { salt = "cs:" .. tostring(cIdx) })
                                    compChecked = compChecked + 1
                                    linesExpanded = linesExpanded + 1
                                    local txt = asm and asm.text or ""
                                    local cKind = nil
                                    if txt == "" then
                                        cKind = "empty_compositional"
                                    elseif string.find(txt, "{", 1, true) or string.find(txt, "}", 1, true) then
                                        cKind = "unexpanded_token"
                                    elseif string.find(txt, "  ", 1, true) then
                                        cKind = "double_space"
                                    elseif checkArticleGlitch(txt) then
                                        cKind = "a_vowel:" .. checkArticleGlitch(txt)
                                    elseif checkDoublePunct(txt) then
                                        cKind = checkDoublePunct(txt)
                                    elseif profStyles[pi] == "clean" and checkCleanProfanityLeak(txt) then
                                        cKind = "clean_profanity_leak:" .. checkCleanProfanityLeak(txt)
                                    elseif verbosities[vi] == "terse" and ((asm.clauseCount or 0) > 2 or (asm.wordCount or 0) > 14) then
                                        cKind = "terse_budget_exceeded:" .. tostring(asm.wordCount) .. "w/" .. tostring(asm.clauseCount) .. "c"
                                    elseif verbosities[vi] == "normal" and (asm.clauseCount or 0) > 2 then
                                        cKind = "normal_clause_cap_exceeded:" .. tostring(asm.clauseCount)
                                    end
                                    if cKind and #issues < 80 then
                                        issues[#issues + 1] = {
                                            pool = "compositional_3clause",
                                            kind = cKind,
                                            ctx = registers[ri] .. "/" .. families[fi] .. "/" .. profStyles[pi] .. "/" .. verbosities[vi],
                                            sample = txt,
                                        }
                                    end
                                end
                            end
                        end
                    end
                end
            end
            respond({
                ok = true,
                surface = {
                    poolsChecked = poolsChecked,
                    linesExpanded = linesExpanded,
                    compositionalChecked = compChecked,
                    maxSlotsSeen = maxSlotsSeen,
                    issueCount = #issues,
                    issues = issues,
                },
            })
        elseif cmd == "STRESS_AUTOCOMPLETE" then
            local npc = req.npcId and state.npcs[req.npcId] or nil
            if not npc then
                respond({ ok = false, error = "npc_not_found" })
            else
                npc = resetNpcState(req.npcId) or npc
                applySet(req.npcId, "npc.isCompanion", "true")
                openSession(npc)
                local probes = {
                    "", "a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l", "m",
                    "n", "o", "p", "q", "r", "s", "t", "u", "v", "w", "y",
                    "follow", "wait", "stay", "guard", "don't", "hold", "how", "what", "where",
                    "can", "got", "let's", "heal", "give", "drop", "get", "sorry", "thanks",
                    "hey", "are", "is", "tell", "watch", "fall", "carry", "trade", "buy", "sell",
                }
                local phrases, seen = {}, {}
                local function addPhrase(txt, source)
                    local s = tostring(txt or "")
                    if s == "" or string.sub(s, -1) == " " then return end
                    local trimmed = (s:gsub("^%s+", ""):gsub("%s+$", ""))
                    local lk = string.lower(trimmed)
                    if trimmed == "" or seen[lk] then return end
                    seen[lk] = true
                    phrases[#phrases + 1] = { text = trimmed, source = source }
                end
                for i = 1, #probes do
                    local ac = runAutocomplete(npc, probes[i], 6, req)
                    for _, it in ipairs(ac.items or {}) do
                        if it.kind ~= "word" and it.kind ~= "autocorrect" then
                            addPhrase(it.replacement or it.label, "suggest:" .. probes[i] .. ":" .. tostring(it.kind))
                        end
                    end
                end
                local total = #phrases
                local passed = 0
                local failures = {}
                for i = 1, total do
                    local ph = phrases[i]
                    npc = resetNpcState(req.npcId) or npc
                    applySet(req.npcId, "npc.isCompanion", "true")
                    openSession(npc)
                    local okS, res = pcall(selectReply, npc, ph.text, false, {})
                    if okS and type(res) == "table" then
                        local tr = type(res.trace) == "table" and res.trace or {}
                        local p = type(res.parse) == "table" and res.parse or (type(tr.parse) == "table" and tr.parse or {})
                        local branch = tostring(tr.branch or "")
                        if branch == "ASK_CLARIFICATION" or branch == "OOD_DEFLECT" then
                            failures[#failures + 1] = {
                                text = ph.text,
                                source = ph.source,
                                branch = branch,
                                reason = tostring(tr.reason or ""),
                                intent = p.intent,
                                action = p.action,
                                confidence = tonumber(p.confidence) or 0,
                                patternID = p.patternID,
                                parser = p.parser,
                                pass = p.pass,
                                reply = tostring(res.reply or ""),
                            }
                        else
                            passed = passed + 1
                        end
                    else
                        failures[#failures + 1] = { text = ph.text, source = ph.source, branch = "LUA_ERROR", reason = tostring(res) }
                    end
                end
                -- Also verify DT_STANDALONE radio-trader autocomplete capability isolation & prefix-first autocorrect.
                local dtLeakProbes = { "head up", "check ", "watch the", "crouch", "stay by", "pile ", "wait " }
                local dtForbidSub = { "head up", "check the", "watch the", "crouch", "stay by", "pile ", "wait by", "follow me", "guard ", "sit down", "scavenge", "loot " }
                local dtCaps = { "core.social", "dt.trade", "dt.haggle", "dt.market_intel" }
                local dtLeaks, dtPrefixIssues = {}, {}
                local dtCtx = {
                    channelMedium = "radio",
                    capabilities = { ["core.social"] = true, ["dt.trade"] = true, ["dt.haggle"] = true, ["dt.market_intel"] = true },
                    isTrader = true,
                    isCompanion = false,
                }
                for pi = 1, #dtLeakProbes do
                    local pr = dtLeakProbes[pi]
                    local okDT, dtItems = pcall(Autocomplete.Suggest, pr, {
                        limit = 6, capabilities = dtCaps, context = dtCtx, channelMedium = "radio",
                    })
                    if okDT and type(dtItems) == "table" then
                        for _, it in ipairs(dtItems) do
                            local txt = string.lower(tostring(it.replacement or it.label or ""))
                            local kind = tostring(it.kind or "")
                            if kind ~= "word" and kind ~= "autocorrect" then
                                for fi = 1, #dtForbidSub do
                                    if string.find(txt, dtForbidSub[fi], 1, true) ~= nil then
                                        dtLeaks[#dtLeaks + 1] = { probe = pr, text = txt, kind = kind }
                                        break
                                    end
                                end
                            end
                        end
                    end
                end
                for _, pp in ipairs({ { "sor", "sorry" }, { "hag", "haggle" } }) do
                    local okP, pItems = pcall(Autocomplete.Suggest, pp[1], {
                        limit = 6, capabilities = dtCaps, context = dtCtx, channelMedium = "radio",
                    })
                    local hasPrefix, badAuto = false, nil
                    if okP and type(pItems) == "table" then
                        for _, it in ipairs(pItems) do
                            local lbl = string.lower(tostring(it.label or it.replacement or ""))
                            if string.find(lbl, pp[2], 1, true) ~= nil then hasPrefix = true end
                            if lbl == "~for" or lbl == "~fog" or lbl == "~hug" then badAuto = lbl end
                        end
                    end
                    if not hasPrefix or badAuto then
                        dtPrefixIssues[#dtPrefixIssues + 1] = { prefix = pp[1], hasPrefix = hasPrefix, badAuto = badAuto }
                    end
                end
                respond({
                    ok = true,
                    autocompleteStress = {
                        total = total,
                        passed = passed,
                        failed = #failures,
                        parityPct = total > 0 and (math.floor((passed / total) * 1000 + 0.5) / 10) or 100.0,
                        failures = failures,
                        dtStandalone = {
                            checked = #dtLeakProbes + 2,
                            leakCount = #dtLeaks,
                            leaks = dtLeaks,
                            prefixIssueCount = #dtPrefixIssues,
                            prefixIssues = dtPrefixIssues,
                            ok = (#dtLeaks == 0 and #dtPrefixIssues == 0),
                        },
                    },
                })
            end
        elseif cmd == "EVAL_SCRIPTS" then
            local okC, Compiler = pcall(require, "PNC/ConvoEngine/BehaviorScriptCompiler")
            local okG, GiftOffer = pcall(require, "PsychopatzCore/Actors/PsychopatzGiftOffer")
            local okF, PHFacts = pcall(require, "PNC/ConvoEngine/Facts/PHFactProviders")
            local okTP, TP = pcall(require, "PsychopatzCore/ConvoEngine/TurnPipeline")
            local okNLU, Splitter = pcall(require, "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticClauseSplitter")
            if not (okC and type(Compiler) == "table" and okG and type(GiftOffer) == "table" and SemanticParser) then
                respond({ ok = false, error = "eval_scripts_modules_unavailable" })
            else
                local spec = type(req.spec) == "table" and req.spec or {}
                local rec = type(spec.npc) == "table" and deepCopy(spec.npc) or {
                    id = "npc_eval", name = "Meghan Reyes", alive = true, tacticalClass = "colonist", colonist = true, recruited = true, x = 10, y = 10, z = 0, homeX = 25, homeY = 25, homeZ = 0,
                }
                local kitchenRoom = { getName = function() return "kitchen" end }
                local mockPlayer = {
                    getOnlineID = function() return 1 end,
                    getUsername = function() return "Patz" end,
                    getCurrentSquare = function()
                        return { getRoom = function() return kitchenRoom end, getX = function() return 10 end, getY = function() return 10 end, getZ = function() return 0 end }
                    end,
                }
                local results = {}
                local function primsOf(plan)
                    local out = {}
                    for i = 1, #(plan and plan.steps or {}) do
                        out[i] = tostring(plan.steps[i].primitive or plan.steps[i].kind or "")
                    end
                    return out
                end
                for _, sc in ipairs(spec.scenarios or {}) do
                    local sid = tostring(sc.id or "")
                    local out = { id = sid, title = sc.title or sid }
                    if sid == "script_1_trash_bin_anaphora" then
                        local plan, err = Compiler.CompileFromText(sc.utterance, rec, mockPlayer, {})
                        local parsed = okNLU and Splitter.ParseScript(sc.utterance, SemanticParser, {}) or {}
                        local actions = {}
                        for _, st in ipairs(parsed.steps or {}) do actions[#actions + 1] = tostring(st.action or "") end
                        out.primitives = primsOf(plan)
                        out.actions = actions
                        out.firstTargetKind = plan and plan.steps[1] and plan.steps[1].target and plan.steps[1].target.kind or nil
                        out.holdMode = plan and plan.steps[2] and plan.steps[2].mode or nil
                        out.holdAnchorKind = plan and plan.steps[2] and plan.steps[2].anchor and plan.steps[2].anchor.kind or nil
                        out.summary = plan and plan.summary or err
                    elseif sid == "script_2_loot_fridge_then_home" then
                        local plan, err = Compiler.CompileFromText(sc.utterance, rec, mockPlayer, {})
                        out.primitives = primsOf(plan)
                        out.source = plan and plan.steps[2] and (plan.steps[2].source or (plan.steps[2].target and plan.steps[2].target.kind)) or nil
                        out.filter = plan and plan.steps[2] and (plan.steps[2].itemFilter or plan.steps[2].filter) or nil
                        out.lastTargetKind = plan and plan.steps[3] and plan.steps[3].targetKind or nil
                        out.summary = plan and plan.summary or err
                    elseif sid == "script_3_room_pickup_to_crate" then
                        local plan, err = Compiler.CompileFromText(sc.utterance, rec, mockPlayer, {})
                        out.primitives = primsOf(plan)
                        out.firstScope = plan and plan.steps[1] and plan.steps[1].areaScope and plan.steps[1].areaScope.kind or nil
                        out.storeDest = plan and plan.steps[3] and plan.steps[3].dest or nil
                        out.filter = plan and plan.steps[1] and (plan.steps[1].itemFilter or plan.steps[1].filter) or nil
                        out.summary = plan and plan.summary or err
                    elseif sid == "script_4_fridge_food_then_door" then
                        local plan, err = Compiler.CompileFromText(sc.utterance, rec, mockPlayer, {})
                        out.primitives = primsOf(plan)
                        out.transferSource = plan and plan.steps[2] and (plan.steps[2].source or (plan.steps[2].target and plan.steps[2].target.kind)) or nil
                        out.transferFilter = plan and plan.steps[2] and (plan.steps[2].itemFilter or plan.steps[2].filter) or nil
                        out.holdAnchorKind = plan and plan.steps[4] and plan.steps[4].anchor and plan.steps[4].anchor.kind or nil
                        out.summary = plan and plan.summary or err
                    elseif sid == "script_5_exclusion_and_self_correction" then
                        local pEx, eEx = Compiler.CompileFromText(sc.exclusionUtterance, rec, mockPlayer, {})
                        local pCor, eCor = Compiler.CompileFromText(sc.correctionUtterance, rec, mockPlayer, {})
                        out.excludeFilter = pEx and pEx.steps[2] and pEx.steps[2].excludeFilter or (pEx and pEx.steps[1] and pEx.steps[1].excludeFilter) or nil
                        out.exclusionSummary = pEx and pEx.summary or eEx
                        out.selfCorrected = pCor and pCor.selfCorrected == true or false
                        out.correctionPrimitives = primsOf(pCor)
                        out.correctionHoldMode = pCor and pCor.steps[2] and pCor.steps[2].mode or nil
                        out.correctionSummary = pCor and pCor.summary or eCor
                    elseif sid == "script_6_spoken_gifts_with_player_inv" then
                        local giftCases = {}
                        for _, gc in ipairs(sc.cases or {}) do
                            applySet(rec.id, "player.inv", gc.inv or "")
                            local adapter = buildPlayerAdapter(state.player)
                            local ir = SemanticParser.Parse(gc.text, {})
                            local padTbl = { v = 0, a = 15, d = 0 }
                            local eval = GiftOffer.EvaluateTurn(gc.text, ir, adapter, gc.channel or "in_person", {
                                parser = SemanticParser,
                                actor = rec,
                                actorID = rec.id,
                                pad = padTbl,
                                bypassCache = true,
                                rawText = gc.text,
                            })
                            giftCases[#giftCases + 1] = {
                                id = gc.id,
                                text = gc.text,
                                status = eval and eval.status or "unhandled",
                                branch = eval and eval.branch or nil,
                                requestedQty = eval and eval.requestedQty or 0,
                                acceptedQty = eval and eval.acceptedQty or 0,
                                isPeaceOffering = eval and eval.isPeaceOffering == true or false,
                                feeling = eval and eval.feeling or nil,
                                padV = padTbl.v,
                                reply = eval and eval.reply or nil,
                            }
                        end
                        out.cases = giftCases
                    elseif sid == "script_7_dt_standalone_autocomplete" then
                        local caps = sc.capabilities or { "core.social", "dt.trade", "dt.haggle", "dt.market_intel" }
                        local capSet = {}
                        for _, c in ipairs(caps) do capSet[string.lower(c)] = true end
                        local dtCtx = { channelMedium = sc.channel or "radio", capabilities = capSet, isTrader = true, isCompanion = false }
                        local forbid = { "head up", "check the", "watch the", "crouch", "stay by", "pile ", "wait by", "follow me", "guard ", "sit down", "scavenge", "loot " }
                        local leaks, prefixRes = {}, {}
                        for _, pr in ipairs(sc.leakProbes or {}) do
                            local items = Autocomplete.Suggest(pr, { limit = 6, capabilities = caps, context = dtCtx, channelMedium = sc.channel or "radio" })
                            for _, it in ipairs(items or {}) do
                                local txt = string.lower(tostring(it.replacement or it.label or ""))
                                if it.kind ~= "word" and it.kind ~= "autocorrect" then
                                    for _, fb in ipairs(forbid) do
                                        if string.find(txt, fb, 1, true) ~= nil then
                                            leaks[#leaks + 1] = { probe = pr, text = txt, kind = it.kind }
                                            break
                                        end
                                    end
                                end
                            end
                        end
                        for _, pp in ipairs(sc.prefixProbes or {}) do
                            local items = Autocomplete.Suggest(pp.prefix, { limit = 6, capabilities = caps, context = dtCtx, channelMedium = sc.channel or "radio" })
                            local labels = {}
                            for _, it in ipairs(items or {}) do
                                labels[#labels + 1] = string.lower(tostring(it.label or it.replacement or ""))
                            end
                            prefixRes[#prefixRes + 1] = { prefix = pp.prefix, labels = labels }
                        end
                        out.leaks = leaks
                        out.prefixResults = prefixRes
                    elseif sid == "script_8_compliance_and_introspection" then
                        local plan = Compiler.CompileFromText("loot all the items on the fridge then go home", rec, mockPlayer, {})
                        local cWill = Compiler.EvaluateCompliance(rec, plan, { padV = 30, approval = 40, inCombat = false, injured = false, seed = "c_will" })
                        local cGrud = Compiler.EvaluateCompliance(rec, plan, { padV = -35, approval = -20, inCombat = false, injured = false, seed = "c_grud" })
                        local cNeed = Compiler.EvaluateCompliance(rec, plan, { padV = -40, injured = true, exhausted = true, inCombat = false, seed = "c_need" })
                        local cDang = Compiler.EvaluateCompliance(rec, plan, { padV = -10, inCombat = true, inImmediateDanger = true, threatLevel = 0.9, seed = "c_dang" })
                        local activeRec = deepCopy(rec)
                        activeRec.runtime = {
                            activeActionPlan = {
                                status = "active", summary = "grab supplies from the fridge, then head home",
                                currentStepIndex = 1, steps = plan and plan.steps or {},
                            },
                        }
                        local pausedRec = deepCopy(rec)
                        pausedRec.runtime = {
                            activeActionPlan = {
                                status = "paused", pausedForCombat = true, pauseReason = "combat_interrupt",
                                currentStepIndex = 2, steps = plan and plan.steps or {},
                            },
                        }
                        local stalledRec = deepCopy(rec)
                        stalledRec.runtime = {
                            lastActionPlan = {
                                status = "stalled", stopReason = "movement_stalled",
                                currentStepIndex = 1, steps = plan and plan.steps or {},
                            },
                        }
                        local activeReply = (okTP and TP.ResolveGroundedFactReply) and TP.ResolveGroundedFactReply(
                            { action = "PLAN_STATUS", rawText = sc.activePrompt or "what are you doing?" },
                            { rec = activeRec, actor = activeRec }, nil, sc.activePrompt or "what are you doing?"
                        ) or nil
                        local pausedReply = (okTP and TP.ResolveGroundedFactReply) and TP.ResolveGroundedFactReply(
                            { action = "PLAN_STATUS", rawText = sc.stoppedPrompt or "why'd you stop?" },
                            { rec = pausedRec, actor = pausedRec }, nil, sc.stoppedPrompt or "why'd you stop?"
                        ) or nil
                        local stalledReply = (okTP and TP.ResolveGroundedFactReply) and TP.ResolveGroundedFactReply(
                            { action = "PLAN_STATUS", rawText = sc.stoppedPrompt or "why'd you stop?" },
                            { rec = stalledRec, actor = stalledRec }, nil, sc.stoppedPrompt or "why'd you stop?"
                        ) or nil
                        out.compliance = {
                            willing = cWill and cWill.outcome or nil,
                            grudging = cGrud and cGrud.outcome or nil,
                            need = cNeed and cNeed.outcome or nil,
                            danger = cDang and cDang.outcome or nil,
                        }
                        out.introspection = {
                            activeReply = activeReply,
                            pausedReply = pausedReply,
                            stalledReply = stalledReply,
                        }
                    elseif sid == "script_9_vad_panic_grief_defiance" then
                        local okAF, Scorer = pcall(require, "PsychopatzCore/ConvoEngine/NLU/AffectiveFallbackScorer")
                        local okFL, FeelingMod = pcall(require, "PsychopatzCore/Actors/PsychopatzFeeling")
                        local okNM, Norm = pcall(require, "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticNormalizer")
                        local sPanic = okAF and Scorer.Score(sc.panicText, okNM and Norm.Normalize(sc.panicText) or nil) or nil
                        local sGrief = okAF and Scorer.Score(sc.griefText, okNM and Norm.Normalize(sc.griefText) or nil) or nil
                        local sDefy = okAF and Scorer.Score(sc.defianceText, okNM and Norm.Normalize(sc.defianceText) or nil) or nil
                        local sBcast = okAF and Scorer.ScoreBroadcast(sc.broadcastDefianceText) or nil
                        local padPanic, padGrief, padDefy = nil, nil, nil
                        if okAF and okFL and type(Scorer.ApplyToPAD) == "function" then
                            local a1 = { id = "vad_p", name = "A1", personality = { bravery = 50, aggression = 50 } }
                            local a2 = { id = "vad_g", name = "A2", personality = { bravery = 50, aggression = 50 } }
                            local a3 = { id = "vad_d", name = "A3", personality = { bravery = 50, aggression = 50 } }
                            padPanic = Scorer.ApplyToPAD(sPanic, a1, "player:patz", { actorID = "vad_p" })
                            padGrief = Scorer.ApplyToPAD(sGrief, a2, "player:patz", { actorID = "vad_g" })
                            padDefy = Scorer.ApplyToPAD(sDefy, a3, "player:patz", { actorID = "vad_d" })
                        end
                        out.panic = sPanic
                        out.grief = sGrief
                        out.defiance = sDefy
                        out.broadcastDefiance = sBcast
                        out.padPanic = padPanic
                        out.padGrief = padGrief
                        out.padDefiance = padDefy
                    elseif sid == "script_10_causal_survival_and_world_coherence" then
                        local okAF, Scorer = pcall(require, "PsychopatzCore/ConvoEngine/NLU/AffectiveFallbackScorer")
                        local aWet = okAF and Scorer.MatchSurvivalAffordance("my clothes are soaked", nil, { allowQuestions = true }) or nil
                        local rWet = aWet and Scorer.ComposeCausalAdvice(aWet, { raining = true, cold = true }) or nil
                        local aGen = okAF and Scorer.MatchSurvivalAffordance("generator's sputtering", nil, { allowQuestions = true }) or nil
                        local rGen = aGen and Scorer.ComposeCausalAdvice(aGen, {}) or nil
                        local aCut = okAF and Scorer.MatchSurvivalAffordance("deep cut", nil, { allowQuestions = true }) or nil
                        local rCut = aCut and Scorer.ComposeCausalAdvice(aCut, {}) or nil
                        local aFridge = okAF and Scorer.MatchSurvivalAffordance("is the fridge food still good", nil, { allowQuestions = true }) or nil
                        local rFridge, cFridge = aFridge and Scorer.ComposeCausalAdvice(aFridge, { powerOn = false, day = 10 }) or nil, nil
                        local aWater = okAF and Scorer.MatchSurvivalAffordance("out of water", nil, { allowQuestions = true }) or nil
                        local rWater, cWater = aWater and Scorer.ComposeCausalAdvice(aWater, { waterOn = false, day = 10 }) or nil, nil
                        local pBar = Compiler.CompileFromText("barricade the windows", rec, mockPlayer, {})
                        local preBar = Compiler.EvaluatePreconditions(rec, pBar, nil, { inventory = { "Hammer" }, checkPreconditions = true })
                        local pRef = Compiler.CompileFromText("refuel the generator", rec, mockPlayer, {})
                        local preRef = Compiler.EvaluatePreconditions(rec, pRef, nil, { inventory = {}, checkPreconditions = true })
                        out.wet = { aff = aWet, reply = rWet }
                        out.gen = { aff = aGen, reply = rGen }
                        out.cut = { aff = aCut, reply = rCut }
                        out.fridgePowerOut = { aff = aFridge, reply = rFridge, coherence = cFridge }
                        out.waterOut = { aff = aWater, reply = rWater, coherence = cWater }
                        out.preBarricade = preBar
                        out.preRefuel = preRef
                    elseif sid == "script_11_dt_abstract_out_of_scope" then
                        local savedPNC = _G.PNC
                        _G.PNC = nil
                        local okPol, DTPolicy = pcall(require, "DTCommon/Conversation/DTCommon_TraderConvoPolicy")
                        local oosRows = {}
                        if okPol and type(DTPolicy) == "table" and type(DTPolicy.ResponseFor) == "function" then
                            for _, pr in ipairs(sc.probes or {}) do
                                local ir = SemanticParser.Parse(pr.text, {})
                                local resp = DTPolicy.ResponseFor("trader_abstract_1", ir, {
                                    actorID = "trader_abstract_1",
                                    traderRole = pr.role or "trader",
                                    conversationMode = pr.channel or "radio",
                                    voiceRegister = pr.voiceRegister,
                                    feelingFamily = pr.feelingFamily,
                                    rawText = pr.text,
                                    playerFirstName = "Patz",
                                    knowsListenerName = true,
                                    relationship = { approval = (pr.feelingFamily == "aversive") and -30 or 20 },
                                })
                                oosRows[#oosRows + 1] = {
                                    text = pr.text,
                                    channel = pr.channel or "radio",
                                    voiceRegister = pr.voiceRegister,
                                    feelingFamily = pr.feelingFamily,
                                    branch = resp and resp.branch or nil,
                                    poolID = resp and resp.poolID or nil,
                                    reply = resp and resp.text or nil,
                                }
                            end
                        end
                        _G.PNC = savedPNC
                        out.probes = oosRows
                    elseif sid == "script_12_b42_lexicons_and_compositional_realization" then
                        local okLR, LexReg = pcall(require, "PsychopatzCore/ConvoEngine/Social/LexiconRegistry")
                        local okMP, MP = pcall(require, "PsychopatzCore/ConvoEngine/MicroPlanner")
                        local b42Missing = {}
                        local checks = {
                            { "knox_world", "ekron" }, { "knox_world", "brandenburg" }, { "knox_world", "irvington" },
                            { "roles_and_relations", "knapping" }, { "roles_and_relations", "carving" },
                            { "roles_and_relations", "blacksmithing" }, { "roles_and_relations", "pottery" },
                            { "roles_and_relations", "masonry" }, { "roles_and_relations", "animal care" },
                            { "roles_and_relations", "glassmaking" },
                            { "medical_and_wounds", "laceration" }, { "medical_and_wounds", "deep wound" },
                            { "medical_and_wounds", "lodged bullet" }, { "medical_and_wounds", "burn" },
                            { "medical_and_wounds", "fracture" },
                        }
                        if okLR and type(LexReg.LookupToken) == "function" then
                            for _, ch in ipairs(checks) do
                                local hit = nil
                                if string.find(ch[2], " ", 1, true) and type(LexReg.MatchTokens) == "function" then
                                    local toks = {}
                                    for w in string.gmatch(ch[2], "%S+") do toks[#toks + 1] = w end
                                    hit = LexReg.MatchTokens(ch[1], toks, "EN", ch[2], { skipFuzzy = true })
                                else
                                    hit = LexReg.LookupToken(ch[1], ch[2], "EN")
                                end
                                if not hit then b42Missing[#b42Missing + 1] = ch[1] .. ":" .. ch[2] end
                            end
                        end
                        local rTerse = okMP and MP.AssembleReply({
                            body = "Spotted {lex.threat.walker|a_an} near {slot.echo_target}.",
                            openerKey = "opener.pad", closerKey = "closer.pad", echoTarget = "Ekron",
                        }, { actorID = "b42_t", voiceRegister = "tactical", verbosity = "terse", feelingFamily = "baseline" }, {}, { salt = "b42t" }) or nil
                        local rChatty = okMP and MP.AssembleReply({
                            body = "Spotted {lex.threat.walker|plural} near {slot.echo_target}.",
                            openerKey = "opener.pad", closerKey = "closer.pad", echoTarget = "Brandenburg",
                        }, { actorID = "b42_c", voiceRegister = "warm", verbosity = "chatty", feelingFamily = "positive" }, {}, { salt = "b42c" }) or nil
                        out.b42Missing = b42Missing
                        out.terse = rTerse
                        out.chatty = rChatty
                    end
                    results[#results + 1] = out
                end
                respond({ ok = true, results = results })
            end
        elseif cmd == "EVAL_FLOOR_INTERJECT" then
            local okF, Floor = pcall(require, "PsychopatzCore/ConvoEngine/ConversationFloor")
            if not (okF and type(Floor) == "table") then
                respond({ ok = false, error = "conversation_floor_unavailable" })
            else
                local groupID = tostring(req.groupID or "eval_floor")
                local participants = type(req.participants) == "table" and req.participants or {}
                local primaryTurn = type(req.primaryTurn) == "table" and req.primaryTurn or {}
                local pick = Floor.PickInterjection(groupID, participants, primaryTurn, req.opts or {})
                local line, vid = nil, nil
                if type(pick) == "table" and pick.kind and Dialogue and type(Dialogue.Select) == "function" then
                    local poolID = "actor.interject." .. tostring(pick.kind)
                    line, vid = Dialogue.Select(poolID, pick.context, pick.tokens, tostring(req.salt or "eval_floor"))
                end
                local chained = Floor.PickInterjection(groupID, participants, {
                    speakerID = pick and pick.actorID or primaryTurn.speakerID,
                    isInterjection = true,
                    heat = primaryTurn.heat,
                    intent = primaryTurn.intent,
                }, req.opts or {})
                respond({
                    ok = true,
                    pick = pick and {
                        actorID = pick.actorID,
                        kind = pick.kind,
                        defenseKind = pick.defenseKind,
                        disagreeDomain = pick.disagreeDomain,
                        disagreeReason = pick.disagreeReason,
                        targetKin = pick.tokens and pick.tokens["floor.target_kin"] or nil,
                        line = line,
                        variant = vid,
                    } or nil,
                    chainedBlocked = (chained == nil),
                })
            end
        elseif cmd == "EVAL_UTILITY_OUTCOMES" then
            local okDF, Flow = pcall(require, "PsychopatzCore/ConvoEngine/DialogueFlow")
            local okDT, Haggle = pcall(require, "DTCommon/DTCommon_HaggleService")
            if not (okDF and type(Flow) == "table") then
                respond({ ok = false, error = "dialogue_flow_unavailable" })
            else
                local act = string.upper(tostring(req.act or ""))
                local trials = math.max(1, math.min(200, tonumber(req.trials) or 40))
                local counts = {}
                local ctxIn = type(req.context) == "table" and req.context or {}
                local threatIn = type(req.threat) == "table" and req.threat or {}
                local baseSeed = tostring(req.seed or "eval_u")
                local lastDiag = nil
                for i = 1, trials do
                    local s = baseSeed .. ":" .. tostring(i)
                    local picked, diag = nil, nil
                    if act == "RECRUIT" then
                        picked, diag = Flow.ResolveRecruitOutcome(ctxIn, s)
                    elseif act == "HAGGLE" then
                        if req.useDTService == true and okDT and type(Haggle) == "table" and type(Haggle.ResolveEmergentOutcome) == "function" then
                            local spec = {}
                            for k, v in pairs(ctxIn) do spec[k] = v end
                            spec.seed = s
                            picked, diag = Haggle.ResolveEmergentOutcome(spec)
                        else
                            picked, diag = Flow.ResolveHaggleOutcome(ctxIn, s)
                        end
                    elseif act == "TACTICAL_ASSESS" then
                        picked, diag = Flow.ResolveTacticalAssessOutcome(ctxIn, threatIn, s)
                    elseif act == "SHARE" or act == "FAVOR" then
                        picked, diag = Flow.ResolveShareFavorOutcome(ctxIn, s)
                    elseif act == "DISCLOSURE" then
                        picked, diag = Flow.ResolveDisclosureOutcome(ctxIn, s)
                    end
                    local key = tostring((type(picked) == "table" and picked.id) or picked or "nil")
                    counts[key] = (counts[key] or 0) + 1
                    lastDiag = diag
                end
                respond({ ok = true, act = act, trials = trials, counts = counts, sampleDiag = lastDiag })
            end
        elseif cmd == "INJECT_BROADCAST" then
            local Digest = PsychopatzCore and PsychopatzCore.BroadcastDigest or nil
            if not Digest then
                local okBD, bd = pcall(require, "PsychopatzCore/WorldKnowledge/PsychopatzBroadcastDigest")
                Digest = (okBD and type(bd) == "table") and bd or nil
            end
            if not Digest or type(Digest.Ingest) ~= "function" then
                respond({ ok = false, error = "broadcast_digest_unavailable" })
            else
                local channel = tostring(req.channel or "Triple-N")
                local rawLine = tostring(req.line or "")
                local nowH = tonumber(req.worldAgeHours or (state.world and state.world.worldAgeHours)) or 48
                local info = Digest.Ingest(nil, "", 0, 0, 0, rawLine, nil, {
                    channelName = channel,
                    frequency = tonumber(req.frequency),
                    isTV = req.isTV,
                    isEmergency = req.isEmergency,
                    worldAgeHours = nowH,
                    immediate = (req.immediate ~= false),
                })
                local exposedList = {}
                if type(req.exposedNpcIds) == "table" then
                    for i = 1, #req.exposedNpcIds do
                        exposedList[#exposedList + 1] = tostring(req.exposedNpcIds[i])
                    end
                elseif req.applyToActive ~= false and req.npcId and state.npcs[req.npcId] then
                    exposedList[1] = tostring(req.npcId)
                end
                local reactions = {}
                local FeelingMod = PsychopatzCore and PsychopatzCore.Feeling or nil
                for i = 1, #exposedList do
                    local tid = exposedList[i]
                    local targetNpc = state.npcs and state.npcs[tid] or nil
                    if targetNpc and info and info.isStatic ~= true then
                        local _, bKey = primaryBond(targetNpc)
                        local react = Digest.ApplyListeningReaction(targetNpc, info, {
                            actorID = targetNpc.id,
                            targetKey = bKey or "*",
                            worldAgeHours = nowH,
                            force = req.force == true,
                        })
                        local resolved = (FeelingMod and type(FeelingMod.Resolve) == "function")
                            and FeelingMod.Resolve(targetNpc, { actor = targetNpc, actorID = targetNpc.id, targetKey = bKey, worldAgeHours = nowH })
                            or nil
                        reactions[tid] = {
                            actorID = targetNpc.id,
                            factID = react and react.factID or (info and info.factID),
                            provenance = react and react.provenance or "radio",
                            dV = react and react.dV or 0,
                            dA = react and react.dA or 0,
                            dD = react and react.dD or 0,
                            hintFeeling = react and react.hintFeeling or nil,
                            feeling = resolved and resolved.feeling or nil,
                            feelingFamily = resolved and resolved.feelingFamily or nil,
                            pad = resolved and resolved.pad or (react and react.pad),
                        }
                    end
                end
                local activeNpc = req.npcId and state.npcs and state.npcs[req.npcId] or nil
                local WKG = PsychopatzCore and PsychopatzCore.WorldKnowledge or nil
                local fact = (WKG and info and info.factID and type(WKG.Peek) == "function") and WKG.Peek(info.factID) or (info and info.fact) or nil
                respond({
                    ok = true,
                    digest = info and {
                        channel = info.channel,
                        show = info.show,
                        theme = info.theme,
                        place = info.place,
                        claim = info.claim,
                        excerpt = info.excerpt,
                        valence = info.valence,
                        emotion = info.emotion,
                        factID = info.factID,
                        isStatic = info.isStatic == true,
                        usedFallbackScorer = info.usedFallbackScorer == true,
                    } or nil,
                    fact = fact and {
                        factID = fact.factID,
                        kind = fact.kind,
                        ttlHours = fact.ttlHours,
                        payload = fact.payload,
                    } or nil,
                    reactions = reactions,
                    npc = activeNpc and compactNPCState(activeNpc) or nil,
                })
            end
        elseif cmd == "EVAL_E7A_PRIMITIVES" then
            local okPr, Promises = pcall(require, "PsychopatzCore/Actors/PsychopatzSocialPromises")
            local okHk, Hooks = pcall(require, "PsychopatzCore/ConvoEngine/PsychopatzConvoHooks")
            local okFl, FeelingMod = pcall(require, "PsychopatzCore/Actors/PsychopatzFeeling")
            local okSM, SessMem = pcall(require, "PsychopatzCore/ConvoEngine/ConvoSessionMemory")
            local okCF, Floor = pcall(require, "PsychopatzCore/ConvoEngine/ConversationFloor")
            local okAB, Circle = pcall(require, "PsychopatzCore/ConvoEngine/AmbientCircleRunner")
            local okAP, Pers = pcall(require, "PsychopatzCore/Actors/PsychopatzActorPersonality")
            local okBD, Digest = pcall(require, "PsychopatzCore/WorldKnowledge/PsychopatzBroadcastDigest")
            local okSt, StoreMgr = pcall(require, "PsychopatzCore/Storage/PsychopatzStoreManager")
            pcall(require, "PsychopatzCore/ConvoEngine/ConvoRuntimeReset")
            local tp = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.TurnPipeline or nil

            local pKey = "player:patz"
            local nowH = 60.0

            -- 1. Micro-favor promise offer (48h TTL, max 1/pair) + fulfillment (PAD + standing bonus).
            local favorActor = {
                id = "e7a_favor_npc", actorID = "e7a_favor_npc", name = "Nora Vance", role = "survivor",
                traits = { "Smoker" },
                personality = { compassion = 75, sociability = 70, forgiveness = 65, bravery = 55, materialism = 35, aggression = 25, loyalty = 75 },
                social = { relationships = { [pKey] = { approval = 10, respect = 5, familiarity = 25, hostilityCount = 0 } } },
            }
            local padBefore = FeelingMod.Resolve(favorActor, { actor = favorActor, actorID = favorActor.id, targetKey = pKey, worldAgeHours = nowH })
            local pr1 = Promises.OfferMicroFavor(favorActor, pKey, "trust", { nowHours = nowH })
            local pr2, pr2Err = Promises.OfferMicroFavor(favorActor, pKey, "trust", { nowHours = nowH + 1 })
            local okFul, fulRes = Promises.FulfillPromise(favorActor, pKey, { nowHours = nowH + 2 })
            local padAfter = FeelingMod.Resolve(favorActor, { actor = favorActor, actorID = favorActor.id, targetKey = pKey, worldAgeHours = nowH + 2 })

            -- 2. Cross-NPC alias contradiction (`lie_caught` across <= 4 direct peers).
            local peerA = {
                id = "e7a_peer_a", actorID = "e7a_peer_a", name = "Dale Mercer",
                social = { relationships = { e7a_peer_b = { approval = 50 }, [pKey] = { approval = 15, respect = 10 } } },
            }
            local peerB = {
                id = "e7a_peer_b", actorID = "e7a_peer_b", name = "Carla Vance",
                social = { relationships = { e7a_peer_a = { approval = 50 }, [pKey] = { approval = 15, respect = 10 } } },
            }
            local roster = { e7a_peer_a = peerA, e7a_peer_b = peerB }
            Promises.RecordPlayerClaim(peerA, pKey, "Patz", false, nowH)
            local postAlias = tp.PostDecision("Call me Marcus", { intent = "INTRODUCE", speechAct = "INTRODUCE", rawText = "Call me Marcus" },
                { branch = "IDENTITY_CLAIM_RECEIVED" }, nil,
                { actor = peerB, actorID = peerB.id, playerKey = pKey, targetKey = pKey, roster = roster, worldAgeHours = nowH + 1, tokens = {} },
                "Nice to meet you.")
            local aliasGist = SessMem.GetGist(peerB.id, pKey)
            local aliasPad = FeelingMod.Resolve(peerB, { actor = peerB, actorID = peerB.id, targetKey = pKey, worldAgeHours = nowH + 1 })

            -- 3. Voice-conditioned ConvoHooks (`social.hook.*`) + RepeatHistory retirement after ack.
            local warmNpc = {
                id = "e7a_hook_warm", actorID = "e7a_hook_warm", name = "Elena", role = "medic",
                personality = { compassion = 90, sociability = 85, bravery = 55, aggression = 15 },
                social = {
                    relationships = { [pKey] = { approval = 40, respect = 30, familiarity = 50 } },
                    memoryBank = { { kind = "saved", label = "pulling you out of that alley", recordedAt = nowH - 2 } },
                },
            }
            local gruffNpc = {
                id = "e7a_hook_gruff", actorID = "e7a_hook_gruff", name = "Vince", role = "guard",
                personality = { compassion = 18, sociability = 22, bravery = 80, aggression = 82 },
                social = {
                    relationships = { [pKey] = { approval = 0, respect = 10, familiarity = 25 } },
                    memoryBank = { { kind = "saved", label = "pulling you out of that alley", recordedAt = nowH - 2 } },
                },
            }
            local hookCtxWarm = { actor = warmNpc, actorID = warmNpc.id, characterUUID = pKey, playerKey = pKey, worldAgeHours = nowH }
            local hookCtxGruff = { actor = gruffNpc, actorID = gruffNpc.id, characterUUID = pKey, playerKey = pKey, worldAgeHours = nowH }
            local warmList = Hooks.Select(warmNpc, hookCtxWarm, { playerKey = pKey })
            local gruffList = Hooks.Select(gruffNpc, hookCtxGruff, { playerKey = pKey })
            local hookWarm = warmList and warmList[1] or nil
            local hookGruff = gruffList and gruffList[1] or nil
            local ackOk = hookWarm and Hooks.Acknowledge(hookWarm, hookCtxWarm) or false
            local afterList = Hooks.Select(warmNpc, hookCtxWarm, { playerKey = pKey })
            local hookAfterAck = afterList and afterList[1] or nil

            -- 4. DialogueStories.ApplyEffects PAD + Gist sync.
            local storyActor = {
                id = "e7a_story_npc", actorID = "e7a_story_npc", name = "Martha",
                personality = { compassion = 75, sociability = 65, forgiveness = 60, bravery = 55, aggression = 30 },
                social = { relationships = { [pKey] = { approval = 0, respect = 0, familiarity = 20 } } },
            }
            local sp0 = FeelingMod.Resolve(storyActor, { actor = storyActor, actorID = storyActor.id, targetKey = pKey, worldAgeHours = nowH })
            local storySink = function(_aid, _tk, eff)
                local r = storyActor.social.relationships[pKey]
                r.approval = (tonumber(r.approval) or 0) + (tonumber(eff.approval) or 0)
                r.respect = (tonumber(r.respect) or 0) + (tonumber(eff.respect) or 0)
                return true
            end
            Stories.ApplyEffects(storyActor.id, pKey, { approval = 15, respect = 10 }, {
                actor = storyActor, effectSink = storySink, worldAgeHours = nowH, storyID = "eval_e7a_pos",
            })
            local spPos = FeelingMod.Resolve(storyActor, { actor = storyActor, actorID = storyActor.id, targetKey = pKey, worldAgeHours = nowH })
            local sgPos = SessMem.GetGist(storyActor.id, pKey)
            Stories.ApplyEffects(storyActor.id, pKey, { approval = -25, respect = -15 }, {
                actor = storyActor, effectSink = storySink, worldAgeHours = nowH + 0.5, storyID = "eval_e7a_neg",
            })
            local spNeg = FeelingMod.Resolve(storyActor, { actor = storyActor, actorID = storyActor.id, targetKey = pKey, worldAgeHours = nowH + 0.5 })
            local sgNeg = SessMem.GetGist(storyActor.id, pKey)

            -- 5. StoreManager unmount reset proof (all 6 runtime caches cleared).
            Floor.RecordTurn("e7a_grp", { speakerID = "e7a_peer_a", speakerName = "Dale", intent = "GREET" })
            Circle.OpenCircle({ participants = { peerA, peerB }, context = { worldFacts = { { subjectLabel = "Louisville bridge", provenance = "radio" } } }, nowSec = 100 })
            Pers.Resolve(favorActor)
            Digest.Ingest(nil, "", 0, 0, 0, "Reports indicate roadblocks near Rosewood.", nil, { channelName = "Triple-N", worldAgeHours = nowH, immediate = false })
            local hadBeforeUnmount = {
                padCount = #(FeelingMod._padOrder or {}),
                gistCount = SessMem.CountGists(),
                floorCount = Floor.Count and Floor.Count() or 0,
                banterCooldowns = Circle._pairCooldowns and Circle._pairCooldowns:Count() or 0,
                persCache = Pers._cacheRing and Pers._cacheRing:Count() or 0,
                digestBuffers = Digest._channelBuffers and Digest._channelBuffers:Count() or 0,
            }
            StoreMgr.unmountWorld()
            local afterUnmount = {
                padCount = #(FeelingMod._padOrder or {}),
                gistCount = SessMem.CountGists(),
                floorCount = Floor.Count and Floor.Count() or 0,
                banterCooldowns = Circle._pairCooldowns and Circle._pairCooldowns:Count() or 0,
                persCache = Pers._cacheRing and Pers._cacheRing:Count() or 0,
                digestBuffers = Digest._channelBuffers and Digest._channelBuffers:Count() or 0,
                digestReacted = Digest._reactedActors and Digest._reactedActors:Count() or 0,
            }

            respond({
                ok = true,
                primitives = {
                    promise = {
                        created = pr1 ~= nil,
                        ttlHours = pr1 and pr1.ttlHours or nil,
                        itemTag = pr1 and pr1.itemTag or nil,
                        secondBlocked = (pr2 == nil and pr2Err == "active_promise_exists"),
                        fulfilled = okFul == true,
                        approvalAfter = favorActor.social.relationships[pKey].approval,
                        padVBefore = padBefore and padBefore.pad and padBefore.pad.v or 0,
                        padVAfter = padAfter and padAfter.pad and padAfter.pad.v or 0,
                    },
                    alias = {
                        contradicted = type(postAlias and postAlias.aliasContradiction) == "table" and postAlias.aliasContradiction.contradicted == true,
                        reply = postAlias and postAlias.reply or nil,
                        gistOffense = aliasGist and aliasGist.unresolvedOffense or nil,
                        padV = aliasPad and aliasPad.pad and aliasPad.pad.v or 0,
                    },
                    hooks = {
                        warmLine = hookWarm and hookWarm.line or nil,
                        warmPool = hookWarm and hookWarm.poolID or nil,
                        gruffLine = hookGruff and hookGruff.line or nil,
                        gruffPool = hookGruff and hookGruff.poolID or nil,
                        ackOk = ackOk == true,
                        retiredAfterAck = (hookAfterAck == nil or hookAfterAck.id ~= (hookWarm and hookWarm.id)),
                    },
                    storySync = {
                        padV0 = sp0 and sp0.pad and sp0.pad.v or 0,
                        padVPos = spPos and spPos.pad and spPos.pad.v or 0,
                        padVNeg = spNeg and spNeg.pad and spNeg.pad.v or 0,
                        posGoodTag = sgPos and sgPos.lastGoodTurnTag or nil,
                        negTension = sgNeg and sgNeg.tension or 0,
                        negTone = sgNeg and sgNeg.lastTone or nil,
                    },
                    unmount = {
                        before = hadBeforeUnmount,
                        after = afterUnmount,
                    },
                },
            })
        elseif cmd == "SAY" then
            local npc = req.npcId and state.npcs[req.npcId] or nil
            if not npc then
                respond({ ok = false, error = "npc_not_found" })
            else
                local opts = {
                    poolID = req.poolID,
                    overrides = req.overrides,
                    auditContext = req.auditContext == true,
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
