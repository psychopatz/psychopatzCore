-- Story selection, provenance/appraisal resolution, and overheard fact persistence
-- for PsychopatzCore.ConvoEngine.AmbientCircleRunner (<= 210 LOC).
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next()).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local DialogueStories = require "PsychopatzCore/ConvoEngine/DialogueStories"
local DialogueFlow = require "PsychopatzCore/ConvoEngine/DialogueFlow"
local Atmosphere = require "PsychopatzCore/ConvoEngine/PsychopatzConvoAtmosphere"
local Personality = require "PsychopatzCore/Actors/PsychopatzActorPersonality"

local M = {}

local KNOWN_QUIRKS = {
    smoker = true,
    teetotaler = true,
    bookworm = true,
    coffee_lover = true,
}

local function normLower(v)
    if type(v) ~= "string" then return "" end
    local s = string.lower(v)
    s = string.gsub(s, "^%s+", "")
    return (string.gsub(s, "%s+$", ""))
end

local function extractID(actor)
    if type(actor) ~= "table" then return tostring(actor or "") end
    return tostring(actor.actorID or actor.actorId or actor.id or "")
end

local function normalizeProvenance(raw)
    local p = normLower(tostring(raw or ""))
    if p == "witnessed" or p == "experienced" then return "witnessed" end
    if p == "radio" then return "radio" end
    return "rumor"
end

local function resolveWorldFactCandidate(ctx)
    if type(ctx.worldFacts) == "table" and #ctx.worldFacts > 0 then
        return ctx.worldFacts[1]
    end
    local wkg = PsychopatzCore and PsychopatzCore.WorldKnowledge or nil
    if wkg and wkg.Ledger and type(wkg.Ledger.PeekRecent) == "function" then
        local recent = wkg.Ledger.PeekRecent(wkg.LedgerState, 1, { now = tonumber(ctx.worldAgeHours) })
        local f = recent and recent[1] or nil
        if type(f) == "table" then
            local p = type(f.payload) == "table" and f.payload or {}
            return {
                factID = f.factID,
                subjectLabel = p.claim or p.subjectLabel or f.kind,
                locationLabel = p.place or p.locationLabel
                    or (type(f.location) == "table" and f.location.name) or "down the road",
                timeLabel = p.timeLabel or "earlier",
                channel = p.channel,
                claim = p.claim or p.excerpt,
                provenance = f.provenance,
            }
        end
    end
    return nil
end

local function resolveBeliefAppraisal(responder, provenance, seed)
    if not DialogueFlow or type(DialogueFlow.ResolveUtilityOutcome) ~= "function" then
        return (provenance == "witnessed") and "BELIEVE" or "SKEPTICAL"
    end
    local provBonus = (provenance == "witnessed") and 34 or ((provenance == "radio") and 16 or 0)
    local picked = DialogueFlow.ResolveUtilityOutcome({
        { id = "BELIEVE", baseWeight = 20 + provBonus, axes = { sociability = 0.35, compassion = 0.25 } },
        { id = "SKEPTICAL", baseWeight = 24 - (provBonus * 0.4), axes = { loyalty = 0.20, sociability = -0.20 } },
        { id = "DISMISS", baseWeight = 4 - (provBonus * 0.5), axes = { aggression = 0.35, sociability = -0.45 } },
    }, { actor = responder }, seed)
    return (type(picked) == "table" and picked.id) or "BELIEVE"
end

function M.Attach(Runner, PROVIDERS)
    -- Unified story priority:
    --   1. Domain-registered story providers (PC_Registry, priority_desc)
    --   2. Quirk reveal (overheard social.quirk discovery)
    --   3. World-news rumor (WorldKnowledge + provenance + DialogueFlow appraisal)
    --   4. Personality tell (high compassion / low sociability)
    --   5. Weather / camp / world-era downtime fallback
    function Runner.SelectStory(participants, ctx)
        ctx = type(ctx) == "table" and ctx or {}
        local pA = type(participants) == "table" and participants[1] or nil
        local pB = type(participants) == "table" and participants[2] or nil
        local actorA = pA and (pA.actor or pA) or {}
        local actorB = pB and (pB.actor or pB) or {}
        local idA, idB = extractID(actorA), extractID(actorB)

        if ctx.skipProviders ~= true then
            local list = PROVIDERS:List()
            for i = 1, #list do
                local prov = list[i]
                local ok, res = PC_Util.safeBoundary("AmbientCircle.Provider:" .. prov.id, prov.select, participants, ctx)
                if ok and type(res) == "table" and type(res.storyID) == "string" and res.storyID ~= ""
                    and DialogueStories.Get(res.storyID) ~= nil
                then
                    res.providerID = prov.id
                    return res
                end
            end
        end

        local quirkA = normLower(tostring(ctx.quirkA or actorA.quirk or (actorA.ca and actorA.ca.quirk) or ""))
        if quirkA ~= "" and KNOWN_QUIRKS[quirkA] == true and DialogueStories.Get("core.ambient.quirk_reveal") then
            return {
                storyID = "core.ambient.quirk_reveal",
                kind = "quirk_reveal",
                topic = "quirk_" .. quirkA,
                maxTurns = 2,
                context = { banterQuirk = quirkA },
                overheardFacts = {
                    { subjectActorID = idA, facts = { ["social.quirk"] = { value = quirkA, status = "suspected" } } },
                },
            }
        end

        local fact = resolveWorldFactCandidate(ctx)
        if type(fact) == "table" and DialogueStories.Get("core.ambient.world_rumor") then
            local provenance = normalizeProvenance(fact.provenance or (fact.channel and "radio" or "rumor"))
            local seed = tostring(ctx.seed or (idA .. ":" .. idB .. ":" .. tostring(ctx.nowSec or 0)))
            local appraisal = ctx.appraisal or resolveBeliefAppraisal(actorB, provenance, seed)
            return {
                storyID = "core.ambient.world_rumor",
                kind = "world_news",
                topic = "world_rumor",
                provenance = provenance,
                appraisal = appraisal,
                maxTurns = 2,
                context = { provenance = provenance, appraisal = appraisal },
                tokens = {
                    ["slot.subject"] = tostring(fact.subjectLabel or fact.topic or "trouble"),
                    ["slot.location"] = tostring(fact.locationLabel or "down the road"),
                    ["slot.time"] = tostring(fact.timeLabel or "earlier"),
                    ["slot.channel"] = fact.channel and tostring(fact.channel) or "the radio",
                    ["slot.claim"] = tostring(fact.claim or fact.subjectLabel or "trouble on the roads"),
                },
            }
        end

        local profA = Personality.Resolve(actorA)
        local axesA = profA and profA.axes or {}
        if DialogueStories.Get("core.ambient.personality_tell") then
            if (tonumber(axesA.compassion) or 50) >= 65 then
                return {
                    storyID = "core.ambient.personality_tell",
                    kind = "personality_tell",
                    topic = "personality_compassion",
                    maxTurns = 2,
                    context = { personalityTell = "compassion_high" },
                    overheardFacts = {
                        { subjectActorID = idA, facts = { ["personality.compassion"] = { value = "high", status = "suspected" } } },
                    },
                }
            elseif (tonumber(axesA.sociability) or 50) <= 35 then
                return {
                    storyID = "core.ambient.personality_tell",
                    kind = "personality_tell",
                    topic = "personality_guarded",
                    maxTurns = 2,
                    context = { personalityTell = "sociability_low" },
                    overheardFacts = {
                        { subjectActorID = idA, facts = { ["personality.sociability"] = { value = "low", status = "suspected" } } },
                    },
                }
            end
        end

        local era = Atmosphere and Atmosphere.ClassifyWorldEra(ctx) or "grid_collapse"
        local env = type(ctx.env) == "table" and ctx.env or {}
        return {
            storyID = "core.ambient.downtime_weather",
            kind = "world_era",
            topic = "downtime_weather",
            maxTurns = 2,
            context = {
                worldEra = era,
                raining = (ctx.raining == true or env.raining == true),
                cold = (ctx.cold == true or env.cold == true or env.snowing == true),
            },
        }
    end

    function Runner.RecordOverheardFacts(player, overheardFacts)
        if type(overheardFacts) ~= "table" or #overheardFacts == 0 then return 0 end
        local server = PsychopatzCore and PsychopatzCore.ActorKnowledgeServer or nil
        if not server or type(server.RecordThirdPartyFacts) ~= "function" then return 0 end
        local recorded = 0
        for i = 1, #overheardFacts do
            local entry = overheardFacts[i]
            if type(entry) == "table" and entry.subjectActorID and type(entry.facts) == "table" then
                if server.RecordThirdPartyFacts(player, entry.subjectActorID, entry.facts, nil, { sourceType = "overheard" }) then
                    recorded = recorded + 1
                end
            end
        end
        return recorded
    end
end

return M
