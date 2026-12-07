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

local function createDefaultCatalog()
    local catalog = { POOLS = {} }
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
    function catalog.Select(poolID, ctx)
        local pool = catalog.POOLS[tostring(poolID or "")]
        if type(pool) ~= "table" or type(pool.variants) ~= "table" or #pool.variants == 0 then
            return nil
        end
        ctx = type(ctx) == "table" and ctx or {}
        local wantedTopic = ctx.topic and tostring(ctx.topic) or nil
        local fallbackVar = nil
        for _, v in ipairs(pool.variants) do
            if type(v) == "table" then
                local cond = type(v.when) == "table" and v.when or nil
                if wantedTopic and cond and tostring(cond.topic or "") == wantedTopic then
                    return v
                end
                if not cond and not fallbackVar then
                    fallbackVar = v
                end
            end
        end
        return fallbackVar or pool.variants[1]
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
