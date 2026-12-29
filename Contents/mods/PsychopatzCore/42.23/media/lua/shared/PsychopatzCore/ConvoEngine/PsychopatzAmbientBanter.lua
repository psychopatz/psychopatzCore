-- Overheard NPC-to-NPC Ambient Banter & Passive Hearsay Discovery Primitive (E7A).
-- Uses Dialogue (`core.banter.*`), live WorldKnowledge (`Ledger.PeekRecent`),
-- explicit provenance (`witnessed` / `radio` / `rumor`), and DialogueFlow
-- belief/skepticism appraisal (`BELIEVE` / `SKEPTICAL` / `DISMISS`).
-- Bounded 64-pair PC_RingCache (0 bytes persisted, 0 OnTick scans). Kahlua2-safe Lua 5.1.

local RingCache = require "PsychopatzCore/Collections/PC_RingCache"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Banter = PsychopatzCore.ConvoEngine.AmbientBanter or {}
PsychopatzCore.ConvoEngine.AmbientBanter = Banter

Banter.VERSION = 2
Banter.DEFAULT_COOLDOWN_SECONDS = 150
Banter.MAX_COOLDOWN_PAIRS = 64

Banter._cooldownCache = Banter._cooldownCache or RingCache.NewMap(Banter.MAX_COOLDOWN_PAIRS)
Banter._pairCooldowns = Banter._cooldownCache.map

local _dialogueMod, _banterPoolLoaded, _flowMod
local function getDialogue()
    if _dialogueMod == false then return nil end
    local d = _dialogueMod or (PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.Dialogue)
    if not d then
        local ok, m = pcall(require, "PsychopatzCore/ConvoEngine/Dialogue")
        d = (ok and type(m) == "table") and m or false
    end
    _dialogueMod = d
    if d and _banterPoolLoaded == nil then
        _banterPoolLoaded = (type(d.HasPool) == "function" and d.HasPool("core.banter.world_lead"))
            or (pcall(require, "PsychopatzCore/Dialogue/Social/social_ambient_banter") == true)
    end
    return d or nil
end

local function getDialogueFlow()
    if _flowMod ~= nil then return _flowMod or nil end
    local f = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.DialogueFlow
    if not f then
        local ok, m = pcall(require, "PsychopatzCore/ConvoEngine/DialogueFlow")
        f = (ok and type(m) == "table") and m or false
    end
    _flowMod = f
    return f or nil
end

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
    return (idA < idB) and (idA .. "|" .. idB) or (idB .. "|" .. idA)
end

local function normLower(s)
    if type(s) ~= "string" then return "" end
    return (string.gsub(string.gsub(string.lower(s), "^%s+", ""), "%s+$", ""))
end

local function normalizeProvenance(raw)
    local p = normLower(tostring(raw or ""))
    if p == "witnessed" or p == "experienced" then return "witnessed" end
    if p == "radio" then return "radio" end
    return "rumor"
end

function Banter.ResetCooldowns()
    Banter._cooldownCache:Clear()
    Banter._pairCooldowns = Banter._cooldownCache.map
end

function Banter.IsOnCooldown(idA, idB, nowSec, cooldownSec)
    local last = Banter._cooldownCache:Get(pairKey(idA, idB))
    if last == nil then return false end
    return (tonumber(nowSec) or 0) - last < (tonumber(cooldownSec) or Banter.DEFAULT_COOLDOWN_SECONDS)
end

local function resolveWorldFactCandidate(context)
    if type(context.worldFacts) == "table" and #context.worldFacts > 0 then
        return context.worldFacts[1]
    end
    local wkg = PsychopatzCore and PsychopatzCore.WorldKnowledge or nil
    if wkg and wkg.Ledger and type(wkg.Ledger.PeekRecent) == "function" then
        local recent = wkg.Ledger.PeekRecent(wkg.LedgerState, 1, { now = tonumber(context.worldAgeHours) })
        local f = recent[1]
        if type(f) == "table" then
            local p = type(f.payload) == "table" and f.payload or {}
            return {
                factID = f.factID,
                subjectLabel = p.claim or p.subjectLabel or f.kind,
                locationLabel = p.place or p.locationLabel or (type(f.location) == "table" and f.location.name) or "down the road",
                timeLabel = p.timeLabel or "earlier",
                channel = p.channel,
                claim = p.claim or p.excerpt,
                provenance = f.provenance,
            }
        end
    end
    return nil
end

local function resolveBeliefAppraisal(speakerB, provenance, seed)
    local flow = getDialogueFlow()
    if not flow or type(flow.ResolveUtilityOutcome) ~= "function" then
        return (provenance == "witnessed") and "BELIEVE" or "SKEPTICAL"
    end
    local provBonus = (provenance == "witnessed") and 34 or ((provenance == "radio") and 16 or 0)
    local picked = flow.ResolveUtilityOutcome({
        { id = "BELIEVE", baseWeight = 20 + provBonus, axes = { sociability = 0.35, compassion = 0.25 } },
        { id = "SKEPTICAL", baseWeight = 24 - (provBonus * 0.4), axes = { loyalty = 0.20, sociability = -0.20 } },
        { id = "DISMISS", baseWeight = 4 - (provBonus * 0.5), axes = { aggression = 0.35, sociability = -0.45 } },
    }, { actor = speakerB }, seed)
    return (type(picked) == "table" and picked.id) or "BELIEVE"
end

function Banter.TryGenerate(speakerA, speakerB, context, nowSec)
    if type(speakerA) ~= "table" or type(speakerB) ~= "table" then return nil end
    context = type(context) == "table" and context or {}
    local idA, idB = extractID(speakerA), extractID(speakerB)
    if idA == "" or idB == "" or idA == idB then return nil end
    if context.skipCooldown ~= true and Banter.IsOnCooldown(idA, idB, nowSec, context.cooldownSeconds) then return nil end

    local nameA, nameB = extractFirstName(speakerA), extractFirstName(speakerB)
    local lineA, lineB, overheard, kind = nil, nil, {}, "ambient"
    local provenance, appraisal = nil, nil

    local quirkA = normLower(context.quirkA or speakerA.quirk or "")
    if quirkA ~= "" and QUIRK_OPENERS[quirkA] then
        kind = "quirk_reveal"
        lineA, lineB = QUIRK_OPENERS[quirkA].lead, QUIRK_OPENERS[quirkA].reply
        overheard[#overheard + 1] = {
            subjectActorID = idA,
            facts = { ["social.quirk"] = { value = quirkA, status = "suspected" } },
        }
    end

    if not lineA then
        local f = resolveWorldFactCandidate(context)
        if type(f) == "table" then
            kind = "world_news"
            provenance = normalizeProvenance(f.provenance or (f.channel and "radio" or "rumor"))
            local subj = tostring(f.subjectLabel or f.topic or "trouble")
            local loc = tostring(f.locationLabel or "down the road")
            local tLbl = tostring(f.timeLabel or "earlier")
            local persMod = PsychopatzCore and PsychopatzCore.ActorPersonality or nil
            local profB = persMod and persMod.Resolve(speakerB) or nil
            local regB = profB and profB.voiceRegister or "guarded"
            local seed = tostring(context.seed or (idA .. ":" .. idB .. ":" .. tostring(nowSec or 0)))
            appraisal = context.appraisal or resolveBeliefAppraisal(speakerB, provenance, seed)
            local dlg = getDialogue()
            local tokens = {
                ["slot.subject"] = subj, ["slot.location"] = loc, ["slot.time"] = tLbl,
                ["slot.channel"] = f.channel, ["slot.claim"] = f.claim or subj,
            }
            if dlg and type(dlg.Select) == "function" then
                lineA = dlg.Select("core.banter.world_lead", { provenance = provenance }, tokens, seed .. ":a")
                lineB = dlg.Select("core.banter.world_reply", { appraisal = appraisal, voiceRegister = regB }, tokens, seed .. ":b")
            end
            if not lineA or lineA == "" then
                lineA = "Heard word of " .. subj .. " over near " .. loc .. " " .. tLbl .. "."
            end
            if not lineB or lineB == "" then
                lineB = "Good to know. We'll stay clear of " .. loc .. " for now."
            end
        end
    end

    if not lineA then
        local persMod = PsychopatzCore and PsychopatzCore.ActorPersonality or nil
        local profA = persMod and persMod.Resolve(speakerA) or nil
        local axesA = profA and profA.axes or {}
        if (tonumber(axesA.compassion) or 50) >= 65 then
            kind = "personality_tell"
            lineA = "Still hate turning away stragglers when they look half-starved."
            lineB = "You've got too soft a heart for Knox Country, " .. nameA .. "."
            overheard[#overheard + 1] = { subjectActorID = idA, facts = { ["personality.compassion"] = { value = "high", status = "suspected" } } }
        elseif (tonumber(axesA.sociability) or 50) <= 35 then
            kind = "personality_tell"
            lineA = "Too many new faces wandering these roads lately. Don't like it."
            lineB = "Easy, " .. nameA .. " - not every stranger's out to rob us."
            overheard[#overheard + 1] = { subjectActorID = idA, facts = { ["personality.sociability"] = { value = "low", status = "suspected" } } }
        else
            kind = "world_era"
            local atmo = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.ConvoAtmosphere or nil
            local era = atmo and atmo.ClassifyWorldEra(context) or "grid_collapse"
            if era == "deep_winter" then
                lineA, lineB = "Wind's cutting straight through my coat today.", "Keep moving - standing still is how you freeze."
            else
                lineA, lineB = "Quiet stretch for once. Almost makes me nervous.", "Don't jinx it, " .. nameA .. ". Enjoy the quiet while it lasts."
            end
        end
    end

    Banter._cooldownCache:Put(pairKey(idA, idB), tonumber(nowSec) or 0)
    return {
        kind = kind,
        provenance = provenance,
        appraisal = appraisal,
        lines = {
            { actorID = idA, name = nameA, text = lineA },
            { actorID = idB, name = nameB, text = lineB },
        },
        overheardFacts = overheard,
    }
end

function Banter.RecordOverheardFacts(player, overheardFacts)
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

return Banter
