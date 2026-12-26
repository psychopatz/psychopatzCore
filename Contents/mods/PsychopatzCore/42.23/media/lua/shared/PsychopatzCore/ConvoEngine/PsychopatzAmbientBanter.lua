-- Overheard NPC-to-NPC Ambient Banter & Passive Hearsay Discovery Primitive.
-- Shared by PsychopatzCore, ProjectHoomans, and DynamicTrading (DT_STANDALONE + DT_EXPANDED).
--
-- Performance & Data-Footprint Contract:
--   * Strictly cooldown-gated per pair (DEFAULT_COOLDOWN_SECONDS = 150s) with a
--     bounded 64-pair RAM table (0 bytes persisted, 0 OnTick scans).
--   * Overhearing a quirk/personality banter beat passively records `suspected`
--     hearsay via existing ActorKnowledgeServer.RecordThirdPartyFacts so the
--     player's RelationshipPanel "Word of mouth" intel updates organically!
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next(), zero circular requires).

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Banter = PsychopatzCore.ConvoEngine.AmbientBanter or {}
PsychopatzCore.ConvoEngine.AmbientBanter = Banter

Banter.VERSION = 1
Banter.DEFAULT_COOLDOWN_SECONDS = 150
Banter.MAX_COOLDOWN_PAIRS = 64

Banter._pairCooldowns = Banter._pairCooldowns or {}
Banter._pairOrder = Banter._pairOrder or {}

local QUIRK_OPENERS = {
    smoker = {
        lead = "Would trade half my canned peaches for a clean pack of smokes right about now.",
        reply = "Keep your lungs clear, boss - we've still got miles to walk.",
    },
    teetotaler = {
        lead = "Found two bottles of bourbon back on the strip and left 'em both. Can't stand the stuff.",
        reply = "Suit yourself - bourbon still trades well when folks get nervous.",
    },
    bookworm = {
        lead = "Keep an eye out if we pass a library or newsstand. I'm running out of anything worth reading.",
        reply = "Long as it doesn't slow down the pack, grab what you want.",
    },
    coffee_lover = {
        lead = "What I wouldn't give for one hot pot of real coffee before sunrise.",
        reply = "Amen to that. Cold beans don't wake anybody up.",
    },
}

local function extractID(actor)
    if type(actor) ~= "table" then return "" end
    return tostring(actor.actorId or actor.actorID or actor.id or "")
end

local function extractFirstName(actor)
    if type(actor) ~= "table" then return "Survivor" end
    local id = type(actor.identity) == "table" and actor.identity or {}
    local raw = id.forename or actor.firstName or id.displayName or actor.displayName or actor.name
    if type(raw) ~= "string" or raw == "" then return "Survivor" end
    return string.match(raw, "^%s*(%S+)") or raw
end

local function pairKey(idA, idB)
    if idA < idB then return idA .. "|" .. idB end
    return idB .. "|" .. idA
end

local function normLower(s)
    if type(s) ~= "string" then return "" end
    local out = string.lower(s)
    out = string.gsub(out, "^%s+", "")
    out = string.gsub(out, "%s+$", "")
    return out
end

function Banter.ResetCooldowns()
    Banter._pairCooldowns = {}
    Banter._pairOrder = {}
end

function Banter.IsOnCooldown(idA, idB, nowSec, cooldownSec)
    local key = pairKey(idA, idB)
    local last = Banter._pairCooldowns[key]
    if last == nil then return false end
    local cd = tonumber(cooldownSec) or Banter.DEFAULT_COOLDOWN_SECONDS
    return (tonumber(nowSec) or 0) - last < cd
end

local function markCooldown(idA, idB, nowSec)
    local key = pairKey(idA, idB)
    if Banter._pairCooldowns[key] == nil then
        while #Banter._pairOrder >= Banter.MAX_COOLDOWN_PAIRS do
            local oldest = table.remove(Banter._pairOrder, 1)
            if oldest then Banter._pairCooldowns[oldest] = nil end
        end
        Banter._pairOrder[#Banter._pairOrder + 1] = key
    end
    Banter._pairCooldowns[key] = tonumber(nowSec) or 0
end

-- Generates a cooldown-gated 2-line ambient NPC-to-NPC micro-exchange + any
-- passive overheard hearsay facts for the listening player.
function Banter.TryGenerate(speakerA, speakerB, context, nowSec)
    if type(speakerA) ~= "table" or type(speakerB) ~= "table" then return nil end
    context = type(context) == "table" and context or {}
    local idA = extractID(speakerA)
    local idB = extractID(speakerB)
    if idA == "" or idB == "" or idA == idB then return nil end

    if context.skipCooldown ~= true and Banter.IsOnCooldown(idA, idB, nowSec, context.cooldownSeconds) then
        return nil
    end

    local nameA = extractFirstName(speakerA)
    local nameB = extractFirstName(speakerB)
    local lineA, lineB = nil, nil
    local overheard = {}
    local kind = "ambient"

    -- 1. Quirk reveal banter (e.g., smoker / teetotaler / bookworm / coffee_lover)
    local quirkA = normLower(context.quirkA or speakerA.quirk or "")
    if quirkA ~= "" and QUIRK_OPENERS[quirkA] then
        kind = "quirk_reveal"
        lineA = QUIRK_OPENERS[quirkA].lead
        lineB = QUIRK_OPENERS[quirkA].reply
        overheard[#overheard + 1] = {
            subjectActorID = idA,
            facts = {
                ["social.quirk"] = { value = quirkA, status = "suspected" },
            },
        }
    end

    -- 2. WorldKnowledge fact banter (gunshot, chopper, raid)
    if not lineA and type(context.worldFacts) == "table" and #context.worldFacts > 0 then
        local f = context.worldFacts[1]
        if type(f) == "table" then
            kind = "world_news"
            local subj = tostring(f.subjectLabel or f.topic or "trouble")
            local loc = tostring(f.locationLabel or "down the road")
            local tLbl = tostring(f.timeLabel or "earlier")
            lineA = "Heard word of " .. subj .. " over near " .. loc .. " " .. tLbl .. "."
            local persMod = PsychopatzCore and PsychopatzCore.ActorPersonality or nil
            local profB = persMod and persMod.Resolve(speakerB) or nil
            local regB = profB and profB.voiceRegister or "guarded"
            if regB == "mercantile" then
                lineB = "Means ammo and med prices are going up before Friday."
            elseif regB == "rough" then
                lineB = "Let 'em come. Keeps my trigger finger warm."
            elseif regB == "warm" then
                lineB = "Hope whoever was over there made it out alright."
            else
                lineB = "Good to know. We'll stay clear of " .. loc .. " for now."
            end
        end
    end

    -- 3. Personality-contrast idle banter (records 1 suspected personality axis!)
    if not lineA then
        local persMod = PsychopatzCore and PsychopatzCore.ActorPersonality or nil
        local profA = persMod and persMod.Resolve(speakerA) or nil
        local axesA = profA and profA.axes or {}
        if (tonumber(axesA.compassion) or 50) >= 65 then
            kind = "personality_tell"
            lineA = "Still hate turning away stragglers when they look half-starved."
            lineB = "You've got too soft a heart for Knox Country, " .. nameA .. "."
            overheard[#overheard + 1] = {
                subjectActorID = idA,
                facts = {
                    ["personality.compassion"] = { value = "high", status = "suspected" },
                },
            }
        elseif (tonumber(axesA.sociability) or 50) <= 35 then
            kind = "personality_tell"
            lineA = "Too many new faces wandering these roads lately. Don't like it."
            lineB = "Easy, " .. nameA .. " - not every stranger's out to rob us."
            overheard[#overheard + 1] = {
                subjectActorID = idA,
                facts = {
                    ["personality.sociability"] = { value = "low", status = "suspected" },
                },
            }
        else
            kind = "world_era"
            local atmo = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.ConvoAtmosphere or nil
            local era = atmo and atmo.ClassifyWorldEra(context) or "grid_collapse"
            if era == "deep_winter" then
                lineA = "Wind's cutting straight through my coat today."
                lineB = "Keep moving - standing still is how you freeze."
            else
                lineA = "Quiet stretch for once. Almost makes me nervous."
                lineB = "Don't jinx it, " .. nameA .. ". Enjoy the quiet while it lasts."
            end
        end
    end

    markCooldown(idA, idB, nowSec)
    return {
        kind = kind,
        lines = {
            { actorID = idA, name = nameA, text = lineA },
            { actorID = idB, name = nameB, text = lineB },
        },
        overheardFacts = overheard,
    }
end

-- Records passive overheard facts directly into authoritative ActorKnowledgeServer
-- (`sourceType = "overheard"`, `status = "suspected"`).
function Banter.RecordOverheardFacts(player, overheardFacts)
    if type(overheardFacts) ~= "table" or #overheardFacts == 0 then return 0 end
    local server = PsychopatzCore and PsychopatzCore.ActorKnowledgeServer or nil
    if not server or type(server.RecordThirdPartyFacts) ~= "function" then return 0 end
    local recorded = 0
    for i = 1, #overheardFacts do
        local entry = overheardFacts[i]
        if type(entry) == "table" and entry.subjectActorID and type(entry.facts) == "table" then
            local ok = server.RecordThirdPartyFacts(player, entry.subjectActorID, entry.facts, nil, {
                sourceType = "overheard",
            })
            if ok then recorded = recorded + 1 end
        end
    end
    return recorded
end

return Banter
