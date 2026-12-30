-- Read-only candidate collectors for PsychopatzConvoHooks (E7A Boy-Scout <= 285 LOC slice).
-- Memory hooks resolve through personality-voiced Dialogue pools (`social.hook.*`)
-- hydrated by EpistemicReference + ActorPersonality + SurfaceLexicon.
-- Kahlua2-safe Lua 5.1; 0 bytes persisted, 0 OnTick.

local Collectors = {}

local _dialogueMod, _hooksPoolLoaded, _persMod, _epiMod

local function getDialogue()
    if _dialogueMod == false then return nil end
    local d = _dialogueMod or (PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.Dialogue)
    if not d then
        local ok, m = pcall(require, "PsychopatzCore/ConvoEngine/Dialogue")
        d = (ok and type(m) == "table") and m or false
    end
    _dialogueMod = d
    if d and _hooksPoolLoaded == nil then
        _hooksPoolLoaded = (type(d.HasPool) == "function" and d.HasPool("social.hook.medical_aid"))
            or (pcall(require, "PsychopatzCore/Dialogue/Social/social_hooks") == true)
    end
    return d or nil
end

local function getPersonality()
    if _persMod ~= nil then return _persMod or nil end
    local m = PsychopatzCore and PsychopatzCore.ActorPersonality
    if not m then
        local ok, l = pcall(require, "PsychopatzCore/Actors/PsychopatzActorPersonality")
        m = (ok and type(l) == "table") and l or false
    end
    _persMod = m
    return m or nil
end

local function getEpistemic()
    if _epiMod ~= nil then return _epiMod or nil end
    local m = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.EpistemicReference
    if not m then
        local ok, l = pcall(require, "PsychopatzCore/ConvoEngine/EpistemicReference")
        m = (ok and type(l) == "table") and l or false
    end
    _epiMod = m
    return m or nil
end

local function normLower(v)
    if type(v) ~= "string" then return "" end
    return (string.gsub(string.gsub(string.lower(v), "^%s+", ""), "%s+$", ""))
end

local MEMORY_SPECS = {
    medical_aid = { priority = 92, detail = "I'd have bled out if you hadn't stepped in. I don't forget that.", followUp = "Glad you pulled through." },
    saved = { priority = 95, detail = "Things were going sideways fast until you stepped up. You earned my trust.", followUp = "Just glad we both made it out." },
    gift = { priority = 76, detail = "Good gear is hard to come by these days. Made a real difference.", followUp = "Anytime - we look out for each other." },
    fair_trade = { priority = 72, detail = "Half the folks on the roads try to short-change you. Refreshing to deal fair.", followUp = "Always try to keep it fair." },
    caravan_upgrade = { priority = 82, detail = "That pack upgrade you traded me has been pulling its weight on every mile since.", followUp = "Glad that gear's holding up on the road." },
    threat = { priority = 96, detail = "You made yourself plenty clear last time. Don't expect me to forget it overnight.", followUp = "Look, I'm not here to start trouble." },
    insult = { priority = 80, detail = "I don't take kindly to being talked down to out here.", followUp = "Sorry about earlier - rough day." },
    ripoff = { priority = 84, detail = "Word gets around quick when someone deals crooked.", followUp = "Let's square things up properly." },
    vouch = { priority = 78, detail = "My crew doesn't vouch for strangers lightly, so you're starting on the right foot.", followUp = "Good to hear they spoke well of me." },
    affection_comfort = { priority = 74, detail = "World's loud and ugly most days - having someone who checks on you keeps a person sane.", followUp = "Always got you when things get heavy." },
    affection_reunion = { priority = 77, detail = "Out here, every hour someone's overdue feels like a week. Good having you back.", followUp = "Not going anywhere if I can help it." },
}

local function matchMemoryKind(mem)
    if type(mem) ~= "table" then return nil end
    local raw = normLower(tostring(mem.eventType or mem.kind or mem.type or mem.tag or ""))
    if raw == "" then return nil end
    if MEMORY_SPECS[raw] then return raw end
    if string.find(raw, "heal", 1, true) or string.find(raw, "bandage", 1, true) or string.find(raw, "medic", 1, true) then return "medical_aid" end
    if string.find(raw, "save", 1, true) or string.find(raw, "rescue", 1, true) then return "saved" end
    if string.find(raw, "threat", 1, true) or string.find(raw, "assault", 1, true) then return "threat" end
    if string.find(raw, "insult", 1, true) or string.find(raw, "hostile", 1, true) then return "insult" end
    if string.find(raw, "gift", 1, true) then return "gift" end
    if string.find(raw, "ripoff", 1, true) or string.find(raw, "scam", 1, true) then return "ripoff" end
    if string.find(raw, "caravan_upgrade", 1, true) or string.find(raw, "pack_upgrade", 1, true) or string.find(raw, "cooler_upgrade", 1, true) then return "caravan_upgrade" end
    if string.find(raw, "trade", 1, true) then return "fair_trade" end
    if string.find(raw, "vouch", 1, true) or string.find(raw, "referral", 1, true) then return "vouch" end
    if string.find(raw, "affection_comfort", 1, true) or string.find(raw, "affection_hug", 1, true) then return "affection_comfort" end
    if string.find(raw, "affection_reunion", 1, true) or string.find(raw, "affection_love", 1, true) then return "affection_reunion" end
    return nil
end

local function memoryMatchesPlayer(mem, playerKey)
    if not playerKey or playerKey == "" then return true end
    local target = tostring(mem.targetKey or mem.actorKey or mem.subjectKey or "")
    if target == "" then return true end
    return target == playerKey or target == string.gsub(playerKey, "^player:", "")
end

local function voiceSelectMemoryLine(kind, actor, context, playerKey)
    local dlg = getDialogue()
    if not dlg or type(dlg.Select) ~= "function" then return nil, nil end
    local dCtx, tokens = {}, {}
    if type(context) == "table" then
        for k, v in pairs(context) do dCtx[k] = v end
        if type(context.tokens) == "table" then
            for k, v in pairs(context.tokens) do tokens[k] = v end
        end
    end
    dCtx.actor = dCtx.actor or actor
    dCtx.tokens = tokens
    local pers = getPersonality()
    if pers and type(pers.ApplyToDialogueContext) == "function" then
        pers.ApplyToDialogueContext(dCtx, actor)
    end
    local epi = getEpistemic()
    if epi and type(epi.HydrateTurnTokens) == "function" then
        epi.HydrateTurnTokens(dCtx, tokens)
    end
    local salt = tostring((type(actor) == "table" and (actor.actorID or actor.id)) or "npc") .. ":" .. kind .. ":" .. tostring(playerKey or "")
    return dlg.Select("social.hook." .. kind, dCtx, tokens, salt)
end

function Collectors.Memory(actor, playerKey, context, maxScan, out)
    local social = type(actor) == "table" and actor.social or nil
    local bank = type(social) == "table" and social.memoryBank or nil
    if type(bank) ~= "table" or #bank == 0 then return end
    local startIdx = math.max(1, #bank - maxScan + 1)
    local best = nil
    for i = #bank, startIdx, -1 do
        local mem = bank[i]
        if type(mem) == "table" and memoryMatchesPlayer(mem, playerKey) then
            local kind = matchMemoryKind(mem)
            local spec = kind and MEMORY_SPECS[kind] or nil
            if spec then
                local prio = spec.priority + (mem.retention == "anchor" and 5 or 0)
                if not best or prio > best.priority then
                    local voicedLine, vid = voiceSelectMemoryLine(kind, actor, context, playerKey)
                    best = {
                        id = "mem:" .. kind, kind = "memory_callback", memoryKind = kind,
                        poolID = "social.hook." .. kind, variantID = vid, priority = prio,
                        line = (type(voicedLine) == "string" and voicedLine ~= "") and voicedLine or spec.detail,
                        detail = spec.detail, followUpLabel = spec.followUp, followUpUtterance = spec.followUp,
                        timeLabel = tostring(mem.timeLabel or "earlier"),
                        locationLabel = tostring(mem.locationLabel or "around here"),
                    }
                end
            end
        end
    end
    if best then out[#out + 1] = best end
end

function Collectors.Grief(actor, out)
    local social = type(actor) == "table" and actor.social or nil
    local rels = type(social) == "table" and social.relationships or (type(actor) == "table" and actor.relationships) or nil
    if type(rels) ~= "table" then return end
    local scanned = 0
    for key, rel in pairs(rels) do
        scanned = scanned + 1
        if scanned > 16 then break end
        if type(rel) == "table" and rel.historical == true then
            local bClass = type(rel.bond) == "table" and normLower(rel.bond.class or "") or ""
            if bClass == "family" or bClass == "lover" or bClass == "friend" then
                local label = tostring(rel.historicalLabel or "")
                if label ~= "" and normLower(label) ~= "stranger" then
                    local first = string.match(label, "^(%S+)") or label
                    local reason = tostring(rel.historicalReason or "the dead")
                    out[#out + 1] = {
                        id = "grief:" .. tostring(key), kind = "grief_loss",
                        priority = (bClass == "family" or bClass == "lover") and 94 or 82,
                        subjectLabel = first, line = "Still can't wrap my head around losing " .. first .. ".",
                        detail = "We lost " .. first .. " to " .. reason .. ". Doesn't get any easier out here.",
                        followUpLabel = "What happened to " .. first .. "?",
                        followUpUtterance = "What happened to " .. first .. "?",
                        timeLabel = "not long ago", locationLabel = "out on the roads",
                    }
                    return
                end
            end
        end
    end
end

function Collectors.World(context, maxScan, out)
    local facts = type(context) == "table" and context.worldFacts or nil
    if type(facts) ~= "table" then
        local wk = PsychopatzCore and PsychopatzCore.WorldKnowledge or nil
        if wk and type(wk.GetRecentTopics) == "function" then
            local ok, list = pcall(wk.GetRecentTopics, maxScan)
            if ok and type(list) == "table" then facts = list end
        end
    end
    if type(facts) ~= "table" or #facts == 0 then return end
    local best = nil
    for i = 1, math.min(#facts, maxScan) do
        local f = facts[i]
        if type(f) == "table" and f.expired ~= true then
            local subj, loc, tLbl = tostring(f.subjectLabel or f.topic or "trouble"), tostring(f.locationLabel or "nearby"), tostring(f.timeLabel or "recently")
            local prio = 65 + math.min(25, math.floor((tonumber(f.salience) or 60) / 4))
            if not best or prio > best.priority then
                best = {
                    id = "world:" .. tostring(f.id or f.topic or i), kind = "world_fact", priority = prio,
                    subjectLabel = subj, locationLabel = loc, timeLabel = tLbl,
                    line = "Heard word of " .. subj .. " over near " .. loc .. " " .. tLbl .. ".",
                    detail = tostring(f.detail or ("Folks reported " .. subj .. " near " .. loc .. " " .. tLbl .. ". Keep your eyes peeled if you head that way.")),
                    followUpLabel = "Where was that?", followUpUtterance = "Where was that?",
                }
            end
        end
    end
    if best then out[#out + 1] = best end
end

function Collectors.RumorAndPromise(actor, playerKey, out)
    local sc = PsychopatzCore and PsychopatzCore.SocialConsequences or nil
    if sc and type(sc.FormatRumorLine) == "function" then
        local line, rumor = sc.FormatRumorLine(actor, playerKey)
        if type(line) == "string" and line ~= "" and type(rumor) == "table" then
            local fromName, isPos = tostring(rumor.fromName or "one of ours"), rumor.polarity == "positive"
            out[#out + 1] = {
                id = "rumor:" .. tostring(rumor.fromActorID or fromName), kind = "reputation_rumor",
                priority = isPos and 84 or 91, subjectLabel = fromName, line = line,
                detail = isPos and (fromName .. " said you came through when it mattered. That carries weight with us.")
                    or (fromName .. " told us to keep an eye on you after what happened."),
                followUpLabel = isPos and ("Good to hear " .. fromName .. " spoke well of me.") or ("What did " .. fromName .. " tell you?"),
                followUpUtterance = isPos and ("Good to hear " .. fromName .. " spoke well of me.") or ("What did " .. fromName .. " tell you?"),
                timeLabel = "recently", locationLabel = "around here",
            }
        end
    end
    local promMod = PsychopatzCore and PsychopatzCore.SocialPromises or nil
    if not promMod then return end
    if type(promMod.GetSourcingRequest) == "function" then
        local srcReq = promMod.GetSourcingRequest(actor, playerKey)
        if type(srcReq) == "table" then
            out[#out + 1] = {
                id = "sourcing:" .. tostring(srcReq.id or "active"), kind = "active_sourcing", priority = 85,
                subjectLabel = tostring(srcReq.label or "that item"),
                line = "Still keeping an eye out for " .. tostring(srcReq.label or "what you asked for") .. " on my stops.",
                detail = "Haven't spotted " .. tostring(srcReq.label or "it") .. " yet, but I'll ring your radio soon as I do.",
                followUpLabel = "Appreciate you keeping an eye out.",
                followUpUtterance = "Appreciate you keeping an eye out.",
                timeLabel = "recently", locationLabel = "on the route",
            }
        end
    end
    if type(promMod.GetActivePromise) == "function" then
        local active = promMod.GetActivePromise(actor, playerKey)
        if type(active) == "table" then
            out[#out + 1] = {
                id = "promise:" .. tostring(active.id or "active"), kind = "active_promise", priority = 89,
                subjectLabel = tostring(active.itemLabel or "supplies"),
                line = "You manage to track down " .. tostring(active.itemLabel or "those supplies") .. " yet?",
                detail = "Bring me " .. tostring(active.itemLabel or "what we agreed on") .. " and I'll hold up my end of the deal.",
                followUpLabel = "Still working on finding " .. tostring(active.itemLabel or "it") .. ".",
                followUpUtterance = "Still working on finding " .. tostring(active.itemLabel or "it") .. ".",
                timeLabel = "earlier", locationLabel = "around here",
            }
            return
        end
    end
    local exts = type(actor) == "table" and type(actor.social) == "table" and actor.social.extensions or nil
    local broken = type(exts) == "table" and exts.lastBrokenPromise or nil
    if type(broken) == "table" and (broken.playerKey == playerKey or broken.playerKey == string.gsub(playerKey, "^player:", "")) then
        out[#out + 1] = {
            id = "promise:broken", kind = "broken_promise", priority = 93,
            subjectLabel = tostring(broken.itemLabel or "supplies"),
            line = "Said you'd bring " .. tostring(broken.itemLabel or "those supplies") .. " - guess your word doesn't mean much.",
            detail = "I waited on you and you never showed. Don't expect another handshake deal anytime soon.",
            followUpLabel = "Sorry - things went sideways out there.",
            followUpUtterance = "Sorry - things went sideways out there.",
            timeLabel = "recently", locationLabel = "around here",
        }
    end
end

return Collectors
