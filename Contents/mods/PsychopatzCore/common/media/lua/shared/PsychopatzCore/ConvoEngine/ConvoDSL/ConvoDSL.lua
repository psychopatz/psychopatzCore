-- ConvoEngine: hand-written
-- Public facade for PsychopatzCore's shared runtime .convo DSL engine.
-- Serves ProjectHoomans, DynamicTrading, and any activated mod that ships
-- media/translation/<LANG>/ConvoBlocks/ packs.
-- Kahlua2 / Lua 5.1 safe.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Schema = require "PsychopatzCore/ConvoEngine/ConvoDSL/ConvoDSL_Schema"
local Parser = require "PsychopatzCore/ConvoEngine/ConvoDSL/ConvoDSL_Parser"
local StoryCompiler = require "PsychopatzCore/ConvoEngine/ConvoDSL/ConvoDSL_StoryCompiler"
local Loader = require "PsychopatzCore/ConvoEngine/ConvoDSL/ConvoDSL_Loader"
local OfferRealizer = require "PsychopatzCore/ConvoEngine/OfferRealizer"
local FlowRegistry = require "PsychopatzCore/ConvoEngine/FlowRegistry"
local ConvoSession = require "PsychopatzCore/ConvoEngine/ConvoSession"
local PacingQueue = require "PsychopatzCore/ConvoEngine/PacingQueue"
local SpeechTransport = require "PsychopatzCore/ConvoEngine/SpeechTransport"
local EpistemicReference = require "PsychopatzCore/ConvoEngine/EpistemicReference"
local ConversationDirector = require "PsychopatzCore/ConvoEngine/ConversationDirector"

local ConvoDSL = PsychopatzCore.ConvoEngine.ConvoDSL or {}
PsychopatzCore.ConvoEngine.ConvoDSL = ConvoDSL

ConvoDSL.VERSION = 4
ConvoDSL.Schema = Schema
ConvoDSL.Parser = Parser
ConvoDSL.StoryCompiler = StoryCompiler
ConvoDSL.StoryMetadata = StoryCompiler.Metadata
ConvoDSL.Loader = Loader
ConvoDSL.OfferRealizer = OfferRealizer
ConvoDSL.FlowRegistry = FlowRegistry
ConvoDSL.Session = ConvoSession
ConvoDSL.PacingQueue = PacingQueue
ConvoDSL.SpeechTransport = SpeechTransport
ConvoDSL.EpistemicReference = EpistemicReference
ConvoDSL.ConversationDirector = ConversationDirector
ConvoDSL.BASE_ROOT = Loader.BASE_ROOT
ConvoDSL.PACK_SUBDIR = Loader.PACK_SUBDIR

local function hashPickKey(text)
    local h = 5381
    local s = tostring(text or "")
    for i = 1, #s do
        h = (h * 33 + string.byte(s, i)) % 2147483647
    end
    return h
end

local function matchPredicateValue(actual, expected)
    if type(expected) == "table" then
        for i = 1, #expected do
            if matchPredicateValue(actual, expected[i]) then
                return true
            end
        end
        return false
    end
    if type(expected) == "boolean" then
        return (actual == true) == expected
    end
    if type(expected) == "number" then
        return tonumber(actual) == expected
    end
    if actual == nil then
        return false
    end
    return tostring(actual) == tostring(expected)
end

local function matchWhenConditions(cond, ctx)
    if type(cond) ~= "table" then
        return true, 0
    end
    local specificity = 0
    for key, expected in pairs(cond) do
        if not matchPredicateValue(ctx[key], expected) then
            return false, 0
        end
        specificity = specificity + 1
    end
    return true, specificity
end

local function createDefaultCatalog()
    local catalog = { POOLS = {}, LAST_VARIANTS = {} }
    function catalog.GetRaw(poolID)
        return catalog.POOLS[tostring(poolID or "")]
    end
    function catalog.Get(poolID)
        return catalog.POOLS[tostring(poolID or "")]
    end
    function catalog.Register(poolID, pool)
        poolID = tostring(poolID or "")
        if poolID == "" or type(pool) ~= "table" then return false end
        catalog.POOLS[poolID] = pool
        return true
    end
    function catalog.Select(poolID, ctx, salt)
        local key = tostring(poolID or "")
        local pool = catalog.POOLS[key]
        if type(pool) ~= "table" or type(pool.variants) ~= "table" or #pool.variants == 0 then
            return nil, "response_pool_unavailable"
        end
        ctx = type(ctx) == "table" and ctx or {}
        local variants = pool.variants
        local bestScore = nil
        local candidates = {}
        for i = 1, #variants do
            local v = variants[i]
            if type(v) == "table" then
                local matched, specificity = matchWhenConditions(v.when, ctx)
                if matched then
                    local score = (tonumber(v.priority) or 0) * 100 + specificity
                    if bestScore == nil or score > bestScore then
                        bestScore = score
                        candidates = { i }
                    elseif score == bestScore then
                        candidates[#candidates + 1] = i
                    end
                end
            end
        end
        if #candidates == 0 then
            return nil, "response_variant_unavailable"
        end
        local selectionKey = key .. ":" .. tostring(ctx.npcID or "")
        local pos = (hashPickKey(tostring(salt or "") .. ":" .. selectionKey) % #candidates) + 1
        local pickedIdx = candidates[pos]
        local prevIdx = catalog.LAST_VARIANTS[selectionKey]
        if #candidates > 1 and prevIdx == pickedIdx then
            pos = (pos % #candidates) + 1
            pickedIdx = candidates[pos]
        end
        catalog.LAST_VARIANTS[selectionKey] = pickedIdx
        return variants[pickedIdx], pickedIdx
    end
    function catalog.ResetSelections()
        catalog.LAST_VARIANTS = {}
        return true
    end
    return catalog
end

function ConvoDSL.BindTargets(targets)
    Loader.BindTargets(targets)
    OfferRealizer.BindStores(targets)
    if type(targets) == "table" and type(targets.Catalog) == "table" then
        PsychopatzCore.ConvoEngine.ResponseCatalog = targets.Catalog
    end
end

if type(PsychopatzCore.ConvoEngine.ResponseCatalog) ~= "table" then
    local defaultCatalog = createDefaultCatalog()
    PsychopatzCore.ConvoEngine.ResponseCatalog = defaultCatalog
    ConvoDSL.BindTargets({
        Catalog = defaultCatalog,
        FlowRegistry = FlowRegistry,
        OfferBlueprints = {},
        GeneratedOffers = {},
        GeneratedOfferUses = {},
    })
end
Loader.RegisterModSource("PsychopatzCore")

function ConvoDSL.RegisterFields(fields)
    return Schema.RegisterFields(fields)
end

function ConvoDSL.RegisterAliases(aliases)
    return Schema.RegisterAliases(aliases)
end

function ConvoDSL.RegisterCapabilities(caps)
    return StoryCompiler.RegisterCapabilities(caps)
end

function ConvoDSL.NewStream(sourcePath, defaultLang)
    return Parser.NewStream(sourcePath, defaultLang)
end

function ConvoDSL.ParseText(text, sourcePath, defaultLang)
    return Parser.ParseText(text, sourcePath, defaultLang)
end

function ConvoDSL.ApplyScripts(scripts, langOverride)
    return Loader.ApplyScripts(scripts, langOverride)
end

function ConvoDSL.RegisterModSource(modID, packSubdir)
    return Loader.RegisterModSource(modID, packSubdir)
end

function ConvoDSL.ActiveLanguage()
    return Loader.ActiveLanguage()
end

function ConvoDSL.LoadLanguage(language, opts)
    return Loader.LoadLanguage(language, opts)
end

function ConvoDSL.EnsureActiveLanguage()
    return Loader.EnsureActiveLanguage()
end

function ConvoDSL.EnsurePoolLoaded(poolID)
    return Loader.EnsurePoolLoaded(poolID)
end

function ConvoDSL.StepStream(maxFiles, budgetMs)
    return Loader.StepStream(maxFiles, budgetMs)
end

function ConvoDSL.FlushStream()
    return Loader.FlushStream()
end

function ConvoDSL.PendingCount()
    return Loader.PendingCount()
end

function ConvoDSL.Reload(language, opts)
    return Loader.Reload(language, opts)
end

function ConvoDSL.GetDiagnostics()
    return Loader.Diagnostics
end

function ConvoDSL.GetStory(storyID)
    return StoryCompiler.GetStory(storyID)
end

function ConvoDSL.ResolveReaction(storyID, nodeID, context, opts)
    return StoryCompiler.ResolveReaction(storyID, nodeID, context, opts)
end

function ConvoDSL.ApplyReactionEffects(actorID, targetKey, reaction, opts)
    return StoryCompiler.ApplyReactionEffects(actorID, targetKey, reaction, opts)
end

function ConvoDSL.ProjectPersonalityContext(personality, outCtx)
    return Schema.ProjectPersonalityContext(personality, outCtx)
end

return ConvoDSL
