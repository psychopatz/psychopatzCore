-- Living Memory & World-Fact Conversational Hook Primitive for PsychopatzCore.
-- Shared by PsychopatzCore, ProjectHoomans, and DynamicTrading (DT_STANDALONE + DT_EXPANDED).
--
-- Performance & Data-Footprint Contract:
--   * 0 bytes persisted to ModData / ModStorage (read-only projection over existing
--     actor.social.memoryBank, actor.social.relationships, WorldKnowledge, and Environment).
--   * Strictly lazy on conversation open / "What's up?" / "Any news?" (0 OnTick).
--   * Hard scan caps: max 8 recent memories + max 8 world facts -> max 2 hooks returned.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next(), zero circular requires).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Hooks = PsychopatzCore.ConvoEngine.ConvoHooks or {}
PsychopatzCore.ConvoEngine.ConvoHooks = Hooks

Hooks.VERSION = 1
Hooks.MAX_MEMORY_SCAN = 8
Hooks.MAX_WORLD_SCAN = 8
Hooks.MAX_HOOKS = 2

local function normLower(v)
    if type(v) ~= "string" then return "" end
    local s = string.lower(v)
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    return s
end

local function compareHooks(a, b)
    if (a.priority or 0) ~= (b.priority or 0) then
        return (a.priority or 0) > (b.priority or 0)
    end
    return tostring(a.id or "") < tostring(b.id or "")
end

local MEMORY_TEMPLATES = {
    medical_aid = {
        priority = 92,
        line = "Still owe you for patching me up back there.",
        detail = "I'd have bled out if you hadn't stepped in. I don't forget that.",
        followUp = "Glad you pulled through.",
    },
    saved = {
        priority = 95,
        line = "Still haven't forgotten you pulling my skin out of the fire.",
        detail = "Things were going sideways fast until you stepped up. You earned my trust.",
        followUp = "Just glad we both made it out.",
    },
    gift = {
        priority = 76,
        line = "Still appreciate the supplies you handed over earlier.",
        detail = "Good gear is hard to come by these days. Made a real difference.",
        followUp = "Anytime - we look out for each other.",
    },
    fair_trade = {
        priority = 72,
        line = "Appreciate you dealing straight on that last trade.",
        detail = "Half the folks on the roads try to short-change you. Refreshing to deal fair.",
        followUp = "Always try to keep it fair.",
    },
    threat = {
        priority = 96,
        line = "Last time we talked you threatened me. Keep your hands visible and keep it short.",
        detail = "You made yourself plenty clear last time. Don't expect me to forget it overnight.",
        followUp = "Look, I'm not here to start trouble.",
    },
    insult = {
        priority = 80,
        line = "Still remember that mouth you had on you last time. Watch your tone.",
        detail = "I don't take kindly to being talked down to out here.",
        followUp = "Sorry about earlier - rough day.",
    },
    ripoff = {
        priority = 84,
        line = "You tried to burn me on that last deal - don't expect any favors today.",
        detail = "Word gets around quick when someone deals crooked.",
        followUp = "Let's square things up properly.",
    },
    vouch = {
        priority = 78,
        line = "Heard a good word about you from my people.",
        detail = "My crew doesn't vouch for strangers lightly, so you're starting on the right foot.",
        followUp = "Good to hear they spoke well of me.",
    },
    affection_comfort = {
        priority = 74,
        line = "Still appreciate you taking a second to hold me steady back there.",
        detail = "World's loud and ugly most days - having someone who actually checks on you keeps a person sane.",
        followUp = "Always got you when things get heavy.",
    },
    affection_reunion = {
        priority = 77,
        line = "Still glad you made it back in one piece earlier - had me worried sick.",
        detail = "Out here, every hour someone's overdue feels like a week. Good having you back.",
        followUp = "Not going anywhere if I can help it.",
    },
}

local function matchMemoryKind(mem)
    if type(mem) ~= "table" then return nil end
    local raw = normLower(tostring(mem.eventType or mem.kind or mem.type or mem.tag or ""))
    if raw == "" then return nil end
    if MEMORY_TEMPLATES[raw] then return raw end
    if string.find(raw, "heal", 1, true) or string.find(raw, "bandage", 1, true) or string.find(raw, "medic", 1, true) then
        return "medical_aid"
    end
    if string.find(raw, "save", 1, true) or string.find(raw, "rescue", 1, true) then
        return "saved"
    end
    if string.find(raw, "threat", 1, true) or string.find(raw, "assault", 1, true) then
        return "threat"
    end
    if string.find(raw, "insult", 1, true) or string.find(raw, "hostile", 1, true) then
        return "insult"
    end
    if string.find(raw, "gift", 1, true) then return "gift" end
    if string.find(raw, "ripoff", 1, true) or string.find(raw, "scam", 1, true) then return "ripoff" end
    if string.find(raw, "trade", 1, true) then return "fair_trade" end
    if string.find(raw, "vouch", 1, true) or string.find(raw, "referral", 1, true) then return "vouch" end
    if string.find(raw, "affection_comfort", 1, true) or string.find(raw, "affection_hug", 1, true) then
        return "affection_comfort"
    end
    if string.find(raw, "affection_reunion", 1, true) or string.find(raw, "affection_love", 1, true) then
        return "affection_reunion"
    end
    return nil
end

local function memoryMatchesPlayer(mem, playerKey)
    if not playerKey or playerKey == "" then return true end
    local target = tostring(mem.targetKey or mem.actorKey or mem.subjectKey or "")
    if target == "" then return true end
    return target == playerKey or target == string.gsub(playerKey, "^player:", "")
end

local function collectMemoryHooks(actor, playerKey, out)
    local social = type(actor) == "table" and actor.social or nil
    local bank = type(social) == "table" and social.memoryBank or nil
    if type(bank) ~= "table" or #bank == 0 then return end
    local startIdx = math.max(1, #bank - Hooks.MAX_MEMORY_SCAN + 1)
    local best = nil
    for i = #bank, startIdx, -1 do
        local mem = bank[i]
        if type(mem) == "table" and memoryMatchesPlayer(mem, playerKey) then
            local kind = matchMemoryKind(mem)
            local tpl = kind and MEMORY_TEMPLATES[kind] or nil
            if tpl then
                local prio = tpl.priority + (mem.retention == "anchor" and 5 or 0)
                if not best or prio > best.priority then
                    best = {
                        id = "mem:" .. kind,
                        kind = "memory_callback",
                        memoryKind = kind,
                        priority = prio,
                        line = tpl.line,
                        detail = tpl.detail,
                        followUpLabel = tpl.followUp,
                        followUpUtterance = tpl.followUp,
                        timeLabel = tostring(mem.timeLabel or "earlier"),
                        locationLabel = tostring(mem.locationLabel or "around here"),
                    }
                end
            end
        end
    end
    if best then out[#out + 1] = best end
end

local function collectGriefHooks(actor, out)
    local social = type(actor) == "table" and actor.social or nil
    local rels = type(social) == "table" and social.relationships or (type(actor) == "table" and actor.relationships) or nil
    if type(rels) ~= "table" then return end
    local scanned = 0
    for key, rel in pairs(rels) do
        scanned = scanned + 1
        if scanned > 16 then break end
        if type(rel) == "table" and rel.historical == true then
            local bond = type(rel.bond) == "table" and rel.bond or nil
            local bClass = bond and normLower(bond.class or "") or ""
            if bClass == "family" or bClass == "lover" or bClass == "friend" then
                local label = tostring(rel.historicalLabel or "")
                if label ~= "" and normLower(label) ~= "stranger" then
                    local first = string.match(label, "^(%S+)") or label
                    local reason = tostring(rel.historicalReason or "the dead")
                    out[#out + 1] = {
                        id = "grief:" .. tostring(key),
                        kind = "grief_loss",
                        priority = (bClass == "family" or bClass == "lover") and 94 or 82,
                        subjectLabel = first,
                        line = "Still can't wrap my head around losing " .. first .. ".",
                        detail = "We lost " .. first .. " to " .. reason .. ". Doesn't get any easier out here.",
                        followUpLabel = "What happened to " .. first .. "?",
                        followUpUtterance = "What happened to " .. first .. "?",
                        timeLabel = "not long ago",
                        locationLabel = "out on the roads",
                    }
                    return
                end
            end
        end
    end
end

local function collectWorldHooks(context, out)
    local facts = type(context) == "table" and context.worldFacts or nil
    if type(facts) ~= "table" then
        local wk = PsychopatzCore and PsychopatzCore.WorldKnowledge or nil
        if wk and type(wk.GetRecentTopics) == "function" then
            local ok, list = pcall(wk.GetRecentTopics, Hooks.MAX_WORLD_SCAN)
            if ok and type(list) == "table" then facts = list end
        end
    end
    if type(facts) ~= "table" or #facts == 0 then return end
    local limit = math.min(#facts, Hooks.MAX_WORLD_SCAN)
    local best = nil
    for i = 1, limit do
        local f = facts[i]
        if type(f) == "table" and f.expired ~= true then
            local subj = tostring(f.subjectLabel or f.topic or "trouble")
            local loc = tostring(f.locationLabel or "nearby")
            local tLbl = tostring(f.timeLabel or "recently")
            local sal = tonumber(f.salience) or 60
            local prio = 65 + math.min(25, math.floor(sal / 4))
            if not best or prio > best.priority then
                best = {
                    id = "world:" .. tostring(f.id or f.topic or i),
                    kind = "world_fact",
                    priority = prio,
                    subjectLabel = subj,
                    locationLabel = loc,
                    timeLabel = tLbl,
                    line = "Heard word of " .. subj .. " over near " .. loc .. " " .. tLbl .. ".",
                    detail = tostring(f.detail or ("Folks reported " .. subj .. " near " .. loc .. " " .. tLbl .. ". Keep your eyes peeled if you head that way.")),
                    followUpLabel = "Where was that?",
                    followUpUtterance = "Where was that?",
                }
            end
        end
    end
    if best then out[#out + 1] = best end
end

local function collectRumorHooks(actor, playerKey, out)
    local sc = PsychopatzCore and PsychopatzCore.SocialConsequences or nil
    if not sc or type(sc.FormatRumorLine) ~= "function" then return end
    local line, rumor = sc.FormatRumorLine(actor, playerKey)
    if type(line) ~= "string" or line == "" or type(rumor) ~= "table" then return end
    local fromName = tostring(rumor.fromName or "one of ours")
    local isPos = rumor.polarity == "positive"
    out[#out + 1] = {
        id = "rumor:" .. tostring(rumor.fromActorID or fromName),
        kind = "reputation_rumor",
        priority = isPos and 84 or 91,
        subjectLabel = fromName,
        line = line,
        detail = isPos
            and (fromName .. " said you came through when it mattered. That carries weight with us.")
            or (fromName .. " told us to keep an eye on you after what happened."),
        followUpLabel = isPos and ("Good to hear " .. fromName .. " spoke well of me.") or ("What did " .. fromName .. " tell you?"),
        followUpUtterance = isPos and ("Good to hear " .. fromName .. " spoke well of me.") or ("What did " .. fromName .. " tell you?"),
        timeLabel = "recently",
        locationLabel = "around here",
    }
end

local function collectPromiseHooks(actor, playerKey, out)
    local promMod = PsychopatzCore and PsychopatzCore.SocialPromises or nil
    if not promMod then return end
    if type(promMod.GetActivePromise) == "function" then
        local active = promMod.GetActivePromise(actor, playerKey)
        if type(active) == "table" then
            out[#out + 1] = {
                id = "promise:" .. tostring(active.id or "active"),
                kind = "active_promise",
                priority = 89,
                subjectLabel = tostring(active.itemLabel or "supplies"),
                line = "You manage to track down " .. tostring(active.itemLabel or "those supplies") .. " yet?",
                detail = "Bring me " .. tostring(active.itemLabel or "what we agreed on") .. " and I'll hold up my end of the deal.",
                followUpLabel = "Still working on finding " .. tostring(active.itemLabel or "it") .. ".",
                followUpUtterance = "Still working on finding " .. tostring(active.itemLabel or "it") .. ".",
                timeLabel = "earlier",
                locationLabel = "around here",
            }
            return
        end
    end
    local exts = type(actor) == "table" and type(actor.social) == "table" and actor.social.extensions or nil
    local broken = type(exts) == "table" and exts.lastBrokenPromise or nil
    if type(broken) == "table" and (broken.playerKey == playerKey or broken.playerKey == string.gsub(playerKey, "^player:", "")) then
        out[#out + 1] = {
            id = "promise:broken",
            kind = "broken_promise",
            priority = 93,
            subjectLabel = tostring(broken.itemLabel or "supplies"),
            line = "Said you'd bring " .. tostring(broken.itemLabel or "those supplies") .. " - guess your word doesn't mean much.",
            detail = "I waited on you and you never showed. Don't expect another handshake deal anytime soon.",
            followUpLabel = "Sorry - things went sideways out there.",
            followUpUtterance = "Sorry - things went sideways out there.",
            timeLabel = "recently",
            locationLabel = "around here",
        }
    end
end

local function collectPersonalStateHooks(actor, context, out)
    local injured = (type(context) == "table" and context.injured == true)
        or (type(actor) == "table" and actor.injured == true)
    local hostile = (type(context) == "table" and context.hostile == true)
    if injured and not hostile then
        out[#out + 1] = {
            id = "state:injured",
            kind = "personal_state",
            priority = 88,
            subjectLabel = "injury",
            line = "Been nursing a bad hit - could really use a breather and clean bandages.",
            detail = "Took a rough scrape earlier. Still on my feet, just slowing me down.",
            followUpLabel = "Do you need medical supplies?",
            followUpUtterance = "Do you need medical supplies?",
            timeLabel = "just earlier",
            locationLabel = "right here",
        }
    end
end

Hooks.SPATIAL_THREAT_TTL_MS = 90000

local function collectSpatialThreatHooks(actor, context, options, out)
    local threat = (type(context) == "table" and type(context.lastSpatialThreat) == "table" and context.lastSpatialThreat)
        or (type(actor) == "table" and type(actor.runtime) == "table" and type(actor.runtime.lastSpatialThreat) == "table" and actor.runtime.lastSpatialThreat)
        or nil
    if not threat then return end
    local now = tonumber((type(options) == "table" and options.now)
        or (type(context) == "table" and context.now)) or nil
    local at = tonumber(threat.at) or nil
    if now and at and (now - at) > Hooks.SPATIAL_THREAT_TTL_MS then
        return
    end
    local loc = tostring(threat.location or threat.phrase or "")
    if loc == "" then return end
    local count = math.max(1, math.floor(tonumber(threat.count) or 1))
    local portal = tostring(threat.portal or "")
    local kind = tostring(threat.kind or "zombie")
    local isBreach = threat.isBreach == true or portal == "door" or portal == "window" or portal == "barricade"
    local isHorde = threat.isHorde == true or count >= 12

    if isBreach then
        local countPhrase = count >= 5 and "a whole pack"
            or (count >= 2 and "several of them" or "something")
        out[#out + 1] = {
            id = "spatial:breach",
            kind = "spatial_threat",
            priority = 97,
            subjectLabel = "something banging " .. loc,
            locationLabel = loc,
            timeLabel = "just now",
            line = "Hold on - I just heard " .. countPhrase .. " banging " .. loc .. ".",
            detail = "Right " .. loc .. ". Sounds like " .. countPhrase .. " trying to force a way in - stay ready.",
            followUpLabel = "Where's that banging coming from?",
            followUpUtterance = "Where's that banging coming from?",
        }
    elseif isHorde then
        out[#out + 1] = {
            id = "spatial:horde",
            kind = "spatial_threat",
            priority = 97,
            subjectLabel = "a massive horde",
            locationLabel = loc,
            timeLabel = "just now",
            line = "Keep your voice down - there's a massive horde " .. loc .. ".",
            detail = "Counted at least " .. tostring(count) .. " of 'em packed " .. loc .. ". One loud sound and they'll be all over us.",
            followUpLabel = "How many did you see?",
            followUpUtterance = "How many did you see?",
        }
    else
        local noun = (kind == "human_hostile" or kind == "bandit" or kind == "hostile")
            and (count > 1 and "hostiles" or "a hostile")
            or (count >= 6 and "a pack of walkers" or (count > 1 and "walkers" or "a walker"))
        out[#out + 1] = {
            id = "spatial:contact",
            kind = "spatial_threat",
            priority = 90,
            subjectLabel = noun,
            locationLabel = loc,
            timeLabel = "just a minute ago",
            line = "Stay sharp - spotted " .. noun .. " " .. loc .. ".",
            detail = "Saw " .. noun .. " " .. loc .. ". Watch your corners if we head that way.",
            followUpLabel = "Where did you see them?",
            followUpUtterance = "Where did you see them?",
        }
    end
end

local function collectMilestoneHooks(actor, playerKey, out)
    local ms = type(actor) == "table" and type(actor.runtime) == "table" and actor.runtime.pendingMilestone or nil
    if type(ms) ~= "table" or type(ms.line) ~= "string" or ms.line == "" then return end
    local target = tostring(ms.playerKey or "")
    local alt = string.gsub(tostring(playerKey or ""), "^player:", "")
    if target ~= "" and target ~= playerKey and target ~= alt then return end
    out[#out + 1] = {
        id = "milestone:" .. tostring(ms.kind or "tier"),
        kind = "relationship_milestone",
        milestoneKind = ms.kind,
        priority = 96,
        subjectLabel = "our standing",
        line = ms.line,
        detail = tostring(ms.detail or ms.line),
        followUpLabel = tostring(ms.followUp or "Glad we're on the same page."),
        followUpUtterance = tostring(ms.followUp or "Glad we're on the same page."),
        timeLabel = "just now",
        locationLabel = "right here",
    }
end

local function collectInfectionTensionHooks(actor, context, out)
    if type(context) == "table" and context.hostile == true then return end
    local atm = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.ConvoAtmosphere or nil
    if not atm or type(atm.ResolveInfectionTension) ~= "function" then return end
    local inf = atm.ResolveInfectionTension(actor, context)
    if type(inf) ~= "table" then return end
    if inf.kind == "secret_bite" then
        out[#out + 1] = {
            id = "tension:secret_bite",
            kind = "infection_tension",
            priority = 95,
            subjectLabel = "that bite",
            line = "Look... keep your voice down. Caught a bad bite back there. Don't tell the others yet, alright?",
            detail = "Got me right through the sleeve. I know what a bite means - just need a minute to think straight.",
            followUpLabel = "Let me take a look at it.",
            followUpUtterance = "Let me take a look at it.",
            timeLabel = "just earlier",
            locationLabel = "right here",
        }
    elseif inf.kind == "fever_scare" then
        out[#out + 1] = {
            id = "tension:fever_scare",
            kind = "infection_tension",
            priority = 91,
            subjectLabel = "this fever",
            line = "Don't tell the rest of the group, but I've been burning up since that scratch. Hoping it's just a regular infection.",
            detail = "Wrapped it best I could, just feels hot as hell. Keep an eye on me if I start slipping.",
            followUpLabel = "Have you cleaned and dressed it?",
            followUpUtterance = "Have you cleaned and dressed it?",
            timeLabel = "since earlier",
            locationLabel = "right here",
        }
    end
end

local function collectPhysicalStrainHooks(actor, context, out)
    if type(context) == "table" and context.hostile == true then return end
    local atm = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.ConvoAtmosphere or nil
    if not atm or type(atm.ResolvePhysicalStrain) ~= "function" then return end
    local st = atm.ResolvePhysicalStrain(actor, context)
    if type(st) ~= "table" or not st.strain or not st.leadCue then return end
    if st.strain == "panicked" then return end
    out[#out + 1] = {
        id = "strain:" .. tostring(st.strain),
        kind = "physical_strain",
        priority = 83,
        subjectLabel = tostring(st.strain),
        line = st.leadCue,
        detail = "Been pushing hard out here and it's catching up fast. Could really use shelter and a breather.",
        followUpLabel = "Let's get you squared away.",
        followUpUtterance = "Let's get you squared away.",
        timeLabel = "right now",
        locationLabel = "out here",
    }
end

-- Selects up to Hooks.MAX_HOOKS (2) most salient read-only hooks for this conversation.
-- NEVER mutates actor or world state (0 bytes persisted).
function Hooks.Select(actor, context, options)
    options = type(options) == "table" and options or {}
    context = type(context) == "table" and context or {}
    local playerKey = tostring(options.playerKey or context.playerKey or "player:local")
    local candidates = {}

    collectSpatialThreatHooks(actor, context, options, candidates)
    collectMilestoneHooks(actor, playerKey, candidates)
    collectInfectionTensionHooks(actor, context, candidates)
    collectMemoryHooks(actor, playerKey, candidates)
    collectPromiseHooks(actor, playerKey, candidates)
    collectRumorHooks(actor, playerKey, candidates)
    collectGriefHooks(actor, candidates)
    collectWorldHooks(context, candidates)
    collectPersonalStateHooks(actor, context, candidates)
    collectPhysicalStrainHooks(actor, context, candidates)

    if #candidates == 0 then return {} end
    local rh = PsychopatzCore and PsychopatzCore.Conversation
        and PsychopatzCore.Conversation.RepeatHistory or nil
    if rh and type(rh.Check) == "function" then
        local filtered = {}
        local hookCtx = {
            characterUUID = playerKey,
            actorID = type(actor) == "table" and (actor.actorId or actor.id) or (context and (context.actorID or context.npcID)),
            worldAgeHours = context and context.worldAgeHours,
        }
        for i = 1, #candidates do
            local c = candidates[i]
            local subj = "hook:" .. tostring(c.id or i)
            local ok = rh.Check(subj, { scope = "pair", maxUses = 1 }, hookCtx)
            if ok then filtered[#filtered + 1] = c end
        end
        candidates = filtered
        if #candidates == 0 then return {} end
    end
    PC_Util.sort(candidates, compareHooks)

    local maxHooks = tonumber(options.maxHooks) or Hooks.MAX_HOOKS
    if #candidates <= maxHooks then return candidates end
    local out = {}
    for i = 1, maxHooks do out[i] = candidates[i] end
    return out
end

-- Answers natural follow-up questions ("where was that?", "when?", "what happened?",
-- "tell me more") directly from an active hook's structured metadata.
function Hooks.AnswerFollowUp(hook, queryText)
    if type(hook) ~= "table" then return nil end
    local q = normLower(tostring(queryText or ""))
    if q == "" then return nil end

    if string.find(q, "where", 1, true) ~= nil then
        local loc = tostring(hook.locationLabel or "around here")
        local subj = tostring(hook.subjectLabel or "that")
        if hook.kind == "spatial_threat" then
            return {
                branch = "CONVO_HOOK_ELABORATED",
                text = tostring(hook.detail or ("Right " .. loc .. ". Stay sharp.")),
                suppressDebate = true,
            }
        end
        return {
            branch = "CONVO_HOOK_ELABORATED",
            text = "Over near " .. loc .. ", from what I heard about " .. subj .. ".",
            suppressDebate = true,
        }
    end
    if string.find(q, "when", 1, true) ~= nil then
        local tLbl = tostring(hook.timeLabel or "not long ago")
        return {
            branch = "CONVO_HOOK_ELABORATED",
            text = "Happened " .. tLbl .. ". Still fresh enough to watch yourself.",
            suppressDebate = true,
        }
    end
    local followNorm = normLower(tostring(hook.followUpUtterance or ""))
    if (followNorm ~= "" and q == followNorm)
        or string.find(q, "what happened", 1, true) ~= nil
        or string.find(q, "tell me more", 1, true) ~= nil
        or string.find(q, "how many", 1, true) ~= nil
        or string.find(q, "medical supplies", 1, true) ~= nil
    then
        return {
            branch = "CONVO_HOOK_ELABORATED",
            text = tostring(hook.detail or hook.line or "That's about all I know for sure."),
            suppressDebate = true,
        }
    end
    return nil
end

function Hooks.TryDispatch(ctx, ir)
    if type(ctx) ~= "table" or type(ctx.activeConvoHook) ~= "table" then return nil end
    local raw = type(ir) == "table" and (ir.rawText or ir.normalizedText) or ""
    if raw == "" then return nil end
    local answered = Hooks.AnswerFollowUp(ctx.activeConvoHook, raw)
    if answered ~= nil then
        local rh = PsychopatzCore and PsychopatzCore.Conversation
            and PsychopatzCore.Conversation.RepeatHistory or nil
        if rh and type(rh.Commit) == "function" and ctx.activeConvoHook.id then
            rh.Commit("hook:" .. tostring(ctx.activeConvoHook.id), { scope = "pair", maxUses = 1 }, ctx, "acknowledged")
        end
        ctx.activeConvoHook = nil
    end
    return answered
end

function Hooks.BuildFollowUpChoice(hooks)
    if type(hooks) ~= "table" or #hooks == 0 then return nil end
    local top = hooks[1]
    if type(top) ~= "table" or not top.followUpLabel or top.followUpLabel == "" then
        return nil
    end
    return {
        id = "hook.followup." .. tostring(top.id or "active"),
        kind = "suggestion",
        band = "band1_reaction",
        label = tostring(top.followUpLabel),
        text = tostring(top.followUpLabel),
        utterance = tostring(top.followUpUtterance or top.followUpLabel),
        source = "ConvoHooks",
        variant = "chip",
    }
end

return Hooks
